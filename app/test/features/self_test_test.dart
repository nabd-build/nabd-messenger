// The self test has to be trustworthy offline, because that is where someone
// with one phone and no data will run it.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/features/selftest/self_test.dart';
import 'package:nabd/features/selftest/self_test_screen.dart';

void main() {
  test('the local stages pass and the network stages are skipped, not failed', () async {
    final report = await SelfTestRunner(
      // A port nothing listens on: the relay stage must report skipped, and a
      // phone with no data must not read as a broken app.
      relayUrl: 'http://127.0.0.1:9',
      networkTimeout: const Duration(seconds: 2),
    ).run();

    final byLabel = <String, SelfTestStatus>{
      for (final stage in report.stages) stage.label: stage.status,
    };
    expect(byLabel['Keys'], SelfTestStatus.pass);
    expect(byLabel['Encryption'], SelfTestStatus.pass);
    expect(byLabel['Relay'], SelfTestStatus.skipped);
    expect(report.hasFailure, isFalse);
    expect(report.networkSkipped, isTrue);
    expect(report.allPassed, isFalse, reason: 'a skipped network stage is not a full pass');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('every stage carries a reason', () async {
    final report = await SelfTestRunner(
      relayUrl: 'http://127.0.0.1:9',
      networkTimeout: const Duration(seconds: 2),
    ).run();
    for (final stage in report.stages) {
      expect(stage.detail, isNotEmpty, reason: '${stage.label} had no detail');
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('the screen says it is a test and offers the run', (WidgetTester tester) async {
    const l10n = L10n('en');
    await tester.pumpWidget(const MaterialApp(home: SelfTestScreen(relayUrl: 'http://127.0.0.1:9', l10n: l10n)));

    expect(find.text(l10n.selfTest), findsOneWidget);
    expect(find.text(l10n.selfTestNotPerson), findsOneWidget);
    expect(find.text(l10n.selfTestRun), findsOneWidget);
  });
}
