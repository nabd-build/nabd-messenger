// BIP-39 recovery phrases (published specification, official English word list).
// Only the 12-word / 128-bit form is used: a master seed is exactly 16 bytes of
// entropy, which is what the app shows the user once at onboarding.
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;

import 'bip39_wordlist.dart';

/// Thrown when a phrase cannot be a valid BIP-39 phrase.
class InvalidMnemonicException implements Exception {
  const InvalidMnemonicException(this.message);
  final String message;
  @override
  String toString() => 'InvalidMnemonicException: $message';
}

/// Encodes 16 bytes of entropy into 12 BIP-39 words.
List<String> entropyToMnemonic(Uint8List entropy) {
  if (entropy.length != 16) {
    throw ArgumentError.value(entropy.length, 'entropy', 'expected 16 bytes');
  }
  final checksum = c.sha256.convert(entropy).bytes;
  final bits = <int>[];
  for (final byte in entropy) {
    for (var i = 7; i >= 0; i--) {
      bits.add((byte >> i) & 1);
    }
  }
  // 128 bits of entropy + 4 bits of checksum = 132 bits = 12 x 11.
  for (var i = 0; i < 4; i++) {
    bits.add((checksum[0] >> (7 - i)) & 1);
  }
  final words = <String>[];
  for (var i = 0; i < 12; i++) {
    var index = 0;
    for (var j = 0; j < 11; j++) {
      index = (index << 1) | bits[i * 11 + j];
    }
    words.add(bip39EnglishWords[index]);
  }
  return words;
}

/// Decodes and validates a 12-word phrase back into its 16 bytes of entropy.
Uint8List mnemonicToEntropy(List<String> words) {
  if (words.length != 12) {
    throw const InvalidMnemonicException('a recovery phrase has 12 words');
  }
  final bits = <int>[];
  for (final word in words) {
    final normalized = word.trim().toLowerCase();
    final index = bip39EnglishWords.indexOf(normalized);
    if (index < 0) {
      throw InvalidMnemonicException('"$normalized" is not a BIP-39 word');
    }
    for (var i = 10; i >= 0; i--) {
      bits.add((index >> i) & 1);
    }
  }
  final entropy = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    var byte = 0;
    for (var j = 0; j < 8; j++) {
      byte = (byte << 1) | bits[i * 8 + j];
    }
    entropy[i] = byte;
  }
  final expected = c.sha256.convert(entropy).bytes[0];
  var checksum = 0;
  for (var i = 0; i < 4; i++) {
    checksum = (checksum << 1) | bits[128 + i];
  }
  if (checksum != (expected >> 4)) {
    throw const InvalidMnemonicException('checksum does not match');
  }
  return entropy;
}

/// Formats a phrase for display, four words per line.
String formatMnemonic(List<String> words) {
  final buffer = StringBuffer();
  for (var i = 0; i < words.length; i++) {
    buffer.write(words[i]);
    buffer.write(i % 4 == 3 ? '\n' : '  ');
  }
  return buffer.toString().trimRight();
}

/// Splits pasted text into words, tolerating newlines, commas and extra spaces.
List<String> splitMnemonicInput(String input) => input
    .toLowerCase()
    .replaceAll(RegExp(r'[\s,;]+'), ' ')
    .trim()
    .split(' ')
    .where((w) => w.isNotEmpty)
    .toList();
