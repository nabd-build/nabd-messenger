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
