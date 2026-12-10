// Entry point. Everything heavy (keys, database, relay session) is created by
// AppController.bootstrap(), so the first frame is instant.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform/crash_reporter.dart';
import 'core/platform/screen_security.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Hooks first: anything that fails from here on is recorded and shown.
  CrashReporter.install();
  try {
    // Screenshots are blocked before anything private is drawn.
    await ScreenSecurity.enable();
    runApp(const ProviderScope(child: NabdApp()));
  } catch (error, stack) {
    CrashReporter.record('startup', error, stack);
    runApp(CrashReporter.screen(error, stack));
  }
}
