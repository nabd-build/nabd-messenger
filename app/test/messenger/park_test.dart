// S1: a message that cannot be read used to be acknowledged and dropped.
//
// The fix has three parts, and each one is a test here: a failure that could be
// temporary is retried and stays on the relay; a failure that can never clear
// is kept in the database with its reason instead of vanishing; and a message
// that opened but could not be filed keeps its plaintext, which can be filed
// again later.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A relay that keeps envelopes in a list instead of on a network.
class _FakeRelay extends RelayClient {
  _FakeRelay() : super(baseUrl: 'http://fake.invalid');

  final List<RelayEnvelope> waiting = <RelayEnvelope>[];
  final List<String> acked = <String>[];
  int sent = 0;

  void put(Uint8List ciphertext, {String from = '', String id = ''}) {
    waiting.add(RelayEnvelope(
      id: id.isEmpty ? 'env-${++sent}' : id,
      from: from,
      ciphertext: ciphertext,
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    ));
  }

  @override
  Future<List<RelayEnvelope>> fetchEnvelopes({int limit = 100}) async => List<RelayEnvelope>.of(waiting);

  @override
  Future<void> ackEnvelopes(List<String> ids) async {
    acked.addAll(ids);
    waiting.removeWhere((e) => ids.contains(e.id));
  }

  int published = 0;
  Map<String, dynamic>? lastBundle;

  @override
  Future<void> publishBundle(Map<String, dynamic> bundle) async {
    published++;
    lastBundle = bundle;
  }
}

Future<PreKeyBundle> _bundleFor(PersonaKeys keys, {required DhKeyPair spk, DhKeyPair? opk}) async => PreKeyBundle(
      identityKey: keys.signing.publicKey,
      dhIdentity: keys.dh.publicKey,
      signedPreKeyId: 1,
      signedPreKey: spk.publicKey,
      signedPreKeySignature: await signBytes(keys.signing, spk.publicKey),
      dhIdentitySignature: await signBytes(
        keys.signing,
        dhIdentitySigningBytes(dhIdentity: keys.dh.publicKey, signedPreKey: spk.publicKey),
      ),
      oneTimePreKeyId: opk == null ? null : 2,
      oneTimePreKey: opk?.publicKey,
    );

/// A signed first message carrying [payload], the way the app makes one.
Future<WireEnvelope> _init({
  required PersonaKeys from,
  required PersonaKeys to,
  required PreKeyBundle bundle,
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
    chatId: payload['c'] as String,
    ratchet: message,
    associatedData: ad,
    dhIdentity: dhIdentity,
    ephemeral: ephemeral,
    signedPreKeyId: bundle.signedPreKeyId,
    oneTimePreKeyId: handshake.usedOneTimePreKeyId,
    signature: b64u(await signBytes(
      from.signing,
      initSigningBytes(
        from: from.identity,
        to: to.identity,
        chatId: payload['c'] as String,
        associatedData: ad,
        dhIdentity: dhIdentity,
        ephemeral: ephemeral,
        signedPreKeyId: bundle.signedPreKeyId,
        oneTimePreKeyId: handshake.usedOneTimePreKeyId,
      ),
    )),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  late PersonaKeys alice;
  late PersonaKeys bob;
  late DhKeyPair bobSpk;
  late DhKeyPair bobOpk;
  late PreKeyBundle bobBundle;
  late NabdDatabase db;
  late _FakeRelay relay;
  late MessengerService messenger;
  late List<MessengerEvent> events;

  setUp(() async {
    alice = await PersonaKeys.derive(generateMasterSeed(), 0);
    bob = await PersonaKeys.derive(generateMasterSeed(), 0);
    bobSpk = await generateDhKeyPair();
    bobOpk = await generateDhKeyPair();
    bobBundle = await _bundleFor(bob, spk: bobSpk, opk: bobOpk);

    db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await db.savePreKey(personaIndex: 0, kind: 'spk', keyId: 1, priv: b64u(bobSpk.privateKey), pub: b64u(bobSpk.publicKey));
    await db.savePreKey(personaIndex: 0, kind: 'opk', keyId: 2, priv: b64u(bobOpk.privateKey), pub: b64u(bobOpk.publicKey));

    relay = _FakeRelay();
    messenger = MessengerService(
      db: db,
      relay: relay,
      sessions: SessionManager(db: db, personaIndex: 0, keys: bob),
      personaIndex: 0,
      selfIdentity: bob.identity,
    );
    events = <MessengerEvent>[];
    messenger.events.listen(events.add);
  });

  tearDown(() async {
    await db.close();
  });

  test('a message that cannot open yet is retried, not acknowledged', () async {
    // A ratcheted message from somebody we have no session with: the init was
    // lost on the way, and dropping this one loses the message for good.
    final wire = WireEnvelope(
      type: WireType.message,
      from: alice.identity,
      to: bob.identity,
      chatId: 'lost-init',
      ratchet: RatchetMessage(
        header: RatchetHeader(dh: Uint8List(32), previousCount: 0, count: 0),
        nonce: Uint8List.fromList(<int>[0, 0, 0, 0]),
        ciphertext: Uint8List.fromList(<int>[0, 0, 0, 0]),
      ),
      associatedData: Uint8List(32),
    );
    relay.put(wire.encode(), from: alice.identity);

    expect(await messenger.pollOnce(), 0);
    expect(relay.acked, isEmpty, reason: 'a retryable failure must not be acked');
    expect(await messenger.parkedCount(), 0);
    expect(relay.waiting, hasLength(1));

    await messenger.pollOnce();
    expect(relay.acked, isEmpty);
    expect(relay.waiting, hasLength(1));
  });

  test('a message that keeps failing is parked with its reason, not lost', () async {
    final wire = WireEnvelope(
      type: WireType.message,
      from: alice.identity,
      to: bob.identity,
      chatId: 'lost-init',
      ratchet: RatchetMessage(
        header: RatchetHeader(dh: Uint8List(32), previousCount: 0, count: 0),
        nonce: Uint8List.fromList(<int>[0, 0, 0, 0]),
        ciphertext: Uint8List.fromList(<int>[0, 0, 0, 0]),
      ),
      associatedData: Uint8List(32),
    );
    relay.put(wire.encode(), from: alice.identity);

    for (var i = 0; i < envelopeAttemptsBeforeParking; i++) {
      await messenger.pollOnce();
    }
    expect(relay.acked, hasLength(1));
    expect(relay.waiting, isEmpty);
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['ciphertext'], isNotEmpty, reason: 'the bytes are kept so the reason can be checked');
    expect(parked.first['error'], contains('no session'));
    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<MessengerError>(), hasLength(1));
  });

  test('a message that can never open is parked at once and acked', () async {
    // An unsigned first message: refused by the C1 check, and no number of
    // retries changes that.
    final envelope = await _init(
      from: alice,
      to: bob,
      bundle: bobBundle,
      payload: <String, dynamic>{'k': 'text', 'b': 'hi', 'c': 'c-unsigned'},
    );
    final unsigned = WireEnvelope(
      type: WireType.init,
      from: envelope.from,
      to: envelope.to,
      chatId: envelope.chatId,
      ratchet: envelope.ratchet,
      associatedData: envelope.associatedData,
      dhIdentity: envelope.dhIdentity,
      ephemeral: envelope.ephemeral,
      signedPreKeyId: envelope.signedPreKeyId,
      oneTimePreKeyId: envelope.oneTimePreKeyId,
    );
    relay.put(unsigned.encode(), from: alice.identity);

    await messenger.pollOnce();
    expect(relay.acked, hasLength(1));
    expect(relay.waiting, isEmpty);
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['error'], contains('not signed'));
  });

  test('a message that opened but could not be filed keeps its plaintext', () async {
    // A sender-key payload with a chain key that is not base64: it opens, then
    // routing throws. The ratchet has already moved, so the bytes cannot be
    // replayed; the plaintext is what has to survive.
    final envelope = await _init(
      from: alice,
      to: bob,
      bundle: bobBundle,
      payload: <String, dynamic>{'k': 'ske', 'g': 'grp', 'ck': 'not base64 !!', 'it': 0, 'c': 'grp'},
    );
    relay.put(envelope.encode(), from: alice.identity);

    expect(await messenger.pollOnce(), 0);
    expect(relay.acked, hasLength(1));
    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1));
    expect(parked.first['payload'], isNotEmpty);
    expect(jsonDecode(parked.first['payload'] as String), containsPair('k', 'ske'));

    // Filing it again is what the retry control does. It fails again here, so
    // the row stays, with the new reason rather than a lost message.
    expect(await messenger.replayParked(), 0);
    expect(await messenger.parkedCount(), 1);
  });

  test('a parked payload that can be filed is filed and removed', () async {
    final envelope = await _init(
      from: alice,
      to: bob,
      bundle: bobBundle,
      payload: <String, dynamic>{'k': 'text', 'b': 'salam', 'c': 'c-1', 'i': 'm-1'},
    );
    await messenger.pollOnce();
    // Move the message out of the database and back into the parked table, the
    // way a routing failure after a successful open would leave it.
    await db.parkEnvelope(
      id: 'env-x',
      fromIdentity: alice.identity,
      error: 'disk full',
      payload: jsonEncode(<String, dynamic>{'k': 'text', 'b': 'salam', 'c': 'c-1', 'i': 'm-1'}),
      chatId: 'c-1',
    );
    expect(await messenger.parkedCount(), 1);
    expect(await messenger.replayParked(), 1);
    expect(await messenger.parkedCount(), 0);
    expect((await db.message('m-1'))?.body, 'salam');
    expect(envelope.chatId, 'c-1');
  });

  test('a re-serialised copy of the same message is dropped without a fuss', () async {
    // S9: same first message, same content, keys written in another order, so
    // the bytes differ. Hashing the bytes used to let this through to the
    // ratchet, where it failed and read as an unreadable message; for an init
    // it also meant a re-serialised replay got past the dedupe and was only
    // stopped by the session check.
    final envelope = await _init(
      from: alice,
      to: bob,
      bundle: bobBundle,
      payload: <String, dynamic>{'k': 'text', 'b': 'once', 'c': 'c-dup', 'i': 'm-dup'},
    );
    relay.put(envelope.encode(), from: alice.identity);
    expect(await messenger.pollOnce(), 1);

    final json = envelope.toJson();
    final reordered = <String, dynamic>{};
    for (final key in json.keys.toList().reversed) {
      reordered[key] = json[key];
    }
    final again = Uint8List.fromList(utf8.encode(jsonEncode(reordered)));
    expect(again, isNot(equals(envelope.encode())), reason: 'the bytes really are different');
    relay.put(again, from: alice.identity);

    expect(await messenger.pollOnce(), 0);
    expect(relay.acked, hasLength(2), reason: 'the copy is acked so it stops coming back');
    expect(await messenger.parkedCount(), 0, reason: 'a copy is not an unreadable message');
    await Future<void>.delayed(Duration.zero);
    expect(events.whereType<MessengerError>(), isEmpty);
    expect((await db.message('m-dup'))?.body, 'once');
  });

  test('the published bundle is topped up, but not on every poll', () async {
    // The relay hands out one one-time prekey per fetch and forgets it, so a
    // client that published once would run out. It refreshes now and then, not
    // on every poll.
    await messenger.pollOnce();
    await messenger.pollOnce();
    await messenger.pollOnce();
    expect(relay.published, 1, reason: 'one publish covers the whole interval');
    final opks = relay.lastBundle?['opks'] as List<dynamic>?;
    expect(opks, isNotEmpty, reason: 'a fresh bundle carries one-time prekeys to hand out');
  });
}
