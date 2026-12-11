// The wait after wrong PINs: five free tries, then thirty seconds doubling to
// fifteen minutes. A guessed PIN has to cost the guesser time.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/safety/duress.dart';

void main() {
  test('five wrong PINs cost nothing', () {
    for (int failures = 0; failures <= pinFreeAttempts; failures++) {
      expect(pinWaitForFailures(failures), Duration.zero, reason: 'after $failures wrong PINs');
    }
  });

  test('the wait starts at thirty seconds and doubles', () {
    expect(pinWaitForFailures(pinFreeAttempts + 1), const Duration(seconds: 30));
    expect(pinWaitForFailures(pinFreeAttempts + 2), const Duration(seconds: 60));
    expect(pinWaitForFailures(pinFreeAttempts + 3), const Duration(seconds: 120));
    expect(pinWaitForFailures(pinFreeAttempts + 4), const Duration(seconds: 240));
  });

  test('the wait never passes fifteen minutes, however many tries', () {
    expect(pinWaitForFailures(pinFreeAttempts + 5), const Duration(seconds: 480));
    expect(pinWaitForFailures(pinFreeAttempts + 6), pinLongestWait);
    expect(pinWaitForFailures(1000), pinLongestWait);
    expect(pinWaitForFailures(1 << 20), pinLongestWait);
  });
}
