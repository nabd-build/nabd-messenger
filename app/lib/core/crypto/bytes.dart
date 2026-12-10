// Small, dependency-free byte helpers used across the crypto layer.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

final Random _rng = Random.secure();

/// Cryptographically secure random bytes.
Uint8List randomBytes(int length) {
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = _rng.nextInt(256);
  }
  return out;
}

/// Base64url without padding, the encoding used on the wire everywhere.
String b64u(List<int> bytes) =>
    _stripPadding(base64UrlEncode(bytes));

/// Decodes base64url that may or may not carry padding.
Uint8List b64uDecode(String value) => base64Url.decode(_pad(value));

/// Base64url has no padding on the wire, and a 64-byte signature carries two
/// padding characters, so every trailing '=' has to go (a real bug caught by the
/// end-to-end test against the Go relay).
String _stripPadding(String s) => s.replaceAll('=', '');

String _pad(String s) {
  final rem = s.length % 4;
  if (rem == 0) return s;
  return s + '=' * (4 - rem);
}

/// Lowercase hex.
String hex(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

/// Parses lowercase or uppercase hex.
Uint8List unhex(String s) {
  if (s.length.isOdd) throw const FormatException('hex string has odd length');
  final out = Uint8List(s.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

/// Constant-time comparison, so a wrong MAC cannot be found byte by byte.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// A random 128-bit identifier, url-safe. Used for chats and messages.
String newNabdId() => b64u(randomBytes(16));

/// UTF-8 bytes of a string.
Uint8List utf8Bytes(String value) => Uint8List.fromList(utf8.encode(value));

/// Concatenates byte lists.
Uint8List concatBytes(List<List<int>> parts) {
  final total = parts.fold<int>(0, (sum, p) => sum + p.length);
  final out = Uint8List(total);
  var offset = 0;
  for (final p in parts) {
    out.setRange(offset, offset + p.length, p);
    offset += p.length;
  }
  return out;
}

/// A 4-byte big-endian integer, used in ratchet headers.
Uint8List uint32(int value) {
  final b = ByteData(4)..setUint32(0, value, Endian.big);
  return b.buffer.asUint8List();
}

/// Best-effort wipe of a key buffer. Dart cannot guarantee it (the GC may have
/// copied the bytes), which is documented in docs/THREAT_MODEL.md.
void wipe(Uint8List? bytes) {
  if (bytes == null) return;
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = 0;
  }
}
