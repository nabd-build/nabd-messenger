// Notifications that carry no content.
//
// The title says a message arrived and the body says nothing else: no sender, no
// text, no photo. A lock screen, a notification listener or a screenshot of the
// shade therefore cannot read a conversation. The quiet-hours rule in
// `safety/urgency.dart` decides whether a notification is shown at all.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../l10n/strings.dart';
import '../models/models.dart';
import '../safety/urgency.dart';

/// Shows the "new message" notification, or stays silent.
class NabdNotifier {
  NabdNotifier(this.l10n);

  final L10n l10n;
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _next = 0;

  /// Whether the platform plugin came up. False in a plain test or on a build
  /// without the plugin, which is not an error: notifications are optional.
  bool get ready => _ready;

  /// Sets the plugin up once, at startup.
  Future<void> init() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    try {
      _ready = await _plugin.initialize(settings: settings) ?? false;
    } on Object {
      _ready = false;
    }
  }

  /// Asks the OS for permission. Android 13 and iOS both need an explicit yes;
  /// a no is respected and simply means no notifications.
  Future<void> requestPermission() async {
    if (!_ready) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } on Object {
      // A refused or unavailable permission is not an error to report.
    }
  }

  /// Shows one content-free notification, unless the ladder silences it.
  /// Returns whether it was shown.
  Future<bool> showMessage({
    required Urgency urgency,
    required bool fromEmergencyContact,
    required int? quietStart,
    required int? quietEnd,
    DateTime? now,
  }) async {
    if (!_ready) return false;
    final at = now ?? DateTime.now();
    if (!shouldNotify(
      urgency: urgency,
      fromEmergencyContact: fromEmergencyContact,
      quietStart: quietStart,
      quietEnd: quietEnd,
      now: at,
    )) {
      return false;
    }
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'messages',
        'Messages',
        channelDescription: 'One line saying a message arrived. Never its content.',
        importance: Importance.high,
        priority: Priority.high,
        visibility: NotificationVisibility.secret,
      ),
      iOS: DarwinNotificationDetails(),
    );
    try {
      await _plugin.show(
        id: _next++,
        title: l10n.appName,
        body: l10n.newMessage,
        notificationDetails: details,
      );
    } on Object {
      return false;
    }
    return true;
  }

  /// Removes everything this app put in the shade, for example on lock.
  Future<void> clear() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } on Object {
      // Nothing to do: the shade is already clear.
    }
  }
}
