// Session establishment and message sealing for one persona.
//
// This is the piece that turns a high-level payload into an envelope the relay
// can carry, and back again. It owns the X3DH handshake, the per-peer Double
// Ratchet state in the encrypted database, and this persona's prekeys.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;

import '../crypto/bytes.dart';
import '../crypto/double_ratchet.dart';
import '../crypto/keys.dart';
import '../crypto/safety_number.dart';
import '../crypto/x3dh.dart';
import '../db/database.dart';
import '../net/relay_client.dart';
import '../protocol/wire.dart';

/// How many one-time prekeys this device keeps published.
const int oneTimePreKeyTarget = 20;

/// How many one-time prekeys a bundle offers in one go.
const int oneTimePreKeysPerBundle = 10;

/// A decrypted envelope, ready to be routed to the UI.
class OpenedEnvelope {
  const OpenedEnvelope({
    required this.peerIdentity,
    required this.chatId,
    required this.payload,
    required this.wasNewSession,
  });

  final String peerIdentity;
  final String chatId;
  final Map<String, dynamic> payload;
  final bool wasNewSession;
}

/// Raised when an envelope cannot be decrypted because there is no session yet
/// for its sender. The caller can drop it and let the sender re-initiate.
class MissingSessionException implements Exception {
  const MissingSessionException(this.peerIdentity);
  final String peerIdentity;
  @override
  String toString() => 'no session with $peerIdentity';
}

/// Manages cryptographic sessions for one persona.
class SessionManager {
  SessionManager({
    required this.db,
    required this.personaIndex,
    required this.keys,
  });

  final NabdDatabase db;
  final int personaIndex;
  final PersonaKeys keys;

  String get identity => keys.identity;

  /// Makes sure this persona has a signed prekey and enough one-time prekeys,
  /// then publishes the bundle. Safe to call on every launch.
  Future<void> publishBundle(RelayClient relay) async {
    var spks = await db.preKeys(personaIndex, 'spk');
    if (spks.isEmpty) {
      final pair = await generateDhKeyPair();
      final id = await db.nextPreKeyId(personaIndex, 'spk');
      await db.savePreKey(
        personaIndex: personaIndex,
        kind: 'spk',
        keyId: id,
        priv: b64u(pair.privateKey),
        pub: b64u(pair.publicKey),
      );
      spks = await db.preKeys(personaIndex, 'spk');
    }
    final spk = spks.last;
    var opks = await db.preKeys(personaIndex, 'opk', unusedOnly: true);
    while (opks.length < oneTimePreKeyTarget) {
      final pair = await generateDhKeyPair();
      final id = await db.nextPreKeyId(personaIndex, 'opk');
      await db.savePreKey(
        personaIndex: personaIndex,
        kind: 'opk',
        keyId: id,
        priv: b64u(pair.privateKey),
        pub: b64u(pair.publicKey),
      );
      opks = await db.preKeys(personaIndex, 'opk', unusedOnly: true);
    }
    final spkPub = b64uDecode(spk['pub'] as String);
    final signature = await signBytes(keys.signing, spkPub);
    // The X25519 identity is signed together with the signed prekey, so nobody
    // can publish a bundle that claims this identity with a DH key of their own.
    final dhSignature = await signBytes(
      keys.signing,
      dhIdentitySigningBytes(dhIdentity: keys.dh.publicKey, signedPreKey: spkPub),
    );
    final bundle = <String, dynamic>{
      'identity_key': b64u(keys.signing.publicKey),
      'dh_identity': b64u(keys.dh.publicKey),
      'spk_id': (spk['key_id'] as num).toInt(),
      'spk': b64u(spkPub),
      'spk_sig': b64u(signature),
      'dhi_sig': b64u(dhSignature),
      'opks': opks
          .take(oneTimePreKeysPerBundle)
          .map((row) => <String, dynamic>{
                'id': (row['key_id'] as num).toInt(),
                'pub': row['pub'],
              })
          .toList(),
      'persona': personaIndex,
      'updated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    };
    await relay.publishBundle(bundle);
  }

  /// Encrypts [payload] for [peerIdentity], starting a session if needed.
  Future<Uint8List> seal({
    required RelayClient relay,
    required String peerIdentity,
    required String chatId,
    required Map<String, dynamic> payload,
  }) async {
    final row = await db.sessionRow(peerIdentity, personaIndex);
    if (row != null) {
      final state = RatchetState.fromJson(jsonDecode(row['state'] as String) as Map<String, dynamic>);
      final ad = b64uDecode(row['associated_data'] as String);
      final message = await ratchetEncrypt(
        state: state,
        plaintext: utf8Bytes(jsonEncode(payload)),
        associatedData: ad,
      );
      await _saveState(peerIdentity, state, ad);
      return WireEnvelope(
        type: WireType.message,
        from: identity,
        to: peerIdentity,
        chatId: chatId,
        ratchet: message,
        associatedData: ad,
      ).encode();
    }

    final bundleJson = await relay.fetchBundle(peerIdentity);
    if (bundleJson == null) {
      throw RelayException(404, 'no_bundle', 'that contact has not published a prekey bundle yet');
    }
    final bundle = PreKeyBundle.fromJson(<String, dynamic>{
      'identity_key': bundleJson['identity_key'],
      'dh_identity': bundleJson['dh_identity'],
      'dhi_sig': bundleJson['dhi_sig'],
      'spk_id': bundleJson['spk_id'],
      'spk': bundleJson['spk'],
      'spk_sig': bundleJson['spk_sig'],
      if (bundleJson['opks'] is List && (bundleJson['opks'] as List).isNotEmpty) ...<String, dynamic>{
        'opk_id': ((bundleJson['opks'] as List).first as Map)['id'],
        'opk': ((bundleJson['opks'] as List).first as Map)['pub'],
      },
    });
    // The bundle must belong to the identity we asked about, or the whole
    // handshake would be with somebody the relay chose.
    final init = await x3dhInitiate(
      me: keys,
      bundle: bundle,
      expectedIdentityKey: b64uDecode(peerIdentity),
    );
    final state = await ratchetInitSender(
      sharedSecret: init.sharedSecret,
      remoteRatchetKey: bundle.signedPreKey,
    );
    final message = await ratchetEncrypt(
      state: state,
      plaintext: utf8Bytes(jsonEncode(payload)),
      associatedData: init.associatedData,
    );
    await _saveState(peerIdentity, state, init.associatedData);
    final dhIdentity = b64u(keys.dh.publicKey);
    final ephemeral = b64u(init.ephemeral.publicKey);
    final signature = await signBytes(
      keys.signing,
      initSigningBytes(
        from: identity,
        to: peerIdentity,
        chatId: chatId,
        associatedData: init.associatedData,
        dhIdentity: dhIdentity,
        ephemeral: ephemeral,
        signedPreKeyId: bundle.signedPreKeyId,
        oneTimePreKeyId: init.usedOneTimePreKeyId,
      ),
    );
    return WireEnvelope(
      type: WireType.init,
      from: identity,
      to: peerIdentity,
      chatId: chatId,
      ratchet: message,
      associatedData: init.associatedData,
      dhIdentity: dhIdentity,
      ephemeral: ephemeral,
      signedPreKeyId: bundle.signedPreKeyId,
      oneTimePreKeyId: init.usedOneTimePreKeyId,
      signature: b64u(signature),
    ).encode();
  }

  /// Decrypts an envelope from [envelope.from].
  ///
  /// [relaySender] is the identity the relay stamped on the envelope, which is
  /// the only part of a delivery the sender cannot choose. When it is given and
  /// disagrees with the envelope's own claim, the envelope is refused.
  Future<OpenedEnvelope> open(WireEnvelope envelope, {String? relaySender}) async {
    final peer = envelope.from;
    if (envelope.to != identity) {
      throw StateError('envelope is addressed to another identity');
    }
    if (relaySender != null && relaySender != peer) {
      throw const FormatException('the relay says this envelope came from another identity');
    }
    final row = await db.sessionRow(peer, personaIndex);

    if (envelope.type == WireType.init) {
      // Re-initialising an existing session is legitimate (a reinstall, or a
      // lost device state), so a new init simply replaces the old state.
      final spkId = envelope.signedPreKeyId;
      final dhIdentity = envelope.dhIdentity;
      final ephemeral = envelope.ephemeral;
      if (spkId == null || dhIdentity == null || ephemeral == null) {
        throw const FormatException('init envelope is missing X3DH material');
      }
      // Everything below is only safe if the init was signed by the identity it
      // claims, so that comes first, before any key agreement.
      final signature = envelope.signature;
      if (signature == null || signature.isEmpty) {
        throw const FormatException('init envelope is not signed');
      }
      final signedBytes = initSigningBytes(
        from: envelope.from,
        to: envelope.to,
        chatId: envelope.chatId,
        associatedData: envelope.associatedData,
        dhIdentity: dhIdentity,
        ephemeral: ephemeral,
        signedPreKeyId: spkId,
        oneTimePreKeyId: envelope.oneTimePreKeyId,
      );
      if (!await verifyBytes(b64uDecode(peer), signedBytes, b64uDecode(signature))) {
        throw const FormatException('init envelope signature does not verify');
      }
      // The associated data has to be the two identity keys and nothing else.
      // If it is not, the ratchet would be bound to a different pair.
      final expectedAd = x3dhAssociatedData(b64uDecode(peer), keys.signing.publicKey);
      if (b64u(expectedAd) != b64u(envelope.associatedData)) {
        throw const FormatException('init envelope carries the wrong identity keys');
      }
      // A captured init replayed later would otherwise reset a live session.
      final initFingerprint = 'init:${b64u(c.sha256.convert(utf8Bytes('$peer\n$dhIdentity\n$ephemeral')).bytes)}';
      if (await db.hasSeenEnvelope(initFingerprint)) {
        throw const FormatException('this init envelope has already been used');
      }
      final spkRows = await db.preKeys(personaIndex, 'spk');
      final spkRow = spkRows.firstWhere(
        (r) => (r['key_id'] as num).toInt() == spkId,
        orElse: () => throw StateError('unknown signed prekey $spkId'),
      );
      final spk = DhKeyPair(b64uDecode(spkRow['priv'] as String), b64uDecode(spkRow['pub'] as String));
      DhKeyPair? opk;
      final opkId = envelope.oneTimePreKeyId;
      if (opkId != null) {
        final opkRows = await db.preKeys(personaIndex, 'opk');
        for (final row in opkRows) {
          if ((row['key_id'] as num).toInt() == opkId) {
            opk = DhKeyPair(b64uDecode(row['priv'] as String), b64uDecode(row['pub'] as String));
            break;
          }
        }
      }
      final shared = await x3dhRespond(
        myDhIdentity: keys.dh,
        mySignedPreKey: spk,
        myOneTimePreKey: opk,
        initiatorDhIdentity: b64uDecode(dhIdentity),
        initiatorEphemeral: b64uDecode(ephemeral),
      );
      final state = await ratchetInitReceiver(sharedSecret: shared, ownRatchetKey: spk);
      final plain = await ratchetDecrypt(
        state: state,
        message: envelope.ratchet,
        associatedData: envelope.associatedData,
      );
      await _saveState(peer, state, envelope.associatedData);
      await db.markEnvelopeSeen(initFingerprint);
      if (opkId != null) {
        await db.markPreKeyUsed(personaIndex, 'opk', opkId);
      }
      return OpenedEnvelope(
        peerIdentity: peer,
        chatId: envelope.chatId,
        payload: jsonDecode(utf8.decode(plain)) as Map<String, dynamic>,
        wasNewSession: row == null,
      );
    }

    if (row == null) {
      throw MissingSessionException(peer);
    }
    final state = RatchetState.fromJson(jsonDecode(row['state'] as String) as Map<String, dynamic>);
    final ad = b64uDecode(row['associated_data'] as String);
    final plain = await ratchetDecrypt(
      state: state,
      message: envelope.ratchet,
      associatedData: ad,
    );
    await _saveState(peer, state, ad);
    return OpenedEnvelope(
      peerIdentity: peer,
      chatId: envelope.chatId,
      payload: jsonDecode(utf8.decode(plain)) as Map<String, dynamic>,
      wasNewSession: false,
    );
  }

  Future<void> _saveState(String peer, RatchetState state, Uint8List associatedData) => db.saveSession(
        peerIdentity: peer,
        personaIndex: personaIndex,
        state: jsonEncode(state.toJson()),
        associatedData: b64u(associatedData),
      );

  /// The safety number for this persona and a contact.
  Future<String> safetyNumberWith(String peerIdentity) async {
    final peerKey = b64uDecode(peerIdentity);
    return _safety(keys.signing.publicKey, peerKey);
  }
}

String _safety(List<int> a, List<int> b) => safetyNumber(a, b);
