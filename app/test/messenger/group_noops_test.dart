// S6: a reaction, an edit, a delete for everybody and a typing notice are
// direct-chat only. They used to return quietly in a group while the screen
// showed the control; now they refuse out loud, and the menu does not offer
// them there.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeRelay extends RelayClient {
  _FakeRelay() : super(baseUrl: 'http://fake.invalid');
}

void main() {
  setUpAll(sqfliteFfiInit);

  late NabdDatabase db;
  late MessengerService messenger;
  late Chat group;
  late Message message;

  setUp(() async {
    final me = await PersonaKeys.derive(generateMasterSeed(), 0);
    db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    messenger = MessengerService(
      db: db,
      relay: _FakeRelay(),
      sessions: SessionManager(db: db, personaIndex: 0, keys: me),
      personaIndex: 0,
      selfIdentity: me.identity,
    );
    group = Chat(
      id: 'group-chat',
      personaIndex: 0,
      kind: 'group',
      groupId: 'group-1',
      title: 'Group',
      createdAt: DateTime.now(),
    );
    message = Message(
      id: 'm-1',
      chatId: group.id,
      senderIdentity: me.identity,
      kind: MessageKind.text,
      body: 'hello',
      outgoing: true,
      sentAt: DateTime.now(),
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('a reaction in a group refuses instead of doing nothing', () {
    expect(
      messenger.sendReaction(chat: group, message: message, emoji: 'x'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('an edit in a group refuses instead of doing nothing', () {
    expect(
      messenger.editMessage(chat: group, message: message, body: 'changed'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('a delete in a group refuses instead of doing nothing', () {
    expect(
      messenger.deleteMessage(chat: group, message: message),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('a typing notice in a group refuses instead of doing nothing', () {
    expect(
      messenger.sendTyping(group, true),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
