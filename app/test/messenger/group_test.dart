// A group of three: one sender key distributed over pairwise sessions, then a
// message sealed once and delivered to both members.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

class _Device {
  _Device(this.db, this.relay, this.messenger, this.keys);

  final NabdDatabase db;
  final RelayClient relay;
  final MessengerService messenger;
  final PersonaKeys keys;
}

Future<_Device> _device() async {
  final db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
  final keys = await PersonaKeys.derive(generateMasterSeed(), 0);
  final relay = RelayClient(baseUrl: relayUrl);
  await relay.authenticate(keys.signing);
  final sessions = SessionManager(db: db, personaIndex: 0, keys: keys);
  final messenger = MessengerService(
    db: db,
    relay: relay,
    sessions: sessions,
    personaIndex: 0,
    selfIdentity: keys.identity,
  );
  await sessions.publishBundle(relay);
  return _Device(db, relay, messenger, keys);
}

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('one group message reaches every member', () async {
    final alice = await _device();
    final bob = await _device();
    final carol = await _device();

    final members = <String>[alice.keys.identity, bob.keys.identity, carol.keys.identity];
    const groupId = 'group-1';
    final chat = Chat(
      id: 'chat-group-1',
      personaIndex: 0,
      kind: 'group',
      groupId: groupId,
      title: 'The three of us',
      createdAt: DateTime.now(),
    );
    await alice.db.upsertChat(chat);
    await alice.db.upsertGroup(<String, Object?>{
      'id': groupId,
      'persona_index': 0,
      'title': 'The three of us',
      'members': '["${members.join('","')}"]',
      'admins': '["${alice.keys.identity}"]',
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });

    // Alice hands her sender key to both members over their pairwise sessions.
    await alice.messenger.distributeSenderKey(chat: chat, members: members);
    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the sender key');
    expect(await carol.messenger.pollOnce(), 1, reason: 'carol receives the sender key');

    final sent = await alice.messenger.sendGroupText(chat: chat, body: 'salam everyone');
    expect(sent.body, 'salam everyone');

    expect(await bob.messenger.pollOnce(), 1);
    expect(await carol.messenger.pollOnce(), 1);

    for (final device in <_Device>[bob, carol]) {
      final chats = await device.db.chats(personaIndex: 0);
      expect(chats, hasLength(1), reason: 'the group message must create one chat on the member');
      final stored = await device.db.messages(chat.id);
      expect(stored, hasLength(1), reason: 'the group message must be stored on the member');
      expect(stored.single.body, 'salam everyone');
      expect(stored.single.outgoing, isFalse);
      expect(chats.single.kind, 'group', reason: 'the chat created by a group message must be a group chat');
      expect(chats.single.groupId, groupId, reason: 'and it must carry the group id');
    }

    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await carol.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
    await carol.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
