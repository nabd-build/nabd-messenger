// The messenger engine itself, not just the crypto under it: a message typed
// into a chat goes through the outbox, over a real relay, and lands in the
// other device's database as a message the UI would draw.
//
// Run with a live relay:
//   flutter test test/messenger --dart-define=NABD_TEST_RELAY=http://127.0.0.1:8089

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

  test('a message typed into a chat arrives on the other device', () async {
    final alice = await _device();
    final bob = await _device();

    // Bob is the contact: his bundle is published by _device.
    final contact = Contact(
      identity: bob.keys.identity,
      personaIndex: 0,
      name: 'Bob',
      createdAt: DateTime.now(),
    );
    final chat = await alice.messenger.ensureDirectChat(contact);
    expect(chat.peerIdentity, bob.keys.identity);

    final events = <MessengerEvent>[];
    final sub = bob.messenger.events.listen(events.add);
    final aliceErrors = <String>[];
    final aliceSub = alice.messenger.events.listen((e) {
      if (e is MessengerError) aliceErrors.add(e.message);
    });

    final sent = await alice.messenger.sendText(chat: chat, body: 'salam from alice');
    expect(sent.body, 'salam from alice');
    expect(sent.outgoing, isTrue);

    // sendText queues and then flushes the outbox itself, so a second flush
    // finds nothing due. Calling it proves that, and that a second pass does
    // not send the message twice.
    final flushedAgain = await alice.messenger.flushOutbox();
    expect(flushedAgain, 0, reason: 'the message is already out; a second flush must find an empty outbox');

    final polled = await bob.messenger.pollOnce();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final bobErrors = events.whereType<MessengerError>().map((e) => e.message).toList();
    expect(polled, greaterThan(0),
        reason: 'bob should have routed one envelope; alice errors: $aliceErrors; bob errors: $bobErrors');

    await Future<void>.delayed(const Duration(milliseconds: 300));

    final received = events.whereType<MessageEvent>().toList();
    expect(received, isNotEmpty, reason: 'bob should emit a MessageEvent for the incoming text');
    final incoming = received.first.message;
    expect(incoming.body, 'salam from alice');
    expect(incoming.outgoing, isFalse);
    expect(incoming.chatId, chat.id, reason: 'both devices must agree on the chat id');
    expect(events.whereType<ChatEvent>(), isNotEmpty,
        reason: 'a chat created by an incoming message must tell the list to redraw');
    final bobChats = await bob.db.chats(personaIndex: 0);
    expect(bobChats, hasLength(1), reason: 'bob should hold exactly one chat');
    final aliceChats = await alice.db.chats(personaIndex: 0);
    expect(aliceChats, hasLength(1), reason: 'alice should hold exactly one chat');
    expect(aliceChats.single.id, bobChats.single.id);

    // Forwarding: a copy of that same message goes back the other way, over the
    // same chat, and arrives as a second message on bob's side.
    final forwarded = await alice.messenger.forwardMessage(target: chat, source: sent);
    expect(forwarded.body, sent.body);
    expect(forwarded.id, isNot(sent.id), reason: 'a forward is a new message, not the old one');

    final polledAgain = await bob.messenger.pollOnce();
    expect(polledAgain, 1, reason: 'bob should receive the forwarded copy');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final forwardedEvents = events.whereType<MessageEvent>().where((e) => e.message.id == forwarded.id);
    expect(forwardedEvents, isNotEmpty, reason: 'the forwarded copy must arrive as its own message');
    expect(forwardedEvents.first.message.body, 'salam from alice');

    await sub.cancel();
    await aliceSub.cancel();
    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
