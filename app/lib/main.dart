// Entry point. Everything heavy (keys, database, relay session) is created by
// AppController.bootstrap(), so the first frame is instant.
//
// A launch that cannot get up now has a way out: the marker in the startup log
// says the last launch never finished, Android's own exit history says why the
// last process died, and the recovery screen offers copy, share, save, repair,
// reset, or opening the app anyway. Nothing in that path needs a cable.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform/crash_reporter.dart';
import 'core/platform/diagnostics.dart';
import 'core/platform/screen_security.dart';
import 'core/platform/startup_log.dart';

Future<void> main() async {
  // The first line of the process. If everything after this dies, the startup
  // log still proves the Dart side started, and names the last step reached.
  StartupLog.line('main entered');
  final previousLaunchUnfinished = StartupLog.markLaunch();
  WidgetsFlutterBinding.ensureInitialized();
  StartupLog.line('binding ready');

  // Anything that fails from here on is recorded and shown.
  CrashReporter.install();

  // What the Android side already knows: a plugin that failed to attach, and
  // Android's own account of why earlier processes ended (a native crash, a
  // low-memory kill, a watchdog) which no Dart handler can see.
  final attachErrors = await Diagnostics.attachErrors();
  for (final entry in attachErrors) {
    StartupLog.line('plugin attach error: ${entry.split('\n').first}');
  }
  final exitHistory = await Diagnostics.exitHistory();
  for (final entry in exitHistory) {
    StartupLog.line('exit history: $entry');
  }

  // The last launch died before the app came up: offer the way out first, and
  // keep the normal start one tap away.
  if (previousLaunchUnfinished) {
    final report = <String>[
      'The previous launch did not finish.',
      if (exitHistory.isNotEmpty) ...<String>['', 'Android exit history:', ...exitHistory],
      if (attachErrors.isNotEmpty) ...<String>['', 'Plugin attach errors:', ...attachErrors],
      '',
      '--- startup log ---',
      StartupLog.text,
    ].join('\n');
    runApp(
      CrashReporter.recovery(
        report: report,
        previousLaunchUnfinished: true,
        onRetry: () => _startApp(clearMarker: true),
      ),
    );
    return;
  }

  await _startApp();
}

/// Starts the normal app, or the failure screen if starting it throws.
Future<void> _startApp({bool clearMarker = false}) async {
  if (clearMarker) {
    // The person asked to open it anyway; do not trap them on this screen.
    StartupLog.clearLaunch();
  }
  try {
    // Screenshots are blocked before anything private is drawn.
    await ScreenSecurity.enable();
    StartupLog.line('screen security ready');
    runApp(const ProviderScope(child: NabdApp()));
    StartupLog.line('runApp returned');
    // The first frame is the point where the app is really up: after that a
    // failure is a crash inside the app, not a launch that never happened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupLog.line('first frame drawn');
      StartupLog.clearLaunch();
    });
  } catch (error, stack) {
    CrashReporter.record('startup', error, stack);
    runApp(CrashReporter.screen(error, stack, onRetry: () => _startApp(clearMarker: true)));
  }
}
