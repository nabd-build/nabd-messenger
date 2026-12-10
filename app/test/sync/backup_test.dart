// Backup: encrypted with a passphrase, restorable into the same identity, and
// refused for a different one.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/models/models.dart';
import 'package:nabd/core/sync/backup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<NabdDatabase> _db() => NabdDatabase.openInMemory(factory: databaseFactoryFfi);

void main() {
  setUpAll(sqfliteFfiInit);

  test('a backup restores into the same identity and rejects another', () async {
    final seed = generateMasterSeed();
    final source = await _db();
    await source.upsertChat(Chat(id: 'c1', personaIndex: 0, kind: 'direct', title: 'Bob', createdAt: DateTime.now()));
    await source.insertMessage(Message(
      id: 'm1',
      chatId: 'c1',
      senderIdentity: 'bob',
      kind: MessageKind.text,
      body: 'kept for later',
      sentAt: DateTime.now(),
      outgoing: false,
    ));

    final path = '${Directory.systemTemp.path}/nabd-backup-test.nabd';
    final result = await BackupService(db: source, masterSeed: seed)
        .export(path: path, passphrase: 'correct horse battery');
    expect(result.byteSize, greaterThan(0));

    // The file is sealed: the plaintext must not appear in it.
    final raw = await File(path).readAsBytes();
    expect(String.fromCharCodes(raw).contains('kept for later'), isFalse,
        reason: 'a backup must never hold plaintext');

    // Same identity: the history comes back.
    final target = await _db();
    await BackupService(db: target, masterSeed: seed).import(path: path, passphrase: 'correct horse battery');
    final restored = await target.message('m1');
    expect(restored, isNotNull);
    expect(restored!.body, 'kept for later');

    // Different identity: refused, and nothing is imported.
    final other = await _db();
    await expectLater(
      BackupService(db: other, masterSeed: generateMasterSeed()).import(path: path, passphrase: 'correct horse battery'),
      throwsA(isA<StateError>()),
    );
    expect(await other.message('m1'), isNull, reason: 'a refused import must not write anything');

    // Wrong passphrase: refused.
    await expectLater(
      BackupService(db: await _db(), masterSeed: seed).import(path: path, passphrase: 'wrong passphrase'),
      throwsA(anything),
    );

    await source.close();
    await target.close();
    await other.close();
    await File(path).delete();
  });
}
