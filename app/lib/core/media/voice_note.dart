// Voice notes: record and play.
//
// Both plugins are created lazily, the first time a voice note is recorded or
// played, and never at startup, so a device that cannot run them cannot take the
// launch path down with it. Every platform call is wrapped: a refused
// microphone or a broken codec becomes a message to the user, not a crash.
import 'dart:io';
import 'dart:typed_data';

import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// One finished recording, ready to be sealed and sent.
class VoiceTake {
  const VoiceTake({
    required this.bytes,
    required this.durationMs,
    required this.mimeType,
    required this.fileName,
  });

  final Uint8List bytes;
  final int durationMs;
  final String mimeType;
  final String fileName;
}

/// Records one note at a time.
class VoiceRecorder {
  AudioRecorder? _recorder;
  String? _path;
  DateTime? _startedAt;

  /// Whether a recording is in progress.
  bool get isRecording => _path != null;

  /// Starts recording. False means the microphone was refused or unavailable.
  Future<bool> start() async {
    if (_path != null) return false;
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) return false;
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/nabd-voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path,
      );
      _path = path;
      _startedAt = DateTime.now();
      return true;
    } on Object {
      await cancel();
      return false;
    }
  }

  /// Stops the recording and returns the take, or null when nothing usable
  /// landed on disk.
  Future<VoiceTake?> stop() async {
    final path = _path;
    final started = _startedAt;
    if (path == null) return null;
    _path = null;
    _startedAt = null;
    try {
      final saved = await _recorder?.stop() ?? path;
      final file = File(saved);
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      final duration = started == null ? 0 : DateTime.now().difference(started).inMilliseconds;
      try {
        await file.delete();
      } on FileSystemException {
        // A leftover temp file is harmless; the bytes are already in memory.
      }
      if (bytes.isEmpty) return null;
      return VoiceTake(
        bytes: bytes,
        durationMs: duration,
        mimeType: 'audio/mp4',
        fileName: 'voice-${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
    } on Object {
      return null;
    }
  }

  /// Throws away the recording in progress.
  Future<void> cancel() async {
    final path = _path;
    _path = null;
    _startedAt = null;
    try {
      await _recorder?.cancel();
    } on Object {
      // Nothing was recording, or the plugin already stopped.
    }
    if (path != null) {
      try {
        final file = File(path);
        if (file.existsSync()) await file.delete();
      } on FileSystemException {
        // A temp file left behind is not worth reporting.
      }
    }
  }

  /// Releases the recorder. Safe to call more than once.
  Future<void> dispose() async {
    await cancel();
    try {
      await _recorder?.dispose();
    } on Object {
      // The plugin is going away either way.
    }
    _recorder = null;
  }
}

/// Plays one note at a time.
class VoicePlayer {
  AudioPlayer? _player;
  bool _playing = false;

  /// Whether a note is playing right now.
  bool get isPlaying => _playing;

  /// Writes the sealed bytes to a temp file and plays them. False means the
  /// platform player refused the file.
  Future<bool> play(Uint8List bytes) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/nabd-play-${DateTime.now().millisecondsSinceEpoch}.m4a');
      await file.writeAsBytes(bytes, flush: true);
      final player = _player ??= AudioPlayer();
      await player.setFilePath(file.path);
      _playing = true;
      await player.play();
      _playing = false;
      return true;
    } on Object {
      _playing = false;
      return false;
    }
  }

  /// Stops whatever is playing.
  Future<void> stop() async {
    _playing = false;
    try {
      await _player?.stop();
    } on Object {
      // Already stopped.
    }
  }

  /// Releases the player. Safe to call more than once.
  Future<void> dispose() async {
    _playing = false;
    try {
      await _player?.dispose();
    } on Object {
      // The plugin is going away either way.
    }
    _player = null;
  }
}
