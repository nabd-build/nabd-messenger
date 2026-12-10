// A capsule: a message that stays hidden until its unlock time, on both the
// sender's device and the receiver's.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/platform/location.dart';
import 'package:nabd/core/safety/capsule_lock.dart';
import 'package:nabd/core/safety/place.dart';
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

  test('a capsule reaches the other device locked and opens at its time', () async {
    final alice = await _device();
    final bob = await _device();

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

    final chat = await alice.messenger.ensureDirectChat(bobAsContact);
    final unlockAt = DateTime.now().add(const Duration(hours: 2));
    final sent = await alice.messenger.sendCapsule(chat: chat, body: 'read this tomorrow', unlockAt: unlockAt);

    // The sender keeps its own capsule row, so it is locked on this side too.
    final aliceCapsules = await alice.db.capsulesForChat(chat.id);
    expect(aliceCapsules, hasLength(1));
    expect(capsuleLocked(aliceCapsules.single), isTrue);

    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the capsule');

    final bobChats = await bob.db.chats(personaIndex: 0);
    final bobChat = bobChats.single;
    final bobCapsules = await bob.db.capsulesForChat(bobChat.id);
    expect(bobCapsules, hasLength(1));
    final capsule = bobCapsules.single;
    expect(capsule['message_id'], sent.id);
    expect(capsule['mode'], 'time');

    // Locked now, open later. The label counts down instead of showing text.
    final now = DateTime.now();
    expect(capsuleLocked(capsule, now: now), isTrue);
    expect(capsuleLockLabel(capsule, const L10n('en'), now: now), startsWith('Unlocks in'));
    expect(capsuleLocked(capsule, now: unlockAt.add(const Duration(seconds: 1))), isFalse);
    expect(formatRemaining(const Duration(hours: 2, minutes: 5)), '2h 5m');
    expect(formatRemaining(const Duration(days: 3, hours: 4)), '3d 4h');

    // A place-locked capsule has no time yet and stays closed.
    expect(capsuleLocked(<String, Object?>{'unlock_at': null}), isTrue);
    expect(capsuleLockLabel(<String, Object?>{'unlock_at': null}, const L10n('en')), 'Locked');
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a place capsule carries its circle to the other device', () async {
    final alice = await _device();
    final bob = await _device();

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

    const cafe = Place(lat: 35.7595, lon: -5.834, radiusMeters: 200, label: 'Cafe');
    final chat = await alice.messenger.ensureDirectChat(bobAsContact);
    final sent = await alice.messenger.sendCapsule(
      chat: chat,
      body: 'when you get there',
      mode: 'place',
      place: cafe,
    );

    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the place capsule');

    final bobChat = (await bob.db.chats(personaIndex: 0)).single;
    final capsule = (await bob.db.capsulesForChat(bobChat.id)).single;
    expect(capsule['message_id'], sent.id);
    expect(capsule['mode'], 'place');
    expect(capsule['unlock_at'], isNull, reason: 'a place capsule has no time');
    expect(capsule['place_label'], 'Cafe');
    expect(capsule['place_radius'], 200);

    // The circle survived the wire trip and decides the lock on this device.
    final place = Place.fromCapsule(capsule);
    expect(place, isNotNull);
    expect(place!.lat, closeTo(cafe.lat, 1e-9));
    expect(place.lon, closeTo(cafe.lon, 1e-9));
    expect(capsuleLocked(capsule, fix: const Fix(lat: 35.7595, lon: -5.834, accuracyMeters: 8)), isFalse);
    expect(capsuleLocked(capsule, fix: const Fix(lat: 35.9, lon: -5.834, accuracyMeters: 8)), isTrue);
    expect(capsuleLocked(capsule), isTrue, reason: 'no fix means closed');
    expect(capsuleLockLabel(capsule, const L10n('en')), 'Locked · Cafe');

    // The sender keeps the same circle on its own copy.
    final aliceCapsule = (await alice.db.capsulesForChat(chat.id)).single;
    expect(aliceCapsule['mode'], 'place');
    expect(Place.fromCapsule(aliceCapsule)!.label, 'Cafe');
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a capsule cannot be sent into a group yet', () async {
    final alice = await _device();
    final bob = await _device();

    await alice.db.upsertContact(Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    ));
    final group = Chat(
      id: 'group-1',
      personaIndex: 0,
      kind: 'group',
      groupId: 'group-1',
      title: 'Friends',
      createdAt: DateTime.now(),
    );
    await alice.db.upsertChat(group);

    expect(
      () => alice.messenger.sendCapsule(chat: group, body: 'hi', unlockAt: DateTime.now()),
      throwsA(isA<StateError>()),
    );
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
