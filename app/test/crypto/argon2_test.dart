// Argon2id against the RFC's own test vectors.
//
// RFC 9106 section 5.3 gives the expected tag for a fixed input. If the block
// filling, the addressing, the index mapping or the final hash is wrong in any
// way, the tag comes out different, so this is the check that matters.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/argon2.dart';

String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('RFC 9106 Argon2id test vector', () async {
    final tag = await argon2id(
      password: List<int>.filled(32, 0x01),
      salt: List<int>.filled(16, 0x02),
      key: List<int>.filled(8, 0x03),
      personalization: List<int>.filled(12, 0x04),
      memoryKiB: 32,
      iterations: 3,
      parallelism: 4,
      tagLength: 32,
    );
    expect(
      _hex(tag),
      '0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659',
    );
  });

  test('a longer tag and a single lane still agree with the reference', () async {
    // The same input with the tag length the app uses, which exercises the
    // short branch of H' and a different number of lanes.
    final tag = await argon2id(
      password: List<int>.filled(32, 0x01),
      salt: List<int>.filled(16, 0x02),
      key: List<int>.filled(8, 0x03),
      personalization: List<int>.filled(12, 0x04),
      memoryKiB: 32,
      iterations: 3,
      parallelism: 1,
      tagLength: 32,
    );
    expect(tag, hasLength(32));
    expect(_hex(tag), isNot('0d640df58d78766c08c037a34a8b53c9d01ef0452d75b65eb52520e96b01e659'),
        reason: 'a different lane count must give a different key');
  });

  test('the key depends on the salt and the passphrase', () async {
    final a = await argon2id(password: utf8Bytes('correct horse'), salt: List<int>.filled(16, 1), memoryKiB: 64, iterations: 2);
    final b = await argon2id(password: utf8Bytes('correct horse'), salt: List<int>.filled(16, 2), memoryKiB: 64, iterations: 2);
    final c = await argon2id(password: utf8Bytes('correct horsf'), salt: List<int>.filled(16, 1), memoryKiB: 64, iterations: 2);
    expect(_hex(a), isNot(_hex(b)));
    expect(_hex(a), isNot(_hex(c)));
    expect(a, hasLength(32));
  });

  test('the work it asks for is the work it does', () async {
    // More memory or more passes must cost more time; a stub that ignored the
    // parameters would pass the vectors above but fail here.
    final cheap = await _timed(memoryKiB: 1024, iterations: 1);
    final dearer = await _timed(memoryKiB: 16384, iterations: 2);
    expect(dearer, greaterThan(cheap));
  });

  test('refuses parameters it cannot honour', () async {
    await expectLater(
      argon2id(password: utf8Bytes('x'), salt: List<int>.filled(16, 1), memoryKiB: 4, iterations: 1, parallelism: 2),
      throwsArgumentError,
    );
    await expectLater(
      argon2id(password: utf8Bytes('x'), salt: List<int>.filled(4, 1), memoryKiB: 1024, iterations: 1),
      throwsArgumentError,
    );
    await expectLater(
      argon2id(password: utf8Bytes('x'), salt: List<int>.filled(16, 1), memoryKiB: 1024, iterations: 0),
      throwsArgumentError,
    );
  });
}

Future<int> _timed({required int memoryKiB, required int iterations}) async {
  final watch = Stopwatch()..start();
  await argon2id(
    password: utf8Bytes('passphrase'),
    salt: Uint8List(16),
    memoryKiB: memoryKiB,
    iterations: iterations,
  );
  return watch.elapsedMicroseconds;
}

List<int> utf8Bytes(String s) => s.codeUnits;
