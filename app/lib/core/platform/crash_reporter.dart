// Startup crash reporting. A Dart-level failure during launch is written to a
// file, copied to the phone's Downloads folder where a file manager can reach it,
// and drawn on a plain screen with a button that saves it again on demand.
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'diagnostics.dart';
import 'startup_log.dart';

/// Records startup failures and renders them.
class CrashReporter {
  CrashReporter._();

  /// The file the last failure was written to, if one was.
  static File? lastReportFile;

  /// The last report, kept so the failure screen can save it again.
  static String lastReport = '';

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

  /// Writes [error] and [stack] down, and asks for a copy in Downloads.
  static void record(String where, Object error, StackTrace stack) {
    debugPrint('NABD startup error ($where): $error\n$stack');
    StartupLog.line('error in $where: $error');
    lastReport = '$where\n$error\n$stack\n\n--- startup log ---\n${StartupLog.text}';
    try {
      final file = File('${Directory.systemTemp.path}/nabd_startup_error.txt');
      file.writeAsStringSync(lastReport, flush: true);
      lastReportFile = file;
    } on FileSystemException {
      // The Downloads copy below is the one that matters; the screen still shows
      // the text either way.
    }
    unawaited(Diagnostics.saveToDownloads(lastReport));
  }

  /// A plain screen that shows the failure text with no app state behind it.
  static Widget screen(Object error, StackTrace stack) {
    lastReport = '$error\n\n$stack\n\n--- startup log ---\n${StartupLog.text}';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _FailureScreen(report: lastReport),
    );
  }
}

/// The screen itself, so the save button can report what it did.
class _FailureScreen extends StatefulWidget {
  const _FailureScreen({required this.report});

  final String report;

  @override
  State<_FailureScreen> createState() => _FailureScreenState();
}

class _FailureScreenState extends State<_FailureScreen> {
  String? _savedTo;
  bool _tried = false;

  Future<void> _save() async {
    final where = await Diagnostics.saveToDownloads(widget.report);
    if (!mounted) return;
    setState(() {
      _tried = true;
      _savedTo = where;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Nabd could not start',
                style: TextStyle(color: Color(0xFFFF6B6B), fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text(
                'Send this text to the developer:',
                style: TextStyle(color: Color(0xFFAAAAAA), fontSize: 14),
              ),
              const SizedBox(height: 12),
              SelectableText(
                widget.report,
                style: const TextStyle(color: Color(0xFFEEEEEE), fontSize: 12, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Save the log to Downloads'),
              ),
              if (_tried) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _savedTo == null
                      ? 'Could not write to Downloads. The text above is the whole report; a screenshot of it works too.'
                      : 'Saved as $_savedTo. Open your file manager, Downloads, and share that file.',
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
