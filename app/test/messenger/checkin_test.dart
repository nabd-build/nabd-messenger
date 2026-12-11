// A safety check-in: nothing leaves the device until the deadline passes, then
// the note the user wrote reaches the people they picked.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/safety/checkin.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

Future<({NabdDatabase db, MessengerService messenger, PersonaKeys keys, CheckinService checkin})> _device(String name) async {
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
  final checkin = CheckinService(
    db: db,
    messenger: messenger,
    personaIndex: 0,
    personaName: name,
    l10n: const L10n('en'),
  );
  return (db: db, messenger: messenger, keys: keys, checkin: checkin);
}

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('a check-in that nobody confirms sends its note to the chosen contact', () async {
    final alice = await _device('Alice');
    final bob = await _device('Bob');

    await alice.db.upsertContact(Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    ));
    await bob.db.upsertContact(Contact(
      identity: alice.keys.identity,
      personaIndex: 0,
      name: 'Alice',
      createdAt: DateTime.now(),
    ));

    final id = await alice.checkin.create(
      deadline: DateTime.now().subtract(const Duration(minutes: 1)),
      contacts: <String>[bob.keys.identity],
      note: 'walking home from the market',
    );

    // It is still only on Alice's device.
    expect(await bob.messenger.pollOnce(), 0, reason: 'nothing sent before release');

    expect(await alice.checkin.releaseDue(), 1);
    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the released note');

    final chats = await bob.db.chats(personaIndex: 0);
    final messages = await bob.db.messages(chats.single.id);
    expect(messages, hasLength(1));
    expect(messages.single.body, contains('walking home from the market'));
    expect(messages.single.body, contains("Alice's safety check-in was not confirmed"));

    // Releasing again does nothing: a check-in is sent once.
    expect(await alice.checkin.releaseDue(), 0);
    expect(await bob.messenger.pollOnce(), 0);
    expect(await alice.checkin.active(), isEmpty);

    final row = await alice.db.checkin(0, id);
    expect(row?['released_at'], isNotNull);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a confirmed check-in never releases, even after its deadline', () async {
    final alice = await _device('Alice');
    final bob = await _device('Bob');

    await alice.db.upsertContact(Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    ));
    await bob.db.upsertContact(Contact(
      identity: alice.keys.identity,
      personaIndex: 0,
      name: 'Alice',
      createdAt: DateTime.now(),
    ));

    final id = await alice.checkin.create(
      deadline: DateTime.now().subtract(const Duration(minutes: 5)),
      contacts: <String>[bob.keys.identity],
      note: 'home safe',
    );
    expect(await alice.checkin.confirm(id), isTrue);
    expect(await alice.checkin.confirm(id), isFalse, reason: 'confirming twice changes nothing');

    expect(await alice.checkin.releaseDue(), 0);
    expect(await bob.messenger.pollOnce(), 0, reason: 'a confirmed check-in stays silent');
    expect(await alice.checkin.active(), isEmpty);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a check-in with time left is not released early', () async {
    final alice = await _device('Alice');
    final bob = await _device('Bob');

    await alice.db.upsertContact(Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    ));

    final id = await alice.checkin.create(
      deadline: DateTime.now().add(const Duration(hours: 1)),
      contacts: <String>[bob.keys.identity],
      note: 'on the train',
    );

    expect(await alice.checkin.releaseDue(), 0);
    final running = await alice.checkin.active();
    expect(running, hasLength(1));
    expect(running.single.id, id);
    expect(running.single.note, 'on the train');
    expect(running.single.overdue, isFalse);
    expect(running.single.contacts, <String>[bob.keys.identity]);

    // The deadline arrives.
    expect(await alice.checkin.releaseDue(now: DateTime.now().add(const Duration(hours: 2))), 1);
    expect(await bob.messenger.pollOnce(), 1);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('the release line reads the same in Arabic', () {
    final body = releaseBody(
      note: '',
      deadline: DateTime(2026, 12, 10, 18, 5),
      personaName: 'عزالدين',
      l10n: const L10n('ar'),
    );
    expect(body, contains('عزالدين'));
    expect(body, contains('10/12 18:05'));
    expect(body, isNot(contains('{name}')));
    expect(body, isNot(contains('{when}')));
  });
}
