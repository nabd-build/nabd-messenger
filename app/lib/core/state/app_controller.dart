// One controller for the whole app: startup, identity, persona switching and the
// data the screens read. Riverpod owns the lifetime; the controller owns the
// state machine.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../call/call_controller.dart';
import '../call/call_signals.dart';
import '../call/media_engine.dart';
import '../crypto/bytes.dart';
import '../crypto/keys.dart';
import '../crypto/kdf.dart';
import '../crypto/mnemonic.dart';
import '../db/database.dart';
import '../models/models.dart';
import '../net/relay_client.dart';
import '../notify/notifier.dart';
import '../safety/duress.dart';
import '../sync/messenger.dart';
import '../sync/session_manager.dart';
import 'services.dart';

/// Where the app is in its own lifecycle.
enum AppStatus {
  /// Reading secure storage and opening the database.
  starting,

  /// No identity on this device yet.
  onboarding,

  /// An identity exists but the app lock is closed.
  locked,

  /// Ready to use.
  ready,

  /// Startup failed; [AppState.error] says why.
  failed,
}

/// The whole app state the UI renders from.
class AppState {
  const AppState({
    this.status = AppStatus.starting,
    this.services,
    this.chats = const <Chat>[],
    this.contacts = const <Contact>[],
    this.requests = const <Contact>[],
    this.personas = const <Persona>[],
    this.error,
    this.relayReachable = false,
    this.relayLimits,
    this.locale = const Locale('ar'),
    this.themeMode = ThemeMode.system,
    this.lockEnabled = false,
    this.toneGuard = false,
    this.space = UnlockSpace.real,
  });

  final AppStatus status;
  final Services? services;
  final List<Chat> chats;
  final List<Contact> contacts;
  final List<Contact> requests;
  final List<Persona> personas;
  final String? error;
  final bool relayReachable;
  final RelayLimits? relayLimits;
  final Locale locale;
  final ThemeMode themeMode;
  final bool lockEnabled;

  /// Tone Guard: check a message on this phone before it is sent. Off until the
  /// user turns it on, because it is an opinion about their words.
  final bool toneGuard;

  /// Which space the last unlock opened. [UnlockSpace.decoy] means the user
  /// typed the duress PIN and must only ever see the decoy persona.
  final UnlockSpace space;

  /// Whether the app is showing the decoy space right now.
  bool get decoy => space == UnlockSpace.decoy;

  AppState copyWith({
    AppStatus? status,
    Services? services,
    List<Chat>? chats,
    List<Contact>? contacts,
    List<Contact>? requests,
    List<Persona>? personas,
    String? error,
    bool? relayReachable,
    RelayLimits? relayLimits,
    Locale? locale,
    ThemeMode? themeMode,
    bool? lockEnabled,
    bool? toneGuard,
    UnlockSpace? space,
    bool clearError = false,
  }) =>
      AppState(
        status: status ?? this.status,
        services: services ?? this.services,
        chats: chats ?? this.chats,
        contacts: contacts ?? this.contacts,
        requests: requests ?? this.requests,
        personas: personas ?? this.personas,
        error: clearError ? null : (error ?? this.error),
        relayReachable: relayReachable ?? this.relayReachable,
        relayLimits: relayLimits ?? this.relayLimits,
        locale: locale ?? this.locale,
        themeMode: themeMode ?? this.themeMode,
        lockEnabled: lockEnabled ?? this.lockEnabled,
        toneGuard: toneGuard ?? this.toneGuard,
        space: space ?? this.space,
      );
}

/// The app controller provider.
final appControllerProvider = NotifierProvider<AppController, AppState>(AppController.new);

/// The default relay. A user can change it at any time; it is only a default.
// The shipped default. A build can point somewhere else (the emulator test
// points at the relay on the host) without changing the shipped value.
const String defaultRelayUrl = String.fromEnvironment(
  'NABD_RELAY_URL',
  defaultValue: 'https://nabd-relay.03pu17.workers.dev',
);

/// The app controller.
class AppController extends Notifier<AppState> {
  static const FlutterSecureStorage _secure = FlutterSecureStorage();
  static const String _seedKey = 'nabd.master_seed';
  static const String _pinKey = 'nabd.pin_hash';

  /// How many wrong PINs have been tried, and until when tries are refused.
  /// Kept in secure storage so closing the app is not a way to reset the count.
  static const String _pinFailuresKey = 'nabd.pin_failures';
  static const String _pinLockedUntilKey = 'nabd.pin_locked_until';

  static const String _duressKey = 'nabd.duress_hash';
  static const String _decoyKey = 'nabd.decoy_persona';
  static const String _localeKey = 'nabd.locale';
  static const String _themeKey = 'nabd.theme';
  static const String _relayKey = 'nabd.relay_url';
  static const String _turnUrlKey = 'nabd.turn_url';
  static const String _turnUserKey = 'nabd.turn_user';
  static const String _turnPassKey = 'nabd.turn_pass';
  static const String _lockKey = 'nabd.lock_enabled';
  static const String _toneGuardKey = 'nabd.tone_guard';

  StreamSubscription<MessengerEvent>? _events;
  Timer? _pollTimer;
  Timer? _callPollTimer;
  NabdNotifier? _notifier;

  /// Called when a call starts ringing on this side, so the app can put the
  /// call screen in front of whatever is open. Set by the app widget.
  void Function()? onIncomingCall;

  @override
  AppState build() {
    ref.onDispose(() {
      _events?.cancel();
      _pollTimer?.cancel();
      _callPollTimer?.cancel();
    });
    return const AppState();
  }

  /// The ICE servers a call may use: free STUN always, plus a TURN relay when
  /// the person configured one. TURN credentials live in secure storage and are
  /// never written to a log or shown in the UI.
  Future<IceConfig> _iceConfig() async {
    final url = await _secure.read(key: _turnUrlKey) ?? '';
    if (url.trim().isEmpty) return IceConfig.stunOnly;
    final user = await _secure.read(key: _turnUserKey) ?? '';
    final pass = await _secure.read(key: _turnPassKey) ?? '';
    if (pass.isEmpty) return IceConfig.stunOnly;
    return IceConfig.withTurn(url: url, username: user, credential: pass);
  }

  /// Stores a TURN relay for calls, or clears it when [url] is empty.
  Future<void> setTurn({required String url, required String username, required String password}) async {
    if (url.trim().isEmpty) {
      await _secure.delete(key: _turnUrlKey);
      await _secure.delete(key: _turnUserKey);
      await _secure.delete(key: _turnPassKey);
      return;
    }
    await _secure.write(key: _turnUrlKey, value: url.trim());
    await _secure.write(key: _turnUserKey, value: username.trim());
    await _secure.write(key: _turnPassKey, value: password);
  }

  /// What calls currently have available, for the settings screen.
  Future<IceConfig> callIceConfig() => _iceConfig();

  /// Reads stored settings and brings the app up.
  Future<void> bootstrap() async {
    try {
      final localeCode = await _secure.read(key: _localeKey) ?? 'ar';
      final themeCode = await _secure.read(key: _themeKey) ?? 'system';
      final locale = Locale(localeCode);
      final themeMode = switch (themeCode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      final seedB64 = await _secure.read(key: _seedKey);
      if (seedB64 == null) {
        state = state.copyWith(status: AppStatus.onboarding, locale: locale, themeMode: themeMode);
        return;
      }
      final lockEnabled = (await _secure.read(key: _lockKey)) == 'true';
      final toneGuard = (await _secure.read(key: _toneGuardKey)) == 'true';
      final services = await _buildServices(b64uDecode(seedB64), locale, themeMode);
      state = state.copyWith(
        status: lockEnabled ? AppStatus.locked : AppStatus.ready,
        services: services,
        locale: locale,
        themeMode: themeMode,
        lockEnabled: lockEnabled,
        toneGuard: toneGuard,
      );
      if (!lockEnabled) {
        await _afterUnlock();
      }
    } on Object catch (e) {
      state = state.copyWith(status: AppStatus.failed, error: '$e');
    }
  }

  /// Creates a brand-new identity and returns the twelve words to show once.
  Future<List<String>> createIdentity({required String name}) async {
    final seed = generateMasterSeed();
    await _secure.write(key: _seedKey, value: b64u(seed));
    final services = await _buildServices(seed, state.locale, state.themeMode);
    await services.db.upsertPersona(Persona(
      index: 0,
      name: name,
      createdAt: DateTime.now(),
      relayUrl: services.relay.baseUrl,
      active: true,
    ));
    state = state.copyWith(status: AppStatus.ready, services: services, clearError: true);
    await _afterUnlock();
    return entropyToMnemonic(seed);
  }

  /// Restores an identity from its twelve words.
  Future<void> restoreIdentity({required List<String> words, required String name}) async {
    final seed = mnemonicToEntropy(words);
    await _secure.write(key: _seedKey, value: b64u(seed));
    final services = await _buildServices(seed, state.locale, state.themeMode);
    final existing = await services.db.personas();
    if (existing.isEmpty) {
      await services.db.upsertPersona(Persona(
        index: 0,
        name: name,
        createdAt: DateTime.now(),
        relayUrl: services.relay.baseUrl,
        active: true,
      ));
    }
    state = state.copyWith(status: AppStatus.ready, services: services, clearError: true);
    await _afterUnlock();
  }

  /// The wait left on the lock, if any. Shown on the lock screen.
  Future<Duration> lockoutRemaining() async {
    final until = int.tryParse(await _secure.read(key: _pinLockedUntilKey) ?? '');
    if (until == null) return Duration.zero;
    final left = DateTime.fromMillisecondsSinceEpoch(until).difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Counts one wrong PIN and returns the wait it earned, if any.
  Future<Duration> _noteWrongPin() async {
    final failures = (int.tryParse(await _secure.read(key: _pinFailuresKey) ?? '') ?? 0) + 1;
    await _secure.write(key: _pinFailuresKey, value: '$failures');
    final wait = pinWaitForFailures(failures);
    if (wait == Duration.zero) return wait;
    await _secure.write(
      key: _pinLockedUntilKey,
      value: '${DateTime.now().add(wait).millisecondsSinceEpoch}',
    );
    return wait;
  }

  Future<void> _clearWrongPins() async {
    await _secure.delete(key: _pinFailuresKey);
    await _secure.delete(key: _pinLockedUntilKey);
  }

  /// Opens the app when a lock is set.
  Future<bool> unlock(String pin) async {
    final stored = await _secure.read(key: _pinKey);
    if (stored == null) {
      // The lock is on but its key is gone (storage wiped, or somebody deleted
      // the entry). Opening anyway would turn "delete one key" into "no PIN",
      // which is the wrong way round for a lock, so this stays shut and says
      // why.
      state = state.copyWith(
        error: 'the app lock is set but its key is missing on this phone',
      );
      return false;
    }
    final waiting = await lockoutRemaining();
    if (waiting > Duration.zero) {
      state = state.copyWith(
        error: 'too many wrong PINs: try again in ${waiting.inSeconds}s',
      );
      return false;
    }
    final salt = await _secure.read(key: 'nabd.pin_salt') ?? '';
    final duressHash = await _secure.read(key: _duressKey);
    final space = spaceForPin(pin: pin, saltB64: salt, realHash: stored, duressHash: duressHash);
    if (space == UnlockSpace.decoy) {
      final services = state.services;
      final decoyIndex = int.tryParse(await _secure.read(key: _decoyKey) ?? '');
      if (services == null || decoyIndex == null) return false;
      await _ensureDecoyPersona(services, decoyIndex);
      // Switch first, then mark ready: the real personas must never be on screen
      // for even one frame after a duress unlock.
      await switchPersona(decoyIndex);
      await _clearWrongPins();
      state = state.copyWith(status: AppStatus.ready, space: UnlockSpace.decoy, clearError: true);
      await _afterUnlock();
      return true;
    }
    final candidate = pinHash(pin, salt);
    if (candidate != stored) {
      final wait = await _noteWrongPin();
      state = state.copyWith(
        error: wait > Duration.zero
            ? 'too many wrong PINs: try again in ${wait.inSeconds}s'
            : 'wrong PIN',
      );
      return false;
    }
    await _clearWrongPins();
    state = state.copyWith(status: AppStatus.ready, space: UnlockSpace.real, clearError: true);
    await _afterUnlock();
    return true;
  }

  /// Sets the PIN that opens the decoy space. Needs the lock already on, and the
  /// duress PIN must differ from the real one.
  Future<bool> setDuressPin(String pin) async {
    final stored = await _secure.read(key: _pinKey);
    final services = state.services;
    if (stored == null || services == null) return false;
    final salt = await _secure.read(key: 'nabd.pin_salt') ?? '';
    if (pin.length < 4) return false;
    // A duress PIN equal to the real PIN would make the decoy space
    // unreachable instead of hidden.
    if (pinHash(pin, salt) == stored) return false;
    final personas = await services.db.personas();
    final index = decoyPersonaIndex(personas.map((p) => p.index));
    await _secure.write(key: _duressKey, value: pinHash(pin, salt));
    await _secure.write(key: _decoyKey, value: '$index');
    await _ensureDecoyPersona(services, index);
    return true;
  }

  /// Forgets the duress PIN. The decoy persona stays in the database, hidden.
  Future<void> clearDuressPin() async {
    await _secure.delete(key: _duressKey);
    await _secure.delete(key: _decoyKey);
  }

  /// Whether a duress PIN is set.
  Future<bool> hasDuressPin() async => (await _secure.read(key: _duressKey)) != null;

  /// Creates the decoy persona row the first time it is needed.
  Future<void> _ensureDecoyPersona(Services services, int index) async {
    final existing = await services.db.personas();
    if (existing.any((p) => p.index == index)) return;
    await services.db.upsertPersona(
      Persona(index: index, name: '', createdAt: DateTime.now(), active: false),
    );
  }

  /// Turns the app lock on with [pin].
  Future<void> enableLock(String pin) async {
    final salt = b64u(randomBytes(16));
    await _secure.write(key: 'nabd.pin_salt', value: salt);
    await _secure.write(key: _pinKey, value: _hashPin(pin, salt));
    await _secure.write(key: _lockKey, value: 'true');
    state = state.copyWith(lockEnabled: true);
  }

  /// Turns Tone Guard on or off. Off by default: it is the user's words.
  Future<void> setToneGuard(bool enabled) async {
    await _secure.write(key: _toneGuardKey, value: enabled ? 'true' : 'false');
    state = state.copyWith(toneGuard: enabled);
  }

  /// Turns the app lock off.
  Future<void> disableLock() async {
    await _secure.delete(key: _pinKey);
    await _secure.write(key: _lockKey, value: 'false');
    state = state.copyWith(lockEnabled: false);
  }

  String _hashPin(String pin, String saltB64) =>
      b64u(deriveLabeled(utf8Bytes('$saltB64:$pin'), 'pin-check', 32));

  Future<Services> _buildServices(Uint8List seed, Locale locale, ThemeMode themeMode) async {
    final dir = await getApplicationSupportDirectory();
    final dbKey = b64u(deriveLabeled(seed, 'database-key', 32));
    final db = await NabdDatabase.open(
      path: p.join(dir.path, 'nabd.db'),
      password: dbKey,
    );
    var personas = await db.personas();
    var active = await db.activePersona();
    if (personas.isEmpty) {
      active = Persona(index: 0, name: '', createdAt: DateTime.now(), active: true);
      await db.upsertPersona(active);
      personas = await db.personas();
    }
    final persona = active ?? personas.first;
    final keys = await PersonaKeys.derive(seed, persona.index);
    final relayUrl = await _secure.read(key: _relayKey) ?? (persona.relayUrl.isEmpty ? defaultRelayUrl : persona.relayUrl);
    final relay = RelayClient(baseUrl: normalizeRelayUrl(relayUrl));
    final sessions = SessionManager(db: db, personaIndex: persona.index, keys: keys);
    final messenger = MessengerService(
      db: db,
      relay: relay,
      sessions: sessions,
      personaIndex: persona.index,
      selfIdentity: keys.identity,
    );
    final calls = CallController(
      db: db,
      selfIdentity: keys.identity,
      sendSignal: (String chatId, String callId, String signal, Map<String, dynamic> data) =>
          messenger.sendCallSignal(chatId: chatId, callId: callId, signal: signal, data: data),
      mediaFactory: WebRtcCallMedia.new,
      ice: _iceConfig,
    )..onRowStored = refresh;
    return Services(
      db: db,
      masterSeed: seed,
      keys: keys,
      persona: persona,
      relay: relay,
      sessions: sessions,
      messenger: messenger,
      calls: calls,
      locale: locale,
      themeMode: themeMode,
    );
  }

  /// Runs once the user can see the app: connect, sync, start polling.
  Future<void> _afterUnlock() async {
    final services = state.services;
    if (services == null) return;
    await refresh();
    _notifier ??= NabdNotifier(services.l10n);
    await _notifier!.init();
    await _notifier!.requestPermission();
    unawaited(_connect(services));
  }

  Future<void> _connect(Services services) async {
    try {
      await services.relay.authenticate(services.keys.signing);
      final limits = await services.relay.limits();
      await services.sessions.publishBundle(services.relay);
      state = state.copyWith(relayReachable: true, relayLimits: limits, clearError: true);
      _events?.cancel();
      services.calls.onRowStored = refresh;
      services.calls.removeListener(_onCallStateChanged);
      services.calls.addListener(_onCallStateChanged);
      _events = services.messenger.events.listen((event) {
        switch (event) {
          case MessageEvent(:final chatId):
            unawaited(_notifyIncoming(services, chatId));
            unawaited(refresh());
          case ChatEvent():
            unawaited(refresh());
          case MessengerError(:final message):
            state = state.copyWith(error: message);
          case CallEvent(:final message, :final from):
            unawaited(services.calls.handleSignal(message, from: from));
          case TypingEvent():
          case StatusEvent():
            break;
        }
      });
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        unawaited(services.messenger.pollOnce());
        // A check-in whose deadline passed while the app was open goes out here.
        unawaited(services.checkin.releaseDue());
      });
      await services.messenger.pollOnce();
      await services.messenger.flushOutbox();
      await services.checkin.releaseDue();
    } on RelayException catch (e) {
      state = state.copyWith(relayReachable: false, error: e.message);
    } on Object catch (e) {
      state = state.copyWith(relayReachable: false, error: '$e');
    }
  }

  /// Raises one content-free notification for a message that just arrived, if
  /// the quiet-hours rule allows it. Own messages and status envelopes never
  /// notify, and nothing about the sender or the text is put in the shade.
  Future<void> _notifyIncoming(Services services, String chatId) async {
    final notifier = _notifier;
    if (notifier == null || chatId == 'status') return;
    final chat = await services.db.chat(chatId);
    if (chat == null) return;
    final latest = await services.db.messages(chatId, limit: 1);
    if (latest.isEmpty || latest.first.outgoing) return;
    final peer = chat.peerIdentity;
    final contact = peer == null ? null : await services.db.contact(peer, services.persona.index);
    await notifier.showMessage(
      urgency: latest.first.urgency,
      fromEmergencyContact: contact?.emergency ?? false,
      quietStart: services.persona.quietStart,
      quietEnd: services.persona.quietEnd,
    );
  }

  /// Keeps the relay polled fast enough for a call to ring and connect, and
  /// puts the call screen in front when a call arrives. Outside a call the app
  /// goes back to its slow cadence so a phone on a battery is not polling once
  /// a second for nothing.
  void _onCallStateChanged() {
    final services = state.services;
    if (services == null) return;
    final call = services.calls.state;
    if (call.needsFastPoll) {
      _callPollTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        unawaited(services.messenger.pollOnce());
      });
    } else if (_callPollTimer != null) {
      _callPollTimer!.cancel();
      _callPollTimer = null;
    }
    if (call.incoming && call.phase == CallPhase.ringing) {
      onIncomingCall?.call();
    }
  }

  /// Reloads the lists the UI shows.
  Future<void> refresh() async {
    final services = state.services;
    if (services == null) return;
    final personaIndex = services.persona.index;
    final previews = await services.db.chatPreviews(personaIndex: personaIndex);
    final chats = (await services.db.chats(personaIndex: personaIndex))
        .map((chat) => previews[chat.id] == null ? chat : chat.copyWith(preview: previews[chat.id]))
        .toList(growable: false);
    final contacts = await services.db.contacts(personaIndex: personaIndex);
    final requests = await services.db.contacts(personaIndex: personaIndex, includeRequests: true)
      ..removeWhere((c) => !c.requestPending);
    final personas = await services.db.personas();
    // The decoy persona is never listed, in either space: in the real space it
    // would give the trick away, and in the decoy space it is the only persona
    // the user should see.
    final decoyIndex = int.tryParse(await _secure.read(key: _decoyKey) ?? '');
    final visible = state.decoy
        ? personas.where((p) => p.index == decoyIndex).toList(growable: false)
        : personas.where((p) => p.index != decoyIndex).toList(growable: false);
    state = state.copyWith(
      chats: chats,
      contacts: contacts,
      requests: requests,
      personas: visible,
    );
  }

  /// Switches to another persona, rebuilding the crypto context.
  Future<void> switchPersona(int index) async {
    final services = state.services;
    if (services == null) return;
    await services.db.setActivePersona(index);
    final personas = await services.db.personas();
    final persona = personas.firstWhere((p) => p.index == index);
    final keys = await PersonaKeys.derive(services.masterSeed, index);
    final relay = RelayClient(baseUrl: normalizeRelayUrl(persona.relayUrl.isEmpty ? defaultRelayUrl : persona.relayUrl));
    final sessions = SessionManager(db: services.db, personaIndex: index, keys: keys);
    final messenger = MessengerService(
      db: services.db,
      relay: relay,
      sessions: sessions,
      personaIndex: index,
      selfIdentity: keys.identity,
    );
    final calls = CallController(
      db: services.db,
      selfIdentity: keys.identity,
      sendSignal: (String chatId, String callId, String signal, Map<String, dynamic> data) =>
          messenger.sendCallSignal(chatId: chatId, callId: callId, signal: signal, data: data),
      mediaFactory: WebRtcCallMedia.new,
      ice: _iceConfig,
    )..onRowStored = refresh;
    await services.messenger.dispose();
    services.calls.dispose();
    services.relay.close();
    final updated = Services(
      db: services.db,
      masterSeed: services.masterSeed,
      keys: keys,
      persona: persona,
      relay: relay,
      sessions: sessions,
      messenger: messenger,
      calls: calls,
      locale: services.locale,
      themeMode: services.themeMode,
    );
    state = state.copyWith(services: updated);
    await refresh();
    unawaited(_connect(updated));
  }

  /// Adds a persona and switches to it.
  Future<void> addPersona(String name) async {
    final services = state.services;
    if (services == null) return;
    final personas = await services.db.personas();
    final index = personas.isEmpty ? 0 : personas.map((p) => p.index).reduce((a, b) => a > b ? a : b) + 1;
    await services.db.upsertPersona(Persona(index: index, name: name, createdAt: DateTime.now()));
    await switchPersona(index);
  }

  /// Changes the relay used by the active persona, and tests it.
  /// Saves a relay address, but only after probing it. The probe comes back
  /// either way, so the caller can say exactly what went wrong instead of
  /// "could not reach that relay".
  Future<RelayProbe> setRelay(String url) async {
    final services = state.services;
    if (services == null) {
      return const RelayProbe(failure: RelayProbeFailure.badAddress, detail: 'no services yet');
    }
    final normalized = normalizeRelayUrl(url);
    final client = RelayClient(baseUrl: normalized);
    final probe = await client.probe();
    client.close();
    if (!probe.ok) {
      state = state.copyWith(relayReachable: false);
      return probe;
    }
    await _secure.write(key: _relayKey, value: normalized);
    await services.db.upsertPersona(services.persona.copyWith(relayUrl: normalized));
    final relay = RelayClient(baseUrl: normalized);
    final messenger = MessengerService(
      db: services.db,
      relay: relay,
      sessions: services.sessions,
      personaIndex: services.persona.index,
      selfIdentity: services.identity,
    );
    await services.messenger.dispose();
    services.calls.dispose();
    services.relay.close();
    final calls = CallController(
      db: services.db,
      selfIdentity: services.keys.identity,
      sendSignal: (String chatId, String callId, String signal, Map<String, dynamic> data) =>
          messenger.sendCallSignal(chatId: chatId, callId: callId, signal: signal, data: data),
      mediaFactory: WebRtcCallMedia.new,
      ice: _iceConfig,
    )..onRowStored = refresh;
    final updated = Services(
      db: services.db,
      masterSeed: services.masterSeed,
      keys: services.keys,
      persona: services.persona.copyWith(relayUrl: normalized),
      relay: relay,
      sessions: services.sessions,
      messenger: messenger,
      calls: calls,
      locale: services.locale,
      themeMode: services.themeMode,
    );
    state = state.copyWith(services: updated);
    unawaited(_connect(updated));
    return probe;
  }

  /// Sets the quiet-hours window for the active persona, in minutes since
  /// midnight. Null means no quiet hours.
  Future<void> setQuietHours(int? start, int? end) async {
    final services = state.services;
    if (services == null) return;
    final persona = services.persona.copyWith(
      quietStart: start,
      quietEnd: end,
      clearQuiet: start == null || end == null,
    );
    await services.db.upsertPersona(persona);
    state = state.copyWith(services: services.copyWith(persona: persona));
  }

  /// Sets the display language.
  Future<void> setLocale(Locale locale) async {
    await _secure.write(key: _localeKey, value: locale.languageCode);
    state = state.copyWith(locale: locale, services: state.services?.copyWith(locale: locale));
  }

  /// Sets the theme preference.
  Future<void> setThemeMode(ThemeMode mode) async {
    final code = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _secure.write(key: _themeKey, value: code);
    state = state.copyWith(themeMode: mode, services: state.services?.copyWith(themeMode: mode));
  }

  /// Wipes this device's identity and database. Irreversible by design.
  Future<void> wipe() async {
    await _notifier?.clear();
    final services = state.services;
    await services?.messenger.dispose();
    services?.relay.close();
    await services?.db.close();
    await _secure.deleteAll();
    state = const AppState(status: AppStatus.onboarding);
  }
}
