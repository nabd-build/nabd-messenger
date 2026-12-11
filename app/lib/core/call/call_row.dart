// The row a finished call leaves in the conversation.
//
// A call is stored like a message, with a small JSON body instead of text, so
// the label is built in the reader's own language at display time rather than
// frozen in whatever language the phone had when the call happened.
import 'dart:convert';

import '../l10n/strings.dart';

/// One call, as it is shown in a chat and in the chat list.
class CallRow {
  const CallRow({required this.outgoing, required this.seconds, required this.reason});

  final bool outgoing;
  final int seconds;

  /// One of `hangup`, `missed`, `declined`, `failed`.
  final String reason;

  static CallRow? parse(String body) {
    if (!body.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final direction = decoded['dir'] as String? ?? 'out';
      return CallRow(
        outgoing: direction != 'in',
        seconds: (decoded['secs'] as num?)?.toInt() ?? 0,
        reason: decoded['reason'] as String? ?? 'hangup',
      );
    } on FormatException {
      return null;
    }
  }

  /// The other side never picked up.
  bool get missed => !outgoing && reason == 'missed';

  /// I called and nobody picked up.
  bool get unanswered => outgoing && reason == 'missed';

  bool get failed => reason == 'failed';
  bool get declined => reason == 'declined';

  /// True when the call never carried any audio, which is what makes a row
  /// worth showing in red.
  bool get missedLike => missed || unanswered || failed || declined;

  String label(L10n l10n) {
    if (missed) return l10n.callRowMissed;
    if (unanswered) return l10n.callRowUnanswered;
    if (failed) return l10n.callRowFailed;
    if (declined) return l10n.callRowDeclined;
    return outgoing ? l10n.callRowOutgoing : l10n.callRowIncoming;
  }

  /// `2:14`, or `1:02:14` past an hour.
  String get durationLabel {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final rest = seconds % 60;
    final tail = '$minutes:${rest.toString().padLeft(2, '0')}';
    return hours > 0 ? '$hours:${minutes.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}' : tail;
  }
}
