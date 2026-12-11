import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/safety_number.dart';
import 'package:nabd/core/crypto/sender_key.dart';
import 'package:nabd/core/crypto/x3dh.dart';

/// Builds a published prekey bundle the way a real client would.
Future<PreKeyBundle> _bundleFor(PersonaKeys keys, DhKeyPair spk, DhKeyPair opk, int spkId, int opkId) async {
  final sig = await signBytes(keys.signing, spk.publicKey);
  final dhSig = await signBytes(
    keys.signing,
    dhIdentitySigningBytes(dhIdentity: keys.dh.publicKey, signedPreKey: spk.publicKey),
  );
  return PreKeyBundle(
    identityKey: keys.signing.publicKey,
    dhIdentity: keys.dh.publicKey,
    signedPreKeyId: spkId,
    signedPreKey: spk.publicKey,
    signedPreKeySignature: sig,
    dhIdentitySignature: dhSig,
    oneTimePreKeyId: opkId,
    oneTimePreKey: opk.publicKey,
  );
}

void main() {
  group('X3DH', () {
    test('both sides derive the same secret', () async {
      final seedA = generateMasterSeed();
      final seedB = generateMasterSeed();
      final alice = await PersonaKeys.derive(seedA, 0);
      final bob = await PersonaKeys.derive(seedB, 0);
      final bobSpk = await generateDhKeyPair();
      final bobOpk = await generateDhKeyPair();
      final bundle = await _bundleFor(bob, bobSpk, bobOpk, 1, 7);

      final init = await x3dhInitiate(me: alice, bundle: bundle);
      final responder = await x3dhRespond(
        myDhIdentity: bob.dh,
        mySignedPreKey: bobSpk,
        myOneTimePreKey: bobOpk,
        initiatorDhIdentity: alice.dh.publicKey,
        initiatorEphemeral: init.ephemeral.publicKey,
      );

      expect(hex(responder), hex(init.sharedSecret));
      expect(init.usedOneTimePreKeyId, 7);
      expect(init.associatedData, x3dhAssociatedData(alice.signing.publicKey, bob.signing.publicKey));
    });

    test('a tampered bundle is refused', () async {
      final alice = await PersonaKeys.derive(generateMasterSeed(), 0);
      final bob = await PersonaKeys.derive(generateMasterSeed(), 0);
      final spk = await generateDhKeyPair();
      final opk = await generateDhKeyPair();
      final good = await _bundleFor(bob, spk, opk, 1, 1);
      final tampered = PreKeyBundle(
        identityKey: good.identityKey,
        dhIdentity: good.dhIdentity,
        signedPreKeyId: good.signedPreKeyId,
        signedPreKey: (await generateDhKeyPair()).publicKey,
        signedPreKeySignature: good.signedPreKeySignature,
        oneTimePreKeyId: good.oneTimePreKeyId,
        oneTimePreKey: good.oneTimePreKey,
      );
      expect(await tampered.verify(), isFalse);
      expect(() => x3dhInitiate(me: alice, bundle: tampered), throwsStateError);
    });

    test('a bundle without a one-time prekey still agrees', () async {
      final alice = await PersonaKeys.derive(generateMasterSeed(), 0);
      final bob = await PersonaKeys.derive(generateMasterSeed(), 0);
      final spk = await generateDhKeyPair();
      final sig = await signBytes(bob.signing, spk.publicKey);
      final bundle = PreKeyBundle(
        identityKey: bob.signing.publicKey,
        dhIdentity: bob.dh.publicKey,
        signedPreKeyId: 3,
        signedPreKey: spk.publicKey,
        signedPreKeySignature: sig,
        dhIdentitySignature: await signBytes(
          bob.signing,
          dhIdentitySigningBytes(dhIdentity: bob.dh.publicKey, signedPreKey: spk.publicKey),
        ),
      );
      final init = await x3dhInitiate(me: alice, bundle: bundle);
      final responder = await x3dhRespond(
        myDhIdentity: bob.dh,
        mySignedPreKey: spk,
        initiatorDhIdentity: alice.dh.publicKey,
        initiatorEphemeral: init.ephemeral.publicKey,
      );
      expect(hex(responder), hex(init.sharedSecret));
    });

    test('personas of one seed are unlinkable but deterministic', () async {
      final seed = generateMasterSeed();
      final first = await PersonaKeys.derive(seed, 0);
      final again = await PersonaKeys.derive(seed, 0);
      final second = await PersonaKeys.derive(seed, 1);
      expect(first.identity, again.identity);
      expect(first.identity, isNot(second.identity));
      expect(hex(first.dh.publicKey), isNot(hex(second.dh.publicKey)));
    });
  });

  group('Double Ratchet', () {
    late RatchetState alice;
    late RatchetState bob;
    late Uint8List ad;

    setUp(() async {
      final secret = randomBytes(32);
      final bobRatchet = await generateDhKeyPair();
      ad = utf8Bytes('alice|bob');
      alice = await ratchetInitSender(sharedSecret: secret, remoteRatchetKey: bobRatchet.publicKey);
      bob = await ratchetInitReceiver(sharedSecret: secret, ownRatchetKey: bobRatchet);
    });

    test('a conversation flows both ways', () async {
      final first = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('hello bob'), associatedData: ad);
      expect(utf8Bytes('hello bob'), await ratchetDecrypt(state: bob, message: first, associatedData: ad));

      final reply = await ratchetEncrypt(state: bob, plaintext: utf8Bytes('hi alice'), associatedData: ad);
      expect(utf8Bytes('hi alice'), await ratchetDecrypt(state: alice, message: reply, associatedData: ad));

      final second = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('how are you'), associatedData: ad);
      expect(utf8Bytes('how are you'), await ratchetDecrypt(state: bob, message: second, associatedData: ad));
    });

    test('out of order delivery still decrypts', () async {
      final m1 = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('one'), associatedData: ad);
      final m2 = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('two'), associatedData: ad);
      final m3 = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('three'), associatedData: ad);
      expect(utf8Bytes('three'), await ratchetDecrypt(state: bob, message: m3, associatedData: ad));
      expect(utf8Bytes('one'), await ratchetDecrypt(state: bob, message: m1, associatedData: ad));
      expect(utf8Bytes('two'), await ratchetDecrypt(state: bob, message: m2, associatedData: ad));
    });

    test('a tampered ciphertext is rejected', () async {
      final m = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('secret'), associatedData: ad);
      final bad = RatchetMessage(
        header: m.header,
        nonce: m.nonce,
        ciphertext: Uint8List.fromList(m.ciphertext)..[0] ^= 0xFF,
      );
      expect(() => ratchetDecrypt(state: bob, message: bad, associatedData: ad), throwsA(anything));
    });

    test('state survives a serialisation round trip', () async {
      final m1 = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('persisted'), associatedData: ad);
      final restored = RatchetState.fromJson(alice.toJson());
      final m2 = await ratchetEncrypt(state: restored, plaintext: utf8Bytes('after restart'), associatedData: ad);
      expect(utf8Bytes('persisted'), await ratchetDecrypt(state: bob, message: m1, associatedData: ad));
      expect(utf8Bytes('after restart'), await ratchetDecrypt(state: bob, message: m2, associatedData: ad));
    });

    test('a huge jump in the header is refused instead of hanging', () async {
      final m = await ratchetEncrypt(state: alice, plaintext: utf8Bytes('x'), associatedData: ad);
      final hostile = RatchetMessage(
        header: RatchetHeader(dh: m.header.dh, previousCount: 0, count: 100000),
        nonce: m.nonce,
        ciphertext: m.ciphertext,
      );
      expect(() => ratchetDecrypt(state: bob, message: hostile, associatedData: ad), throwsStateError);
    });
  });

  group('Sender keys', () {
    test('a group member reads what the sender wrote', () async {
      final sender = SenderKeyState.fresh(groupId: 'g1', senderIdentity: 'alice');
      final receiver = SenderKeyState.fromJson(
        SenderKeyState(
          groupId: 'g1',
          senderIdentity: 'alice',
          chainKey: Uint8List.fromList(sender.chainKey),
        ).toJson(),
      );
      final m1 = await senderKeyEncrypt(state: sender, plaintext: utf8Bytes('first'));
      final m2 = await senderKeyEncrypt(state: sender, plaintext: utf8Bytes('second'));
      expect(utf8Bytes('first'), await senderKeyDecrypt(state: receiver, message: m1));
      expect(utf8Bytes('second'), await senderKeyDecrypt(state: receiver, message: m2));
    });

    test('a skipped message is refused rather than silently wrong', () async {
      final sender = SenderKeyState.fresh(groupId: 'g1', senderIdentity: 'alice');
      final receiver = SenderKeyState(
        groupId: 'g1',
        senderIdentity: 'alice',
        chainKey: Uint8List.fromList(sender.chainKey),
      );
      final m1 = await senderKeyEncrypt(state: sender, plaintext: utf8Bytes('first'));
      final m2 = await senderKeyEncrypt(state: sender, plaintext: utf8Bytes('second'));
      expect(utf8Bytes('second'), await senderKeyDecrypt(state: receiver, message: m2));
      expect(() => senderKeyDecrypt(state: receiver, message: m1), throwsStateError);
    });

    test('a foreign group key cannot read the message', () async {
      final sender = SenderKeyState.fresh(groupId: 'g1', senderIdentity: 'alice');
      final attacker = SenderKeyState.fresh(groupId: 'g1', senderIdentity: 'alice');
      final m = await senderKeyEncrypt(state: sender, plaintext: utf8Bytes('secret'));
      expect(() => senderKeyDecrypt(state: attacker, message: m), throwsA(anything));
    });

    test('the distribution message survives JSON', () async {
      final sender = SenderKeyState.fresh(groupId: 'g1', senderIdentity: 'alice');
      final json = sender.toDistribution().toJson();
      final back = SenderKeyDistribution.fromJson(json);
      expect(back.groupId, 'g1');
      expect(hex(back.chainKey), hex(sender.chainKey));
    });
  });

  group('Safety numbers', () {
    test('are symmetric and stable', () async {
      final a = (await PersonaKeys.derive(generateMasterSeed(), 0)).signing.publicKey;
      final b = (await PersonaKeys.derive(generateMasterSeed(), 0)).signing.publicKey;
      final ab = safetyNumber(a, b);
      final ba = safetyNumber(b, a);
      expect(ab, ba);
      expect(safetyNumber(a, b), ab);
      expect(ab.split(' ').length, 6);
      expect(ab.replaceAll(' ', '').length, 30);
    });

    test('change when either identity changes', () async {
      final a = (await PersonaKeys.derive(generateMasterSeed(), 0)).signing.publicKey;
      final b = (await PersonaKeys.derive(generateMasterSeed(), 0)).signing.publicKey;
      final c = (await PersonaKeys.derive(generateMasterSeed(), 0)).signing.publicKey;
      expect(safetyNumber(a, b), isNot(safetyNumber(a, c)));
      expect(safetyNumber(a, b), isNot(safetyNumber(b, c)));
    });

    test('are rendered in readable rows', () {
      final formatted = formatSafetyNumber('12345 67890 11111 22222 33333 44444');
      expect(formatted.split('\n').length, 2);
    });
  });
}
