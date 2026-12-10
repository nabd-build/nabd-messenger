// The duress PIN and the decoy space: which space a PIN opens, and what a PIN
// has to be before it can count as a duress PIN.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/safety/duress.dart';

void main() {
  const String salt = 'c2FsdA';
  final String realHash = pinHash('1234', salt);

  test('the real PIN opens the real space', () {
    expect(spaceForPin(pin: '1234', saltB64: salt, realHash: realHash), UnlockSpace.real);
    expect(pinHash('1234', salt), realHash);
  });

  test('a wrong PIN does not match the real hash', () {
    expect(pinHash('9999', salt), isNot(realHash));
    // The space helper never grants access on its own: the caller still compares
    // the hash, and a wrong PIN opens nothing.
    expect(spaceForPin(pin: '9999', saltB64: salt, realHash: realHash), UnlockSpace.real);
  });

  test('the duress PIN opens the decoy space', () {
    final String duress = pinHash('0000', salt);
    expect(
      spaceForPin(pin: '0000', saltB64: salt, realHash: realHash, duressHash: duress),
      UnlockSpace.decoy,
    );
    expect(
      spaceForPin(pin: '1234', saltB64: salt, realHash: realHash, duressHash: duress),
      UnlockSpace.real,
      reason: 'the real PIN still opens the real space when a duress PIN exists',
    );
  });

  test('with no duress PIN set, nothing can open the decoy space', () {
    expect(
      spaceForPin(pin: '0000', saltB64: salt, realHash: realHash, duressHash: null),
      UnlockSpace.real,
    );
    expect(
      spaceForPin(pin: '0000', saltB64: salt, realHash: realHash, duressHash: ''),
      UnlockSpace.real,
    );
  });

  test('the same PIN hashes differently under a different salt', () {
    expect(pinHash('1234', 'b3RoZXI'), isNot(realHash));
  });

  test('a duress PIN must be long enough and must not be the real PIN', () {
    expect(duressPinAcceptable(candidate: '12', realPin: '1234', saltB64: salt), isFalse);
    expect(
      duressPinAcceptable(candidate: '1234', realPin: '1234', saltB64: salt),
      isFalse,
      reason: 'a duress PIN equal to the real PIN would make the decoy unreachable',
    );
    expect(duressPinAcceptable(candidate: '5555', realPin: '1234', saltB64: salt), isTrue);
  });

  test('the decoy persona index sits above every persona in use', () {
    expect(decoyPersonaIndex(const <int>[]), 100);
    expect(decoyPersonaIndex(const <int>[0]), 1);
    expect(decoyPersonaIndex(const <int>[0, 3, 7]), 8);
  });
}
