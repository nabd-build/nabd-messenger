// S2: a decrypted payload used to name its own destination and could reach
// anything. Now the chat id inside the payload has to be a chat the sender
// belongs to, and an edit, a delete, a reaction or a receipt only lands on a
// message that is in that chat, and only on a message of theirs (for an edit or
// a delete) or of ours (for a receipt).
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeRelay extends RelayClient {
  _FakeRelay() : super(baseUrl: 'http://fake.invalid');

  final List<RelayEnvelope> waiting = <RelayEnvelope>[];
  int sent = 0;

  @override
  Future<List<RelayEnvelope>> fetchEnvelopes({int limit = 100}) async => List<RelayEnvelope>.of(waiting);

  @override
  Future<void> ackEnvelopes(List<String> ids) async => waiting.removeWhere((e) => ids.contains(e.id));
}

Future<PreKeyBundle> _bundleFor(PersonaKeys keys, {required DhKeyPair spk}) async => PreKeyBundle(
      identityKey: keys.signing.publicKey,
      dhIdentity: keys.dh.publicKey,
      signedPreKeyId: 1,
      signedPreKey: spk.publicKey,
      signedPreKeySignature: await signBytes(keys.signing, spk.publicKey),
      dhIdentitySignature: await signBytes(
        keys.signing,
        dhIdentitySigningBytes(dhIdentity: keys.dh.publicKey, signedPreKey: spk.publicKey),
      ),
    );

Future<WireEnvelope> _init({
  required PersonaKeys from,
  required PersonaKeys to,
  required PreKeyBundle bundle,
  required String chatId,
  required Map<String, dynamic> payload,
}) async {
  final handshake = await x3dhInitiate(me: from, bundle: bundle, expectedIdentityKey: b64uDecode(to.identity));
  final state = await ratchetInitSender(sharedSecret: handshake.sharedSecret, remoteRatchetKey: bundle.signedPreKey);
  final ad = Uint8List.fromList(handshake.associatedData);
  final message = await ratchetEncrypt(
    state: state,
    plaintext: utf8.encode(jsonEncode(<String, dynamic>{...payload, 'c': chatId})),
    associatedData: ad,
  );
  final dhIdentity = b64u(from.dh.publicKey);
  final ephemeral = b64u(handshake.ephemeral.publicKey);
  return WireEnvelope(
    type: WireType.init,
    from: from.identity,
    to: to.identity,
    chatId: chatId,
    ratchet: message,
    associatedData: ad,
    dhIdentity: dhIdentity,
    ephemeral: ephemeral,
    signedPreKeyId: bundle.signedPreKeyId,
    signature: b64u(await signBytes(
      from.signing,
      initSigningBytes(
        from: from.identity,
        to: to.identity,
        chatId: chatId,
        associatedData: ad,
        dhIdentity: dhIdentity,
        ephemeral: ephemeral,
        signedPreKeyId: bundle.signedPreKeyId,
        oneTimePreKeyId: null,
      ),
    )),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  late PersonaKeys alice;
  late PersonaKeys bob;
  late PersonaKeys carol;
  late PreKeyBundle bobBundle;
  late NabdDatabase db;
  late _FakeRelay relay;
  late MessengerService messenger;

  setUp(() async {
    alice = await PersonaKeys.derive(generateMasterSeed(), 0);
    bob = await PersonaKeys.derive(generateMasterSeed(), 0);
    carol = await PersonaKeys.derive(generateMasterSeed(), 0);
    final bobSpk = await generateDhKeyPair();
    bobBundle = await _bundleFor(bob, spk: bobSpk);

    db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await db.savePreKey(personaIndex: 0, kind: 'spk', keyId: 1, priv: b64u(bobSpk.privateKey), pub: b64u(bobSpk.publicKey));

    relay = _FakeRelay();
    messenger = MessengerService(
      db: db,
      relay: relay,
      sessions: SessionManager(db: db, personaIndex: 0, keys: bob),
      personaIndex: 0,
      selfIdentity: bob.identity,
    );

    // A conversation that already exists on Bob's phone, with Carol.
    await db.upsertChat(Chat(
      id: 'chat-with-carol',
      personaIndex: 0,
      kind: 'direct',
      peerIdentity: carol.identity,
      title: 'Carol',
      createdAt: DateTime.now(),
    ));
    await db.insertMessage(Message(
      id: 'carol-says',
      chatId: 'chat-with-carol',
      senderIdentity: carol.identity,
      kind: MessageKind.text,
      body: 'from carol',
      outgoing: false,
      sentAt: DateTime.now(),
    ));
    await db.insertMessage(Message(
      id: 'bob-says',
      chatId: 'chat-with-carol',
      senderIdentity: bob.identity,
      kind: MessageKind.text,
      body: 'from bob',
      outgoing: true,
      sentAt: DateTime.now(),
    ));
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> deliver(Map<String, dynamic> payload, {required String chatId}) async {
    final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: chatId, payload: payload);
    relay.waiting.add(RelayEnvelope(
      id: 'env-${++relay.sent}',
      from: alice.identity,
      ciphertext: envelope.encode(),
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    ));
    await messenger.pollOnce();
  }

  test('a payload cannot file itself into somebody else\'s conversation', () async {
    await deliver(<String, dynamic>{'k': 'text', 'b': 'injected', 'i': 'm-injected'}, chatId: 'chat-with-carol');

    expect(await db.message('m-injected'), isNull, reason: 'the message must not land in Carol\'s chat');
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['error'], contains('somebody else'));
  });

  test('an edit of somebody else\'s message is ignored', () async {
    await deliver(<String, dynamic>{'k': 'edit', 'i': 'carol-says', 'b': 'rewritten'}, chatId: 'chat-with-carol');
    expect((await db.message('carol-says'))?.body, 'from carol');
  });

  test('a delete of somebody else\'s message is ignored', () async {
    await deliver(<String, dynamic>{'k': 'delete', 'i': 'carol-says'}, chatId: 'chat-with-carol');
    final message = await db.message('carol-says');
    expect(message?.deleted, isFalse);
    expect(message?.body, 'from carol');
  });

  test('a reaction to a message in another chat is ignored', () async {
    await deliver(<String, dynamic>{'k': 'reaction', 'i': 'carol-says', 'e': 'x'}, chatId: 'a-different-chat');
    expect((await db.message('carol-says'))?.reactions, isEmpty);
  });

  test('a reaction to a message in this chat lands', () async {
    await deliver(<String, dynamic>{'k': 'text', 'b': 'from alice', 'i': 'm-from-alice'}, chatId: 'chat-with-alice');
    await deliver(<String, dynamic>{'k': 'reaction', 'i': 'm-from-alice', 'e': 'x'}, chatId: 'chat-with-alice');
    // ignore: avoid_print
    expect((await db.message('m-from-alice'))?.reactions.keys, contains('x'));
  });

  test('a receipt for a message that is not ours is ignored', () async {
    await deliver(<String, dynamic>{'k': 'receipt', 'i': 'carol-says', 's': 'read'}, chatId: 'chat-with-carol');
    expect((await db.message('carol-says'))?.status, isNot(MessageStatus.read));
  });

  test('a message into a chat nobody has seen yet still arrives', () async {
    await deliver(<String, dynamic>{'k': 'text', 'b': 'hello', 'i': 'm-new'}, chatId: 'chat-with-alice');
    final message = await db.message('m-new');
    expect(message?.body, 'hello');
    expect(message?.chatId, 'chat-with-alice');
    expect((await db.chat('chat-with-alice'))?.peerIdentity, alice.identity);
  });

  test('a receipt cannot name a state of its own choosing', () async {
    await deliver(<String, dynamic>{'k': 'receipt', 'i': 'bob-says', 's': 'exploded'}, chatId: 'chat-with-carol');
    expect((await db.message('bob-says'))?.status, isNot('exploded'));
  });
}
