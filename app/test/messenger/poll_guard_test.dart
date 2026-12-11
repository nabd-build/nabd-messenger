// S3 and S5 on the poll loop: a queued message goes out on the poll beat instead
// of waiting for the next thing the user types, and a blocked contact's
// envelope is acknowledged without being read or stored.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/sync/messenger.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeRelay extends RelayClient {
  _FakeRelay() : super(baseUrl: 'http://fake.invalid');

  final List<RelayEnvelope> waiting = <RelayEnvelope>[];
  final List<String> sentTo = <String>[];
  final List<String> sentIds = <String>[];

  @override
  Future<List<RelayEnvelope>> fetchEnvelopes({int limit = 100}) async => List<RelayEnvelope>.of(waiting);

  @override
  Future<void> ackEnvelopes(List<String> ids) async => waiting.removeWhere((e) => ids.contains(e.id));

  @override
  Future<void> sendEnvelope({required String to, required String id, required Uint8List ciphertext, Duration? ttl}) async {
    sentTo.add(to);
    sentIds.add(id);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late PersonaKeys me;
  late NabdDatabase db;
  late _FakeRelay relay;
  late MessengerService messenger;

  setUp(() async {
    me = await PersonaKeys.derive(generateMasterSeed(), 0);
    db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    relay = _FakeRelay();
    messenger = MessengerService(
      db: db,
      relay: relay,
      sessions: SessionManager(db: db, personaIndex: 0, keys: me),
      personaIndex: 0,
      selfIdentity: me.identity,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('a due message in the outbox leaves on a poll, without a new send', () async {
    await db.enqueueOutbox(
      chatId: 'chat-1',
      messageId: 'm-queued',
      peerIdentity: 'peer-identity',
      payload: <String, dynamic>{'wire': b64u(Uint8List.fromList(<int>[1, 2, 3, 4])), 'payload': <String, dynamic>{}},
    );
    expect(await db.outboxCount(), 1);

    await messenger.pollOnce();

    expect(relay.sentIds, contains('m-queued'), reason: 'the poll beat flushes what is due');
    expect(await db.outboxCount(), 0);
  });

  test('a blocked contact is acknowledged and never read', () async {
    const String blocked = 'blocked-peer';
    await db.upsertContact(Contact(
      identity: blocked,
      personaIndex: 0,
      name: 'Blocked',
      blocked: true,
      createdAt: DateTime.now(),
    ));
    relay.waiting.add(RelayEnvelope(
      id: 'env-blocked',
      from: blocked,
      // Not even a valid envelope: the block is checked before anything reads it.
      ciphertext: Uint8List.fromList(<int>[9, 9, 9]),
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    ));

    await messenger.pollOnce();

    expect(relay.waiting, isEmpty, reason: 'the envelope is acknowledged so the relay stops offering it');
    expect(await db.parkedEnvelopes(), isEmpty, reason: 'a blocked message is not even parked');
    expect(await db.outboxCount(), 0);
  });

  test('an unblocked contact is still read', () async {
    const String peer = 'open-peer';
    await db.upsertContact(Contact(
      identity: peer,
      personaIndex: 0,
      name: 'Open',
      blocked: false,
      createdAt: DateTime.now(),
    ));
    relay.waiting.add(RelayEnvelope(
      id: 'env-open',
      from: peer,
      ciphertext: Uint8List.fromList(<int>[9, 9, 9]),
      createdAt: DateTime.now(),
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    ));

    await messenger.pollOnce();

    final parked = await db.parkedEnvelopes();
    expect(parked, hasLength(1), reason: 'the bytes are kept with the reason they could not be read');
    expect(jsonEncode(parked.first['error']), isNotEmpty);
  });
}
