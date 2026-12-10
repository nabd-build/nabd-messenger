// A startup log the user can read without a cable.
//
// Written from the very first line of main, before any plugin attaches, to two
// places: the app's own external files directory (visible to a file manager on
// most phones and to any USB connection) and the app cache directory. If the
// process dies during launch, the last line in this file says how far it got.
import 'dart:io';

/// Appends one line per startup milestone.
class StartupLog {
  StartupLog._();

  /// The file that accepted the last write, if any.
  static String? lastPath;

  static final List<String> _lines = <String>[];

  /// Everything this process has logged since it started, oldest first.
  static String get text => _lines.join('\n');

  /// Marks the start of a launch and reports whether the last one finished.
  ///
  /// The marker is deleted once the app is really up (see [clearLaunch]). If the
  /// process dies before that, the next launch finds the marker and can offer
  /// the recovery screen instead of looping through the same crash.
  static bool markLaunch() {
    for (final file in _targets()) {
      try {
        final unfinished = file.existsSync() && file.readAsStringSync().contains('LAUNCH_UNFINISHED');
        file.writeAsStringSync(
          '${DateTime.now().toIso8601String()} LAUNCH_UNFINISHED\n',
          mode: FileMode.append,
          flush: true,
        );
        return unfinished;
      } on FileSystemException {
        // Try the next location.
      }
    }
    return false;
  }

  /// Records that this launch got all the way up.
  static void clearLaunch() {
    for (final file in _targets()) {
      try {
        if (!file.existsSync()) continue;
        final kept = file
            .readAsLinesSync()
            .where((line) => !line.contains('LAUNCH_UNFINISHED'))
            .join('\n');
        file.writeAsStringSync('$kept\n', flush: true);
        return;
      } on FileSystemException {
        // Try the next location.
      }
    }
  }

  /// Every line starts with a timestamp so a stale file is obvious.
  static void line(String text) {
    final entry = '${DateTime.now().toIso8601String()} $text\n';
    _lines.add(entry.trimRight());
    for (final file in _targets()) {
      try {
        file.writeAsStringSync(entry, mode: FileMode.append, flush: true);
        lastPath = file.path;
        return;
      } on FileSystemException {
        // Try the next location; the cache directory almost always works.
      }
    }
  }

  static List<File> _targets() {
    const external = '/storage/emulated/0/Android/data/app.nabd.messenger/files';
    return <File>[
      File('$external/nabd_startup.log'),
      File('${Directory.systemTemp.path}/nabd_startup.log'),
    ];
  }
}
