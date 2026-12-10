// Key material and derivation.
//
// Nabd uses two independent key pairs per persona, both derived from the master
// seed: an Ed25519 key for authentication and signatures, and an X25519 key for
// Diffie-Hellman. Signal derives both from one key with XEdDSA; using two keys
// derived from the same 128-bit seed through separate HKDF labels gives the same
// security properties without re-implementing XEdDSA. The reasoning is written
// up in docs/DECISIONS.md and docs/THREAT_MODEL.md.
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'bytes.dart';
import 'kdf.dart';

final X25519 _x25519 = X25519();
final Ed25519 _ed25519 = Ed25519();

/// An X25519 key pair, held as raw 32-byte values.
class DhKeyPair {
  DhKeyPair(this.privateKey, this.publicKey);

  final Uint8List privateKey;
  final Uint8List publicKey;

  Map<String, String> toJson() => <String, String>{
        'priv': b64u(privateKey),
        'pub': b64u(publicKey),
      };

  static DhKeyPair fromJson(Map<String, dynamic> json) => DhKeyPair(
        b64uDecode(json['priv'] as String),
        b64uDecode(json['pub'] as String),
      );
}

/// An Ed25519 key pair: a 32-byte seed plus its 32-byte public key.
class SigningKeyPair {
  SigningKeyPair(this.seed, this.publicKey);

  final Uint8List seed;
  final Uint8List publicKey;

  Map<String, String> toJson() => <String, String>{
        'seed': b64u(seed),
        'pub': b64u(publicKey),
      };

  static SigningKeyPair fromJson(Map<String, dynamic> json) => SigningKeyPair(
        b64uDecode(json['seed'] as String),
        b64uDecode(json['pub'] as String),
      );
}

/// Creates a fresh X25519 key pair from the platform RNG.
Future<DhKeyPair> generateDhKeyPair() async {
  final pair = await _x25519.newKeyPair();
  return _toDh(pair);
}

/// Re-creates an X25519 key pair from a 32-byte private key.
Future<DhKeyPair> dhKeyPairFromSeed(Uint8List seed) async {
  final pair = await _x25519.newKeyPairFromSeed(seed);
  return _toDh(pair);
}

Future<DhKeyPair> _toDh(SimpleKeyPair pair) async {
  final pub = await pair.extractPublicKey();
  final priv = await pair.extractPrivateKeyBytes();
  return DhKeyPair(Uint8List.fromList(priv), Uint8List.fromList(pub.bytes));
}

/// X25519 Diffie-Hellman. Returns the raw 32-byte shared secret.
Future<Uint8List> dhSharedSecret(DhKeyPair mine, List<int> remotePublicKey) async {
  final pair = SimpleKeyPairData(
    mine.privateKey,
    publicKey: SimplePublicKey(mine.publicKey, type: KeyPairType.x25519),
    type: KeyPairType.x25519,
  );
  final secret = await _x25519.sharedSecretKey(
    keyPair: pair,
    remotePublicKey: SimplePublicKey(remotePublicKey, type: KeyPairType.x25519),
  );
  return Uint8List.fromList(await secret.extractBytes());
}

/// Re-creates an Ed25519 key pair from a 32-byte seed.
Future<SigningKeyPair> signingKeyPairFromSeed(Uint8List seed) async {
  final pair = await _ed25519.newKeyPairFromSeed(seed);
  final pub = await pair.extractPublicKey();
  return SigningKeyPair(seed, Uint8List.fromList(pub.bytes));
}

/// Signs [message] with an Ed25519 key pair.
Future<Uint8List> signBytes(SigningKeyPair keyPair, List<int> message) async {
  final pair = SimpleKeyPairData(
    keyPair.seed,
    publicKey: SimplePublicKey(keyPair.publicKey, type: KeyPairType.ed25519),
    type: KeyPairType.ed25519,
  );
  final sig = await _ed25519.sign(message, keyPair: pair);
  return Uint8List.fromList(sig.bytes);
}

/// Verifies an Ed25519 signature.
Future<bool> verifyBytes(List<int> publicKey, List<int> message, List<int> signature) async {
  if (publicKey.length != 32 || signature.length != 64) return false;
  try {
    return await _ed25519.verify(
      message,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
      ),
    );
  } on Object {
    return false;
  }
}

/// A fresh 16-byte master seed: 128 bits, which is exactly one 12-word phrase.
Uint8List generateMasterSeed() => randomBytes(16);

/// Everything one persona needs to exist: its identity keys plus a label.
class PersonaKeys {
  const PersonaKeys({
    required this.index,
    required this.signing,
    required this.dh,
  });

  /// Persona slot, 0 for the first one. Derivation is deterministic per index.
  final int index;

  /// Ed25519 identity: what the relay authenticates and what contacts verify.
  final SigningKeyPair signing;

  /// X25519 identity: what X3DH uses for Diffie-Hellman.
  final DhKeyPair dh;

  /// The relay-facing identity string (base64url Ed25519 public key).
  String get identity => b64u(signing.publicKey);

  /// Derives the persona's identity keys from the master seed.
  static Future<PersonaKeys> derive(Uint8List masterSeed, int index) async {
    if (index < 0 || index > 4095) {
      throw ArgumentError.value(index, 'index', 'persona index out of range');
    }
    final edSeed = deriveLabeled(masterSeed, 'persona/$index/ed25519', 32);
    final dhSeed = deriveLabeled(masterSeed, 'persona/$index/x25519', 32);
    final signing = await signingKeyPairFromSeed(edSeed);
    final dh = await dhKeyPairFromSeed(dhSeed);
    return PersonaKeys(index: index, signing: signing, dh: dh);
  }
}
