// Screenshot blocking. On Android this sets FLAG_SECURE, which stops screenshots,
// screen recording and the thumbnail in the recent-apps switcher.
//
// iOS needs a different mechanism (a secure text field in the view hierarchy),
// which is not wired yet, so this reports false there instead of pretending.
import 'dart:io';

import 'package:flutter/services.dart';

/// Turns the platform's screenshot block on and off.
class ScreenSecurity {
  static const MethodChannel _channel = MethodChannel('app.nabd/screen');
  static bool _enabled = false;

  /// Whether the block is on. False on a platform that cannot do it.
  static bool get enabled => _enabled;

  /// Blocks screenshots for this app. Safe to call on any platform: it is a
  /// no-op that returns false where the mechanism does not exist.
  static Future<bool> enable() async {
    if (!Platform.isAndroid) {
      _enabled = false;
      return false;
    }
    try {
      await _channel.invokeMethod<void>('secure');
      _enabled = true;
    } on PlatformException {
      _enabled = false;
    } on MissingPluginException {
      _enabled = false;
    } on Object {
      // A channel that is not there at all must not stop the app from starting.
      _enabled = false;
    }
    return _enabled;
  }
}
