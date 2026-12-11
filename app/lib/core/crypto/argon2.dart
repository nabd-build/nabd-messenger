// Argon2id, the password hashing function from RFC 9106.
//
// A backup passphrase is the only thing standing between a copied backup file
// and its contents, so stretching it has to be slow and memory-hungry on
// purpose. This is the version 1.3 memory-hard function with the hybrid
// addressing mode (Argon2id): data-independent for the first half of the first
// pass, which blunts side-channel attacks, and data-dependent after that, which
// blunts time-memory trade-offs.
//
// Written here rather than taken from a package so it can be checked against
// the RFC's own test vectors, which `test/crypto/argon2_test.dart` does. BLAKE2b
// comes from `package:cryptography`, the same place the rest of the primitives
// in this directory come from.
import 'dart:typed_data';

import 'package:cryptography/dart.dart';

/// Argon2 version 1.3.
const int argon2Version = 0x13;

/// Argon2id, the hybrid mode.
const int argon2TypeId = 2;

const int _blockWords = 128; // 1024 bytes per block, as 64-bit words
const int _syncPoints = 4; // slices per pass
const int _addressesInBlock = _blockWords;

const int _mask64 = 0xFFFFFFFFFFFFFFFF;

/// Derives a [tagLength]-byte key from [password] and [salt].
///
/// [memoryKiB] is the memory cost in kibibytes, [iterations] the number of
/// passes. [key] and [personalization] exist for the RFC's test vectors; the app
/// passes neither.
Future<Uint8List> argon2id({
  required List<int> password,
  required List<int> salt,
  required int memoryKiB,
  required int iterations,
  int parallelism = 1,
  int tagLength = 32,
  List<int> key = const <int>[],
  List<int> personalization = const <int>[],
}) async {
  if (iterations < 1) throw ArgumentError.value(iterations, 'iterations', 'at least 1');
  if (parallelism < 1 || parallelism > 0xFFFFFF) {
    throw ArgumentError.value(parallelism, 'parallelism', 'between 1 and 2^24-1');
  }
  if (tagLength < 4) throw ArgumentError.value(tagLength, 'tagLength', 'at least 4');
  if (salt.length < 8) throw ArgumentError.value(salt.length, 'salt', 'at least 8 bytes');
  if (memoryKiB < 8 * parallelism) {
    throw ArgumentError.value(memoryKiB, 'memoryKiB', 'at least 8 KiB per lane');
  }

  // The number of blocks is rounded down to a multiple of 4 lanes, as the spec
  // requires, so every slice is the same length.
  final lanes = parallelism;
  final blocks = (memoryKiB ~/ (_syncPoints * lanes)) * (_syncPoints * lanes);
  final segmentLength = blocks ~/ (_syncPoints * lanes);
  final laneLength = segmentLength * _syncPoints;

  final initial = await _initialHash(
    password: password,
    salt: salt,
    key: key,
    personalization: personalization,
    lanes: lanes,
    tagLength: tagLength,
    memoryKiB: memoryKiB,
    iterations: iterations,
  );

  final memory = Uint64List(blocks * _blockWords);
  // The first two blocks of every lane come straight from the initial hash.
  for (var lane = 0; lane < lanes; lane++) {
    final first = await _variableHash(1024, <int>[...initial, ..._le32(0), ..._le32(lane)]);
    final second = await _variableHash(1024, <int>[...initial, ..._le32(1), ..._le32(lane)]);
    _putBlock(memory, lane * laneLength * _blockWords, first);
    _putBlock(memory, (lane * laneLength + 1) * _blockWords, second);
  }

  final addresses = Uint64List(_blockWords);
  final input = Uint64List(_blockWords);
  final zero = Uint64List(_blockWords);

  for (var pass = 0; pass < iterations; pass++) {
    for (var slice = 0; slice < _syncPoints; slice++) {
      for (var lane = 0; lane < lanes; lane++) {
        // Argon2id: the first half of the first pass uses addresses that do not
        // depend on the data, so the pattern leaks nothing.
        final independent = pass == 0 && slice < 2;
        if (independent) {
          input.fillRange(0, _blockWords, 0);
          input[0] = pass;
          input[1] = lane;
          input[2] = slice;
          input[3] = blocks;
          input[4] = iterations;
          input[5] = argon2TypeId;
        }
        var counter = 0;
        final start = (pass == 0 && slice == 0) ? 2 : 0;
        if (independent && pass == 0 && slice == 0) {
          // The first two blocks of the first slice are already there, so the
          // addresses for them are generated up front.
          counter++;
          _nextAddresses(input, addresses, zero, counter);
        }
        for (var index = start; index < segmentLength; index++) {
          final position = slice * segmentLength + index;
          final previous = position == 0 ? laneLength - 1 : position - 1;
          final previousOffset = (lane * laneLength + previous) * _blockWords;

          int j1;
          int j2;
          if (independent) {
            final at = index % _addressesInBlock;
            if (at == 0 && !(pass == 0 && slice == 0 && index == start)) {
              counter++;
              _nextAddresses(input, addresses, zero, counter);
            }
            j1 = addresses[at] & 0xFFFFFFFF;
            j2 = addresses[at] >>> 32;
          } else {
            j1 = memory[previousOffset] & 0xFFFFFFFF;
            j2 = memory[previousOffset] >>> 32;
          }

          var referenceLane = j2 % lanes;
          if (pass == 0 && slice == 0) referenceLane = lane;

          final sameLane = referenceLane == lane;
          final int referenceArea;
          if (pass == 0) {
            if (slice == 0) {
              referenceArea = index - 1;
            } else if (sameLane) {
              referenceArea = slice * segmentLength + index - 1;
            } else {
              referenceArea = slice * segmentLength + (index == 0 ? -1 : 0);
            }
          } else if (sameLane) {
            referenceArea = laneLength - segmentLength + index - 1;
          } else {
            referenceArea = laneLength - segmentLength + (index == 0 ? -1 : 0);
          }

          final startPosition = (pass == 0 || slice == _syncPoints - 1) ? 0 : (slice + 1) * segmentLength;
          var relative = (j1 * j1) >>> 32;
          relative = referenceArea - 1 - ((referenceArea * relative) >>> 32);
          final referencePosition = (startPosition + relative) % laneLength;
          final referenceOffset = (referenceLane * laneLength + referencePosition) * _blockWords;

          _fillBlock(
            memory,
            previousOffset,
            referenceOffset,
            (lane * laneLength + position) * _blockWords,
            withXor: pass > 0,
          );
        }
      }
    }
  }

  // The tag is the last block of every lane, xor-ed together, then hashed.
  final last = Uint64List(_blockWords);
  for (var lane = 0; lane < lanes; lane++) {
    final offset = (lane * laneLength + laneLength - 1) * _blockWords;
    for (var i = 0; i < _blockWords; i++) {
      last[i] ^= memory[offset + i];
    }
  }
  final tag = await _variableHash(tagLength, _blockBytes(last));
  return Uint8List.fromList(tag.sublist(0, tagLength));
}

Future<Uint8List> _initialHash({
  required List<int> password,
  required List<int> salt,
  required List<int> key,
  required List<int> personalization,
  required int lanes,
  required int tagLength,
  required int memoryKiB,
  required int iterations,
}) async {
  final input = <int>[
    ..._le32(lanes),
    ..._le32(tagLength),
    ..._le32(memoryKiB),
    ..._le32(iterations),
    ..._le32(argon2Version),
    ..._le32(argon2TypeId),
    ..._le32(password.length),
    ...password,
    ..._le32(salt.length),
    ...salt,
    ..._le32(key.length),
    ...key,
    ..._le32(personalization.length),
    ...personalization,
  ];
  final hash = await DartBlake2b(hashLengthInBytes: 64).hash(input);
  return Uint8List.fromList(hash.bytes);
}

/// The variable-length hash H' from RFC 9106 section 3.3.
Future<List<int>> _variableHash(int length, List<int> input) async {
  if (length <= 64) {
    final hash = await DartBlake2b(hashLengthInBytes: length).hash(<int>[..._le32(length), ...input]);
    return hash.bytes;
  }
  final rounds = (length + 31) ~/ 32 - 2;
  final out = <int>[];
  var current = (await DartBlake2b(hashLengthInBytes: 64).hash(<int>[..._le32(length), ...input])).bytes;
  out.addAll(current.sublist(0, 32));
  for (var i = 1; i < rounds; i++) {
    current = (await DartBlake2b(hashLengthInBytes: 64).hash(current)).bytes;
    out.addAll(current.sublist(0, 32));
  }
  final remaining = length - 32 * rounds;
  final tail = await DartBlake2b(hashLengthInBytes: remaining).hash(current);
  out.addAll(tail.bytes);
  return out;
}

/// Fills [addresses] with the next block of pseudo-random addresses.
void _nextAddresses(Uint64List input, Uint64List addresses, Uint64List zero, int counter) {
  input[6] = counter;
  // address = G(zero, input); address = G(zero, address)
  _fillBlockFrom(input, zero, addresses, withXor: false);
  final copy = Uint64List.fromList(addresses);
  _fillBlockFrom(copy, zero, addresses, withXor: false);
}

void _fillBlockFrom(Uint64List previous, Uint64List reference, Uint64List next, {required bool withXor}) {
  final r = Uint64List(_blockWords);
  for (var i = 0; i < _blockWords; i++) {
    r[i] = previous[i] ^ reference[i];
  }
  final q = Uint64List.fromList(r);
  for (var row = 0; row < 8; row++) {
    _permute(q, row * 16, 1);
  }
  for (var column = 0; column < 8; column++) {
    _permuteColumns(q, column);
  }
  for (var i = 0; i < _blockWords; i++) {
    final z = q[i] ^ r[i];
    next[i] = withXor ? next[i] ^ z : z;
  }
}

void _fillBlock(Uint64List memory, int previousOffset, int referenceOffset, int nextOffset, {required bool withXor}) {
  final r = Uint64List(_blockWords);
  for (var i = 0; i < _blockWords; i++) {
    r[i] = memory[previousOffset + i] ^ memory[referenceOffset + i];
  }
  final q = Uint64List.fromList(r);
  for (var row = 0; row < 8; row++) {
    _permute(q, row * 16, 1);
  }
  for (var column = 0; column < 8; column++) {
    _permuteColumns(q, column);
  }
  for (var i = 0; i < _blockWords; i++) {
    final z = q[i] ^ r[i];
    memory[nextOffset + i] = withXor ? memory[nextOffset + i] ^ z : z;
  }
}

/// The 16-word permutation P, on words [offset], [offset+stride], ... 16 of them.
void _permute(Uint64List words, int offset, int stride) {
  final v = Uint64List(16);
  for (var i = 0; i < 16; i++) {
    v[i] = words[offset + i * stride];
  }
  _round(v, 0, 4, 8, 12);
  _round(v, 1, 5, 9, 13);
  _round(v, 2, 6, 10, 14);
  _round(v, 3, 7, 11, 15);
  _round(v, 0, 5, 10, 15);
  _round(v, 1, 6, 11, 12);
  _round(v, 2, 7, 8, 13);
  _round(v, 3, 4, 9, 14);
  for (var i = 0; i < 16; i++) {
    words[offset + i * stride] = v[i];
  }
}

/// The column half of P: words 2c, 2c+1, 2c+16, 2c+17, and so on.
void _permuteColumns(Uint64List words, int column) {
  final v = Uint64List(16);
  for (var i = 0; i < 8; i++) {
    v[2 * i] = words[16 * i + 2 * column];
    v[2 * i + 1] = words[16 * i + 2 * column + 1];
  }
  _round(v, 0, 4, 8, 12);
  _round(v, 1, 5, 9, 13);
  _round(v, 2, 6, 10, 14);
  _round(v, 3, 7, 11, 15);
  _round(v, 0, 5, 10, 15);
  _round(v, 1, 6, 11, 12);
  _round(v, 2, 7, 8, 13);
  _round(v, 3, 4, 9, 14);
  for (var i = 0; i < 8; i++) {
    words[16 * i + 2 * column] = v[2 * i];
    words[16 * i + 2 * column + 1] = v[2 * i + 1];
  }
}

/// The modified G of Argon2: a + b + 2 * low32(a) * low32(b), then xors and
/// rotations. The extra multiplication is what makes the function memory-hard.
void _round(Uint64List v, int a, int b, int c, int d) {
  v[a] = _blamka(v[a], v[b]);
  v[d] = _rotr(v[d] ^ v[a], 32);
  v[c] = _blamka(v[c], v[d]);
  v[b] = _rotr(v[b] ^ v[c], 24);
  v[a] = _blamka(v[a], v[b]);
  v[d] = _rotr(v[d] ^ v[a], 16);
  v[c] = _blamka(v[c], v[d]);
  v[b] = _rotr(v[b] ^ v[c], 63);
}

int _blamka(int x, int y) =>
    (x + y + 2 * ((x & 0xFFFFFFFF) * (y & 0xFFFFFFFF))) & _mask64;

int _rotr(int x, int n) => ((x >>> n) | (x << (64 - n))) & _mask64;

List<int> _le32(int value) => <int>[value & 0xFF, (value >>> 8) & 0xFF, (value >>> 16) & 0xFF, (value >>> 24) & 0xFF];

void _putBlock(Uint64List memory, int offset, List<int> bytes) {
  for (var i = 0; i < _blockWords; i++) {
    var word = 0;
    for (var b = 7; b >= 0; b--) {
      word = (word << 8) | bytes[i * 8 + b];
    }
    memory[offset + i] = word;
  }
}

List<int> _blockBytes(Uint64List words) {
  final out = Uint8List(words.length * 8);
  for (var i = 0; i < words.length; i++) {
    var word = words[i];
    for (var b = 0; b < 8; b++) {
      out[i * 8 + b] = word & 0xFF;
      word = word >>> 8;
    }
  }
  return out;
}
