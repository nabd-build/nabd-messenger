// P1 to P4 from the third review pass, on the receive path itself: the session
// decides which chat a message belongs to, a group is not created by whoever
// writes into it, a sender key comes only from a member, and a replayed sender
// key cannot throw away what has already been read.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/sender_key.dart';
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

/// Seals [payload] as it stands, so a test can name a chat inside the payload
/// that is not the chat on the envelope.
Future<WireEnvelope> _seal({
  required PersonaKeys from,
  required PersonaKeys to,
  required PreKeyBundle bundle,
  required String envelopeChatId,
  required Map<String, dynamic> payload,
}) async {
  final handshake = await x3dhInitiate(me: from, bundle: bundle, expectedIdentityKey: b64uDecode(to.identity));
  final state = await ratchetInitSender(sharedSecret: handshake.sharedSecret, remoteRatchetKey: bundle.signedPreKey);
  final ad = Uint8List.fromList(handshake.associatedData);
  final message = await ratchetEncrypt(
    state: state,
    plaintext: utf8.encode(jsonEncode(payload)),
    associatedData: ad,
  );
  final dhIdentity = b64u(from.dh.publicKey);
  final ephemeral = b64u(handshake.ephemeral.publicKey);
  return WireEnvelope(
    type: WireType.init,
    from: from.identity,
    to: to.identity,
    chatId: envelopeChatId,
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
        chatId: envelopeChatId,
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
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> deliver(PersonaKeys from, Map<String, dynamic> payload, {required String envelopeChatId}) async {
    final envelope = await _seal(
      from: from,
      to: bob,
      bundle: bobBundle,
      envelopeChatId: envelopeChatId,
      payload: payload,
    );
    relay.waiting.add(RelayEnvelope(
      id: 'env-${++relay.sent}',
      from: from.identity,
      ciphertext: envelope.encode(),
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    ));
    await messenger.pollOnce();
  }

  Future<void> chat(String id, {required String peer, bool group = false, String? groupId}) => db.upsertChat(Chat(
        id: id,
        personaIndex: 0,
        kind: group ? 'group' : 'direct',
        peerIdentity: group ? null : peer,
        groupId: groupId,
        title: id,
        createdAt: DateTime.now(),
      ));

  Future<void> group(String id, List<String> members) => db.upsertGroup(<String, Object?>{
        'id': id,
        'persona_index': 0,
        'title': 'group $id',
        'members': jsonEncode(members),
        'admins': jsonEncode(<String>[members.first]),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

  test('a payload cannot name a chat the session did not open', () async {
    await chat('chat-with-carol', peer: carol.identity);
    await chat('chat-with-carol-2', peer: carol.identity);

    await deliver(
      carol,
      <String, dynamic>{'k': 'text', 'c': 'chat-with-carol-2', 'b': 'sideways', 'i': 'm-sideways'},
      envelopeChatId: 'chat-with-carol',
    );

    expect(await db.message('m-sideways'), isNull, reason: 'the payload does not choose the chat');
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['error'], contains('did not open'));
  });

  test('a stranger cannot put a group in the chat list with a sender key', () async {
    await deliver(
      alice,
      senderKeyPayload(chatId: 'g-chat-stranger', groupId: 'g-stranger', chainKey: b64u(randomBytes(32)), iteration: 0),
      envelopeChatId: 'chat-with-alice',
    );

    final groups = await db.groups(0);
    expect(groups, isEmpty, reason: 'no group is created for somebody who is not a contact');
    expect(await db.chat('g-chat-stranger'), isNull);
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['error'], contains('unknown'));
  });

  test('a contact can hand out a group key, and the group is made then', () async {
    await db.upsertContact(Contact(
      identity: alice.identity,
      personaIndex: 0,
      name: 'Alice',
      requestPending: false,
      createdAt: DateTime.now(),
    ));

    await deliver(
      alice,
      senderKeyPayload(chatId: 'g-chat-1', groupId: 'g-1', chainKey: b64u(randomBytes(32)), iteration: 0),
      envelopeChatId: 'chat-with-alice',
    );

    final groups = await db.groups(0);
    expect(groups, hasLength(1));
    expect(jsonDecode(groups.first['members'] as String), containsAll(<String>[alice.identity, bob.identity]));
    expect(await db.senderKey(0, 'g-1', alice.identity), isNotNull);
  });

  test('a sender key from somebody outside the group is refused', () async {
    await group('g-2', <String>[bob.identity, 'someone-else']);

    await deliver(
      carol,
      senderKeyPayload(chatId: 'g-chat-2', groupId: 'g-2', chainKey: b64u(randomBytes(32)), iteration: 0),
      envelopeChatId: 'chat-with-carol',
    );

    expect(await db.senderKey(0, 'g-2', carol.identity), isNull);
    final parked = await db.parkedEnvelopes();
    expect(parked.first['error'], contains('outside'));
  });

  test('a replayed sender key does not reset a chain that has moved', () async {
    await group('g-3', <String>[bob.identity, alice.identity]);
    final chainKey = b64u(randomBytes(32));

    await deliver(
      alice,
      senderKeyPayload(chatId: 'g-chat-3', groupId: 'g-3', chainKey: chainKey, iteration: 0),
      envelopeChatId: 'chat-with-alice',
    );
    final stored = SenderKeyState.fromJson(jsonDecode((await db.senderKey(0, 'g-3', alice.identity))!) as Map<String, dynamic>);
    expect(stored.iteration, 0);

    stored.iteration = 7;
    await db.saveSenderKey(personaIndex: 0, groupId: 'g-3', senderIdentity: alice.identity, state: jsonEncode(stored.toJson()));

    await deliver(
      alice,
      senderKeyPayload(chatId: 'g-chat-3', groupId: 'g-3', chainKey: chainKey, iteration: 0),
      envelopeChatId: 'chat-with-alice',
    );

    final after = SenderKeyState.fromJson(jsonDecode((await db.senderKey(0, 'g-3', alice.identity))!) as Map<String, dynamic>);
    expect(after.iteration, 7, reason: 'an old distribution cannot move the chain backwards');
  });

  test('a group message for a group nobody joined is refused', () async {
    await deliver(
      alice,
      <String, dynamic>{
        'k': 'group',
        'c': 'g-chat-none',
        'g': 'g-none',
        'it': 0,
        'n': b64u(randomBytes(12)),
        'ct': b64u(randomBytes(32)),
      },
      envelopeChatId: 'chat-with-alice',
    );

    expect(await db.chat('g-chat-none'), isNull, reason: 'no chat is invented for an unknown group');
    expect(await db.groups(0), isEmpty);
    final parked = await db.parkedEnvelopes();
    expect(parked.first['error'], contains('nobody here joined'));
  });

  test("a group message cannot land in another group's chat", () async {
    await group('g-4', <String>[bob.identity, alice.identity]);
    await group('g-5', <String>[bob.identity, alice.identity]);
    await chat('g-chat-4', peer: '', group: true, groupId: 'g-4');

    await deliver(
      alice,
      <String, dynamic>{
        'k': 'group',
        'c': 'g-chat-4',
        'g': 'g-5',
        'it': 0,
        'n': b64u(randomBytes(12)),
        'ct': b64u(randomBytes(32)),
      },
      envelopeChatId: 'chat-with-alice',
    );

    final parked = await db.parkedEnvelopes();
    expect(parked.first['error'], contains('another conversation'));
  });

  test('a group message that arrives before its key is kept, not lost', () async {
    await group('g-6', <String>[bob.identity, alice.identity]);

    await deliver(
      alice,
      <String, dynamic>{
        'k': 'group',
        'c': 'g-chat-6',
        'g': 'g-6',
        'it': 0,
        'n': b64u(randomBytes(12)),
        'ct': b64u(randomBytes(32)),
      },
      envelopeChatId: 'chat-with-alice',
    );

    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1), reason: 'H8: a quiet return lost the message for good');
    expect(parked.first['error'], contains('before its key'));
  });
}
