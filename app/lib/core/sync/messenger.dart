// The messenger: the piece that ties the database, the relay and the crypto
// together. The UI talks to this class and nothing else.
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';


import '../call/call_signals.dart';
import '../crypto/bytes.dart';
import '../crypto/kdf.dart';
import '../crypto/sender_key.dart';
import '../db/database.dart';
import '../models/models.dart';
import '../net/relay_client.dart';
import '../protocol/wire.dart';
import '../safety/place.dart';
import 'session_manager.dart';

/// Something the UI should react to.
sealed class MessengerEvent {
  const MessengerEvent();
}

/// A message was added or changed.
class MessageEvent extends MessengerEvent {
  const MessageEvent(this.chatId, this.message);
  final String chatId;
  final Message message;
}

/// A chat appeared or its metadata changed.
class ChatEvent extends MessengerEvent {
  const ChatEvent(this.chatId);
  final String chatId;
}

/// Someone is typing (or stopped).
class TypingEvent extends MessengerEvent {
  const TypingEvent(this.chatId, this.peerIdentity, this.typing);
  final String chatId;
  final String peerIdentity;
  final bool typing;
}

/// An inbound call signal.
class CallEvent extends MessengerEvent {
  const CallEvent(this.message, this.from);
  final CallSignalMessage message;

  /// The identity the ratchet authenticated for this envelope. The payload's own
  /// idea of who sent it is worth nothing, so the call handler is told this.
  final String from;
}

/// A status was posted or received.
class StatusEvent extends MessengerEvent {
  const StatusEvent(this.statusId);
  final String statusId;
}

/// Something went wrong that the user should hear about.
class MessengerError extends MessengerEvent {
  const MessengerError(this.message, {this.retryable = true});
  final String message;
  final bool retryable;
}

/// Raised when a decrypted payload tries to reach a chat, or a message, its
/// sender has no business touching. Permanent: retrying the same bytes cannot
/// help, so the message is parked with this reason.
class IncomingRefused implements Exception {
  const IncomingRefused(this.reason);
  final String reason;
  @override
  String toString() => 'refused: $reason';
}

/// How often the published prekey bundle is refreshed while the app polls.
///
/// The relay hands each one-time prekey to one fetcher and then forgets it, so
/// the published set drains as people start conversations. Republishing puts
/// the unused ones back. A prekey the relay dropped without anybody using it
/// can be offered again; one that was used is marked used on this device and
/// never goes back out.
const Duration bundleRefreshInterval = Duration(minutes: 30);

/// How many polls a message may fail before it is parked instead of retried.
const int envelopeAttemptsBeforeParking = 3;

/// Sends and receives messages for one persona on one relay.
class MessengerService {
  MessengerService({
    required this.db,
    required this.relay,
    required this.sessions,
    required this.personaIndex,
    required this.selfIdentity,
  });

  final NabdDatabase db;
  final RelayClient relay;
  final SessionManager sessions;
  final int personaIndex;
  final String selfIdentity;

  /// When the bundle was last published successfully, so a busy poll loop does
  /// not re-publish on every pass.
  DateTime? _lastBundlePublish;

  final StreamController<MessengerEvent> _events = StreamController<MessengerEvent>.broadcast();

  /// Everything the UI listens to.
  Stream<MessengerEvent> get events => _events.stream;

  bool _flushing = false;
  bool _polling = false;

  /// Returns the direct chat with [contact], creating it on first use.
  Future<Chat> ensureDirectChat(Contact contact) async {
    final existing = await db.directChatFor(contact.identity, personaIndex);
    if (existing != null) return existing;
    final chat = Chat(
      id: newNabdId(),
      personaIndex: personaIndex,
      kind: 'direct',
      peerIdentity: contact.identity,
      title: contact.name,
      createdAt: DateTime.now(),
    );
    await db.upsertChat(chat);
    _events.add(ChatEvent(chat.id));
    return chat;
  }

  /// Sends a text message.
  Future<Message> sendText({
    required Chat chat,
    required String body,
    String? replyTo,
    Urgency urgency = Urgency.normal,
    DateTime? notBefore,
  }) async {
    final peer = chat.peerIdentity;
    if (peer == null) {
      throw StateError('text sending for groups goes through sendGroupText');
    }
    final now = DateTime.now();
    final id = newNabdId();
    final message = Message(
      id: id,
      chatId: chat.id,
      senderIdentity: selfIdentity,
      kind: MessageKind.text,
      body: body,
      sentAt: now,
      status: MessageStatus.pending,
      replyTo: replyTo,
      urgency: urgency,
      outgoing: true,
      expiresAt: chat.disappearingSeconds > 0 ? now.add(Duration(seconds: chat.disappearingSeconds)) : null,
    );
    await db.insertMessage(message);
    _events.add(MessageEvent(chat.id, message));

    final payload = textPayload(
      chatId: chat.id,
      messageId: id,
      body: body,
      replyTo: replyTo,
      urgency: urgency.name,
      disappearSeconds: chat.disappearingSeconds > 0 ? chat.disappearingSeconds : null,
    );
    await _queue(chat: chat, peer: peer, messageId: id, payload: payload, notBefore: notBefore);
    return message;
  }

  /// Drops a message that is still waiting in the outbox, before it leaves the
  /// phone. Returns false when it is too late: the message has already gone.
  Future<bool> cancelPendingSend(String messageId) async {
    final existing = await db.message(messageId);
    if (existing == null) return false;
    if (existing.status != MessageStatus.pending) return false;
    await db.deleteQueuedMessage(messageId);
    _events.add(MessageEvent(existing.chatId, existing));
    return true;
  }

  /// Encrypts, uploads and sends an attachment.
  Future<Message> sendAttachment({
    required Chat chat,
    required MessageKind kind,
    required Uint8List bytes,
    required String mimeType,
    required String fileName,
    String caption = '',
    int? durationMs,
  }) async {
    final peer = chat.peerIdentity;
    if (peer == null) throw StateError('attachments to groups are not implemented yet');
    final key = randomBytes(32);
    final nonce = randomBytes(aeadNonceLength);
    final sealed = await aeadSeal(key: key, nonce: nonce, plaintext: bytes);
    final blobId = await relay.uploadBlob(sealed);
    final media = <String, dynamic>{
      'blob': blobId,
      'key': b64u(key),
      'nonce': b64u(nonce),
      'mime': mimeType,
      'name': fileName,
      'size': bytes.length,
      'duration_ms': ?durationMs,
    };
    final now = DateTime.now();
    final id = newNabdId();
    final message = Message(
      id: id,
      chatId: chat.id,
      senderIdentity: selfIdentity,
      kind: kind,
      body: caption,
      media: media,
      sentAt: now,
      status: MessageStatus.pending,
      outgoing: true,
      expiresAt: chat.disappearingSeconds > 0 ? now.add(Duration(seconds: chat.disappearingSeconds)) : null,
    );
    await db.insertMessage(message);
    _events.add(MessageEvent(chat.id, message));
    await _queue(
      chat: chat,
      peer: peer,
      messageId: id,
      payload: mediaPayload(
        chatId: chat.id,
        messageId: id,
        kind: kind.name,
        media: media,
        caption: caption,
        disappearSeconds: chat.disappearingSeconds > 0 ? chat.disappearingSeconds : null,
      ),
    );
    return message;
  }

  /// Sends a copy of [source] into [target], keeping its body and, for media,
  /// the same sealed blob and key. Nothing is re-uploaded: the blob is already
  /// encrypted and the recipient of the copy gets the key inside the payload.
  Future<Message> forwardMessage({required Chat target, required Message source}) async {
    final peer = target.peerIdentity;
    if (peer == null) throw StateError('forwarding to groups is not implemented yet');
    final now = DateTime.now();
    final id = newNabdId();
    final expires = target.disappearingSeconds > 0 ? now.add(Duration(seconds: target.disappearingSeconds)) : null;
    final message = Message(
      id: id,
      chatId: target.id,
      senderIdentity: selfIdentity,
      kind: source.kind,
      body: source.body,
      media: source.media,
      sentAt: now,
      status: MessageStatus.pending,
      urgency: source.urgency,
      outgoing: true,
      expiresAt: expires,
    );
    await db.insertMessage(message);
    _events.add(MessageEvent(target.id, message));

    final media = source.media;
    final payload = media == null
        ? textPayload(
            chatId: target.id,
            messageId: id,
            body: source.body,
            urgency: source.urgency.name,
            disappearSeconds: target.disappearingSeconds > 0 ? target.disappearingSeconds : null,
          )
        : mediaPayload(
            chatId: target.id,
            messageId: id,
            kind: source.kind.name,
            media: media,
            caption: source.body,
            urgency: source.urgency.name,
            disappearSeconds: target.disappearingSeconds > 0 ? target.disappearingSeconds : null,
          );
    await _queue(chat: target, peer: peer, messageId: id, payload: payload);
    return message;
  }

  /// Downloads and decrypts an attachment into memory.
  Future<Uint8List> openAttachment(Map<String, dynamic> media) async {
    final sealed = await relay.downloadBlob(media['blob'] as String);
    return aeadOpen(
      key: b64uDecode(media['key'] as String),
      nonce: b64uDecode(media['nonce'] as String),
      sealed: sealed,
    );
  }

  /// The peer of a direct chat, or a refusal. A reaction, an edit, a delete and
  /// a typing notice are direct-chat only: a group carries none of them yet, and
  /// saying so is better than doing nothing while the screen shows the control.
  String _peerOrRefuse(Chat chat, String what) {
    final peer = chat.peerIdentity;
    if (peer == null) throw UnsupportedError('$what in a group is not built yet');
    return peer;
  }

  /// Sends a reaction.
  Future<void> sendReaction({required Chat chat, required Message message, required String emoji}) async {
    final peer = _peerOrRefuse(chat, 'a reaction');
    final reactions = Map<String, List<String>>.from(message.reactions);
    final list = List<String>.from(reactions[emoji] ?? const <String>[]);
    if (!list.contains(selfIdentity)) list.add(selfIdentity);
    reactions[emoji] = list;
    await db.updateMessage(message.id, <String, Object?>{'reactions': jsonEncode(reactions)});
    final updated = await db.message(message.id);
    if (updated != null) _events.add(MessageEvent(chat.id, updated));
    await _queue(
      chat: chat,
      peer: peer,
      messageId: newNabdId(),
      payload: reactionPayload(chatId: chat.id, messageId: message.id, emoji: emoji),
    );
  }

  /// Edits one of my own messages.
  Future<void> editMessage({required Chat chat, required Message message, required String body}) async {
    final peer = _peerOrRefuse(chat, 'an edit');
    await db.updateMessage(message.id, <String, Object?>{
      'body': body,
      'edited_at': DateTime.now().millisecondsSinceEpoch,
    });
    final updated = await db.message(message.id);
    if (updated != null) _events.add(MessageEvent(chat.id, updated));
    await _queue(
      chat: chat,
      peer: peer,
      messageId: newNabdId(),
      payload: editPayload(chatId: chat.id, messageId: message.id, body: body),
    );
  }

  /// Deletes a message for everyone.
  Future<void> deleteMessage({required Chat chat, required Message message}) async {
    final peer = _peerOrRefuse(chat, 'a delete');
    // Deleting for everybody also forgets the picture or the voice note: leaving
    // it on the phone would make "deleted" a label on a message whose content is
    // still there.
    await db.forgetMedia(message.id);
    await db.updateMessage(message.id, <String, Object?>{'deleted': 1, 'body': ''});
    final updated = await db.message(message.id);
    if (updated != null) _events.add(MessageEvent(chat.id, updated));
    await _queue(
      chat: chat,
      peer: peer,
      messageId: newNabdId(),
      payload: deletePayload(chatId: chat.id, messageId: message.id),
    );
  }

  /// Tells the peer that this device is typing. Nothing is stored.
  Future<void> sendTyping(Chat chat, bool typing) async {
    final peer = _peerOrRefuse(chat, 'a typing notice');
    await _queue(
      chat: chat,
      peer: peer,
      messageId: newNabdId(),
      payload: typingPayload(chatId: chat.id, on: typing),
      retry: false,
    );
  }

  /// Sends one call signal to the other side of [chat].
  ///
  /// Call signals skip the outbox on purpose: an ICE candidate that waits for a
  /// retry is a candidate that arrives after the call gave up, and a hang-up
  /// that waits is a call that will not end. One immediate attempt; the call
  /// layer decides what a failure means.
  Future<void> sendCallSignal({
    required String chatId,
    required String callId,
    required String signal,
    required Map<String, dynamic> data,
  }) async {
    final chat = await db.chat(chatId);
    final peer = chat?.peerIdentity;
    if (chat == null || peer == null) {
      throw StateError('this chat has no single other side to signal');
    }
    final sealed = await sessions.seal(
      relay: relay,
      peerIdentity: peer,
      chatId: chat.id,
      payload: callPayload(chatId: chat.id, callId: callId, signal: signal, data: data),
    );
    await relay.sendEnvelope(to: peer, id: newNabdId(), ciphertext: sealed);
  }

  /// Acknowledges read state, which also tells the peer.
  Future<void> markRead(Chat chat) async {
    final peer = chat.peerIdentity;
    await db.markChatRead(chat.id);
    if (peer == null) return;
    // A read receipt is about what the other side sent, so it names the newest
    // message of theirs. Naming our own newest message told them nothing and,
    // worse, asked them to mark a message of theirs read on our word.
    final incoming = (await db.messages(chat.id)).where((m) => !m.outgoing).toList();
    if (incoming.isEmpty) return;
    incoming.sort((a, b) {
      final at = a.sentAt ?? a.receivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.sentAt ?? b.receivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    await _queue(
      chat: chat,
      peer: peer,
      messageId: newNabdId(),
      payload: receiptPayload(chatId: chat.id, messageId: incoming.first.id, status: 'read'),
      retry: false,
    );
  }

  /// Sends a group message: sealed with my sender key, then delivered to each
  /// member over that member's pairwise session.
  Future<Message> sendGroupText({required Chat chat, required String body}) async {
    final groupId = chat.groupId;
    if (groupId == null) throw StateError('not a group chat');
    final memberRows = await db.groups(personaIndex);
    final group = memberRows.firstWhere((g) => g['id'] == groupId);
    final members = (jsonDecode(group['members'] as String) as List<dynamic>).cast<String>();
    final senderKeyJson = await db.senderKey(personaIndex, groupId, selfIdentity);
    final state = senderKeyJson == null
        ? SenderKeyState.fresh(groupId: groupId, senderIdentity: selfIdentity)
        : SenderKeyState.fromJson(jsonDecode(senderKeyJson) as Map<String, dynamic>);
    final id = newNabdId();
    final inner = textPayload(chatId: chat.id, messageId: id, body: body);
    final sealed = await senderKeyEncrypt(state: state, plaintext: utf8Bytes(jsonEncode(inner)));
    await db.saveSenderKey(personaIndex: personaIndex, groupId: groupId, senderIdentity: selfIdentity, state: jsonEncode(state.toJson()));

    final message = Message(
      id: id,
      chatId: chat.id,
      senderIdentity: selfIdentity,
      kind: MessageKind.text,
      body: body,
      sentAt: DateTime.now(),
      status: MessageStatus.pending,
      outgoing: true,
    );
    await db.insertMessage(message);
    _events.add(MessageEvent(chat.id, message));

    final envelopePayload = groupPayload(
      chatId: chat.id,
      groupId: groupId,
      senderIdentity: selfIdentity,
      iteration: sealed.iteration,
      nonce: b64u(sealed.nonce),
      ciphertext: b64u(sealed.ciphertext),
      innerKind: PayloadKind.text,
      title: chat.title,
    );
    for (final member in members) {
      if (member == selfIdentity) continue;
      await _queue(chat: chat, peer: member, messageId: newNabdId(), payload: envelopePayload);
    }
    return message;
  }

  /// Hands out my sender key to every member of a group, over pairwise sessions.
  Future<void> distributeSenderKey({required Chat chat, required List<String> members}) async {
    final groupId = chat.groupId;
    if (groupId == null) return;
    final state = SenderKeyState.fresh(groupId: groupId, senderIdentity: selfIdentity);
    await db.saveSenderKey(personaIndex: personaIndex, groupId: groupId, senderIdentity: selfIdentity, state: jsonEncode(state.toJson()));
    for (final member in members) {
      if (member == selfIdentity) continue;
      await _queue(
        chat: chat,
        peer: member,
        messageId: newNabdId(),
        payload: senderKeyPayload(
          chatId: chat.id,
          groupId: groupId,
          chainKey: b64u(state.chainKey),
          iteration: state.iteration,
        ),
      );
    }
  }

  /// Posts a photo status: the picture is sealed and uploaded as a blob, and the
  /// status carries the key so each recipient can decrypt it. The relay only
  /// ever holds the sealed bytes, exactly as it does for a chat attachment.
  Future<String> postPhotoStatus({
    required Uint8List bytes,
    required String mimeType,
    required String fileName,
    String caption = '',
  }) async {
    final key = randomBytes(32);
    final nonce = randomBytes(aeadNonceLength);
    final sealed = await aeadSeal(key: key, nonce: nonce, plaintext: bytes);
    final blobId = await relay.uploadBlob(sealed);
    final media = <String, dynamic>{
      'blob': blobId,
      'key': b64u(key),
      'nonce': b64u(nonce),
      'mime': mimeType,
      'name': fileName,
      'size': bytes.length,
    };
    return postStatus(body: caption, kind: MessageKind.image, media: media);
  }

  /// Posts a status: a short update that lives for 24 hours and goes to every
  /// contact this persona has. Nothing is stored on the relay beyond the
  /// encrypted envelope.
  Future<String> postStatus({String body = '', MessageKind kind = MessageKind.text, Map<String, dynamic>? media}) async {
    final now = DateTime.now();
    final expires = now.add(const Duration(hours: 24));
    final id = newNabdId();
    await db.insertStatus(<String, Object?>{
      'id': id,
      'persona_index': personaIndex,
      'author_identity': selfIdentity,
      'kind': kind.name,
      'body': body,
      'media': media == null ? null : jsonEncode(media),
      'created_at': now.millisecondsSinceEpoch,
      'expires_at': expires.millisecondsSinceEpoch,
    });
    _events.add(StatusEvent(id));

    final payload = statusPayload(
      chatId: 'status',
      statusId: id,
      body: body,
      expiresAtSeconds: expires.millisecondsSinceEpoch ~/ 1000,
      kind: kind.name,
      media: media,
    );
    final people = await db.contacts(personaIndex: personaIndex);
    for (final contact in people) {
      await _queue(chat: Chat(
        id: 'status',
        personaIndex: personaIndex,
        kind: 'direct',
        peerIdentity: contact.identity,
        title: contact.name,
        createdAt: now,
      ), peer: contact.identity, messageId: newNabdId(), payload: payload);
    }
    return id;
  }

  /// A time-locked or place-locked capsule: the sealed body only becomes
  /// readable at [unlockAt], or inside [place], or both, depending on [mode].
  ///
  /// The place travels as coordinates so the other device can decide for itself
  /// whether it is inside the circle; the lock is a display lock on both sides,
  /// not encryption that only the right place can open.
  Future<Message> sendCapsule({
    required Chat chat,
    required String body,
    DateTime? unlockAt,
    String mode = 'time',
    Place? place,
  }) async {
    final peer = chat.peerIdentity;
    if (peer == null) throw StateError('capsules need a direct chat');
    final unlockMs = unlockAt?.millisecondsSinceEpoch;
    if (mode != 'place' && unlockMs == null) {
      throw ArgumentError('a capsule with a time needs an unlock time');
    }
    if (mode != 'time' && place == null) {
      throw ArgumentError('a place capsule needs a place');
    }
    final id = newNabdId();
    final message = Message(
      id: id,
      chatId: chat.id,
      senderIdentity: selfIdentity,
      kind: MessageKind.text,
      body: body,
      sentAt: DateTime.now(),
      status: MessageStatus.pending,
      outgoing: true,
    );
    await db.insertMessage(message);
    await db.insertCapsule(<String, Object?>{
      'id': id,
      'chat_id': chat.id,
      'message_id': id,
      'mode': mode,
      'unlock_at': unlockMs,
      'place_lat': place?.lat,
      'place_lon': place?.lon,
      'place_radius': place?.radiusMeters,
      'place_label': place?.label,
      'released': 0,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    _events.add(MessageEvent(chat.id, message));
    await _queue(
      chat: chat,
      peer: peer,
      messageId: id,
      payload: capsulePayload(
        chatId: chat.id,
        messageId: id,
        mode: mode,
        body: body,
        unlockAt: unlockMs == null ? null : unlockMs ~/ 1000,
        placeLabel: place?.label,
        placeLat: place?.lat,
        placeLon: place?.lon,
        placeRadius: place?.radiusMeters,
      ),
    );
    return message;
  }

  /// Adds a message to the outbox and tries to send it right away.
  Future<void> _queue({
    required Chat chat,
    required String peer,
    required String messageId,
    required Map<String, dynamic> payload,
    bool retry = true,
    DateTime? notBefore,
  }) async {
    Uint8List sealed;
    try {
      sealed = await sessions.seal(
        relay: relay,
        peerIdentity: peer,
        chatId: chat.id,
        payload: payload,
      );
    } on Object catch (e) {
      // Anything that stops the seal, a dead relay included, is queued rather
      // than dropped: the session may be creatable on the next pass, and a
      // message the user typed is not the place to find out.
      if (retry) {
        await db.enqueueOutbox(
          chatId: chat.id,
          messageId: messageId,
          peerIdentity: peer,
          payload: <String, dynamic>{'wire': '', 'payload': payload},
          nextAttemptAt: notBefore,
        );
      }
      _events.add(MessengerError(e is RelayException ? e.message : '$e'));
      return;
    }
    await db.enqueueOutbox(
      chatId: chat.id,
      messageId: messageId,
      peerIdentity: peer,
      payload: <String, dynamic>{'wire': b64u(sealed)},
      nextAttemptAt: notBefore,
    );
    await flushOutbox();
  }

  /// Sends everything that is due, with exponential backoff on failure.
  Future<int> flushOutbox() async {
    if (_flushing) return 0;
    _flushing = true;
    var sent = 0;
    try {
      final due = await db.dueOutbox();
      for (final row in due) {
        final id = (row['id'] as num).toInt();
        final messageId = row['message_id'] as String;
        final peer = row['peer_identity'] as String;
        final payload = jsonDecode(row['payload'] as String) as Map<String, dynamic>;
        final wireB64 = payload['wire'] as String?;
        if (wireB64 == null || wireB64.isEmpty) {
          final inner = payload['payload'];
          if (inner is! Map<String, dynamic>) {
            await db.deleteOutbox(id);
            continue;
          }
          try {
            final sealed = await sessions.seal(
              relay: relay,
              peerIdentity: peer,
              chatId: row['chat_id'] as String,
              payload: inner,
            );
            payload['wire'] = b64u(sealed);
            // Saved before the send: a retry must send these bytes, not seal the
            // same message again under a new counter.
            await db.updateOutboxPayload(id, jsonEncode(payload));
          } on Object catch (e) {
            await _backoff(id, row, e);
            continue;
          }
        }
        try {
          await relay.sendEnvelope(
            to: peer,
            id: messageId,
            ciphertext: b64uDecode(payload['wire'] as String),
          );
          await db.deleteOutbox(id);
          final existing = await db.message(messageId);
          if (existing != null && existing.status == MessageStatus.pending) {
            await db.updateMessage(messageId, <String, Object?>{'status': MessageStatus.sent.name});
            final updated = await db.message(messageId);
            if (updated != null) _events.add(MessageEvent(existing.chatId, updated));
          }
          sent++;
        } on RelayException catch (e) {
          if (e.isAuthFailure) {
            // The session ran out. Log in again and keep the message for the next
            // pass: an expired token is not a reason to throw away what the user
            // wrote.
            try {
              await relay.renewSession();
            } on Object {
              // Still no session: the backoff below tries again later.
            }
            await _backoff(id, row, e);
          } else if (!e.isRetryable) {
            await db.deleteOutbox(id);
            await db.updateMessage(messageId, <String, Object?>{'status': MessageStatus.failed.name});
            _events.add(MessengerError(e.message, retryable: false));
          } else {
            await _backoff(id, row, e);
          }
        } on Object catch (e) {
          await _backoff(id, row, e);
        }
      }
    } finally {
      _flushing = false;
    }
    return sent;
  }

  Future<void> _backoff(int id, Map<String, Object?> row, Object error) async {
    final attempts = ((row['attempts'] as num?)?.toInt() ?? 0) + 1;
    final delaySeconds = min(600, pow(2, min(attempts, 9)).toInt() * 5);
    await db.retryOutbox(id, attempts, DateTime.now().add(Duration(seconds: delaySeconds)));
    if (attempts == 1) {
      _events.add(MessengerError('could not reach the relay: $error'));
    }
  }

  /// Fetches, decrypts and stores everything waiting on the relay.
  ///
  /// Nothing is acknowledged before it is stored. A message that fails to open
  /// for a reason that could be temporary is left on the relay and tried again
  /// on the next poll; one that keeps failing, or that can never open, is
  /// parked in the database with its reason instead of being dropped, so the
  /// only thing lost is the ability to read it in place.
  Future<int> pollOnce({int limit = 100}) async {
    if (_polling) return 0;
    _polling = true;
    var handled = 0;
    await _refreshBundleIfStale();
    try {
      final envelopes = await relay.fetchEnvelopes(limit: limit);
      final acked = <String>[];
      for (final envelope in envelopes) {
        // A blocked contact is not read at all: the envelope is acknowledged so
        // the relay does not hand it back, and nothing is stored. Blocking is a
        // decision about what reaches this phone, so it is checked before the
        // envelope is opened rather than after.
        if (await _blocked(envelope.from)) {
          acked.add(envelope.id);
          continue;
        }
        if (await db.hasSeenEnvelope(envelope.id)) {
          acked.add(envelope.id);
          continue;
        }

        // Two copies of the same message can reach us under different relay
        // ids, and the same message re-encoded with its keys in another order
        // is different bytes. Name it by what it says, not by how it was
        // serialised, so both copies are recognised and dropped silently
        // instead of failing in the ratchet and reading as an unreadable
        // message.
        final WireEnvelope wire;
        try {
          wire = WireEnvelope.decode(envelope.ciphertext);
        } on FormatException catch (e) {
          await _park(envelope, error: e.message, ciphertext: b64u(envelope.ciphertext));
          acked.add(envelope.id);
          continue;
        }
        final fingerprint = wire.dedupeKey();
        if (await db.hasSeenEnvelope(fingerprint)) {
          acked.add(envelope.id);
          continue;
        }

        final OpenedEnvelope opened;
        try {
          opened = await sessions.open(wire, relaySender: envelope.from);
        } on FormatException catch (e) {
          // Malformed, unsigned, wrongly signed, replayed or re-addressed: no
          // amount of retrying turns these bytes into a message, so keep them
          // where the reason can be read and stop asking the relay for them.
          await _park(envelope, error: e.message, ciphertext: b64u(envelope.ciphertext), fingerprint: fingerprint);
          acked.add(envelope.id);
          continue;
        } on Object catch (e) {
          final attempts = await db.bumpEnvelopeAttempt(envelope.id, '$e');
          if (attempts < envelopeAttemptsBeforeParking) {
            // Leave it on the relay and try again next poll.
            continue;
          }
          await _park(envelope, error: '$e', ciphertext: b64u(envelope.ciphertext), fingerprint: fingerprint);
          await db.clearEnvelopeAttempts(envelope.id);
          acked.add(envelope.id);
          continue;
        }

        try {
          await _route(opened);
          await db.clearEnvelopeAttempts(envelope.id);
          await db.markEnvelopeSeen(envelope.id);
          await db.markEnvelopeSeen(fingerprint);
          acked.add(envelope.id);
          handled++;
        } on Object catch (e) {
          // It opened, so the ratchet has already moved and the same bytes
          // cannot be replayed. Keep what came out of it instead.
          await db.parkEnvelope(
            id: envelope.id,
            fromIdentity: envelope.from,
            error: '$e',
            payload: jsonEncode(opened.payload),
            chatId: opened.chatId,
          );
          await db.clearEnvelopeAttempts(envelope.id);
          await db.markEnvelopeSeen(envelope.id);
          await db.markEnvelopeSeen(fingerprint);
          acked.add(envelope.id);
          _events.add(MessengerError('a message arrived but could not be filed: $e'));
        }
      }
      await relay.ackEnvelopes(acked);
    } on RelayException catch (e) {
      _events.add(MessengerError(e.message));
    } finally {
      _polling = false;
    }
    // A queued message that is due goes out on the same beat as a poll, so a
    // message written while the relay was unreachable does not sit there until
    // the user happens to type again.
    if (await db.dueOutboxCount() > 0) {
      try {
        await flushOutbox();
      } on Object {
        // flushOutbox records what went wrong and backs the row off.
      }
    }
    return handled;
  }

  /// Tops up the published bundle now and then, so the relay has one-time
  /// prekeys to hand out.
  Future<void> _refreshBundleIfStale() async {
    final last = _lastBundlePublish;
    if (last != null && DateTime.now().difference(last) < bundleRefreshInterval) return;
    try {
      await sessions.publishBundle(relay);
      _lastBundlePublish = DateTime.now();
    } on Object {
      // No relay, no keys to publish. The next poll tries again.
    }
  }

  Future<void> _park(
    RelayEnvelope envelope, {
    required String error,
    required String ciphertext,
    String fingerprint = '',
  }) async {
    await db.parkEnvelope(
      id: envelope.id,
      fromIdentity: envelope.from,
      error: error,
      ciphertext: ciphertext,
    );
    await db.markEnvelopeSeen(envelope.id);
    if (fingerprint.isNotEmpty) await db.markEnvelopeSeen(fingerprint);
    _events.add(MessengerError('a message could not be read: $error'));
  }

  /// Whether this identity is a blocked contact.
  Future<bool> _blocked(String identity) async {
    final contact = await db.contact(identity, personaIndex);
    return contact?.blocked ?? false;
  }

  /// How many messages are parked, waiting to be read again.
  Future<int> parkedCount() => db.parkedEnvelopeCount();

  /// Files the parked messages that did open but could not be routed the first
  /// time. Ones that never opened stay parked with their reason.
  Future<int> replayParked() async {
    var replayed = 0;
    for (final row in await db.parkedEnvelopes()) {
      final payload = row['payload'] as String? ?? '';
      if (payload.isEmpty) continue;
      try {
        await _route(OpenedEnvelope(
          peerIdentity: row['from_identity'] as String,
          chatId: row['chat_id'] as String,
          payload: jsonDecode(payload) as Map<String, dynamic>,
          wasNewSession: false,
        ));
        await db.deleteParkedEnvelope(row['id'] as String);
        replayed++;
      } on Object catch (e) {
        await db.parkEnvelope(
          id: row['id'] as String,
          fromIdentity: row['from_identity'] as String? ?? '',
          error: '$e',
          payload: payload,
          chatId: row['chat_id'] as String? ?? '',
        );
      }
    }
    return replayed;
  }

  /// Handles one decrypted payload.
  Future<void> _route(OpenedEnvelope opened) async {
    final payload = opened.payload;
    final kind = payload['k'] as String? ?? '';
    final peer = opened.peerIdentity;
    // The chat id inside the payload decides where the message lands, so it has
    // to be a chat this sender belongs to. Otherwise anybody could write into
    // a conversation they are not part of.
    // The session decides the conversation. A payload may name the group its
    // own group message belongs to and nothing else: naming another chat would
    // let a peer file a message into a conversation the session did not open.
    final requested = (payload['c'] as String?)?.isNotEmpty == true ? payload['c'] as String : opened.chatId;
    final chatId = await _chatTheSenderMayUse(
      requested,
      peer,
      openedChatId: opened.chatId,
      kind: kind,
      groupId: payload['g'] as String? ?? '',
    );

    switch (kind) {
      case PayloadKind.typing:
        _events.add(TypingEvent(chatId, peer, payload['on'] == true));
        return;
      case PayloadKind.receipt:
        final target = payload['i'] as String?;
        // Only the two states a receipt can name. Anything else would be a
        // string off the wire deciding what a message's state is.
        final asked = payload['s'] as String? ?? 'delivered';
        final status = asked == 'read' ? 'read' : 'delivered';
        if (target != null && await _ownMessage(target, chatId)) {
          await db.updateMessage(target, <String, Object?>{'status': status});
          final updated = await db.message(target);
          if (updated != null) _events.add(MessageEvent(updated.chatId, updated));
        }
        return;
      case PayloadKind.reaction:
        final target = payload['i'] as String?;
        final emoji = payload['e'] as String?;
        if (target != null && emoji != null) {
          final message = await db.message(target);
          // A reaction reaches a message in this chat and nowhere else.
          if (message != null && message.chatId == chatId) {
            final reactions = Map<String, List<String>>.from(message.reactions);
            final list = List<String>.from(reactions[emoji] ?? const <String>[]);
            if (!list.contains(peer)) list.add(peer);
            reactions[emoji] = list;
            await db.updateMessage(target, <String, Object?>{'reactions': jsonEncode(reactions)});
            final updated = await db.message(target);
            if (updated != null) _events.add(MessageEvent(updated.chatId, updated));
          }
        }
        return;
      case PayloadKind.edit:
        final target = payload['i'] as String?;
        if (target != null && await _theirMessage(target, chatId, peer)) {
          await db.updateMessage(target, <String, Object?>{
            'body': payload['b'] as String? ?? '',
            'edited_at': DateTime.now().millisecondsSinceEpoch,
          });
          final updated = await db.message(target);
          if (updated != null) _events.add(MessageEvent(updated.chatId, updated));
        }
        return;
      case PayloadKind.delete:
        final target = payload['i'] as String?;
        if (target != null && await _theirMessage(target, chatId, peer)) {
          await db.updateMessage(target, <String, Object?>{'deleted': 1, 'body': ''});
          final updated = await db.message(target);
          if (updated != null) _events.add(MessageEvent(updated.chatId, updated));
        }
        return;
      case PayloadKind.call:
        final signal = CallSignalMessage.fromPayload(payload);
        if (signal != null) _events.add(CallEvent(signal, peer));
        return;
      case PayloadKind.senderKey:
        final groupId = payload['g'] as String?;
        final chainKey = payload['ck'] as String?;
        if (groupId != null && chainKey != null) {
          await _acceptSenderKey(
            groupId: groupId,
            peer: peer,
            chainKey: chainKey,
            iteration: (payload['it'] as num?)?.toInt() ?? 0,
          );
        }
        return;
      case PayloadKind.group:
        await _routeGroup(chatId, peer, payload);
        return;
      case PayloadKind.status:
        final statusId = payload['i'] as String? ?? newNabdId();
        final expiresSeconds = payload['x'] as num?;
        await db.insertStatus(<String, Object?>{
          'id': statusId,
          'persona_index': personaIndex,
          'author_identity': peer,
          'kind': payload['sk'] as String? ?? 'text',
          'body': payload['b'] as String? ?? '',
          'media': payload['a'] == null ? null : jsonEncode(payload['a']),
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'expires_at': expiresSeconds == null
              ? DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch
              : expiresSeconds.toInt() * 1000,
        });
        _events.add(StatusEvent(statusId));
        return;
      case PayloadKind.text:
      case PayloadKind.media:
      case PayloadKind.capsule:
      case PayloadKind.checkin:
        await _storeIncoming(chatId, peer, payload);
        return;
      default:
        // A kind this version does not know: kept with its reason rather than
        // acknowledged and dropped, so a version that adds it can read it.
        throw IncomingRefused('a message of a kind this version does not know ($kind)');
    }
  }

  /// Returns the chat id a payload may be filed under, or refuses it.
  ///
  /// The chat the session opened is the one the message belongs to. A payload
  /// may name a different chat only to name the group its own group message
  /// belongs to, and then only a group this device has and the sender is in.
  /// A chat id nobody has seen yet is accepted for a direct message, because
  /// the sender is the one who named it and it is created for that sender and
  /// nobody else.
  Future<String> _chatTheSenderMayUse(
    String requested,
    String peer, {
    required String openedChatId,
    required String kind,
    required String groupId,
  }) async {
    if (requested != openedChatId) {
      // Only a group message and a sender key distribution name another chat,
      // and both name the group chat they belong to.
      final namesGroupChat = kind == PayloadKind.group || kind == PayloadKind.senderKey;
      if (!namesGroupChat || groupId.isEmpty) {
        throw IncomingRefused('a message named a chat the session did not open ($requested)');
      }
      final row = await _groupRow(groupId);
      if (row == null) {
        if (kind != PayloadKind.senderKey) {
          throw IncomingRefused('a group message for a group nobody here joined ($groupId)');
        }
        // A group this device has not got yet: the distribution is how it
        // arrives, and taking it is decided in _acceptSenderKey.
        if (await db.chat(requested) != null) {
          throw IncomingRefused('a sender key named a chat of another conversation ($requested)');
        }
        return requested;
      }
      final members = _membersOf(row);
      if (!members.contains(peer) || !members.contains(selfIdentity)) {
        throw IncomingRefused('a group message from somebody outside $groupId');
      }
      final chat = await db.chat(requested);
      if (chat != null && (!chat.isGroup || chat.groupId != groupId)) {
        throw IncomingRefused('a group message named a chat of another conversation ($requested)');
      }
      return requested;
    }
    final chat = await db.chat(requested);
    if (chat == null) return requested;
    if (chat.isGroup) {
      final members = await _groupMembers(chat.groupId ?? '');
      if (!members.contains(peer)) {
        throw IncomingRefused('a group message from somebody outside $requested');
      }
      return requested;
    }
    if (chat.peerIdentity != peer) {
      throw IncomingRefused('a message for a chat with somebody else ($requested)');
    }
    return requested;
  }

  /// The stored group row for [groupId], or null when this device has none.
  Future<Map<String, Object?>?> _groupRow(String groupId) async {
    final rows = await db.groups(personaIndex);
    for (final row in rows) {
      if (row['id'] == groupId) return row;
    }
    return null;
  }

  List<String> _membersOf(Map<String, Object?> group) =>
      (jsonDecode(group['members'] as String? ?? '[]') as List<dynamic>).map((m) => '$m').toList();

  Future<List<String>> _groupMembers(String groupId) async {
    final row = await _groupRow(groupId);
    return row == null ? const <String>[] : _membersOf(row);
  }

  /// Takes a peer's sender key for a group.
  ///
  /// A group is created here only when the peer is already a contact, because
  /// the distribution is the only way a member learns a group exists. A
  /// distribution for a group this device has is accepted only from a member.
  /// One that carries the chain key already stored, at or behind the iteration
  /// already reached, is a replay and is dropped: storing it would throw away
  /// every message read since.
  Future<void> _acceptSenderKey({
    required String groupId,
    required String peer,
    required String chainKey,
    required int iteration,
  }) async {
    final members = await _groupMembers(groupId);
    if (members.isEmpty) {
      final contact = await db.contact(peer, personaIndex);
      if (contact == null || contact.requestPending) {
        throw IncomingRefused('a sender key for a group from somebody unknown');
      }
      await db.upsertGroup(<String, Object?>{
        'id': groupId,
        'persona_index': personaIndex,
        'title': '',
        'members': jsonEncode(<String>[peer, selfIdentity]),
        'admins': jsonEncode(<String>[peer]),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    } else if (!members.contains(peer) || !members.contains(selfIdentity)) {
      throw IncomingRefused('a sender key from somebody outside $groupId');
    }
    final existing = await db.senderKey(personaIndex, groupId, peer);
    if (existing != null) {
      final old = SenderKeyState.fromJson(jsonDecode(existing) as Map<String, dynamic>);
      if (b64u(old.chainKey) == chainKey && iteration <= old.iteration) return;
    }
    final state = SenderKeyState(
      groupId: groupId,
      senderIdentity: peer,
      chainKey: b64uDecode(chainKey),
      iteration: iteration,
    );
    await db.saveSenderKey(
      personaIndex: personaIndex,
      groupId: groupId,
      senderIdentity: peer,
      state: jsonEncode(state.toJson()),
    );
  }

  /// A message of ours in this chat, for a receipt.
  Future<bool> _ownMessage(String id, String chatId) async {
    final message = await db.message(id);
    return message != null && message.chatId == chatId && message.outgoing;
  }

  /// A message of theirs in this chat, for an edit or a delete.
  Future<bool> _theirMessage(String id, String chatId, String peer) async {
    final message = await db.message(id);
    return message != null && message.chatId == chatId && !message.outgoing && message.senderIdentity == peer;
  }

  Future<void> _routeGroup(String chatId, String peer, Map<String, dynamic> payload) async {
    final groupId = payload['g'] as String?;
    if (groupId == null) return;
    final stored = await db.senderKey(personaIndex, groupId, peer);
    if (stored == null) {
      // No key yet: refuse rather than return, so the payload is parked with its
      // reason instead of being acknowledged and lost. Filing the parked
      // messages again once the key has arrived reads it.
      throw IncomingRefused('a group message arrived before its key');
    }
    final state = SenderKeyState.fromJson(jsonDecode(stored) as Map<String, dynamic>);
    final message = GroupMessage(
      groupId: groupId,
      senderIdentity: peer,
      iteration: (payload['it'] as num).toInt(),
      nonce: b64uDecode(payload['n'] as String),
      ciphertext: b64uDecode(payload['ct'] as String),
    );
    final clear = await senderKeyDecrypt(state: state, message: message);
    await db.saveSenderKey(personaIndex: personaIndex, groupId: groupId, senderIdentity: peer, state: jsonEncode(state.toJson()));
    final inner = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    await _storeIncoming(chatId, peer, inner, groupId: groupId, groupTitle: payload['t'] as String? ?? '');
  }

  Future<void> _storeIncoming(
    String chatId,
    String peer,
    Map<String, dynamic> payload, {
    String? groupId,
    String groupTitle = '',
  }) async {
    var chat = await db.chat(chatId);
    if (groupId != null) {
      // A group this device has, and a sender inside it. Nothing is invented
      // here: a group nobody joined is not created by whoever writes into it,
      // or a stranger could put a group in the chat list by naming one.
      final group = await _groupRow(groupId);
      if (group == null) {
        throw IncomingRefused('a group message for a group nobody here joined ($groupId)');
      }
      final members = _membersOf(group);
      if (!members.contains(peer) || !members.contains(selfIdentity)) {
        throw IncomingRefused('a group message from somebody outside $groupId');
      }
      if (chat == null) {
        chat = Chat(
          id: chatId,
          personaIndex: personaIndex,
          kind: 'group',
          groupId: groupId,
          title: groupTitle.isNotEmpty ? groupTitle : (group['title'] as String? ?? ''),
          createdAt: DateTime.now(),
        );
        await db.upsertChat(chat);
        _events.add(ChatEvent(chat.id));
      } else if (!chat.isGroup || chat.groupId != groupId) {
        throw IncomingRefused('a group message named a chat of another conversation ($chatId)');
      }
    }
    if (chat == null) {
      var contact = await db.contact(peer, personaIndex);
      if (contact == null) {
        contact = Contact(
          identity: peer,
          personaIndex: personaIndex,
          name: '',
          requestPending: true,
          createdAt: DateTime.now(),
        );
        await db.upsertContact(contact);
      }
      chat = Chat(
        id: chatId,
        personaIndex: personaIndex,
        kind: 'direct',
        peerIdentity: peer,
        title: contact.name,
        createdAt: DateTime.now(),
      );
      await db.upsertChat(chat);
      _events.add(ChatEvent(chat.id));
    }

    final messageId = payload['i'] as String? ?? newNabdId();
    final kindName = payload['k'] == PayloadKind.media ? (payload['m'] as String? ?? 'file') : 'text';
    final expires = payload['d'] is num
        ? DateTime.now().add(Duration(seconds: (payload['d'] as num).toInt()))
        : null;
    final message = Message(
      id: messageId,
      chatId: chat.id,
      senderIdentity: peer,
      kind: messageKindFromString(kindName),
      body: payload['b'] as String? ?? '',
      media: payload['a'] as Map<String, dynamic>?,
      sentAt: DateTime.now(),
      receivedAt: DateTime.now(),
      status: MessageStatus.delivered,
      replyTo: payload['r'] as String?,
      urgency: urgencyFromString(payload['u'] as String?),
      outgoing: false,
      expiresAt: expires,
    );
    await db.insertMessage(message);
    _events.add(MessageEvent(chat.id, message));

    if (payload['k'] == PayloadKind.capsule) {
      final unlockAt = payload['at'];
      final placeLat = payload['plat'];
      final placeLon = payload['plon'];
      final placeRadius = payload['prad'];
      await db.insertCapsule(<String, Object?>{
        'id': messageId,
        'chat_id': chat.id,
        'message_id': messageId,
        'mode': payload['mode'] as String? ?? 'time',
        'unlock_at': unlockAt is num ? unlockAt.toInt() * 1000 : null,
        'place_lat': placeLat is num ? placeLat.toDouble() : null,
        'place_lon': placeLon is num ? placeLon.toDouble() : null,
        'place_radius': placeRadius is num ? placeRadius.toInt() : null,
        'place_label': payload['place'] as String?,
        'released': unlockAt is num && DateTime.now().millisecondsSinceEpoch >= unlockAt.toInt() * 1000 ? 1 : 0,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  Future<void> dispose() async {
    await _events.close();
  }
}
