// S7: the Worker answered `rate_per_minute` in /v1/config and enforced nothing,
// so a client could hammer it as fast as it liked. This drives one identity past
// the number the relay advertises and expects the relay to say no, then checks
// that a different identity is still served, so the limit is per identity and
// not a switch that locks the relay.
//
// Run against a live relay:
//   flutter test test/integration/rate_limit_test.dart \
//     --dart-define=NABD_TEST_RELAY=https://nabd-relay.03pu17.workers.dev
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/net/relay_client.dart';

const String relayUrl = String.fromEnvironment('NABD_TEST_RELAY');

void main() {
  final hasRelay = relayUrl.isNotEmpty;

  test('the relay refuses once the advertised number of requests is passed', () async {
    final keys = await PersonaKeys.derive(generateMasterSeed(), 0);
    final relay = RelayClient(baseUrl: relayUrl);
    await relay.authenticate(keys.signing);
    final limits = await relay.limits();
    // A relay that advertises 0 is saying it does not limit. There is nothing to
    // prove there, and hammering it 480 times would only prove the absence. CI
    // starts the Go relay with the limiter turned off, which is why this is a
    // skip and not a failure.
    if (limits.ratePerMinute == 0) {
      markTestSkipped('this relay advertises no rate limit, so there is none to enforce');
      return;
    }

    // Fired together rather than one at a time: a Worker answers in a few
    // hundred milliseconds, so a sequential run would not pass the limit inside
    // one minute window, and firing together also shows that two requests in
    // flight cannot both slip past the counter.
    final counts = <int, int>{};
    Future<void> one() async {
      try {
        await relay.fetchEnvelopes(limit: 1);
        counts[200] = (counts[200] ?? 0) + 1;
      } on RelayException catch (e) {
        counts[e.statusCode] = (counts[e.statusCode] ?? 0) + 1;
      }
    }

    await Future.wait(<Future<void>>[
      for (var i = 0; i < limits.ratePerMinute * 2; i++) one(),
    ]);

    expect(counts[429] ?? 0, greaterThan(0),
        reason: 'no 429 came back after ${limits.ratePerMinute * 2} requests: ${counts.keys.toList()}');
    expect(counts[200] ?? 0, greaterThan(limits.ratePerMinute ~/ 2),
        reason: 'the relay must still serve a caller under the limit');
    expect(counts.keys.toSet().difference(<int>{200, 429}), isEmpty,
        reason: 'nothing but a clean answer or a refusal: ${counts.keys.toList()}');

    final other = RelayClient(baseUrl: relayUrl);
    await other.authenticate((await PersonaKeys.derive(generateMasterSeed(), 0)).signing);
    final served = await other.fetchEnvelopes(limit: 1);
    expect(served, isEmpty, reason: 'a fresh identity has nothing waiting and must still be served');
  }, skip: hasRelay ? false : 'set NABD_TEST_RELAY to run this against a live relay',
      timeout: const Timeout(Duration(minutes: 6)));
}
