// The log a user can actually send.
//
// Until now a failed start wrote its reason to the app's own cache directory,
// which on Android 11 and later no file manager can open, so the one thing that
// would explain a crash was also the one thing he could not reach. This asks the
// Android side to put the same text in the phone's Downloads folder instead,
// where the file manager already installed on the phone can find it and share
// it.
//
// Nothing here runs on a healthy launch: the write happens when a start fails or
// when the person taps the button on the failure screen. Every call is wrapped,
// because a diagnostic that throws is worse than no diagnostic.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Where a failure report goes, and what the Android side already caught.
class Diagnostics {
  Diagnostics._();

  static const MethodChannel _channel = MethodChannel('app.nabd/diagnostics');

  /// The name the file has in Downloads.
  static const String fileName = 'nabd-startup-error.txt';

  /// Where the last successful write landed, for the screen to show.
  static String? lastSavedTo;

  /// What the Android side caught while plugins were attaching, if anything.
  ///
  /// A non-empty list means a plugin failed to register and the app is running
  /// without it. That is worth showing a person, not just logging.
  static Future<List<String>> attachErrors() async {
    if (!Platform.isAndroid) return const <String>[];
    try {
      final list = await _channel.invokeMethod<List<Object?>>('attachErrors');
      return list?.map((entry) => '$entry').toList() ?? const <String>[];
    } on Object {
      return const <String>[];
    }
  }

  /// Android's own record of why earlier processes ended, oldest first.
  ///
  /// This is the only channel that can report a crash below Dart: a native
  /// abort, a low-memory kill or a watchdog, which no Dart handler sees.
  static Future<List<String>> exitHistory() async {
    if (!Platform.isAndroid) return const <String>[];
    try {
      final list = await _channel.invokeMethod<List<Object?>>('exitInfo');
      return list?.map((entry) => '$entry').toList() ?? const <String>[];
    } on Object {
      return const <String>[];
    }
  }

  /// Hands [text] to the system share sheet (mail, chat, notes, a file).
  static Future<bool> share(String text, {String subject = 'Nabd report'}) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'shareText',
        <String, Object?>{'text': text, 'subject': subject},
      );
      return ok ?? false;
    } on Object {
      return false;
    }
  }

  /// Deletes this app's local data, including the identity. The recovery phrase
  /// is the way back, so callers must say that before calling this.
  static Future<bool> resetLocalData() async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('resetLocalData');
      return ok ?? false;
    } on Object {
      return false;
    }
  }

  /// Clears caches only. Nothing that cannot be rebuilt.
  static Future<bool> repair() async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('repair');
      return ok ?? false;
    } on Object {
      return false;
    }
  }

  /// Writes [text] to Downloads and returns where it landed, or null.
  static Future<String?> saveToDownloads(String text, {String name = fileName}) async {
    if (!Platform.isAndroid) return null;
    try {
      final where = await _channel
          .invokeMethod<String>('saveText', <String, Object?>{'name': name, 'text': text})
          .timeout(const Duration(seconds: 5));
      lastSavedTo = where;
      return where;
    } on Object {
      return null;
    }
  }
}
