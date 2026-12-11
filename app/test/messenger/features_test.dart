// The 1:1 features that were built but never exercised: replies, reactions,
// edits, deletes, typing, read receipts and disappearing messages. Each one is
// driven through two real MessengerService instances over a real relay.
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

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 150));

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('reply, react, edit, delete, typing, receipt and expiry all work', () async {
    final alice = await _device();
    final bob = await _device();

    final chat = await alice.messenger.ensureDirectChat(
      Contact(identity: bob.keys.identity, personaIndex: 0, name: 'Bob', createdAt: DateTime.now()),
    );

    // --- a plain message, which everything else hangs off
    final sent = await alice.messenger.sendText(chat: chat, body: 'first');
    expect(await bob.messenger.pollOnce(), 1);
    await _settle();
    final bobChat = (await bob.db.chats(personaIndex: 0)).single;
    final received = (await bob.db.messages(bobChat.id)).single;
    expect(received.body, 'first');

    // --- reply
    final reply = await bob.messenger.sendText(chat: bobChat, body: 'a reply', replyTo: received.id);
    expect(await alice.messenger.pollOnce(), 1);
    await _settle();
    final replyOnAlice = await alice.db.message(reply.id);
    expect(replyOnAlice, isNotNull);
    expect(replyOnAlice!.replyTo, sent.id, reason: 'the reply must point at the message it answers');

    // --- reaction, sent by bob about alice's message
    await bob.messenger.sendReaction(chat: bobChat, message: received, emoji: '❤️');
    expect(await alice.messenger.pollOnce(), 1);
    await _settle();
    final reacted = await alice.db.message(sent.id);
    expect(reacted!.reactions['❤️'], contains(bob.keys.identity));

    // --- typing indicator, which is never stored
    final typing = <TypingEvent>[];
    final typingSub = bob.messenger.events.where((e) => e is TypingEvent).cast<TypingEvent>().listen(typing.add);
    await alice.messenger.sendTyping(chat, true);
    expect(await bob.messenger.pollOnce(), 1);
    await _settle();
    await typingSub.cancel();
    expect(typing, isNotEmpty, reason: 'a typing signal must reach the other device');
    expect(typing.first.typing, isTrue);
    expect(typing.first.chatId, chat.id);

    // --- read receipt
    await bob.messenger.markRead(bobChat);
    expect(await alice.messenger.pollOnce(), 1);
    await _settle();
    // The receipt is about the message Alice sent, which is the only kind of
    // message a receipt can be about.
    final read = await alice.db.message(sent.id);
    expect(read!.status, MessageStatus.read);

    // --- edit
    await alice.messenger.editMessage(chat: chat, message: sent, body: 'first, corrected');
    expect(await bob.messenger.pollOnce(), 1);
    await _settle();
    final editedOnBob = await bob.db.message(sent.id);
    expect(editedOnBob!.body, 'first, corrected');

    // --- delete for everyone
    await alice.messenger.deleteMessage(chat: chat, message: sent);
    expect(await bob.messenger.pollOnce(), 1);
    await _settle();
    final deletedOnBob = await bob.db.message(sent.id);
    expect(deletedOnBob!.deleted, isTrue);
    expect(deletedOnBob.body, isEmpty);

    // --- disappearing messages: an expired message is purged, and only it
    final expiring = await alice.messenger.sendText(chat: chat, body: 'this one goes');
    await bob.messenger.pollOnce();
    await alice.db.updateMessage(expiring.id, <String, Object?>{
      'expires_at': DateTime.now().subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
    });
    expect(await alice.db.expiredMessages(DateTime.now()), hasLength(1));
    await alice.db.purgeExpiredMessages(DateTime.now());
    expect(await alice.db.message(expiring.id), isNull, reason: 'the expired message must be gone');
    expect(await alice.db.message(reply.id), isNotNull, reason: 'and nothing else may be touched');

    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
