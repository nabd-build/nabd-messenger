// The failure path itself: the startup log, the report text, and the screen a
// person sees when the app cannot start.
//
// The Android half of this (the MediaStore write into Downloads) cannot run in a
// test, so what is pinned here is the Dart half: the log accumulates, a report
// carries the log with it, and the screen offers the save button and says
// honestly when the write did not happen.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
}
