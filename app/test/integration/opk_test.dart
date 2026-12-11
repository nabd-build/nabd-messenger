// The relay hands each one-time prekey to one fetcher and then forgets it.
//
// S8: a bundle used to be served whole, to everyone, for ever. Two people who
// wrote at the same moment shared a prekey, and anybody who fetched the bundle
// could drain the set. This test asks the relay for the same bundle more often
// than it has prekeys and checks that no key comes back twice, and that the
// bundle is still served once the set is empty, because a session can start
// without one.
//
// Run against a live relay:
//   flutter test test/integration/opk_test.dart --dart-define=NABD_TEST_RELAY=http://127.0.0.1:8089
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/sync/session_manager.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

void main() {
  final hasRelay = relayUrl.isNotEmpty;
  setUpAll(() {
    if (hasRelay) sqfliteFfiInit();
  });

  test('no one-time prekey is served twice', () async {
    final db = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    addTearDown(db.close);
    final keys = await PersonaKeys.derive(generateMasterSeed(), 0);
    final relay = RelayClient(baseUrl: relayUrl);
    addTearDown(relay.close);
    await relay.authenticate(keys.signing);
    await SessionManager(db: db, personaIndex: 0, keys: keys).publishBundle(relay);

    final served = <String>[];
    for (var i = 0; i < 13; i++) {
      final bundle = await relay.fetchBundle(keys.identity);
      final opks = (bundle!['opks'] as List).cast<Map<String, dynamic>>();
      expect(opks.length, lessThanOrEqualTo(1), reason: 'fetch $i served ${opks.length} one-time prekeys');
      if (opks.isEmpty) break;
      final pub = opks.first['pub'] as String;
      expect(served, isNot(contains(pub)), reason: 'one-time prekey $pub was served twice');
      served.add(pub);
    }
    expect(served, hasLength(oneTimePreKeysPerBundle), reason: 'every published one-time prekey is handed out once');

    // Drained: the bundle is still served, with no one-time prekey in it.
    final after = await relay.fetchBundle(keys.identity);
    expect(after, isNotNull);
    expect(after!['opks'], isEmpty);
    expect(after['identity_key'], isNotNull);
    expect(after['spk'], isNotNull);
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay');
}
