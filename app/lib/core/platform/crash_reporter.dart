// Startup crash reporting and the recovery screen.
//
// Two things live here. `record` writes a failure down (a file in the cache, a
// copy in Downloads, and the startup log), and `screen`/`recovery` draw it for
// the person holding the phone, with the actions that can get them out: copy,
// share, save, repair, reset, or open the app anyway.
//
// The recovery screen exists because a crash loop is the worst outcome: an app
// that dies during startup and offers nothing is an app you can only uninstall.
import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diagnostics.dart';
import 'startup_log.dart';

/// Records startup failures and renders them.
class CrashReporter {
  CrashReporter._();

  /// The file the last failure was written to, if one was.
  static File? lastReportFile;

  /// The last report, kept so a screen can save it again.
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

  /// The screen shown when startup threw: the report, and the way out.
  static Widget screen(Object error, StackTrace stack, {Future<void> Function()? onRetry}) {
    lastReport = '$error\n\n$stack\n\n--- startup log ---\n${StartupLog.text}';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _ReportScreen(
        title: 'Nabd could not start',
        lead: 'Send this text to the developer:',
        report: lastReport,
        onRetry: onRetry,
        retryLabel: 'Try again',
        allowReset: true,
      ),
    );
  }

  /// The screen shown when the previous launch died before the app came up.
  ///
  /// [onRetry] opens the normal app, because by definition this launch reached
  /// the point where drawing a screen works.
  static Widget recovery({
    required String report,
    required bool previousLaunchUnfinished,
    Future<void> Function()? onRetry,
  }) {
    final lead = previousLaunchUnfinished
        ? 'The last launch stopped before the app came up. This is what this phone knows about it:'
        : 'The app could not finish starting. This is what this phone knows about it:';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: _ReportScreen(
        title: 'Nabd needs a hand',
        lead: lead,
        report: report,
        onRetry: onRetry,
        retryLabel: 'Open Nabd anyway',
        allowReset: true,
      ),
    );
  }
}

/// One screen for every failure: the text, then the actions that might help.
class _ReportScreen extends StatefulWidget {
  const _ReportScreen({
    required this.title,
    required this.lead,
    required this.report,
    required this.retryLabel,
    this.onRetry,
    this.allowReset = false,
  });

  final String title;
  final String lead;
  final String report;
  final String retryLabel;
  final Future<void> Function()? onRetry;
  final bool allowReset;

  @override
  State<_ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<_ReportScreen> {
  String _status = '';

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.report));
    if (mounted) setState(() => _status = 'Copied. Paste it wherever you can send it.');
  }

  Future<void> _share() async {
    final ok = await Diagnostics.share(widget.report, subject: 'Nabd report');
    if (!mounted) return;
    setState(() => _status = ok ? 'Shared.' : 'Sharing is not available here. Copy the text instead.');
  }

  Future<void> _save() async {
    final where = await Diagnostics.saveToDownloads(widget.report);
    if (!mounted) return;
    setState(() => _status = where == null
        ? 'Could not write to Downloads. Copy the text instead.'
        : 'Saved as $where. Open your file manager, Downloads, and send that file.');
  }

  Future<void> _repair() async {
    final ok = await Diagnostics.repair();
    if (!mounted) return;
    setState(() => _status = ok
        ? 'Caches cleared. Nothing that cannot be rebuilt was touched.'
        : 'Could not clear the caches.');
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete all local data?'),
        content: const Text(
          'This removes the identity and every message on this phone. The only way back is your '
          'twelve words. If you have not written them down, do not do this.',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep my data')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await Diagnostics.resetLocalData();
    if (!mounted) return;
    setState(() => _status = ok
        ? 'Local data deleted. Close Nabd and open it again to start from the first screen.'
        : 'Could not delete local data.');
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
              Text(
                widget.title,
                style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(widget.lead, style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 14)),
              const SizedBox(height: 12),
              SelectableText(
                widget.report,
                style: const TextStyle(color: Color(0xFFEEEEEE), fontSize: 12, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy_all_outlined, size: 18),
                    label: const Text('Copy'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _share,
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Share'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Save the log to Downloads'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _repair,
                    icon: const Icon(Icons.build_outlined, size: 18),
                    label: const Text('Repair (clear caches)'),
                  ),
                  if (widget.allowReset)
                    OutlinedButton.icon(
                      onPressed: _reset,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete local data'),
                    ),
                  if (widget.onRetry != null)
                    FilledButton.icon(
                      onPressed: widget.onRetry,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(widget.retryLabel),
                    ),
                ],
              ),
              if (_status.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Text(_status, style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
