// The objects one running app instance needs, created once at startup.
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../call/call_controller.dart';
import '../crypto/keys.dart';
import '../db/database.dart';
import '../l10n/strings.dart';
import '../models/models.dart';
import '../net/relay_client.dart';
import '../safety/checkin.dart';
import '../sync/messenger.dart';
import '../sync/session_manager.dart';

/// Everything that is expensive to build and must be shared.
class Services {
  Services({
    required this.db,
    required this.masterSeed,
    required this.keys,
    required this.persona,
    required this.relay,
    required this.sessions,
    required this.messenger,
    required this.calls,
    required this.locale,
    required this.themeMode,
  });

  final NabdDatabase db;
  final Uint8List masterSeed;
  final PersonaKeys keys;
  final Persona persona;
  final RelayClient relay;
  final SessionManager sessions;
  final MessengerService messenger;

  /// The one call this persona can have at a time.
  final CallController calls;
  final Locale locale;
  final ThemeMode themeMode;

  /// The identity string the relay and contacts use.
  String get identity => keys.identity;

  L10n get l10n => L10n(locale.languageCode);

  /// Check-ins read and write through the same database and messenger, so this
  /// is built on demand rather than stored.
  CheckinService get checkin => CheckinService(
        db: db,
        messenger: messenger,
        personaIndex: persona.index,
        personaName: persona.name,
        l10n: l10n,
      );

  Services copyWith({Persona? persona, Locale? locale, ThemeMode? themeMode}) => Services(
        db: db,
        masterSeed: masterSeed,
        keys: keys,
        persona: persona ?? this.persona,
        relay: relay,
        sessions: sessions,
        messenger: messenger,
        calls: calls,
        locale: locale ?? this.locale,
        themeMode: themeMode ?? this.themeMode,
      );

  Future<void> dispose() async {
    calls.dispose();
    await messenger.dispose();
    relay.close();
    await db.close();
  }
}
