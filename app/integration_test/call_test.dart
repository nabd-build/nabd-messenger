// A real call on a real device, with the log as the evidence.
//
// Two identities, two real WebRTC peer connections, real audio capture, and the
// signalling crossing the relay the app actually ships with. Both ends live in
// one process because there is only one phone here; everything else is the
// production path, including the sealed ratchets, the relay protocol and the
// call rows written afterwards.
//
// Every stage prints a NABD-CALL line, so the device log is the record of the
// call rather than a screenshot of a ringing screen.
//
// Needs a relay: --dart-define=NABD_RELAY_URL=https://... (defaults to the
// shipped relay).
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nabd/core/call/call_selftest.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a call connects between two identities on the relay', (WidgetTester tester) async {
    const String relay = String.fromEnvironment(
      'NABD_RELAY_URL',
      defaultValue: 'https://nabd-relay.03pu17.workers.dev',
    );

    final report = await CallSelfTest(relayUrl: relay).run();
    for (final String line in report.lines) {
      // The point of this test is the log; print it where the CI job keeps it.
      // ignore: avoid_print
      print(line);
    }
    // ignore: avoid_print
    print('NABD-CALL summary: connected=${report.connected} '
        'elapsed=${report.elapsed.inMilliseconds}ms '
        'bytesSent=${report.bytesSent} bytesReceived=${report.bytesReceived}');

    final failures = report.stages.where((CallStage s) => !s.ok).map((CallStage s) => '${s.label}: ${s.detail}').join('; ');
    final firstFailure = report.stages.where((CallStage s) => !s.ok).map((CallStage s) => s.label).firstOrNull;
    // ignore: avoid_print
    print('NABD-CALL first failing marker: ${firstFailure ?? 'none'}');
    expect(report.connected, isTrue, reason: 'the call never connected');
    expect(failures, isEmpty, reason: failures);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
