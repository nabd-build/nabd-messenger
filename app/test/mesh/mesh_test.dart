// The mesh queue's rules: dedupe, hops, TTL, and what a stranger's JSON may not
// do. The radio is not built, so nothing here needs a device.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/mesh/mesh.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

MeshBundle _bundle({
  String id = 'bundle-1',
  String recipient = 'bob',
  int hops = 0,
  int maxHops = 4,
  Duration ttl = const Duration(hours: 2),
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return MeshBundle(
    id: id,
    recipient: recipient,
    sender: 'alice',
    payload: 'sealed-bytes',
    hops: hops,
    maxHops: maxHops,
    expiresAt: at.add(ttl),
    createdAt: at,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  Future<NabdDatabase> fresh() => NabdDatabase.openInMemory(factory: databaseFactoryFfi);

  test('a bundle is taken in once and only once', () async {
    final db = await fresh();
    final store = MeshStore(db);
    final bundle = _bundle();

    expect(await store.offer(bundle), isTrue);
    expect(await store.offer(bundle), isFalse, reason: 'the same id is the same bundle');
    expect(await store.count(), 1);
  });

  test('only the addressed identity is offered its bundles', () async {
    final db = await fresh();
    final store = MeshStore(db);
    await store.offer(_bundle(id: 'a', recipient: 'bob'));
    await store.offer(_bundle(id: 'b', recipient: 'carol'));

    final forBob = await store.forRecipient('bob');
    expect(forBob, hasLength(1));
    expect(forBob.single.id, 'a');
    expect(await store.forRecipient('dave'), isEmpty);
  });

  test('a bundle past its TTL is neither offered nor carried', () async {
    final db = await fresh();
    final store = MeshStore(db);
    final past = DateTime.now().subtract(const Duration(hours: 1));
    await store.offer(_bundle(id: 'old', ttl: const Duration(minutes: 1), now: past));

    expect(await store.forRecipient('bob'), isEmpty);
    expect(await store.carryable(), isEmpty);
    expect(await store.purgeExpired(), 1);
    expect(await store.count(), 0);
  });

  test('a bundle at its hop limit is not carried further', () async {
    final db = await fresh();
    final store = MeshStore(db);
    await store.offer(_bundle(id: 'tired', hops: 4, maxHops: 4));

    expect(await store.carryable(), isEmpty);
    // It can still be delivered to its recipient if it is for this phone.
    expect(await store.forRecipient('bob'), hasLength(1));
  });

  test('forwarding spends a hop and then drops the bundle', () async {
    final db = await fresh();
    final store = MeshStore(db);
    final bundle = _bundle(hops: 3, maxHops: 4);
    await store.offer(bundle);

    await store.markForwarded(bundle);
    expect(await store.carryable(), isEmpty, reason: 'four hops used, out of hops');
    expect(await store.count(), 0, reason: 'and it is gone rather than stuck');
  });

  test('the row survives a round trip through the database', () async {
    final db = await fresh();
    final store = MeshStore(db);
    final bundle = _bundle(id: 'round-trip', recipient: 'carol', hops: 2, maxHops: 6);
    await store.offer(bundle);

    final back = (await store.forRecipient('carol')).single;
    expect(back.id, 'round-trip');
    expect(back.sender, 'alice');
    expect(back.payload, 'sealed-bytes');
    expect(back.hops, 2);
    expect(back.maxHops, 6);
    expect(back.expiresAt.millisecondsSinceEpoch, bundle.expiresAt.millisecondsSinceEpoch);
  });

  group('a bundle offered by a stranger', () {
    test('is read back exactly when it is well formed', () async {
      final bundle = _bundle(id: 'from-a-peer', hops: 1);
      final back = MeshBundle.fromJson(bundle.toJson());
      expect(back, isNotNull);
      expect(back!.id, 'from-a-peer');
      expect(back.hops, 1);
      expect(back.payload, 'sealed-bytes');
    });

    test('is refused when it is out of hops', () {
      expect(MeshBundle.fromJson(_bundle(hops: 4, maxHops: 4).toJson()), isNull);
    });

    test('is refused when it is already expired', () {
      final stale = _bundle(ttl: const Duration(seconds: -1));
      expect(MeshBundle.fromJson(stale.toJson()), isNull);
    });

    test('is refused when it is not a bundle at all', () {
      expect(MeshBundle.fromJson('not json'), isNull);
      expect(MeshBundle.fromJson('{"id":"x"}'), isNull);
      expect(MeshBundle.fromJson(jsonEncode(<String, Object?>{'id': 5})), isNull);
    });
  });
}
