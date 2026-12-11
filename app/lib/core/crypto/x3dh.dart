// X3DH key agreement (Signal's published "X3DH Key Agreement Protocol" spec).
//
// The deviations from the spec, all deliberate and documented in
// docs/DECISIONS.md:
//   * Ed25519 and X25519 identities are separate keys derived from one seed
//     (the spec uses XEdDSA to serve both roles with one key).
//   * The information string is "nabd/v1/x3dh" instead of the Signal app name.
// Everything else follows the spec: four DH operations, the 0xFF padding prefix,
// HKDF with a zero salt, and the concatenated identity keys as associated data.
import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';
import 'keys.dart';
import 'kdf.dart';

const String x3dhInfo = 'nabd/v1/x3dh';
const int _curve25519Padding = 32;

/// A published prekey bundle, as the relay stores and serves it.
class PreKeyBundle {
  const PreKeyBundle({
    required this.identityKey,
    required this.dhIdentity,
    required this.signedPreKeyId,
    required this.signedPreKey,
    required this.signedPreKeySignature,
    this.dhIdentitySignature = const <int>[],
    this.oneTimePreKeyId,
    this.oneTimePreKey,
  });

  /// Ed25519 identity public key (32 bytes).
  final Uint8List identityKey;

  /// X25519 identity public key (32 bytes).
  final Uint8List dhIdentity;

  /// Identifier of the signed prekey, so the owner knows which one was used.
  final int signedPreKeyId;

  /// X25519 signed prekey public value.
  final Uint8List signedPreKey;

  /// Ed25519 signature over [signedPreKey] by [identityKey].
  final Uint8List signedPreKeySignature;

  /// Ed25519 signature over [dhIdentity] followed by [signedPreKey], by
  /// [identityKey]. Without it the X25519 identity in a bundle is a bare claim
  /// and somebody else's DH key could be swapped in.
  final List<int> dhIdentitySignature;

  /// Optional one-time prekey identifier.
  final int? oneTimePreKeyId;

  /// Optional one-time prekey public value.
  final Uint8List? oneTimePreKey;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'identity_key': b64u(identityKey),
        'dh_identity': b64u(dhIdentity),
        'spk_id': signedPreKeyId,
        'spk': b64u(signedPreKey),
        'spk_sig': b64u(signedPreKeySignature),
        'dhi_sig': b64u(dhIdentitySignature),
        if (oneTimePreKeyId != null) 'opk_id': oneTimePreKeyId,
        if (oneTimePreKey != null) 'opk': b64u(oneTimePreKey!),
      };

  static PreKeyBundle fromJson(Map<String, dynamic> json) => PreKeyBundle(
        identityKey: b64uDecode(json['identity_key'] as String),
        dhIdentity: b64uDecode(json['dh_identity'] as String),
        signedPreKeyId: (json['spk_id'] as num).toInt(),
        signedPreKey: b64uDecode(json['spk'] as String),
        signedPreKeySignature: b64uDecode(json['spk_sig'] as String),
        dhIdentitySignature: json['dhi_sig'] == null
            ? const <int>[]
            : b64uDecode(json['dhi_sig'] as String),
        oneTimePreKeyId: (json['opk_id'] as num?)?.toInt(),
        oneTimePreKey: json['opk'] == null ? null : b64uDecode(json['opk'] as String),
      );

  /// Checks both of the bundle's self-signatures. A caller must do this before
  /// using it, and must also check [identityKey] is the identity it asked for.
  Future<bool> verify() async {
    if (signedPreKey.length != 32 || dhIdentity.length != 32 || identityKey.length != 32) {
      return false;
    }
    if (dhIdentitySignature.isEmpty) return false;
    // The signed prekey is covered by a prefixed signature. Bundles published
    // before the prefix existed carry a bare signature over the same key; they
    // are still accepted for one release, because a client cannot re-sign a
    // bundle it has already published.
    final prefixed = await verifyBytes(identityKey, spkSigningBytes(signedPreKey), signedPreKeySignature);
    if (!prefixed && !await verifyBytes(identityKey, signedPreKey, signedPreKeySignature)) return false;
    return verifyBytes(
      identityKey,
      dhIdentitySigningBytes(dhIdentity: dhIdentity, signedPreKey: signedPreKey),
      dhIdentitySignature,
    );
  }
}

/// The bytes a bundle's `spk_sig` covers: the signed prekey under a version
/// prefix, so this signature can never be confused with a login signature or
/// any other signature by the same key over 32 bytes.
Uint8List spkSigningBytes(List<int> signedPreKey) => concatBytes(<List<int>>[
      utf8.encode('nabd-spk-v1'),
      signedPreKey,
    ]);

/// The bytes a bundle's `dhi_sig` covers: the X25519 identity key followed by
/// the signed prekey, under a version prefix.
Uint8List dhIdentitySigningBytes({required List<int> dhIdentity, required List<int> signedPreKey}) =>
    concatBytes(<List<int>>[
      utf8.encode('nabd-bundle-v1'),
      dhIdentity,
      signedPreKey,
    ]);

/// The result of the initiator's half of X3DH.
class X3dhInitiatorResult {
  const X3dhInitiatorResult({
    required this.sharedSecret,
    required this.ephemeral,
    required this.usedOneTimePreKeyId,
    required this.associatedData,
  });

  /// 32-byte shared secret to seed the Double Ratchet.
  final Uint8List sharedSecret;

  /// Ephemeral X25519 key pair whose public half travels in the first message.
  final DhKeyPair ephemeral;

  /// Which one-time prekey of the recipient was consumed, if any.
  final int? usedOneTimePreKeyId;

  /// Associated data binding both identities into every ratchet message.
  final Uint8List associatedData;
}

/// Runs X3DH as the side that starts the conversation.
Future<X3dhInitiatorResult> x3dhInitiate({
  required PersonaKeys me,
  required PreKeyBundle bundle,
  List<int>? expectedIdentityKey,
}) async {
  if (expectedIdentityKey != null && b64u(bundle.identityKey) != b64u(expectedIdentityKey)) {
    throw StateError('the prekey bundle belongs to another identity');
  }
  if (!await bundle.verify()) {
    throw StateError('prekey bundle signature does not verify');
  }
  final ephemeral = await generateDhKeyPair();
  final dh1 = await dhSharedSecret(me.dh, bundle.signedPreKey);
  final dh2 = await dhSharedSecret(ephemeral, bundle.dhIdentity);
  final dh3 = await dhSharedSecret(ephemeral, bundle.signedPreKey);
  Uint8List? dh4;
  if (bundle.oneTimePreKey != null) {
    dh4 = await dhSharedSecret(ephemeral, bundle.oneTimePreKey!);
  }
  final secret = _combine(<Uint8List>[dh1, dh2, dh3, ?dh4]);
  return X3dhInitiatorResult(
    sharedSecret: secret,
    ephemeral: ephemeral,
    usedOneTimePreKeyId: bundle.oneTimePreKeyId,
    associatedData: x3dhAssociatedData(me.signing.publicKey, bundle.identityKey),
  );
}

/// Runs X3DH as the side that answers a first message.
Future<Uint8List> x3dhRespond({
  required DhKeyPair myDhIdentity,
  required DhKeyPair mySignedPreKey,
  DhKeyPair? myOneTimePreKey,
  required List<int> initiatorDhIdentity,
  required List<int> initiatorEphemeral,
}) async {
  final dh1 = await dhSharedSecret(mySignedPreKey, initiatorDhIdentity);
  final dh2 = await dhSharedSecret(myDhIdentity, initiatorEphemeral);
  final dh3 = await dhSharedSecret(mySignedPreKey, initiatorEphemeral);
  Uint8List? dh4;
  if (myOneTimePreKey != null) {
    dh4 = await dhSharedSecret(myOneTimePreKey, initiatorEphemeral);
  }
  return _combine(<Uint8List>[dh1, dh2, dh3, ?dh4]);
}

Uint8List _combine(List<Uint8List> dhs) {
  final material = concatBytes(<List<int>>[
    Uint8List(_curve25519Padding)..fillRange(0, _curve25519Padding, 0xFF),
    ...dhs,
  ]);
  return hkdfSha256(
    ikm: material,
    salt: Uint8List(32),
    info: utf8.encode(x3dhInfo),
    length: 32,
  );
}

/// The associated data both sides bind into ratchet messages.
Uint8List x3dhAssociatedData(List<int> a, List<int> b) {
  // Ordered so both sides compute the same value regardless of who started.
  final first = hex(a).compareTo(hex(b)) <= 0 ? a : b;
  final second = identical(first, a) ? b : a;
  return concatBytes([first, second]);
}
