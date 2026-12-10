import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/kdf.dart';

// Test vectors from RFC 5869 appendix A (HKDF with SHA-256).
void main() {
  test('HKDF-SHA256 matches RFC 5869 test case 1', () {
    final okm = hkdfSha256(
      ikm: unhex('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'),
      salt: unhex('000102030405060708090a0b0c'),
      info: unhex('f0f1f2f3f4f5f6f7f8f9'),
      length: 42,
    );
    expect(
      hex(okm),
      '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf'
      '34007208d5b887185865',
    );
  });

  test('HKDF-SHA256 matches RFC 5869 test case 2 (long inputs)', () {
    final ikm = unhex(
      '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f'
      '202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f'
      '404142434445464748494a4b4c4d4e4f',
    );
    final salt = unhex(
      '606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f'
      '808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f'
      'a0a1a2a3a4a5a6a7a8a9aaabacadaeaf',
    );
    final info = unhex(
      'b0b1b2b3b4b5b6b7b8b9babbbcbdbebfc0c1c2c3c4c5c6c7c8c9cacbcccdcecf'
      'd0d1d2d3d4d5d6d7d8d9dadbdcdddedfe0e1e2e3e4e5e6e7e8e9eaebecedeeef'
      'f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff',
    );
    final okm = hkdfSha256(ikm: ikm, salt: salt, info: info, length: 82);
    expect(
      hex(okm),
      'b11e398dc80327a1c8e7f78c596a49344f012eda2d4efad8a050cc4c19afa97c'
      '59045a99cac7827271cb41c65e590e09da3275600c2f09b8367793a9aca3db71'
      'cc30c58179ec3e87c14c01d5c1f3434f1d87',
    );
  });

  test('HKDF-SHA256 matches RFC 5869 test case 3 (empty salt and info)', () {
    final okm = hkdfSha256(
      ikm: unhex('0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b'),
      salt: Uint8List(0),
      info: Uint8List(0),
      length: 42,
    );
    expect(
      hex(okm),
      '8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d'
      '9d201395faa4b61a96c8',
    );
  });

  test('labelled derivation separates purposes', () {
    final secret = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final a = deriveLabeled(secret, 'one', 32);
    final b = deriveLabeled(secret, 'two', 32);
    expect(hex(a), isNot(hex(b)));
    expect(hex(deriveLabeled(secret, 'one', 32)), hex(a));
  });

  test('AEAD round trip and tamper detection', () async {
    final key = randomBytes(32);
    final nonce = randomBytes(12);
    final sealed = await aeadSeal(
      key: key,
      nonce: nonce,
      plaintext: utf8Bytes('hello nabd'),
      aad: utf8Bytes('header'),
    );
    final opened = await aeadOpen(
      key: key,
      nonce: nonce,
      sealed: sealed,
      aad: utf8Bytes('header'),
    );
    expect(utf8Bytes('hello nabd'), opened);

    final tampered = Uint8List.fromList(sealed);
    tampered[0] ^= 1;
    expect(
      () => aeadOpen(key: key, nonce: nonce, sealed: tampered, aad: utf8Bytes('header')),
      throwsA(anything),
    );
    expect(
      () => aeadOpen(key: key, nonce: nonce, sealed: sealed, aad: utf8Bytes('other')),
      throwsA(anything),
    );
  });

  test('constant time comparison agrees with equality', () {
    expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 3]), isTrue);
    expect(constantTimeEquals(<int>[1, 2, 3], <int>[1, 2, 4]), isFalse);
    expect(constantTimeEquals(<int>[1, 2], <int>[1, 2, 3]), isFalse);
  });
}
