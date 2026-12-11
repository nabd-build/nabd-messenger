// The conversation list must show the newest message, never the identity code,
// and a capsule must keep its lock in the preview.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<NabdDatabase> _open() => NabdDatabase.openInMemory(factory: databaseFactoryFfi);

Chat _chat(String id, {int persona = 0, String peer = 'peer-1'}) => Chat(
      id: id,
      personaIndex: persona,
      kind: 'direct',
      peerIdentity: peer,
      createdAt: DateTime.now(),
    );

void main() {
  setUpAll(sqfliteFfiInit);

  test('the preview is the newest message of that chat', () async {
    final db = await _open();
    await db.upsertChat(_chat('c1'));
    await db.insertMessage(Message(
      id: 'm1',
      chatId: 'c1',
      senderIdentity: 'peer-1',
      kind: MessageKind.text,
      body: 'older',
      sentAt: DateTime.now().subtract(const Duration(minutes: 5)),
      outgoing: false,
    ));
    await db.insertMessage(Message(
      id: 'm2',
      chatId: 'c1',
      senderIdentity: 'peer-1',
      kind: MessageKind.text,
      body: 'newest',
      sentAt: DateTime.now(),
      outgoing: false,
    ));

    final previews = await db.chatPreviews(personaIndex: 0);
    expect(previews['c1']!.body, 'newest');
    expect(previews['c1']!.outgoing, isFalse);
    expect(previews['c1']!.locked, isFalse);
  });

  test('a capsule that has not opened is marked locked, with its unlock time', () async {
    final db = await _open();
    await db.upsertChat(_chat('c1'));
    final unlock = DateTime.now().add(const Duration(hours: 3));
    await db.insertMessage(Message(
      id: 'm1',
      chatId: 'c1',
      senderIdentity: 'peer-1',
      kind: MessageKind.text,
      body: 'the hidden text',
      sentAt: DateTime.now(),
      outgoing: false,
    ));
    await db.insertCapsule(<String, Object?>{
      'id': 'cap-1',
      'chat_id': 'c1',
      'message_id': 'm1',
      'mode': 'time',
      'unlock_at': unlock.millisecondsSinceEpoch,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });

    final preview = (await db.chatPreviews(personaIndex: 0))['c1']!;
    expect(preview.locked, isTrue);
    expect(preview.capsuleMode, 'time');
    expect(preview.capsuleUnlockAt!.difference(unlock).inSeconds.abs(), lessThanOrEqualTo(1));
  });

  test('another persona\'s chats never appear', () async {
    final db = await _open();
    await db.upsertChat(_chat('mine', persona: 0));
    await db.upsertChat(_chat('theirs', persona: 1, peer: 'peer-2'));
    for (final id in <String>['mine', 'theirs']) {
      await db.insertMessage(Message(
        id: 'm-$id',
        chatId: id,
        senderIdentity: 'peer',
        kind: MessageKind.text,
        body: 'hello $id',
        sentAt: DateTime.now(),
        outgoing: false,
      ));
    }
    final previews = await db.chatPreviews(personaIndex: 0);
    expect(previews.keys, <String>['mine']);
  });
}
