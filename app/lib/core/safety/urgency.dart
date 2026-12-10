// The urgency ladder and quiet hours: which arriving messages are allowed to
// interrupt. Kept as plain functions so the rule is testable without a device,
// and so the notification path and the UI agree on one answer.
import '../models/models.dart';

/// True when [now] falls inside the quiet window, in minutes since midnight.
///
/// A window like 22:00 to 07:00 wraps past midnight; a window with equal ends is
/// no window at all.
bool inQuietHours(DateTime now, int? start, int? end) {
  if (start == null || end == null || start == end) return false;
  final minute = now.hour * 60 + now.minute;
  return start < end ? minute >= start && minute < end : minute >= start || minute < end;
}

/// Whether an arriving message should raise a notification now.
///
/// Outside quiet hours everything notifies. Inside them the ladder decides:
/// an urgent message always breaks through, an important one only when it comes
/// from someone the user marked as an emergency contact, and a normal one waits.
bool shouldNotify({
  required Urgency urgency,
  required bool fromEmergencyContact,
  required int? quietStart,
  required int? quietEnd,
  required DateTime now,
}) {
  if (!inQuietHours(now, quietStart, quietEnd)) return true;
  return switch (urgency) {
    Urgency.urgent => true,
    Urgency.important => fromEmergencyContact,
    Urgency.normal => false,
  };
}

/// How long an unanswered urgent message waits before it is raised again.
const Duration urgentEscalationDelay = Duration(minutes: 5);

/// True when an urgent message has waited long enough to be raised a second
/// time. Nothing else escalates: a normal message that was silenced stays
/// silenced.
bool shouldEscalate({
  required Urgency urgency,
  required DateTime sentAt,
  required bool seen,
  required DateTime now,
}) =>
    urgency == Urgency.urgent && !seen && now.difference(sentAt) >= urgentEscalationDelay;

/// `22:00` for a quiet-hours bound stored as minutes since midnight.
String formatMinuteOfDay(int minute) {
  final hour = (minute ~/ 60) % 24;
  final rest = minute % 60;
  return '${hour.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
}
