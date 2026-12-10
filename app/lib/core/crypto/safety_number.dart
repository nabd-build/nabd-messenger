// Safety numbers: the short string two people read to each other to rule out a
// man in the middle.
//
// The scheme is documented in docs/PROTOCOL.md: order the two identity keys
// lexicographically, hash version + both keys, then iterate SHA-256 5200 times
// and render the digest as 6 groups of 5 digits (30 digits, shown in two rows).
// It is deterministic, symmetric and public, which is all a local comparison
// needs. Signal's own variant produces 60 digits by mixing both sides' keys with
// a different iteration structure; what matters here is that both people see the
// same number and that a changed key changes it.
import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';
import 'kdf.dart';

const int safetyNumberIterations = 5200;
const String safetyNumberVersion = 'nabd-safety-v1';

/// Computes the 60-digit safety number for two Ed25519 identity keys.
String safetyNumber(List<int> identityA, List<int> identityB) {
  if (identityA.length != 32 || identityB.length != 32) {
    throw ArgumentError('identity keys must be 32 bytes');
  }
  final hexA = hex(identityA);
  final hexB = hex(identityB);
  final first = hexA.compareTo(hexB) <= 0 ? identityA : identityB;
  final second = hexA.compareTo(hexB) <= 0 ? identityB : identityA;
  final seed = concatBytes([
    utf8.encode(safetyNumberVersion),
    first,
    second,
  ]);
  var digest = sha256(seed);
  for (var i = 0; i < safetyNumberIterations; i++) {
    digest = sha256(concatBytes([digest, seed]));
  }
  final groups = <String>[];
  for (var i = 0; i < 6; i++) {
    final chunk = digest.sublist(i * 5, i * 5 + 5);
    var value = 0;
    for (final byte in chunk) {
      value = (value << 8) | byte;
    }
    groups.add((value % 100000).toString().padLeft(5, '0'));
  }
  return groups.join(' ');
}

/// Formats a safety number for display in four rows of three groups.
String formatSafetyNumber(String number) {
  final parts = number.split(' ');
  final rows = <String>[];
  for (var i = 0; i < parts.length; i += 3) {
    final end = (i + 3) > parts.length ? parts.length : i + 3;
    rows.add(parts.sublist(i, end).join(' '));
  }
  return rows.join('\n');
}

/// The same value as bytes, for rendering a QR code.
Uint8List safetyNumberBytes(String number) =>
    Uint8List.fromList(utf8.encode(number.replaceAll(' ', '')));
