// When a capsule is allowed to open, and what its bubble says while it is shut.
//
// Three modes: a time, a place, or both. The decision is pure so it can be
// tested without a device; the caller supplies the clock and, for a place, the
// fix it managed to get. A place capsule with no fix stays locked, which is the
// safe direction: an unavailable location must never open a capsule.
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../platform/location.dart';
import 'place.dart';

/// True while a capsule's body has to stay hidden.
bool capsuleLocked(Map<String, Object?> capsule, {DateTime? now, Fix? fix}) {
  final mode = capsule['mode'] as String? ?? 'time';
  final place = Place.fromCapsule(capsule);
  final at = capsule['unlock_at'];
  final timeOpen = at is int && !DateTime.fromMillisecondsSinceEpoch(at).isAfter(now ?? DateTime.now());
  final placeOpen = place != null && fix != null && insidePlace(place: place, lat: fix.lat, lon: fix.lon);
  return switch (mode) {
    'place' => !placeOpen,
    'both' => !(timeOpen && placeOpen),
    _ => !timeOpen,
  };
}

/// The label on a locked capsule: a countdown, the place, or both.
String capsuleLockLabel(Map<String, Object?> capsule, L10n l10n, {DateTime? now, Fix? fix}) {
  final mode = capsule['mode'] as String? ?? 'time';
  final place = Place.fromCapsule(capsule);
  final where = (place?.label.isNotEmpty ?? false) ? place!.label : '';
  final at = capsule['unlock_at'];
  if (mode == 'place' || mode == 'both') {
    if (mode == 'both' && at is int) {
      final left = DateTime.fromMillisecondsSinceEpoch(at).difference(now ?? DateTime.now());
      if (!left.isNegative) {
        final countdown = '${l10n.unlocksIn} ${formatRemaining(left)}';
        return where.isEmpty ? countdown : '$countdown · $where';
      }
    }
    return where.isEmpty ? l10n.locked : '${l10n.locked} · $where';
  }
  if (at is! int) return l10n.locked;
  final left = DateTime.fromMillisecondsSinceEpoch(at).difference(now ?? DateTime.now());
  return '${l10n.unlocksIn} ${formatRemaining(left)}';
}

/// "2d 4h", "3h 12m", "1m" for a countdown.
String formatRemaining(Duration left) {
  if (left.inMinutes < 1) return '1m';
  if (left.inDays > 0) return '${left.inDays}d ${left.inHours % 24}h';
  if (left.inHours > 0) return '${left.inHours}h ${left.inMinutes % 60}m';
  return '${left.inMinutes}m';
}

/// One icon per capsule mode, for the bubble and the composer.
IconData capsuleModeIcon(String mode) => switch (mode) {
      'place' => Icons.place_outlined,
      'both' => Icons.where_to_vote_outlined,
      _ => Icons.lock_clock,
    };
