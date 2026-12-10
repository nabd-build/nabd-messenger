// Search and Memory Lane, on a real database.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('search finds a message by a word in it, and only that persona', () async {
    final db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await db.upsertChat(Chat(id: 'c1', personaIndex: 0, kind: 'direct', title: 'Bob', createdAt: DateTime.now()));
    await db.upsertChat(Chat(id: 'c2', personaIndex: 1, kind: 'direct', title: 'Other', createdAt: DateTime.now()));

    Future<void> add(String id, String chatId, String body) => db.insertMessage(Message(
          id: id,
          chatId: chatId,
          senderIdentity: 'x',
          kind: MessageKind.text,
          body: body,
          sentAt: DateTime.now(),
          outgoing: false,
        ));

    await add('m1', 'c1', 'the relay was slow today');
    await add('m2', 'c1', 'nothing to see');
    await add('m3', 'c2', 'a relay in another persona');

    final hits = await db.search('relay', personaIndex: 0);
    expect(hits.map((m) => m.id), <String>['m1'],
        reason: 'only the matching message of this persona comes back');

    final prefix = await db.search('slo', personaIndex: 0);
    expect(prefix.map((m) => m.id), <String>['m1'], reason: 'a prefix of a word matches');

    expect(await db.search('   ', personaIndex: 0), isEmpty);
    expect(await db.search('nothing', personaIndex: 0), hasLength(1));

    await db.close();
  });

  test('Memory Lane returns the same day in an earlier year only', () async {
    final db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    await db.upsertChat(Chat(id: 'c1', personaIndex: 0, kind: 'direct', title: 'Bob', createdAt: DateTime.now()));

    Future<void> add(String id, DateTime when, String body) => db.insertMessage(Message(
          id: id,
          chatId: 'c1',
          senderIdentity: 'x',
          kind: MessageKind.text,
          body: body,
          sentAt: when,
          outgoing: false,
        ));

    final now = DateTime.now();
    await add('old', DateTime(now.year - 2, now.month, now.day, 12), 'two years ago today');
    await add('yesterday', now.subtract(const Duration(days: 1)), 'yesterday');
    await add('today', now, 'today');

    final lane = await db.onThisDay(now, personaIndex: 0);
    expect(lane.map((m) => m.id), <String>['old'],
        reason: 'only the same calendar day, strictly before today');

    await db.close();
  });
}
