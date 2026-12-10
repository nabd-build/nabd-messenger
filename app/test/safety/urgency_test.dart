// The urgency ladder and quiet hours.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/safety/urgency.dart';

void main() {
  // 22:00 to 07:00, the usual night window.
  const nightStart = 22 * 60;
  const nightEnd = 7 * 60;

  DateTime at(int hour, int minute) => DateTime(2026, 12, 10, hour, minute);

  test('quiet hours wrap past midnight', () {
    expect(inQuietHours(at(23, 30), nightStart, nightEnd), isTrue);
    expect(inQuietHours(at(3, 0), nightStart, nightEnd), isTrue);
    expect(inQuietHours(at(6, 59), nightStart, nightEnd), isTrue);
    expect(inQuietHours(at(7, 0), nightStart, nightEnd), isFalse);
    expect(inQuietHours(at(12, 0), nightStart, nightEnd), isFalse);
    expect(inQuietHours(at(21, 59), nightStart, nightEnd), isFalse);
    expect(inQuietHours(at(22, 0), nightStart, nightEnd), isTrue);
  });

  test('no window means no quiet hours', () {
    expect(inQuietHours(at(3, 0), null, null), isFalse);
    expect(inQuietHours(at(3, 0), 60, 60), isFalse);
  });

  test('an ordinary message waits, an urgent one breaks through', () {
    bool notify(Urgency urgency, {bool emergency = false}) => shouldNotify(
          urgency: urgency,
          fromEmergencyContact: emergency,
          quietStart: nightStart,
          quietEnd: nightEnd,
          now: at(2, 0),
        );

    expect(notify(Urgency.normal), isFalse);
    expect(notify(Urgency.important), isFalse, reason: 'important alone does not break through');
    expect(notify(Urgency.important, emergency: true), isTrue);
    expect(notify(Urgency.urgent), isTrue);
    expect(notify(Urgency.urgent, emergency: true), isTrue);
  });

  test('outside quiet hours everything notifies', () {
    for (final urgency in Urgency.values) {
      expect(
        shouldNotify(
          urgency: urgency,
          fromEmergencyContact: false,
          quietStart: nightStart,
          quietEnd: nightEnd,
          now: at(14, 30),
        ),
        isTrue,
      );
    }
  });

  test('only an unseen urgent message escalates', () {
    final sent = at(9, 0);
    expect(shouldEscalate(urgency: Urgency.urgent, sentAt: sent, seen: false, now: at(9, 4)), isFalse);
    expect(shouldEscalate(urgency: Urgency.urgent, sentAt: sent, seen: false, now: at(9, 5)), isTrue);
    expect(shouldEscalate(urgency: Urgency.urgent, sentAt: sent, seen: true, now: at(9, 30)), isFalse);
    expect(shouldEscalate(urgency: Urgency.important, sentAt: sent, seen: false, now: at(9, 30)), isFalse);
  });

  test('quiet-hour bounds read as clock times', () {
    expect(formatMinuteOfDay(nightStart), '22:00');
    expect(formatMinuteOfDay(nightEnd), '07:00');
    expect(formatMinuteOfDay(0), '00:00');
  });
}
