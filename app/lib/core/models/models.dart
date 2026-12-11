// Plain data classes for everything the app stores. They are deliberately
// dependency-free: no code generation, no annotations, just fromMap/toMap.
import 'dart:convert';

/// How urgent a message is (signature feature H).
enum Urgency { normal, important, urgent }

Urgency urgencyFromString(String? value) => switch (value) {
      'important' => Urgency.important,
      'urgent' => Urgency.urgent,
      _ => Urgency.normal,
    };

/// What kind of content a message carries.
enum MessageKind { text, image, video, file, voice, sticker, poll, system, call }

MessageKind messageKindFromString(String? value) => switch (value) {
      'image' => MessageKind.image,
      'video' => MessageKind.video,
      'file' => MessageKind.file,
      'voice' => MessageKind.voice,
      'sticker' => MessageKind.sticker,
      'poll' => MessageKind.poll,
      'system' => MessageKind.system,
      'call' => MessageKind.call,
      _ => MessageKind.text,
    };

/// Delivery state of an outgoing message.
enum MessageStatus { pending, sent, delivered, read, failed }

MessageStatus messageStatusFromString(String? value) => switch (value) {
      'sent' => MessageStatus.sent,
      'delivered' => MessageStatus.delivered,
      'read' => MessageStatus.read,
      'failed' => MessageStatus.failed,
      _ => MessageStatus.pending,
    };

/// One persona: an independent identity inside the same app (feature A).
class Persona {
  const Persona({
    required this.index,
    required this.name,
    this.bio = '',
    this.avatarPath,
    this.relayUrl = '',
    this.quietStart,
    this.quietEnd,
    this.active = false,
    required this.createdAt,
  });

  final int index;
  final String name;
  final String bio;
  final String? avatarPath;
  final String relayUrl;
  final int? quietStart;
  final int? quietEnd;
  final bool active;
  final DateTime createdAt;

  Persona copyWith({
    String? name,
    String? bio,
    String? avatarPath,
    String? relayUrl,
    bool? active,
    int? quietStart,
    int? quietEnd,
    bool clearQuiet = false,
  }) =>
      Persona(
        index: index,
        name: name ?? this.name,
        bio: bio ?? this.bio,
        avatarPath: avatarPath ?? this.avatarPath,
        relayUrl: relayUrl ?? this.relayUrl,
        quietStart: clearQuiet ? null : (quietStart ?? this.quietStart),
        quietEnd: quietEnd,
        active: active ?? this.active,
        createdAt: createdAt,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'persona_index': index,
        'name': name,
        'bio': bio,
        'avatar_path': avatarPath,
        'relay_url': relayUrl,
        'quiet_start': quietStart,
        'quiet_end': quietEnd,
        'active': active ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  static Persona fromMap(Map<String, Object?> map) => Persona(
        index: (map['persona_index'] as num).toInt(),
        name: map['name'] as String? ?? '',
        bio: map['bio'] as String? ?? '',
        avatarPath: map['avatar_path'] as String?,
        relayUrl: map['relay_url'] as String? ?? '',
        quietStart: (map['quiet_start'] as num?)?.toInt(),
        quietEnd: (map['quiet_end'] as num?)?.toInt(),
        active: (map['active'] as num?)?.toInt() == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((map['created_at'] as num?)?.toInt() ?? 0),
      );
}

/// A contact inside one persona.
class Contact {
  const Contact({
    required this.identity,
    required this.personaIndex,
    required this.name,
    this.username = '',
    this.avatarPath,
    this.safetyNumber = '',
    this.verified = false,
    this.blocked = false,
    this.emergency = false,
    this.relayUrl = '',
    this.requestPending = false,
    this.createdAt,
  });

  /// Base64url Ed25519 public key: the contact's permanent address.
  final String identity;
  final int personaIndex;
  final String name;
  final String username;
  final String? avatarPath;
  final String safetyNumber;
  final bool verified;
  final bool blocked;

  /// Emergency contacts may break through Do-Not-Disturb with Urgent messages.
  final bool emergency;
  final String relayUrl;

  /// True while the contact sits in the message-requests inbox.
  final bool requestPending;
  final DateTime? createdAt;

  Contact copyWith({
    String? name,
    String? username,
    String? safetyNumber,
    bool? verified,
    bool? blocked,
    bool? emergency,
    bool? requestPending,
    String? relayUrl,
  }) =>
      Contact(
        identity: identity,
        personaIndex: personaIndex,
        name: name ?? this.name,
        username: username ?? this.username,
        avatarPath: avatarPath,
        safetyNumber: safetyNumber ?? this.safetyNumber,
        verified: verified ?? this.verified,
        blocked: blocked ?? this.blocked,
        emergency: emergency ?? this.emergency,
        relayUrl: relayUrl ?? this.relayUrl,
        requestPending: requestPending ?? this.requestPending,
        createdAt: createdAt,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'identity': identity,
        'persona_index': personaIndex,
        'name': name,
        'username': username,
        'avatar_path': avatarPath,
        'safety_number': safetyNumber,
        'verified': verified ? 1 : 0,
        'blocked': blocked ? 1 : 0,
        'emergency': emergency ? 1 : 0,
        'relay_url': relayUrl,
        'request_pending': requestPending ? 1 : 0,
        'created_at': (createdAt ?? DateTime.now()).millisecondsSinceEpoch,
      };

  static Contact fromMap(Map<String, Object?> map) => Contact(
        identity: map['identity'] as String,
        personaIndex: (map['persona_index'] as num).toInt(),
        name: map['name'] as String? ?? '',
        username: map['username'] as String? ?? '',
        avatarPath: map['avatar_path'] as String?,
        safetyNumber: map['safety_number'] as String? ?? '',
        verified: (map['verified'] as num?)?.toInt() == 1,
        blocked: (map['blocked'] as num?)?.toInt() == 1,
        emergency: (map['emergency'] as num?)?.toInt() == 1,
        relayUrl: map['relay_url'] as String? ?? '',
        requestPending: (map['request_pending'] as num?)?.toInt() == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

/// The last thing that happened in a chat, for the conversation list. Built
/// from the newest message plus its capsule row, if it has one.
class ChatPreview {
  const ChatPreview({
    required this.chatId,
    required this.kind,
    this.body = '',
    this.outgoing = false,
    this.deleted = false,
    this.capsuleMode,
    this.capsuleUnlockAt,
    this.status = MessageStatus.sent,
    this.durationMs,
  });

  final String chatId;
  final String kind;
  final String body;
  final bool outgoing;
  final bool deleted;
  final String? capsuleMode;
  final DateTime? capsuleUnlockAt;

  /// Delivery state of your own newest message, for the tick marks.
  final MessageStatus status;

  /// Length of a voice note, when the newest message is one.
  final int? durationMs;

  /// True when the newest message is a capsule that has not opened yet.
  bool get locked =>
      capsuleMode != null && (capsuleUnlockAt == null || capsuleUnlockAt!.isAfter(DateTime.now()));
}

/// A conversation: one-to-one or group.
class Chat {
  const Chat({
    required this.id,
    required this.personaIndex,
    required this.kind,
    this.peerIdentity,
    this.groupId,
    this.title = '',
    this.avatarPath,
    this.muted = false,
    this.pinned = false,
    this.archived = false,
    this.disappearingSeconds = 0,
    this.unread = 0,
    this.lastMessageAt,
    this.preview,
    required this.createdAt,
  });

  final String id;
  final int personaIndex;

  /// 'direct' or 'group'.
  final String kind;
  final String? peerIdentity;
  final String? groupId;
  final String title;
  final String? avatarPath;
  final bool muted;
  final bool pinned;
  final bool archived;
  final int disappearingSeconds;
  final int unread;
  final DateTime? lastMessageAt;

  /// The newest message, for the conversation list. Null until it is loaded.
  final ChatPreview? preview;
  final DateTime createdAt;

  bool get isGroup => kind == 'group';

  Chat copyWith({
    String? title,
    String? avatarPath,
    bool? muted,
    bool? pinned,
    bool? archived,
    int? disappearingSeconds,
    int? unread,
    DateTime? lastMessageAt,
    ChatPreview? preview,
  }) =>
      Chat(
        id: id,
        personaIndex: personaIndex,
        kind: kind,
        peerIdentity: peerIdentity,
        groupId: groupId,
        title: title ?? this.title,
        avatarPath: avatarPath ?? this.avatarPath,
        muted: muted ?? this.muted,
        pinned: pinned ?? this.pinned,
        archived: archived ?? this.archived,
        disappearingSeconds: disappearingSeconds ?? this.disappearingSeconds,
        unread: unread ?? this.unread,
        preview: preview ?? this.preview,
        lastMessageAt: lastMessageAt ?? this.lastMessageAt,
        createdAt: createdAt,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'persona_index': personaIndex,
        'kind': kind,
        'peer_identity': peerIdentity,
        'group_id': groupId,
        'title': title,
        'avatar_path': avatarPath,
        'muted': muted ? 1 : 0,
        'pinned': pinned ? 1 : 0,
        'archived': archived ? 1 : 0,
        'disappearing_seconds': disappearingSeconds,
        'unread': unread,
        'last_message_at': lastMessageAt?.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  static Chat fromMap(Map<String, Object?> map) => Chat(
        id: map['id'] as String,
        personaIndex: (map['persona_index'] as num).toInt(),
        kind: map['kind'] as String? ?? 'direct',
        peerIdentity: map['peer_identity'] as String?,
        groupId: map['group_id'] as String?,
        title: map['title'] as String? ?? '',
        avatarPath: map['avatar_path'] as String?,
        muted: (map['muted'] as num?)?.toInt() == 1,
        pinned: (map['pinned'] as num?)?.toInt() == 1,
        archived: (map['archived'] as num?)?.toInt() == 1,
        disappearingSeconds: (map['disappearing_seconds'] as num?)?.toInt() ?? 0,
        unread: (map['unread'] as num?)?.toInt() ?? 0,
        lastMessageAt: map['last_message_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((map['last_message_at'] as num).toInt()),
        createdAt: DateTime.fromMillisecondsSinceEpoch((map['created_at'] as num?)?.toInt() ?? 0),
      );
}

/// One message.
class Message {
  const Message({
    required this.id,
    required this.chatId,
    required this.senderIdentity,
    required this.kind,
    this.body = '',
    this.media,
    this.sentAt,
    this.receivedAt,
    this.status = MessageStatus.pending,
    this.replyTo,
    this.editedAt,
    this.deleted = false,
    this.expiresAt,
    this.urgency = Urgency.normal,
    this.reactions = const <String, List<String>>{},
    this.outgoing = true,
    this.starred = false,
    this.transcript,
    });

  final String id;
  final String chatId;
  final String senderIdentity;
  final MessageKind kind;
  final String body;

  /// Metadata for attachments: blob id, key, nonce, mime type, size, duration.
  final Map<String, dynamic>? media;
  final DateTime? sentAt;
  final DateTime? receivedAt;
  final MessageStatus status;
  final String? replyTo;
  final DateTime? editedAt;
  final bool deleted;
  final DateTime? expiresAt;
  final Urgency urgency;
  final Map<String, List<String>> reactions;
  final bool outgoing;
  final bool starred;

  /// On-device speech-to-text of a voice note (feature G), when available.
  final String? transcript;

  bool get isDeleted => deleted;

  Message copyWith({
    String? body,
    MessageStatus? status,
    DateTime? sentAt,
    DateTime? receivedAt,
    DateTime? editedAt,
    bool? deleted,
    Map<String, List<String>>? reactions,
    bool? starred,
    String? transcript,
    Map<String, dynamic>? media,
  }) =>
      Message(
        id: id,
        chatId: chatId,
        senderIdentity: senderIdentity,
        kind: kind,
        body: body ?? this.body,
        media: media ?? this.media,
        sentAt: sentAt ?? this.sentAt,
        receivedAt: receivedAt ?? this.receivedAt,
        status: status ?? this.status,
        replyTo: replyTo,
        editedAt: editedAt ?? this.editedAt,
        deleted: deleted ?? this.deleted,
        expiresAt: expiresAt,
        urgency: urgency,
        reactions: reactions ?? this.reactions,
        outgoing: outgoing,
        starred: starred ?? this.starred,
        transcript: transcript ?? this.transcript,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'chat_id': chatId,
        'sender_identity': senderIdentity,
        'kind': kind.name,
        'body': body,
        'media': media == null ? null : jsonEncode(media),
        'sent_at': sentAt?.millisecondsSinceEpoch,
        'received_at': receivedAt?.millisecondsSinceEpoch,
        'status': status.name,
        'reply_to': replyTo,
        'edited_at': editedAt?.millisecondsSinceEpoch,
        'deleted': deleted ? 1 : 0,
        'expires_at': expiresAt?.millisecondsSinceEpoch,
        'urgency': urgency.name,
        'reactions': jsonEncode(reactions),
        'outgoing': outgoing ? 1 : 0,
        'starred': starred ? 1 : 0,
        'transcript': transcript,
      };

  static Message fromMap(Map<String, Object?> map) {
    final reactionsRaw = map['reactions'] as String?;
    final reactions = <String, List<String>>{};
    if (reactionsRaw != null && reactionsRaw.isNotEmpty) {
      final decoded = jsonDecode(reactionsRaw);
      if (decoded is Map) {
        decoded.forEach((key, value) {
          if (value is List) {
            reactions['$key'] = value.map((e) => '$e').toList();
          }
        });
      }
    }
    final mediaRaw = map['media'] as String?;
    return Message(
      id: map['id'] as String,
      chatId: map['chat_id'] as String,
      senderIdentity: map['sender_identity'] as String,
      kind: messageKindFromString(map['kind'] as String?),
      body: map['body'] as String? ?? '',
      media: mediaRaw == null || mediaRaw.isEmpty ? null : jsonDecode(mediaRaw) as Map<String, dynamic>,
      sentAt: map['sent_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((map['sent_at'] as num).toInt()),
      receivedAt: map['received_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((map['received_at'] as num).toInt()),
      status: messageStatusFromString(map['status'] as String?),
      replyTo: map['reply_to'] as String?,
      editedAt: map['edited_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((map['edited_at'] as num).toInt()),
      deleted: (map['deleted'] as num?)?.toInt() == 1,
      expiresAt: map['expires_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch((map['expires_at'] as num).toInt()),
      urgency: urgencyFromString(map['urgency'] as String?),
      reactions: reactions,
      outgoing: (map['outgoing'] as num?)?.toInt() != 0,
      starred: (map['starred'] as num?)?.toInt() == 1,
      transcript: map['transcript'] as String?,
    );
  }
}
