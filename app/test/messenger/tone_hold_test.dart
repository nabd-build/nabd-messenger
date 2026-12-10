// The 30-second hold behind Tone Guard: a message that waits in the outbox and
// can be called back before it leaves the phone.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

Future<({NabdDatabase db, MessengerService messenger, PersonaKeys keys})> _device() async {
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
  return (db: db, messenger: messenger, keys: keys);
}

Future<Chat> _pair(
  ({NabdDatabase db, MessengerService messenger, PersonaKeys keys}) alice,
  ({NabdDatabase db, MessengerService messenger, PersonaKeys keys}) bob,
) async {
  final bobAsContact = Contact(
    identity: bob.keys.identity,
    personaIndex: 0,
    name: 'Bob',
    createdAt: DateTime.now(),
  );
  await alice.db.upsertContact(bobAsContact);
  await bob.db.upsertContact(Contact(
    identity: alice.keys.identity,
    personaIndex: 0,
    name: 'Alice',
    createdAt: DateTime.now(),
  ));
  return alice.messenger.ensureDirectChat(bobAsContact);
}

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('a held message does not leave the phone until its time', () async {
    final alice = await _device();
    final bob = await _device();
    final chat = await _pair(alice, bob);

    final message = await alice.messenger.sendText(
      chat: chat,
      body: 'I am still angry about this',
      notBefore: DateTime.now().add(const Duration(milliseconds: 500)),
    );

    // Nothing on the wire yet, even though the message is on the sender's screen.
    expect(await alice.messenger.flushOutbox(), 0, reason: 'not due yet');
    expect(await bob.messenger.pollOnce(), 0, reason: 'bob has nothing');
    expect(await alice.db.outboxCount(), 1, reason: 'it is parked, not lost');
    final mine = await alice.db.message(message.id);
    expect(mine!.status, MessageStatus.pending);

    await Future<void>.delayed(const Duration(milliseconds: 700));

    expect(await alice.messenger.flushOutbox(), 1, reason: 'now it is due');
    expect(await alice.db.outboxCount(), 0);
    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives it late, once');

    final bobChat = (await bob.db.chats(personaIndex: 0)).single;
    final received = (await bob.db.messages(bobChat.id)).single;
    expect(received.body, 'I am still angry about this');
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a cancelled message never leaves the phone at all', () async {
    final alice = await _device();
    final bob = await _device();
    final chat = await _pair(alice, bob);

    final message = await alice.messenger.sendText(
      chat: chat,
      body: 'never mind',
      notBefore: DateTime.now().add(const Duration(seconds: 30)),
    );
    expect(await alice.db.outboxCount(), 1);

    expect(await alice.messenger.cancelPendingSend(message.id), isTrue);

    // Gone from the outbox and from the transcript, and it stays gone.
    expect(await alice.db.outboxCount(), 0);
    expect(await alice.db.message(message.id), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await alice.messenger.flushOutbox(), 0);
    expect(await bob.messenger.pollOnce(), 0, reason: 'bob never sees it');

    // Cancelling twice, or cancelling something already sent, reports false.
    expect(await alice.messenger.cancelPendingSend(message.id), isFalse);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('an ordinary message is not delayed by any of this', () async {
    final alice = await _device();
    final bob = await _device();
    final chat = await _pair(alice, bob);

    await alice.messenger.sendText(chat: chat, body: 'plain');
    expect(await bob.messenger.pollOnce(), 1);
    expect(await alice.db.outboxCount(), 0);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
