// N1 and N2: a ratchet must not move on a message it could not verify, and two
// sends that overlap must not share a key.
//
// Both defects were real. The group chain advanced its sending key after the
// await, so two overlapping sends sealed with the same key and nonce; and both
// ratchets walked forward before the tag had been checked, so one forged message
// could burn a receiving chain for good.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/sender_key.dart';

SenderKeyState _chain() => SenderKeyState(
      groupId: 'g1',
      senderIdentity: 'alice',
      chainKey: Uint8List.fromList(List<int>.generate(32, (i) => i)),
    );

Future<RatchetState> _pair() async {
  final alice = await generateDhKeyPair();
  final bob = await generateDhKeyPair();
  final secret = await dhSharedSecret(alice, bob.publicKey);
  return ratchetInitSender(sharedSecret: secret, remoteRatchetKey: bob.publicKey);
}

void main() {
  test('N1: two overlapping group sends never share a key or a nonce', () async {
    final chain = _chain();
    // Started together, which is what a send while another send is in flight
    // looks like.
    final first = senderKeyEncrypt(state: chain, plaintext: utf8Bytes('one'));
    final second = senderKeyEncrypt(state: chain, plaintext: utf8Bytes('two'));
    final a = await first;
    final b = await second;
    expect(a.iteration, 0);
    expect(b.iteration, 1);
    expect(b64u(a.nonce), isNot(b64u(b.nonce)), reason: 'the same nonce twice is a broken ratchet');

    // And the receiver can read both, in order.
    final receiving = _chain();
    expect(utf8.decode(await senderKeyDecrypt(state: receiving, message: a)), 'one');
    expect(utf8.decode(await senderKeyDecrypt(state: receiving, message: b)), 'two');
  });

  test('N1: a forged group message does not burn the receiving chain', () async {
    final sending = _chain();
    final real = await senderKeyEncrypt(state: sending, plaintext: utf8Bytes('real'));

    final receiving = _chain();
    final forged = GroupMessage(
      groupId: real.groupId,
      senderIdentity: real.senderIdentity,
      iteration: real.iteration,
      nonce: real.nonce,
      ciphertext: Uint8List.fromList(List<int>.filled(real.ciphertext.length, 7)),
    );
    await expectLater(senderKeyDecrypt(state: receiving, message: forged), throwsA(anything));
    expect(receiving.iteration, 0, reason: 'a failed message must not advance the chain');

    // The real message still opens afterwards, which it could not do if the
    // forged one had walked the chain forward.
    expect(utf8.decode(await senderKeyDecrypt(state: receiving, message: real)), 'real');
  });

  test('N2: a forged ratchet header does not desync the session', () async {
    final state = await _pair();
    final ad = utf8Bytes('associated');
    final real = await ratchetEncrypt(state: state, plaintext: utf8Bytes('hello'), associatedData: ad);

    final receiving = RatchetState(
      selfKey: await generateDhKeyPair(),
      rootKey: Uint8List(32),
      sendChain: Uint8List(32),
      recvChain: Uint8List(32),
      remoteKey: state.selfKey.publicKey,
    );
    final before = jsonEncode(receiving.toJson());

    // A header naming a key we have never seen, with a body that cannot verify.
    final forged = RatchetMessage(
      header: RatchetHeader(dh: Uint8List(32), previousCount: 0, count: 0),
      nonce: real.nonce,
      ciphertext: real.ciphertext,
    );
    await expectLater(
      ratchetDecrypt(state: receiving, message: forged, associatedData: ad),
      throwsA(anything),
    );
    expect(jsonEncode(receiving.toJson()), before,
        reason: 'a forged header must leave the session exactly as it was');
  });

  test('N2: a message that verifies does move the session', () async {
    final alice = await generateDhKeyPair();
    final bob = await generateDhKeyPair();
    final secret = await dhSharedSecret(alice, bob.publicKey);
    final sending = await ratchetInitSender(sharedSecret: secret, remoteRatchetKey: bob.publicKey);
    final receiving = await ratchetInitReceiver(sharedSecret: secret, ownRatchetKey: bob);
    final ad = utf8Bytes('associated');

    final first = await ratchetEncrypt(state: sending, plaintext: utf8Bytes('one'), associatedData: ad);
    expect(utf8.decode(await ratchetDecrypt(state: receiving, message: first, associatedData: ad)), 'one');
    final second = await ratchetEncrypt(state: sending, plaintext: utf8Bytes('two'), associatedData: ad);
    expect(utf8.decode(await ratchetDecrypt(state: receiving, message: second, associatedData: ad)), 'two');
  });
}
