// The failure path itself: the startup log, the report text, and the screen a
// person sees when the app cannot start.
//
// The Android half of this (the MediaStore write into Downloads) cannot run in a
// test, so what is pinned here is the Dart half: the log accumulates, a report
// carries the log with it, and the screen offers the save button and says
// honestly when the write did not happen.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/platform/crash_reporter.dart';
import 'package:nabd/core/platform/diagnostics.dart';
import 'package:nabd/core/platform/startup_log.dart';

void main() {
  test('the startup log keeps every line it was given', () {
    StartupLog.line('first line');
    StartupLog.line('second line');
    expect(StartupLog.text, contains('first line'));
    expect(StartupLog.text, contains('second line'));
  });

  test('a report carries the error and the startup log with it', () {
    StartupLog.line('main entered');
    CrashReporter.record('startup', Exception('boom'), StackTrace.current);
    expect(CrashReporter.lastReport, contains('startup'));
    expect(CrashReporter.lastReport, contains('boom'));
    expect(CrashReporter.lastReport, contains('main entered'));
  });

  test('the diagnostics calls are harmless where the platform has no channel', () async {
    expect(await Diagnostics.attachErrors(), isEmpty);
    expect(await Diagnostics.saveToDownloads('nothing to see'), isNull);
  });

  testWidgets('the failure screen shows the report and offers to save it', (tester) async {
    final screen = CrashReporter.screen(Exception('could not open the database'), StackTrace.current);
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();

    expect(find.text('Nabd could not start'), findsOneWidget);
    expect(find.textContaining('could not open the database'), findsWidgets);

    await tester.tap(find.text('Save the log to Downloads'));
    await tester.pumpAndSettle();

    // No Android channel here, so the screen says so instead of pretending.
    expect(find.textContaining('Could not write to Downloads'), findsOneWidget);
  });

  test('a launch marker survives until it is cleared, then reports the unfinished one', () {
    // Clear whatever a previous test left behind.
    StartupLog.clearLaunch();
    expect(StartupLog.markLaunch(), isFalse, reason: 'nothing was left running');
    expect(StartupLog.markLaunch(), isTrue, reason: 'the first marker was never cleared');
    StartupLog.clearLaunch();
    expect(StartupLog.markLaunch(), isFalse, reason: 'cleared, so the next launch is clean');
    StartupLog.clearLaunch();
  });

  test('the recovery actions are harmless where the platform has no channel', () async {
    expect(await Diagnostics.share('nothing'), isFalse);
    expect(await Diagnostics.resetLocalData(), isFalse);
    expect(await Diagnostics.repair(), isFalse);
    expect(await Diagnostics.exitHistory(), isEmpty);
  });

  testWidgets('the recovery screen offers a way out of a crash loop', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      CrashReporter.recovery(
        report: 'The previous launch did not finish.\nAndroid exit history:\nexit at ...: reason=native crash',
        previousLaunchUnfinished: true,
        onRetry: () async => retried = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nabd needs a hand'), findsOneWidget);
    expect(find.textContaining('stopped before the app came up'), findsOneWidget);
    expect(find.textContaining('native crash'), findsWidgets);
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Repair (clear caches)'), findsOneWidget);
    expect(find.text('Delete local data'), findsOneWidget);

    await tester.tap(find.text('Open Nabd anyway'));
    await tester.pumpAndSettle();
    expect(retried, isTrue, reason: 'the normal app is one tap away');
  });

  testWidgets('deleting local data asks first and can be refused', (tester) async {
    await tester.pumpWidget(
      CrashReporter.recovery(report: 'report', previousLaunchUnfinished: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete local data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all local data?'), findsOneWidget);
    expect(find.textContaining('twelve words'), findsOneWidget);

    await tester.tap(find.text('Keep my data'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all local data?'), findsNothing, reason: 'refused, nothing deleted');
  });
}
