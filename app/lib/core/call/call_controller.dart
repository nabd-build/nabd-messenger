// One call at a time: the state machine behind the call button.
//
// The controller owns the phases a person sees (dialing, ringing, connecting,
// connected, ended), the signals that move between the two phones, and the row
// that lands in the conversation afterwards. It does not know what WebRTC is:
// the media engine is injected, so the same state machine runs against a fake
// in the tests and against the real microphone on a phone.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../db/database.dart';
import '../models/models.dart';
import 'call_signals.dart';
import 'media_engine.dart';

/// What the call screen is showing.
enum CallPhase { idle, dialing, ringing, connecting, connected, ended }

/// Everything the call screen needs to draw itself.
@immutable
class CallUiState {
  const CallUiState({
    this.phase = CallPhase.idle,
    this.callId,
    this.chatId,
    this.peerName = '',
    this.incoming = false,
    this.muted = false,
    this.speaker = false,
    this.startedAt,
    this.duration = Duration.zero,
    this.reason,
    this.error,
    this.relayed = false,
  });

  final CallPhase phase;
  final String? callId;
  final String? chatId;
  final String peerName;

  /// True when the other side started this call.
  final bool incoming;
  final bool muted;
  final bool speaker;
  final DateTime? startedAt;
  final Duration duration;

  /// Why the call ended, one of [CallEndReason].
  final String? reason;

  /// Plain reason a call could not be set up, when there is one.
  final String? error;

  /// True when this side has a TURN relay configured, so a relayed call was
  /// possible.
  final bool relayed;

  bool get busy => phase != CallPhase.idle;

  /// The relay has to be polled faster than the idle cadence while a call is
  /// being set up or is up, or ringing arrives late.
  bool get needsFastPoll => busy;

  CallUiState copyWith({
    CallPhase? phase,
    String? callId,
    String? chatId,
    String? peerName,
    bool? incoming,
    bool? muted,
    bool? speaker,
    DateTime? startedAt,
    Duration? duration,
    String? reason,
    String? error,
    bool? relayed,
  }) =>
      CallUiState(
        phase: phase ?? this.phase,
        callId: callId ?? this.callId,
        chatId: chatId ?? this.chatId,
        peerName: peerName ?? this.peerName,
        incoming: incoming ?? this.incoming,
        muted: muted ?? this.muted,
        speaker: speaker ?? this.speaker,
        startedAt: startedAt ?? this.startedAt,
        duration: duration ?? this.duration,
        reason: reason ?? this.reason,
        error: error ?? this.error,
        relayed: relayed ?? this.relayed,
      );
}

/// Builds one media engine. Injected so tests can supply a fake.
typedef CallMediaFactory = CallMediaEngine Function();

/// Reads the ICE servers to use. Injected so the settings screen owns TURN.
typedef IceConfigLoader = Future<IceConfig> Function();

/// Sends one signalling payload to the other side of a chat. The app passes the
/// messenger's call path; the tests pass a wire that connects two controllers,
/// which is how the whole call is exercised without a relay.
typedef CallSignalSender = Future<void> Function(
  String chatId,
  String callId,
  String signal,
  Map<String, dynamic> data,
);

/// Drives one call.
class CallController extends ChangeNotifier {
  CallController({
    required this.db,
    required this.selfIdentity,
    required this.sendSignal,
    required this.mediaFactory,
    this.trace,
    required this.ice,
    this.ringTimeout = const Duration(seconds: 40),
    this.connectTimeout = const Duration(seconds: 25),
  });

  final NabdDatabase db;

  /// This persona's identity, recorded on the call row this side writes.
  final String selfIdentity;

  /// How a signal reaches the other side.
  final CallSignalSender sendSignal;
  /// Builds the audio side of a call.
  final CallMediaFactory mediaFactory;

  /// Where the steps of a call are reported, when somebody is watching. The
  /// self test wires this to its log so a call that hangs names the step it
  /// hung in instead of running out one long timeout.
  final void Function(String step)? trace;

  /// Reads the ICE servers to use.
  final IceConfigLoader ice;

  /// How long the other side may ring before the call is written down as
  /// unanswered.
  final Duration ringTimeout;

  /// How long ICE may try before the call is called failed.
  final Duration connectTimeout;

  /// Called after a call row is written, so the lists can refresh.
  Future<void> Function()? onRowStored;

  CallUiState _state = const CallUiState();
  CallUiState get state => _state;

  CallMediaEngine? _media;
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _tickTimer;
  final List<Map<String, dynamic>> _pendingCandidates = <Map<String, dynamic>>[];

  /// Our own candidates, held until the description that makes them useful has
  /// actually been sent. A candidate that reaches the other side before the
  /// offer has no call to attach to and would be dropped there.
  final List<Map<String, dynamic>> _localCandidates = <Map<String, dynamic>>[];
  bool _descriptionSent = false;
  String? _pendingOffer;
  bool _remoteDescriptionSet = false;
  bool _finishing = false;

  /// Starts a call to the other side of [chat].
  Future<void> dial(Chat chat) async {
    if (_state.busy) return;
    final peer = chat.peerIdentity;
    if (peer == null) {
      _set(_state.copyWith(phase: CallPhase.ended, reason: CallEndReason.failed, error: 'this chat has no single other side'));
      return;
    }
    final String callId = _newCallId();
    _resetTransient();
    _set(CallUiState(
      phase: CallPhase.dialing,
      callId: callId,
      chatId: chat.id,
      peerName: chat.title,
      incoming: false,
      speaker: true,
    ));
    try {
      final media = mediaFactory();
      _media = media;
      _wireMedia(media, chatId: chat.id, callId: callId);
      trace?.call('media engine attached');
      final iceConfig = await ice();
      _set(_state.copyWith(relayed: iceConfig.turnConfigured));
      trace?.call('ice config ready (turn=${iceConfig.turnConfigured})');
      final offer = await media.createOffer(iceConfig);
      trace?.call('offer created (${offer.length} chars of sdp)');
      await _send(chat.id, callId, CallSignal.offer, <String, dynamic>{
        'sdp': offer,
        'turn': iceConfig.turnConfigured,
      });
      trace?.call('offer posted to the relay');
      _descriptionSent = true;
      await _flushLocalCandidates();
      await media.setSpeaker(true);
    } on Object catch (error) {
      await _finish(CallEndReason.failed, notifyPeer: false, error: _plain(error));
      return;
    }
    _ringTimer = Timer(ringTimeout, () {
      unawaited(_finish(CallEndReason.missed, notifyPeer: true));
    });
  }

  /// Takes a call that is ringing.
  Future<void> accept() async {
    final offer = _pendingOffer;
    final chatId = _state.chatId;
    final callId = _state.callId;
    if (offer == null || chatId == null || callId == null) return;
    _ringTimer?.cancel();
    _set(_state.copyWith(phase: CallPhase.connecting));
    try {
      final media = mediaFactory();
      _media = media;
      _wireMedia(media, chatId: chatId, callId: callId);
      final iceConfig = await ice();
      _set(_state.copyWith(relayed: iceConfig.turnConfigured));
      trace?.call('callee: ice config ready');
      final answer = await media.acceptOffer(iceConfig, offer);
      trace?.call('callee: answer created');
      _remoteDescriptionSet = true;
      await _flushCandidates();
      await _send(chatId, callId, CallSignal.answer, <String, dynamic>{'sdp': answer});
      trace?.call('callee: answer posted to the relay');
      _descriptionSent = true;
      await _flushLocalCandidates();
      await media.setSpeaker(true);
    } on Object catch (error) {
      await _finish(CallEndReason.failed, notifyPeer: true, error: _plain(error));
      return;
    }
    _startConnectTimeout();
  }

  /// Refuses a ringing call.
  Future<void> decline() async {
    await _finish(CallEndReason.declined, notifyPeer: true);
  }

  /// Hangs up a call that is up, or stops one that is still dialing.
  Future<void> hangUp() async {
    final reason = _state.phase == CallPhase.connected ? CallEndReason.hangup : CallEndReason.missed;
    await _finish(reason, notifyPeer: true);
  }

  /// Clears the ended screen and goes back to idle.
  void dismiss() {
    if (_state.phase != CallPhase.ended) return;
    _resetTransient();
    _set(const CallUiState());
  }

  Future<void> toggleMute() async {
    final next = !_state.muted;
    _set(_state.copyWith(muted: next));
    await _media?.setMuted(next);
  }

  Future<void> toggleSpeaker() async {
    final next = !_state.speaker;
    _set(_state.copyWith(speaker: next));
    await _media?.setSpeaker(next);
  }

  /// Handles one signal that arrived inside the ratchet.
  /// Handles one call signal from [from], the identity the ratchet
  /// authenticated. A signal is acted on only when that identity is the other
  /// side of the chat it names: a call id is not a password, and the payload's
  /// claim about who sent it is worth nothing.
  Future<void> handleSignal(CallSignalMessage message, {required String from}) async {
    final chat = await db.chat(message.chatId);
    if (chat == null || chat.peerIdentity != from) return;
    switch (message.signal) {
      case CallSignal.offer:
        unawaited(_onOffer(message));
      case CallSignal.answer:
        unawaited(_onAnswer(message));
      case CallSignal.ice:
        unawaited(_onIce(message));
      case CallSignal.decline:
        unawaited(_onDecline(message));
      case CallSignal.hangup:
        unawaited(_onHangup(message));
    }
  }

  Future<void> _onOffer(CallSignalMessage message) async {
    if (_state.busy && _state.callId != message.callId) {
      // Already on another call: say so instead of ringing over it.
      await _send(message.chatId, message.callId, CallSignal.decline, <String, dynamic>{
        'reason': 'busy',
      });
      return;
    }
    if (_state.callId == message.callId && _state.phase != CallPhase.idle) return;
    final sdp = message.data['sdp'] as String?;
    if (sdp == null || sdp.isEmpty) return;
    _resetTransient();
    _pendingOffer = sdp;
    final chat = await db.chat(message.chatId);
    _set(CallUiState(
      phase: CallPhase.ringing,
      callId: message.callId,
      chatId: message.chatId,
      peerName: chat?.title ?? '',
      incoming: true,
      relayed: message.peerHasTurn,
    ));
    _ringTimer = Timer(ringTimeout, () {
      unawaited(_finish(CallEndReason.missed, notifyPeer: false));
    });
  }

  Future<void> _onAnswer(CallSignalMessage message) async {
    if (message.callId != _state.callId || _state.incoming) return;
    final sdp = message.data['sdp'] as String?;
    final media = _media;
    if (sdp == null || sdp.isEmpty || media == null) return;
    _ringTimer?.cancel();
    try {
      await media.setAnswer(sdp);
      _remoteDescriptionSet = true;
      await _flushCandidates();
    } on Object catch (error) {
      await _finish(CallEndReason.failed, notifyPeer: true, error: _plain(error));
      return;
    }
    if (_state.phase != CallPhase.connected) {
      _set(_state.copyWith(phase: CallPhase.connecting));
    }
    _startConnectTimeout();
  }

  Future<void> _onIce(CallSignalMessage message) async {
    if (message.callId != _state.callId) return;
    final media = _media;
    if (media == null || !_remoteDescriptionSet) {
      _pendingCandidates.add(message.data);
      return;
    }
    try {
      await media.addRemoteCandidate(message.data);
    } on Object {
      // A candidate that arrives too late is not a reason to drop the call.
    }
  }

  Future<void> _onDecline(CallSignalMessage message) async {
    if (message.callId != _state.callId) return;
    await _finish(CallEndReason.declined, notifyPeer: false);
  }

  Future<void> _onHangup(CallSignalMessage message) async {
    if (message.callId != _state.callId) return;
    final reason = message.data['reason'] as String? ?? CallEndReason.hangup;
    final mapped = reason == CallEndReason.declined ? CallEndReason.declined : CallEndReason.missed;
    await _finish(_state.phase == CallPhase.connected ? CallEndReason.hangup : mapped, notifyPeer: false);
  }

  /// Sends the candidates gathered before the offer or the answer went out.
  Future<void> _flushLocalCandidates() async {
    final queued = List<Map<String, dynamic>>.from(_localCandidates);
    _localCandidates.clear();
    for (final candidate in queued) {
      final chatId = _state.chatId;
      final callId = _state.callId;
      if (chatId == null || callId == null) continue;
      try {
        await _send(chatId, callId, CallSignal.ice, candidate);
      } on Object {
        // One lost candidate is not a lost call: ICE will pick another.
      }
    }
  }

  Future<void> _flushCandidates() async {
    final media = _media;
    if (media == null) return;
    final queued = List<Map<String, dynamic>>.from(_pendingCandidates);
    _pendingCandidates.clear();
    for (final candidate in queued) {
      try {
        await media.addRemoteCandidate(candidate);
      } on Object {
        // Same as above: one lost candidate is not a lost call.
      }
    }
  }

  void _wireMedia(CallMediaEngine media, {required String chatId, required String callId}) {
    media.onLocalCandidate = (Map<String, dynamic> candidate) {
      if (!_descriptionSent) {
        _localCandidates.add(candidate);
        return;
      }
      unawaited(_send(chatId, callId, CallSignal.ice, candidate));
    };
    media.onLinkState = (CallLinkState link) {
      switch (link) {
        case CallLinkState.connected:
          if (_state.phase != CallPhase.connected && !_finishing) {
            _ringTimer?.cancel();
            _connectTimer?.cancel();
            _set(_state.copyWith(phase: CallPhase.connected, startedAt: DateTime.now()));
            _startTicker();
          }
        case CallLinkState.failed:
          unawaited(_finish(CallEndReason.failed, notifyPeer: true));
        case CallLinkState.connecting:
        case CallLinkState.closed:
          break;
      }
    };
  }

  void _startConnectTimeout() {
    _connectTimer?.cancel();
    if (_state.phase == CallPhase.connected) return;
    _connectTimer = Timer(connectTimeout, () {
      unawaited(_finish(CallEndReason.failed, notifyPeer: true));
    });
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final started = _state.startedAt;
      if (started == null) return;
      _set(_state.copyWith(duration: DateTime.now().difference(started)));
    });
  }

  Future<void> _finish(String reason, {required bool notifyPeer, String? error}) async {
    if (_finishing) return;
    final current = _state;
    if (!current.busy) return;
    _finishing = true;
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _tickTimer?.cancel();
    final callId = current.callId;
    final chatId = current.chatId;
    if (notifyPeer && callId != null && chatId != null) {
      try {
        await _send(chatId, callId, CallSignal.hangup, <String, dynamic>{'reason': reason});
      } on Object {
        // The other side will time out on its own; the local call still ends.
      }
    }
    final seconds = current.startedAt == null ? 0 : DateTime.now().difference(current.startedAt!).inSeconds;
    final media = _media;
    _media = null;
    if (media != null) {
      try {
        await media.close();
      } on Object {
        // Releasing the microphone is best effort at this point.
      }
    }
    await _record(current, reason: reason, seconds: seconds);
    _set(current.copyWith(
      phase: CallPhase.ended,
      reason: reason,
      error: error,
      duration: Duration(seconds: seconds),
    ));
    _finishing = false;
    await onRowStored?.call();
  }

  /// Writes the call into the conversation, the same way a message is written,
  /// so the chat list and the chat both show it.
  Future<void> _record(CallUiState call, {required String reason, required int seconds}) async {
    final chatId = call.chatId;
    final callId = call.callId;
    if (chatId == null || callId == null) return;
    final message = Message(
      id: 'call-$callId',
      chatId: chatId,
      senderIdentity: selfIdentity,
      kind: MessageKind.call,
      body: jsonEncode(<String, dynamic>{
        'dir': call.incoming ? 'in' : 'out',
        'secs': seconds,
        'reason': reason,
      }),
      sentAt: DateTime.now(),
      receivedAt: call.incoming ? DateTime.now() : null,
      status: MessageStatus.sent,
      outgoing: !call.incoming,
    );
    try {
      await db.insertMessage(message);
    } on Object {
      // A call that happened is still a call that happened; a failed write must
      // not turn into a crash on the end screen.
    }
  }

  Future<void> _send(String chatId, String callId, String signal, Map<String, dynamic> data) async {
    await sendSignal(chatId, callId, signal, data);
  }

  void _resetTransient() {
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _tickTimer?.cancel();
    _pendingCandidates.clear();
    _localCandidates.clear();
    _descriptionSent = false;
    _pendingOffer = null;
    _remoteDescriptionSet = false;
    _finishing = false;
  }

  void _set(CallUiState next) {
    _state = next;
    notifyListeners();
  }

  String _newCallId() {
    final random = Random.secure();
    final bytes = List<int>.generate(12, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String _plain(Object error) {
    final text = error.toString();
    return text.length > 180 ? text.substring(0, 180) : text;
  }

  @override
  void dispose() {
    _resetTransient();
    unawaited(_media?.close());
    _media = null;
    super.dispose();
  }
}
