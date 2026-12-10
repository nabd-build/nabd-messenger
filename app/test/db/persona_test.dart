// Quiet hours live on the persona row; they must survive a save and be clearable.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('quiet hours round-trip and can be cleared', () async {
    final db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await db.upsertPersona(Persona(
      index: 0,
      name: 'Me',
      createdAt: DateTime.now(),
      active: true,
      quietStart: 22 * 60,
      quietEnd: 7 * 60,
    ));

    final stored = await db.activePersona();
    expect(stored, isNotNull);
    expect(stored!.quietStart, 1320);
    expect(stored.quietEnd, 420);

    await db.upsertPersona(stored.copyWith(clearQuiet: true));
    final cleared = await db.activePersona();
    expect(cleared!.quietStart, isNull);
    expect(cleared.quietEnd, isNull);
    expect(cleared.name, 'Me', reason: 'clearing quiet hours keeps the rest of the persona');

    await db.close();
  });
}
