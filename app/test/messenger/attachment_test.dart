// An attachment: sealed on the sender's device, uploaded as an opaque blob, and
// downloaded and decrypted by the other device.
import 'dart:typed_data';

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

  test('a photo arrives intact and decrypts on the other device', () async {
    final alice = await _device();
    final bob = await _device();

    final chat = await alice.messenger.ensureDirectChat(
      Contact(identity: bob.keys.identity, personaIndex: 0, name: 'Bob', createdAt: DateTime.now()),
    );

    // Not a real image: the point is that the bytes survive sealing, upload,
    // download and opening, byte for byte.
    final bytes = Uint8List.fromList(List<int>.generate(64 * 1024, (i) => i % 256));
    final sent = await alice.messenger.sendAttachment(
      chat: chat,
      kind: MessageKind.image,
      bytes: bytes,
      mimeType: 'image/jpeg',
      fileName: 'photo.jpg',
      caption: 'look',
    );
    expect(sent.media, isNotNull);
    expect(sent.media!['size'], bytes.length);

    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the media message');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final bobChat = (await bob.db.chats(personaIndex: 0)).single;
    final received = (await bob.db.messages(bobChat.id)).single;
    expect(received.kind, MessageKind.image);
    expect(received.body, 'look', reason: 'the caption travels with the photo');
    expect(received.media, isNotNull);

    final opened = await bob.messenger.openAttachment(received.media!);
    expect(opened.length, bytes.length);
    expect(opened, equals(bytes), reason: 'the bytes must be identical after the round trip');

    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');

  test('a voice note carries its length and comes back byte-identical', () async {
    final alice = await _device();
    final bob = await _device();

    final chat = await alice.messenger.ensureDirectChat(
      Contact(identity: bob.keys.identity, personaIndex: 0, name: 'Bob', createdAt: DateTime.now()),
    );

    // Not real audio: the point is that the bytes and the length survive the
    // seal, the upload, the download and the open.
    final bytes = Uint8List.fromList(List<int>.generate(12 * 1024, (i) => (i * 7) % 256));
    final sent = await alice.messenger.sendAttachment(
      chat: chat,
      kind: MessageKind.voice,
      bytes: bytes,
      mimeType: 'audio/mp4',
      fileName: 'voice.m4a',
      durationMs: 4200,
    );
    expect(sent.kind, MessageKind.voice);
    expect(sent.media!['duration_ms'], 4200);

    expect(await bob.messenger.pollOnce(), 1, reason: 'bob receives the voice note');
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final bobChat = (await bob.db.chats(personaIndex: 0)).single;
    final received = (await bob.db.messages(bobChat.id)).single;
    expect(received.kind, MessageKind.voice);
    expect(received.media!['duration_ms'], 4200, reason: 'the length travels so the bubble can show it');
    expect(received.media!['mime'], 'audio/mp4');

    final opened = await bob.messenger.openAttachment(received.media!);
    expect(opened, equals(bytes), reason: 'the audio bytes must be identical after the round trip');

    await alice.messenger.dispose();
    await bob.messenger.dispose();
    await alice.db.close();
    await bob.db.close();
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
