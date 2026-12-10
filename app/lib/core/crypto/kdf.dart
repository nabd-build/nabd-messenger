// Key derivation built only from published primitives: SHA-256 (FIPS 180-4),
// HMAC-SHA256 (RFC 2104) and HKDF (RFC 5869). The HKDF implementation is
// checked against the RFC's own test vectors in test/crypto/kdf_test.dart.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
import 'package:cryptography/cryptography.dart';

import 'bytes.dart';

final Chacha20 _chacha = Chacha20.poly1305Aead();

SecretKey _secretKey(List<int> key) => SecretKey(key);

/// SHA-256 of [data].
Uint8List sha256(List<int> data) => Uint8List.fromList(c.sha256.convert(data).bytes);

/// HMAC-SHA256 of [data] under [key].
Uint8List hmacSha256(List<int> key, List<int> data) =>
    Uint8List.fromList(c.Hmac(c.sha256, key).convert(data).bytes);

/// HKDF-SHA256 (RFC 5869) extract-and-expand.
Uint8List hkdfSha256({
  required List<int> ikm,
  required List<int> salt,
  required List<int> info,
  required int length,
}) {
  if (length <= 0 || length > 255 * 32) {
    throw ArgumentError.value(length, 'length', 'HKDF output must be 1..8160 bytes');
  }
  final prk = hmacSha256(salt.isEmpty ? Uint8List(32) : salt, ikm);
  final out = Uint8List(length);
  var previous = Uint8List(0);
  var offset = 0;
  var counter = 1;
  while (offset < length) {
    final block = hmacSha256(prk, concatBytes([previous, info, [counter]]));
    final take = (length - offset) < block.length ? (length - offset) : block.length;
    out.setRange(offset, offset + take, block);
    offset += take;
    previous = block;
    counter++;
  }
  return out;
}

/// Derives labelled sub-keys from one secret. Every use site names its purpose,
/// so two derivations can never collide.
Uint8List deriveLabeled(List<int> secret, String label, int length, {List<int>? salt}) =>
    hkdfSha256(
      ikm: secret,
      salt: salt ?? Uint8List(32),
      info: utf8.encode('nabd/v1/$label'),
      length: length,
    );

/// ChaCha20-Poly1305 (RFC 8439) helpers, backed by the audited `cryptography`
/// package rather than a hand-written cipher.
Future<Uint8List> aeadSeal({
  required List<int> key,
  required List<int> nonce,
  required List<int> plaintext,
  List<int> aad = const <int>[],
}) async {
  final box = await _chacha.encrypt(
    plaintext,
    secretKey: _secretKey(key),
    nonce: nonce,
    aad: aad,
  );
  return concatBytes([box.cipherText, box.mac.bytes]);
}

/// Opens a sealed box, throwing [SecretBoxAuthenticationError] when the tag fails.
Future<Uint8List> aeadOpen({
  required List<int> key,
  required List<int> nonce,
  required List<int> sealed,
  List<int> aad = const <int>[],
}) async {
  if (sealed.length < 16) {
    throw const FormatException('sealed box is shorter than its tag');
  }
  final cipherText = sealed.sublist(0, sealed.length - 16);
  final tag = sealed.sublist(sealed.length - 16);
  final clear = await _chacha.decrypt(
    SecretBox(cipherText, nonce: nonce, mac: Mac(tag)),
    secretKey: _secretKey(key),
    aad: aad,
  );
  return Uint8List.fromList(clear);
}

/// 12-byte nonce length used by every AEAD call in this app.
const int aeadNonceLength = 12;

/// 16-byte Poly1305 tag length.
const int aeadTagLength = 16;
