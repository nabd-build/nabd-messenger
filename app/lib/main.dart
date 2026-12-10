// Entry point. Everything heavy (keys, database, relay session) is created by
// AppController.bootstrap(), so the first frame is instant.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/platform/screen_security.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Screenshots are blocked before anything private is drawn.
  await ScreenSecurity.enable();
  runApp(const ProviderScope(child: NabdApp()));
}
