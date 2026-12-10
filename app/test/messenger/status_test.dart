// A status: posted once, delivered to every contact, and gone after 24 hours.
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

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('a status reaches a contact and expires after a day', () async {
    final alice = await _device();
    final bob = await _device();

    // Bob is in Alice's contacts, which is who a status goes to.
    await alice.db.upsertContact(Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    ));
    // And Alice in Bob's, so Bob would show her status.
    await bob.db.upsertContact(Contact(
      identity: alice.keys.identity,
      personaIndex: 0,
      name: 'Alice',
      createdAt: DateTime.now(),
    ));

    final id = await alice.messenger.postStatus(body: 'on the road');
    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the status');

    final onBob = await bob.db.statuses(0);
    expect(onBob, hasLength(1));
    expect(onBob.single['body'], 'on the road');
    expect(onBob.single['author_identity'], alice.keys.identity);

    // 24 hours later it is gone from both sides.
    final tomorrow = DateTime.now().add(const Duration(hours: 25));
    expect(await bob.db.statuses(0, now: tomorrow), isEmpty);
    await bob.db.purgeExpiredStatuses(tomorrow);
    expect(await bob.db.statuses(0, now: tomorrow), isEmpty);

    // Alice still has her own, until the same purge runs.
    expect(await alice.db.statuses(0), hasLength(1));
    await alice.db.purgeExpiredStatuses(tomorrow);
    expect(await alice.db.statuses(0), isEmpty);
    expect(id, isNotEmpty);

    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
