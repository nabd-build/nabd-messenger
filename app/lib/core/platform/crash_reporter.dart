// Startup crash reporting. A Dart-level failure during launch is written to a
// file in the app's own storage and drawn on a plain screen, so the phone shows
// the reason instead of Android's generic "closed because of an internal error".
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'startup_log.dart';

/// Records startup failures and renders them.
class CrashReporter {
  CrashReporter._();

  /// The file the last failure was written to, if one was.
  static File? lastReportFile;

  /// Wires the framework's error hooks. Call once, right after the binding.
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      record('FlutterError', details.exception, details.stack ?? StackTrace.empty);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record('uncaught', error, stack);
      return true;
    };
  }

  /// Writes [error] and [stack] to a file in the app's cache directory.
  static void record(String where, Object error, StackTrace stack) {
    debugPrint('NABD startup error ($where): $error\n$stack');
    StartupLog.line('error in $where: $error');
    try {
      final file = File('${Directory.systemTemp.path}/nabd_startup_error.txt');
      file.writeAsStringSync('$where\n$error\n$stack\n', flush: true);
      lastReportFile = file;
    } on FileSystemException {
      // The screen still shows the text, so the report is not lost.
    }
  }

  /// A plain screen that shows the failure text with no app state behind it.
  static Widget screen(Object error, StackTrace stack) {
    final text = '$error\n\n$stack';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF111111),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nabd could not start',
                  style: TextStyle(
                    color: Color(0xFFFF6B6B),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Send this text to the developer:',
                  style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 14),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  text,
                  style: const TextStyle(
                    color: Color(0xFFEEEEEE),
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
