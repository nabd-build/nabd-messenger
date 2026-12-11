// A round trip a phone can run against itself.
//
// The app can only prove itself with two identities, and someone with one phone
// has no way to tell a working app from a broken one. This runs the real path
// with a second identity created inside the app: the same key derivation, the
// same X3DH handshake, the same ratchet, the same relay client, the same
// encrypted database. Nothing here is a mock.
//
// The network stages are reported as skipped, not failed, when the relay cannot
// be reached: a phone with no data must not read as a broken app.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/crypto/bytes.dart';
import '../../core/crypto/double_ratchet.dart';
import '../../core/crypto/keys.dart';
import '../../core/crypto/x3dh.dart';
import '../../core/db/database.dart';
import '../../core/net/relay_client.dart';
import '../../core/protocol/wire.dart';

/// How one stage of the self test went.
enum SelfTestStatus { pass, fail, skipped }

/// One line of the report.
class SelfTestStage {
  const SelfTestStage(this.label, this.status, this.detail);

  final String label;
  final SelfTestStatus status;

  /// Short reason, shown next to the label. Never contains key material.
  final String detail;
}

/// The whole run.
class SelfTestReport {
  const SelfTestReport(this.stages, this.elapsed, this.roundTrip);

  final List<SelfTestStage> stages;
  final Duration elapsed;

  /// The text that came back through the relay, or null if it never did.
  final String? roundTrip;

  bool get hasFailure => stages.any((s) => s.status == SelfTestStatus.fail);
  bool get networkSkipped => stages.any((s) => s.status == SelfTestStatus.skipped);
  bool get allPassed => !hasFailure && !networkSkipped;
}

/// Runs the self test against [relayUrl].
///
/// [storageDirectory] is where the throwaway encrypted database goes. Left null,
/// the storage stage is skipped: that is what unit tests use, because the
/// SQLCipher plugin needs a device.
class SelfTestRunner {
  SelfTestRunner({
    required this.relayUrl,
    this.storageDirectory,
    this.networkTimeout = const Duration(seconds: 30),
  });

  final String relayUrl;
  final String? storageDirectory;
  final Duration networkTimeout;

  Future<SelfTestReport> run() async {
    final started = DateTime.now();
    final stages = <SelfTestStage>[];
    final text = 'nabd self test ${started.millisecondsSinceEpoch}';

    // 1. Keys. Two identities from one seed, the way the app makes them.
    late final PersonaKeys me;
    late final PersonaKeys peer;
    try {
      final seed = generateMasterSeed();
      me = await PersonaKeys.derive(seed, 0);
      peer = await PersonaKeys.derive(seed, 1);
      if (me.identity == peer.identity) {
        throw StateError('two identities came out identical');
      }
      stages.add(const SelfTestStage(
        'Keys',
        SelfTestStatus.pass,
        'two identities derived on this phone',
      ));
    } catch (error) {
      stages.add(SelfTestStage('Keys', SelfTestStatus.fail, _reason(error)));
      return SelfTestReport(stages, DateTime.now().difference(started), null);
    }

    // 2. Encryption. A real handshake and a real ratchet, entirely offline.
    late final X3dhInitiatorResult handshake;
    late final DhKeyPair peerSignedPreKey;
    late final RatchetState sender;
    try {
      peerSignedPreKey = await generateDhKeyPair();
      final peerOneTime = await generateDhKeyPair();
      final signature = await signBytes(peer.signing, peerSignedPreKey.publicKey);
      final bundle = PreKeyBundle(
        identityKey: peer.signing.publicKey,
        dhIdentity: peer.dh.publicKey,
        signedPreKeyId: 1,
        signedPreKey: peerSignedPreKey.publicKey,
        signedPreKeySignature: signature,
        dhIdentitySignature: await signBytes(
          peer.signing,
          dhIdentitySigningBytes(dhIdentity: peer.dh.publicKey, signedPreKey: peerSignedPreKey.publicKey),
        ),
        oneTimePreKeyId: 1,
        oneTimePreKey: peerOneTime.publicKey,
      );
      handshake = await x3dhInitiate(me: me, bundle: bundle);
      final shared = await x3dhRespond(
        myDhIdentity: peer.dh,
        mySignedPreKey: peerSignedPreKey,
        myOneTimePreKey: peerOneTime,
        initiatorDhIdentity: me.dh.publicKey,
        initiatorEphemeral: handshake.ephemeral.publicKey,
      );
      if (b64u(shared) != b64u(handshake.sharedSecret)) {
        throw StateError('the two sides derived different secrets');
      }
      sender = await ratchetInitSender(
        sharedSecret: handshake.sharedSecret,
        remoteRatchetKey: peerSignedPreKey.publicKey,
      );
      stages.add(const SelfTestStage(
        'Encryption',
        SelfTestStatus.pass,
        'handshake and ratchet agree',
      ));
    } catch (error) {
      stages.add(SelfTestStage('Encryption', SelfTestStatus.fail, _reason(error)));
      return SelfTestReport(stages, DateTime.now().difference(started), null);
    }

    // 3. Storage. A throwaway encrypted database, written and read back.
    stages.add(await _storageStage(started));

    // 4. The relay, and the round trip through it.
    final relay = RelayClient(baseUrl: relayUrl);
    final peerRelay = RelayClient(baseUrl: relayUrl);
    String? roundTrip;
    try {
      final reachable = await relay.healthy().timeout(networkTimeout);
      if (!reachable) throw const SocketException('the relay did not answer');
      stages.add(SelfTestStage('Relay', SelfTestStatus.pass, Uri.parse(relayUrl).host));
    } catch (error) {
      stages.add(SelfTestStage(
        'Relay',
        SelfTestStatus.skipped,
        'no connection to the relay, so the network stages were skipped',
      ));
      relay.close();
      peerRelay.close();
      return SelfTestReport(stages, DateTime.now().difference(started), null);
    }

    try {
      final peerSigned = await signBytes(peer.signing, peerSignedPreKey.publicKey);
      await peerRelay.authenticate(peer.signing);
      await peerRelay.publishBundle(<String, dynamic>{
        'identity_key': b64u(peer.signing.publicKey),
        'dh_identity': b64u(peer.dh.publicKey),
        'spk_id': 1,
        'spk': b64u(peerSignedPreKey.publicKey),
        'spk_sig': b64u(peerSigned),
        'dhi_sig': b64u(await signBytes(
          peer.signing,
          dhIdentitySigningBytes(dhIdentity: peer.dh.publicKey, signedPreKey: peerSignedPreKey.publicKey),
        )),
        'opks': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'pub': b64u((await generateDhKeyPair()).publicKey)},
        ],
      });
      await relay.authenticate(me.signing);

      final payload = textPayload(chatId: 'self-test', messageId: 'self-test-1', body: text);
      final message = await ratchetEncrypt(
        state: sender,
        plaintext: utf8.encode(jsonEncode(payload)),
        associatedData: handshake.associatedData,
      );
      final envelope = WireEnvelope(
        type: WireType.init,
        from: me.identity,
        to: peer.identity,
        chatId: 'self-test',
        ratchet: message,
        associatedData: Uint8List.fromList(handshake.associatedData),
        dhIdentity: b64u(me.dh.publicKey),
        ephemeral: b64u(handshake.ephemeral.publicKey),
        signedPreKeyId: 1,
        oneTimePreKeyId: handshake.usedOneTimePreKeyId,
        signature: b64u(await signBytes(
          me.signing,
          initSigningBytes(
            from: me.identity,
            to: peer.identity,
            chatId: 'self-test',
            associatedData: Uint8List.fromList(handshake.associatedData),
            dhIdentity: b64u(me.dh.publicKey),
            ephemeral: b64u(handshake.ephemeral.publicKey),
            signedPreKeyId: 1,
            oneTimePreKeyId: handshake.usedOneTimePreKeyId,
          ),
        )),
      );
      await relay.sendEnvelope(to: peer.identity, id: 'self-test-1', ciphertext: envelope.encode());
      stages.add(const SelfTestStage(
        'Send',
        SelfTestStatus.pass,
        'envelope accepted by the relay',
      ));

      final deadline = DateTime.now().add(networkTimeout);
      RelayEnvelope? received;
      while (DateTime.now().isBefore(deadline) && received == null) {
        final waiting = await peerRelay.fetchEnvelopes();
        for (final candidate in waiting) {
          if (candidate.id == 'self-test-1') received = candidate;
        }
        if (received == null) await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (received == null) throw TimeoutException('the envelope never came back');
      await peerRelay.ackEnvelopes(<String>[received.id]);
      stages.add(const SelfTestStage(
        'Receive',
        SelfTestStatus.pass,
        'envelope came back from the relay',
      ));

      final opened = WireEnvelope.decode(received.ciphertext);
      final shared = await x3dhRespond(
        myDhIdentity: peer.dh,
        mySignedPreKey: peerSignedPreKey,
        myOneTimePreKey: null,
        initiatorDhIdentity: b64uDecode(opened.dhIdentity!),
        initiatorEphemeral: b64uDecode(opened.ephemeral!),
      );
      final receiver = await ratchetInitReceiver(
        sharedSecret: shared,
        ownRatchetKey: peerSignedPreKey,
      );
      final plain = await ratchetDecrypt(
        state: receiver,
        message: opened.ratchet,
        associatedData: opened.associatedData,
      );
      final decoded = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      roundTrip = decoded['b'] as String?;
      if (roundTrip != text) throw StateError('the text came back changed');
      stages.add(const SelfTestStage(
        'Decrypt',
        SelfTestStatus.pass,
        'the same text came out of the envelope',
      ));
    } catch (error) {
      stages.add(SelfTestStage('Round trip', SelfTestStatus.fail, _reason(error)));
    } finally {
      relay.close();
      peerRelay.close();
    }

    return SelfTestReport(stages, DateTime.now().difference(started), roundTrip);
  }

  Future<SelfTestStage> _storageStage(DateTime started) async {
    final directory = storageDirectory;
    if (directory == null) {
      return const SelfTestStage(
        'Storage',
        SelfTestStatus.skipped,
        'no writable directory in this environment',
      );
    }
    final path = '$directory/selftest-${started.millisecondsSinceEpoch}.db';
    try {
      final database = await NabdDatabase.open(
        path: path,
        password: b64u(randomBytes(32)),
      );
      try {
        await database.db.execute('CREATE TABLE selftest (k TEXT PRIMARY KEY, v BLOB NOT NULL)');
        await database.db.insert('selftest', <String, Object?>{
          'k': 'probe',
          'v': Uint8List.fromList(utf8.encode('nabd self test')),
        });
        final rows = await database.db.query('selftest', where: 'k = ?', whereArgs: <Object?>['probe']);
        final stored = rows.single['v'];
        if (stored is! Uint8List || utf8.decode(stored) != 'nabd self test') {
          throw StateError('what came back out of the database is not what went in');
        }
      } finally {
        await database.db.close();
      }
      // The point of the encrypted database is that the file does not carry the
      // plaintext, so check the bytes on disk rather than trusting the API.
      final raw = await File(path).readAsBytes();
      final leaks = _contains(raw, utf8.encode('nabd self test'));
      if (leaks) throw StateError('the database file contains plaintext');
      await File(path).delete();
      return const SelfTestStage(
        'Storage',
        SelfTestStatus.pass,
        'written, read back, and not readable on disk',
      );
    } catch (error) {
      try {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      } on Object {
        // Nothing useful to do: the stage already reports the failure.
      }
      return SelfTestStage('Storage', SelfTestStatus.fail, _reason(error));
    }
  }

  static bool _contains(List<int> haystack, List<int> needle) {
    if (needle.isEmpty || haystack.length < needle.length) return false;
    for (var i = 0; i <= haystack.length - needle.length; i++) {
      var match = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }

  static String _reason(Object error) {
    if (error is TimeoutException) return 'timed out';
    if (error is SocketException) return 'no connection';
    if (error is StateError) return error.message;
    final text = error.toString();
    return text.length > 120 ? '${text.substring(0, 120)}…' : text;
  }
}
