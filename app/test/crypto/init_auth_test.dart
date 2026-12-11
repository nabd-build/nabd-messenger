// The two ways a first message could be hijacked, and the checks that stop it.
//
// C1: an init envelope used to carry a self-declared sender, so anyone could
// claim to be somebody else and reset that person's session. Now the init is
// signed by the identity it claims, the routing is inside the signature, the
// associated data has to be the two identity keys, and the relay's own stamp on
// the envelope has to agree.
//
// C2: a prekey bundle used to be usable for whoever fetched it. Now the bundle
// has to name the identity that was asked for, and its X25519 identity key is
// signed together with the signed prekey.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/protocol/wire.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A published bundle for [keys], with both self-signatures a real client makes.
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

/// A whole first message, signed the way the app signs it.
Future<WireEnvelope> _init({
  required PersonaKeys from,
  required PersonaKeys to,
  required PreKeyBundle bundle,
  required String chatId,
  Uint8List? associatedData,
  bool sign = true,
}) async {
  final handshake = await x3dhInitiate(me: from, bundle: bundle, expectedIdentityKey: b64uDecode(to.identity));
  final state = await ratchetInitSender(sharedSecret: handshake.sharedSecret, remoteRatchetKey: bundle.signedPreKey);
  final ad = associatedData ?? Uint8List.fromList(handshake.associatedData);
  final message = await ratchetEncrypt(
    state: state,
    plaintext: utf8.encode(jsonEncode(<String, dynamic>{'k': 'text', 'b': 'hello'})),
    associatedData: ad,
  );
  final dhIdentity = b64u(from.dh.publicKey);
  final ephemeral = b64u(handshake.ephemeral.publicKey);
  String? signature;
  if (sign) {
    signature = b64u(await signBytes(
      from.signing,
      initSigningBytes(
        from: from.identity,
        to: to.identity,
        chatId: chatId,
        associatedData: ad,
        dhIdentity: dhIdentity,
        ephemeral: ephemeral,
        signedPreKeyId: bundle.signedPreKeyId,
        oneTimePreKeyId: handshake.usedOneTimePreKeyId,
      ),
    ));
  }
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
    oneTimePreKeyId: handshake.usedOneTimePreKeyId,
    signature: signature,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  late PersonaKeys alice;
  late PersonaKeys bob;
  late PersonaKeys mallory;
  late DhKeyPair bobSpk;
  late DhKeyPair bobOpk;
  late PreKeyBundle bobBundle;
  late NabdDatabase bobDb;
  late SessionManager bobSessions;

  setUp(() async {
    alice = await PersonaKeys.derive(generateMasterSeed(), 0);
    bob = await PersonaKeys.derive(generateMasterSeed(), 0);
    mallory = await PersonaKeys.derive(generateMasterSeed(), 0);
    bobSpk = await generateDhKeyPair();
    bobOpk = await generateDhKeyPair();
    bobBundle = await _bundleFor(bob, spk: bobSpk, opk: bobOpk);

    bobDb = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await bobDb.savePreKey(
      personaIndex: 0,
      kind: 'spk',
      keyId: 1,
      priv: b64u(bobSpk.privateKey),
      pub: b64u(bobSpk.publicKey),
    );
    await bobDb.savePreKey(
      personaIndex: 0,
      kind: 'opk',
      keyId: 2,
      priv: b64u(bobOpk.privateKey),
      pub: b64u(bobOpk.publicKey),
    );
    bobSessions = SessionManager(db: bobDb, personaIndex: 0, keys: bob);
  });

  tearDown(() async {
    await bobDb.close();
  });

  group('C1: the init envelope is signed by the identity it claims', () {
    test('a real init opens, and the payload comes out', () async {
      final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: 'c1');
      final opened = await bobSessions.open(envelope, relaySender: alice.identity);
      expect(opened.peerIdentity, alice.identity);
      expect(opened.payload['b'], 'hello');
      expect(opened.wasNewSession, isTrue);
    });

    test('an init claiming to be somebody else is refused', () async {
      // Mallory signs nothing that can pass as Alice: the signature is checked
      // against the key in `from`, not against a key she supplies.
      final envelope = await _init(from: mallory, to: bob, bundle: bobBundle, chatId: 'c1');
      final forged = WireEnvelope(
        type: WireType.init,
        from: alice.identity,
        to: bob.identity,
        chatId: envelope.chatId,
        ratchet: envelope.ratchet,
        associatedData: envelope.associatedData,
        dhIdentity: envelope.dhIdentity,
        ephemeral: envelope.ephemeral,
        signedPreKeyId: envelope.signedPreKeyId,
        oneTimePreKeyId: envelope.oneTimePreKeyId,
        signature: envelope.signature,
      );
      await expectLater(
        bobSessions.open(forged, relaySender: alice.identity),
        throwsA(isA<FormatException>()),
      );
    });

    test('an unsigned init is refused', () async {
      final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: 'c1', sign: false);
      await expectLater(
        bobSessions.open(envelope, relaySender: alice.identity),
        throwsA(isA<FormatException>()),
      );
    });

    test('init associated data swapped for another pair of keys is refused', () async {
      final envelope = await _init(
        from: alice,
        to: bob,
        bundle: bobBundle,
        chatId: 'c1',
        associatedData: Uint8List(64)..fillRange(0, 64, 7),
      );
      await expectLater(
        bobSessions.open(envelope, relaySender: alice.identity),
        throwsA(isA<FormatException>()),
      );
    });

    test('the relay stamp has to agree with the claimed sender', () async {
      final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: 'c1');
      await expectLater(
        bobSessions.open(envelope, relaySender: mallory.identity),
        throwsA(isA<FormatException>()),
      );
    });

    test('a captured init replayed later cannot reset a live session', () async {
      final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: 'c1');
      await bobSessions.open(envelope, relaySender: alice.identity);
      await expectLater(
        bobSessions.open(envelope, relaySender: alice.identity),
        throwsA(isA<FormatException>()),
      );
    });

    test('re-addressing a signed init to another chat is refused', () async {
      final envelope = await _init(from: alice, to: bob, bundle: bobBundle, chatId: 'c1');
      final moved = WireEnvelope(
        type: WireType.init,
        from: envelope.from,
        to: envelope.to,
        chatId: 'another-chat',
        ratchet: envelope.ratchet,
        associatedData: envelope.associatedData,
        dhIdentity: envelope.dhIdentity,
        ephemeral: envelope.ephemeral,
        signedPreKeyId: envelope.signedPreKeyId,
        oneTimePreKeyId: envelope.oneTimePreKeyId,
        signature: envelope.signature,
      );
      await expectLater(
        bobSessions.open(moved, relaySender: alice.identity),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('C2: a prekey bundle is bound to the identity it names', () {
    test('a bundle for another identity is refused before any key agreement', () async {
      await expectLater(
        x3dhInitiate(me: alice, bundle: bobBundle, expectedIdentityKey: b64uDecode(mallory.identity)),
        throwsA(isA<StateError>()),
      );
    });

    test('an unsigned bundle is refused', () async {
      final unsigned = PreKeyBundle(
        identityKey: bob.signing.publicKey,
        dhIdentity: bob.dh.publicKey,
        signedPreKeyId: 1,
        signedPreKey: bobSpk.publicKey,
        signedPreKeySignature: await signBytes(bob.signing, bobSpk.publicKey),
      );
      expect(await unsigned.verify(), isFalse);
      await expectLater(x3dhInitiate(me: alice, bundle: unsigned), throwsA(isA<StateError>()));
    });

    test('a swapped X25519 identity key is refused', () async {
      final swapped = PreKeyBundle(
        identityKey: bob.signing.publicKey,
        dhIdentity: mallory.dh.publicKey,
        signedPreKeyId: 1,
        signedPreKey: bobSpk.publicKey,
        signedPreKeySignature: await signBytes(bob.signing, bobSpk.publicKey),
        dhIdentitySignature: await signBytes(
          bob.signing,
          dhIdentitySigningBytes(dhIdentity: bob.dh.publicKey, signedPreKey: bobSpk.publicKey),
        ),
      );
      expect(await swapped.verify(), isFalse);
    });

    test('a bundle that survives the round trip through JSON verifies', () async {
      final decoded = PreKeyBundle.fromJson(bobBundle.toJson());
      expect(await decoded.verify(), isTrue);
      expect(decoded.identityKey, bobBundle.identityKey);
    });
  });
}
