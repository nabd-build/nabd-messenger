// End to end: two independent identities, a real relay process, real X3DH, a
// real Double Ratchet. CI starts the Go relay and passes its URL with
// --dart-define=NABD_TEST_RELAY=http://127.0.0.1:8089 .
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';
import 'package:nabd/core/sync/session_manager.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  test('two devices exchange an end-to-end encrypted message through the relay',
      () async {
    final aliceKeys = await PersonaKeys.derive(generateMasterSeed(), 0);
    final bobKeys = await PersonaKeys.derive(generateMasterSeed(), 0);

    final aliceRelay = RelayClient(baseUrl: relayUrl);
    final bobRelay = RelayClient(baseUrl: relayUrl);
    await aliceRelay.authenticate(aliceKeys.signing);
    await bobRelay.authenticate(bobKeys.signing);

    // A store-less SessionManager stand-in: this test only exercises the
    // handshake and the ratchet, so it keeps state in memory.
    final alice = _MemorySession(aliceKeys);
    final bob = _MemorySession(bobKeys);

    await bob.publish(bobRelay);

    final payload = textPayload(chatId: 'chat-1', messageId: 'm-1', body: 'salam from alice');
    final sealed = await alice.seal(relay: aliceRelay, peer: bobKeys.identity, chatId: 'chat-1', payload: payload);
    await aliceRelay.sendEnvelope(to: bobKeys.identity, id: 'env-1', ciphertext: sealed);

    final waiting = await bobRelay.fetchEnvelopes();
    expect(waiting, hasLength(1));

    final opened = await bob.open(WireEnvelope.decode(waiting.first.ciphertext));
    expect(opened.payload['b'], 'salam from alice');
    expect(opened.wasNewSession, isTrue);
    await bobRelay.ackEnvelopes(<String>[waiting.first.id]);

    // And the reply, which exercises the other half of the ratchet.
    final replyPayload = textPayload(chatId: 'chat-1', messageId: 'm-2', body: 'salam from bob');
    final replySealed = await bob.seal(relay: bobRelay, peer: aliceKeys.identity, chatId: 'chat-1', payload: replyPayload);
    await bobRelay.sendEnvelope(to: aliceKeys.identity, id: 'env-2', ciphertext: replySealed);

    final back = await aliceRelay.fetchEnvelopes();
    final replyOpened = await alice.open(WireEnvelope.decode(back.first.ciphertext));
    expect(replyOpened.payload['b'], 'salam from bob');

    aliceRelay.close();
    bobRelay.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('the relay refuses an unauthenticated fetch', () async {
    final anonymous = RelayClient(baseUrl: relayUrl);
    expect(
      () => anonymous.fetchEnvelopes(),
      throwsA(isA<StateError>()),
    );
    anonymous.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}

/// A SessionManager-shaped helper that keeps ratchet state in memory.
class _MemorySession {
  _MemorySession(this.keys);

  final PersonaKeys keys;
  RatchetState? _state;
  List<int> _ad = const <int>[];

  Future<void> publish(RelayClient relay) async {
    final spk = await generateDhKeyPair();
    final opk = await generateDhKeyPair();
    final signature = await signBytes(keys.signing, spk.publicKey);
    await relay.publishBundle(<String, dynamic>{
      'identity_key': b64u(keys.signing.publicKey),
      'dh_identity': b64u(keys.dh.publicKey),
      'spk_id': 1,
      'spk': b64u(spk.publicKey),
      'spk_sig': b64u(signature),
      'dhi_sig': b64u(await signBytes(
        keys.signing,
        dhIdentitySigningBytes(dhIdentity: keys.dh.publicKey, signedPreKey: spk.publicKey),
      )),
      'opks': <Map<String, dynamic>>[
        <String, dynamic>{'id': 1, 'pub': b64u(opk.publicKey)},
      ],
    });
    _spk = spk;
    _opk = opk;
  }

  DhKeyPair? _spk;
  DhKeyPair? _opk;

  Future<Uint8List> seal({
    required RelayClient relay,
    required String peer,
    required String chatId,
    required Map<String, dynamic> payload,
  }) async {
    final existing = _state;
    if (existing != null) {
      final message = await ratchetEncrypt(
        state: existing,
        plaintext: utf8.encode(jsonEncode(payload)),
        associatedData: _ad,
      );
      return WireEnvelope(
        type: WireType.message,
        from: keys.identity,
        to: peer,
        chatId: chatId,
        ratchet: message,
        associatedData: Uint8List.fromList(_ad),
      ).encode();
    }
    final bundleJson = await relay.fetchBundle(peer);
    final bundle = PreKeyBundle(
      identityKey: b64uDecode(bundleJson!['identity_key'] as String),
      dhIdentity: b64uDecode(bundleJson['dh_identity'] as String),
      signedPreKeyId: (bundleJson['spk_id'] as num).toInt(),
      signedPreKey: b64uDecode(bundleJson['spk'] as String),
      signedPreKeySignature: b64uDecode(bundleJson['spk_sig'] as String),
      dhIdentitySignature: b64uDecode(bundleJson['dhi_sig'] as String),
      // The relay hands out one one-time prekey per fetch and may have none
      // left, which is fine: a session can start without one.
      oneTimePreKeyId: (bundleJson['opks'] as List).isEmpty
          ? null
          : ((bundleJson['opks'] as List).first as Map)['id'] as int,
      oneTimePreKey: (bundleJson['opks'] as List).isEmpty
          ? null
          : b64uDecode(((bundleJson['opks'] as List).first as Map)['pub'] as String),
    );
    final init = await x3dhInitiate(
      me: keys,
      bundle: bundle,
      expectedIdentityKey: b64uDecode(peer),
    );
    final state = await ratchetInitSender(sharedSecret: init.sharedSecret, remoteRatchetKey: bundle.signedPreKey);
    final message = await ratchetEncrypt(
      state: state,
      plaintext: utf8.encode(jsonEncode(payload)),
      associatedData: init.associatedData,
    );
    _state = state;
    _ad = init.associatedData;
    return WireEnvelope(
      type: WireType.init,
      from: keys.identity,
      to: peer,
      chatId: chatId,
      ratchet: message,
      associatedData: init.associatedData,
      dhIdentity: b64u(keys.dh.publicKey),
      ephemeral: b64u(init.ephemeral.publicKey),
      signedPreKeyId: bundle.signedPreKeyId,
      oneTimePreKeyId: init.usedOneTimePreKeyId,
    ).encode();
  }

  Future<OpenedEnvelope> open(WireEnvelope envelope) async {
    if (envelope.type == WireType.init) {
      final shared = await x3dhRespond(
        myDhIdentity: keys.dh,
        mySignedPreKey: _spk!,
        myOneTimePreKey: _opk,
        initiatorDhIdentity: b64uDecode(envelope.dhIdentity!),
        initiatorEphemeral: b64uDecode(envelope.ephemeral!),
      );
      final state = await ratchetInitReceiver(sharedSecret: shared, ownRatchetKey: _spk!);
      final plain = await ratchetDecrypt(
        state: state,
        message: envelope.ratchet,
        associatedData: envelope.associatedData,
      );
      _state = state;
      _ad = envelope.associatedData;
      return OpenedEnvelope(
        peerIdentity: envelope.from,
        chatId: envelope.chatId,
        payload: jsonDecode(utf8.decode(plain)) as Map<String, dynamic>,
        wasNewSession: true,
      );
    }
    final plain = await ratchetDecrypt(
      state: _state!,
      message: envelope.ratchet,
      associatedData: _ad,
    );
    return OpenedEnvelope(
      peerIdentity: envelope.from,
      chatId: envelope.chatId,
      payload: jsonDecode(utf8.decode(plain)) as Map<String, dynamic>,
      wasNewSession: false,
    );
  }
}
