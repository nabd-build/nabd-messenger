// The duress PIN and the decoy space.
//
// Two PINs can exist. The normal one opens the real space. The duress one opens
// a decoy space that looks like a working messenger with its own conversations,
// while the real personas never appear. Entering the duress PIN is designed to
// look exactly like a normal unlock: same screen, same speed, no banner, no
// hint that anything else exists.
//
// This file is the pure part: hashing, which space a PIN opens, and which
// persona index the decoy space uses. The controller owns the storage.
import 'dart:math' as math;

import '../crypto/bytes.dart';
import '../crypto/kdf.dart';

/// Which space a typed PIN opens.
enum UnlockSpace { real, decoy }

/// Salted hash of a PIN. Same derivation the lock already uses, so there is one
/// place to change if that ever moves to Argon2.
String pinHash(String pin, String saltB64) =>
    b64u(deriveLabeled(utf8Bytes('$saltB64:$pin'), 'pin-check', 32));

/// The space [pin] opens.
///
/// The duress PIN is checked first. A device without a duress PIN can only ever
/// return [UnlockSpace.real], so the feature costs nothing when it is unused.
UnlockSpace spaceForPin({
  required String pin,
  required String saltB64,
  required String? realHash,
  String? duressHash,
}) {
  final candidate = pinHash(pin, saltB64);
  if (duressHash != null && duressHash.isNotEmpty && candidate == duressHash) {
    return UnlockSpace.decoy;
  }
  return UnlockSpace.real;
}

/// Whether a candidate duress PIN is acceptable: long enough and not the same
/// as the real one, because a duress PIN that equals the real PIN would make the
/// decoy space unreachable rather than hidden.
bool duressPinAcceptable({
  required String candidate,
  required String realPin,
  required String saltB64,
}) {
  if (candidate.length < 4) return false;
  return pinHash(candidate, saltB64) != pinHash(realPin, saltB64);
}

/// The persona index reserved for the decoy space: one above everything in use,
/// so a decoy persona can never collide with a real one, including personas the
/// user adds later. Stored at setup and reused, never recomputed per unlock.
int decoyPersonaIndex(Iterable<int> usedIndexes) {
  if (usedIndexes.isEmpty) return 100;
  return usedIndexes.reduce(math.max) + 1;
}

/// How many wrong PINs are free before a wait starts, and how the wait grows:
/// thirty seconds, doubling, up to fifteen minutes. Kept next to the PIN rules
/// so the lock screen, the controller and the tests read one number.
const int pinFreeAttempts = 5;
const Duration pinFirstWait = Duration(seconds: 30);
const Duration pinLongestWait = Duration(minutes: 15);

/// The wait earned after [failures] wrong PINs in a row.
Duration pinWaitForFailures(int failures) {
  if (failures <= pinFreeAttempts) return Duration.zero;
  final int step = failures - pinFreeAttempts - 1;
  final int seconds = pinFirstWait.inSeconds * (1 << (step > 5 ? 5 : step));
  return Duration(
    seconds: seconds > pinLongestWait.inSeconds ? pinLongestWait.inSeconds : seconds,
  );
}
