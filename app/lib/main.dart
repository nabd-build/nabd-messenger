// Entry point. Everything heavy (keys, database, relay session) is created by
// AppController.bootstrap(), so the first frame is instant.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform/crash_reporter.dart';
import 'core/platform/screen_security.dart';
import 'core/platform/startup_log.dart';

Future<void> main() async {
  // The first line of the process. If everything after this dies, the startup
  // log still proves the Dart side started, and names the last step reached.
  StartupLog.line('main entered');
  WidgetsFlutterBinding.ensureInitialized();
  StartupLog.line('binding ready');
  // Hooks next: anything that fails from here on is recorded and shown.
  CrashReporter.install();
  try {
    // Screenshots are blocked before anything private is drawn.
    await ScreenSecurity.enable();
    StartupLog.line('screen security ready');
    runApp(const ProviderScope(child: NabdApp()));
    StartupLog.line('runApp returned');
  } catch (error, stack) {
    CrashReporter.record('startup', error, stack);
    runApp(CrashReporter.screen(error, stack));
  }
}
