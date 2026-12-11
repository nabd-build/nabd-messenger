// Safety check-ins: "I will confirm by this time, and if I do not, send this
// note to these people."
//
// Everything stays on the device until the deadline passes. The release goes out
// on the normal end-to-end encrypted path, so the relay learns nothing it would
// not learn from a normal message, and there is no server-side scheduler that
// knows someone is being watched.
import 'dart:convert';

import '../crypto/bytes.dart';
import '../db/database.dart';
import '../l10n/strings.dart';
import '../sync/messenger.dart';

/// One check-in, typed out of the `checkins` row.
class Checkin {
  const Checkin({
    required this.id,
    required this.deadline,
    required this.contacts,
    required this.note,
    this.location,
  });

  final String id;
  final DateTime deadline;
  final List<String> contacts;
  final String note;
  final String? location;

  /// True once the deadline is behind us. The release itself is driven by
  /// [CheckinService.releaseDue], not by this getter.
  bool get overdue => DateTime.now().isAfter(deadline);

  static Checkin fromRow(Map<String, Object?> row) => Checkin(
        id: row['id'] as String,
        deadline: DateTime.fromMillisecondsSinceEpoch(row['deadline_at'] as int),
        contacts: decodeIdentities(row['contacts'] as String?),
        note: (row['note'] as String? ?? ''),
        location: row['location'] as String?,
      );
}

/// Reads the JSON list of contact identities stored on a check-in.
List<String> decodeIdentities(String? raw) {
  if (raw == null || raw.isEmpty) return const <String>[];
  try {
    return (jsonDecode(raw) as List<dynamic>).cast<String>();
  } on FormatException {
    return const <String>[];
  }
}

/// `dd/MM HH:mm`, which reads the same in every language the app ships.
String formatCheckinTime(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(at.day)}/${two(at.month)} ${two(at.hour)}:${two(at.minute)}';
}

/// Creates, confirms and releases the check-ins of one persona.
class CheckinService {
  CheckinService({
    required this.db,
    required this.messenger,
    required this.personaIndex,
    required this.personaName,
    required this.l10n,
  });

  final NabdDatabase db;
  final MessengerService messenger;
  final int personaIndex;
  final String personaName;
  final L10n l10n;

  /// Starts a check-in. Nothing leaves the device until [releaseDue] runs after
  /// [deadline].
  Future<String> create({
    required DateTime deadline,
    required List<String> contacts,
    String note = '',
    String? location,
  }) async {
    final id = newNabdId();
    await db.insertCheckin(<String, Object?>{
      'persona_index': personaIndex,
      'id': id,
      'deadline_at': deadline.millisecondsSinceEpoch,
      'contacts': jsonEncode(contacts),
      'note': note.trim(),
      'location': location,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  /// Every check-in still waiting for an answer, soonest deadline first.
  Future<List<Checkin>> active() async {
    final rows = await db.activeCheckins(personaIndex);
    return rows.map(Checkin.fromRow).toList();
  }

  /// The user is safe. A confirmed check-in never releases, even when late.
  Future<bool> confirm(String id) async {
    final row = await db.checkin(personaIndex, id);
    if (row == null) return false;
    if (row['confirmed_at'] != null || row['released_at'] != null) return false;
    await db.confirmCheckin(id);
    return true;
  }

  /// Sends every check-in whose deadline has passed, and returns how many were
  /// released. Safe to call on a timer: a released check-in is never sent twice.
  Future<int> releaseDue({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final due = await db.dueCheckins(personaIndex, at);
    var released = 0;
    for (final row in due) {
      final note = (row['note'] as String? ?? '').trim();
      final deadline = DateTime.fromMillisecondsSinceEpoch(row['deadline_at'] as int);
      final body = releaseBody(
        note: note,
        deadline: deadline,
        personaName: personaName,
        l10n: l10n,
      );
      for (final identity in decodeIdentities(row['contacts'] as String?)) {
        final contact = await db.contact(identity, personaIndex);
        if (contact == null) continue;
        final chat = await messenger.ensureDirectChat(contact);
        await messenger.sendText(chat: chat, body: body);
      }
      await db.markCheckinReleased(row['id'] as String);
      released++;
    }
    return released;
  }
}

/// What the contacts read: the note the user wrote, then one line saying why it
/// arrived on its own.
String releaseBody({
  required String note,
  required DateTime deadline,
  required String personaName,
  required L10n l10n,
}) {
  final line = l10n.checkinRelease(personaName, formatCheckinTime(deadline));
  final trimmed = note.trim();
  return trimmed.isEmpty ? line : '$trimmed\n\n$line';
}
