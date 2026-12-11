// The whole call, both sides, with a fake microphone and a wire between two
// controllers. Everything except the audio and the relay is the real code: the
// same state machine, the same signals, the same rows written to the database.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/call/call_controller.dart';
import 'package:nabd/core/call/call_row.dart';
import 'package:nabd/core/call/call_signals.dart';
import 'package:nabd/core/call/media_engine.dart';
import 'package:nabd/core/db/database.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A microphone that does what the test tells it to.
class FakeMedia implements CallMediaEngine {
  FakeMedia(this.label);

  final String label;
  bool closed = false;
  bool muted = false;
  bool speaker = false;
  String? receivedOffer;
  String? receivedAnswer;
  final List<Map<String, dynamic>> remoteCandidates = <Map<String, dynamic>>[];

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  @override
  void Function(CallLinkState state)? onLinkState;

  @override
  Future<String> createOffer(IceConfig ice) async {
    onLocalCandidate?.call(<String, dynamic>{'candidate': 'candidate:$label:1', 'mid': '0', 'line': 0});
    return 'offer from $label';
  }

  @override
  Future<String> acceptOffer(IceConfig ice, String offerSdp) async {
    receivedOffer = offerSdp;
    onLocalCandidate?.call(<String, dynamic>{'candidate': 'candidate:$label:2', 'mid': '0', 'line': 0});
    return 'answer from $label';
  }

  @override
  Future<void> setAnswer(String sdp) async {
    receivedAnswer = sdp;
  }

  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async {
    remoteCandidates.add(candidate);
  }

  @override
  Future<void> setMuted(bool value) async {
    muted = value;
  }

  @override
  Future<void> setSpeaker(bool on) async {
    speaker = on;
  }

  @override
  Future<CallMediaStats> stats() async => CallMediaStats(
        bytesSent: 1200,
        bytesReceived: 900,
        link: closed ? CallLinkState.closed : CallLinkState.connected,
      );

  @override
  Future<void> close() async {
    closed = true;
    onLinkState?.call(CallLinkState.closed);
  }

  /// What ICE and DTLS coming up looks like to the controller.
  void connect() => onLinkState?.call(CallLinkState.connected);

  /// What a network that never comes up looks like.
  void fail() => onLinkState?.call(CallLinkState.failed);
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

/// Waits for a state the call reaches after a few asynchronous hops (a signal,
/// a database write, closing the microphone).
Future<void> waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 3)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('condition never became true');
}

void main() {
  setUpAll(sqfliteFfiInit);

  late NabdDatabase callerDb;
  late NabdDatabase calleeDb;
  late FakeMedia callerMedia;
  late FakeMedia calleeMedia;
  late CallController caller;
  late CallController callee;
  late List<CallSignalMessage> delivered;

  Future<void> build({Duration ringTimeout = const Duration(seconds: 40), Duration connectTimeout = const Duration(seconds: 25)}) async {
    callerDb = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    calleeDb = await NabdDatabase.openInMemory(factory: databaseFactoryFfi);
    callerMedia = FakeMedia('caller');
    calleeMedia = FakeMedia('callee');
    delivered = <CallSignalMessage>[];
    Future<void> deliver(CallController target, String chatId, String callId, String signal, Map<String, dynamic> data) async {
      final message = CallSignalMessage(chatId: chatId, callId: callId, signal: signal, data: data);
      delivered.add(message);
      await target.handleSignal(message, from: target == callee ? 'alice-key' : 'bob-key');
      await settle();
    }

    caller = CallController(
      db: callerDb,
      selfIdentity: 'alice',
      sendSignal: (String chatId, String callId, String signal, Map<String, dynamic> data) =>
          deliver(callee, chatId, callId, signal, data),
      mediaFactory: () => callerMedia,
      ice: () async => IceConfig.stunOnly,
      ringTimeout: ringTimeout,
      connectTimeout: connectTimeout,
    );
    callee = CallController(
      db: calleeDb,
      selfIdentity: 'bob',
      sendSignal: (String chatId, String callId, String signal, Map<String, dynamic> data) =>
          deliver(caller, chatId, callId, signal, data),
      mediaFactory: () => calleeMedia,
      ice: () async => IceConfig.stunOnly,
      ringTimeout: ringTimeout,
      connectTimeout: connectTimeout,
    );
    for (final NabdDatabase db in <NabdDatabase>[callerDb, calleeDb]) {
      await db.upsertChat(Chat(
        id: 'chat-1',
        personaIndex: 0,
        kind: 'direct',
        peerIdentity: db == callerDb ? 'bob-key' : 'alice-key',
        title: db == callerDb ? 'Bob' : 'Alice',
        createdAt: DateTime.now(),
      ));
    }
  }

  Chat chatFor(NabdDatabase db) => Chat(
        id: 'chat-1',
        personaIndex: 0,
        kind: 'direct',
        peerIdentity: db == callerDb ? 'bob-key' : 'alice-key',
        title: db == callerDb ? 'Bob' : 'Alice',
        createdAt: DateTime.now(),
      );

  test('a call is dialled, answered, connected, muted and hung up', () async {
    await build();
    final chat = chatFor(callerDb);

    await caller.dial(chat);
    await settle();
    expect(caller.state.phase, CallPhase.dialing);
    expect(callee.state.phase, CallPhase.ringing);
    expect(callee.state.incoming, isTrue);
    expect(callee.state.peerName, 'Alice');
    expect(callerMedia.receivedAnswer, isNull);

    await callee.accept();
    await settle();
    expect(calleeMedia.receivedOffer, 'offer from caller');
    expect(callerMedia.receivedAnswer, 'answer from callee');
    expect(caller.state.phase, CallPhase.connecting);

    // ICE candidates crossed both ways while the descriptions were being set.
    expect(calleeMedia.remoteCandidates, isNotEmpty);
    expect(callerMedia.remoteCandidates, isNotEmpty);

    calleeMedia.connect();
    callerMedia.connect();
    await settle();
    expect(caller.state.phase, CallPhase.connected);
    expect(callee.state.phase, CallPhase.connected);
    expect(caller.state.startedAt, isNotNull);

    await caller.toggleMute();
    expect(caller.state.muted, isTrue);
    expect(callerMedia.muted, isTrue);
    await caller.toggleMute();
    expect(callerMedia.muted, isFalse);

    await caller.toggleSpeaker();
    expect(callerMedia.speaker, isFalse);

    await caller.hangUp();
    await waitFor(() => callee.state.phase == CallPhase.ended);
    expect(caller.state.phase, CallPhase.ended);
    expect(caller.state.reason, CallEndReason.hangup);
    expect(callerMedia.closed, isTrue);
    expect(callee.state.phase, CallPhase.ended);
    expect(callee.state.reason, CallEndReason.hangup);

    // Both sides wrote the call into the conversation, from their own side.
    final callerRows = await callerDb.messages('chat-1');
    final calleeRows = await calleeDb.messages('chat-1');
    expect(callerRows, hasLength(1));
    expect(calleeRows, hasLength(1));
    expect(callerRows.first.kind, MessageKind.call);
    expect(callerRows.first.outgoing, isTrue);
    expect(calleeRows.first.outgoing, isFalse);
    final row = CallRow.parse(callerRows.first.body)!;
    expect(row.outgoing, isTrue);
    expect(row.reason, CallEndReason.hangup);

    caller.dismiss();
    expect(caller.state.phase, CallPhase.idle);
    expect(caller.state.callId, isNull);
  });

  test('declining reaches the caller and both sides record it', () async {
    await build();
    await caller.dial(chatFor(callerDb));
    await settle();
    await callee.decline();
    await settle();

    expect(callee.state.phase, CallPhase.ended);
    expect(callee.state.reason, CallEndReason.declined);
    expect(caller.state.phase, CallPhase.ended);
    expect(caller.state.reason, CallEndReason.declined);

    final callerRow = CallRow.parse((await callerDb.messages('chat-1')).single.body)!;
    expect(callerRow.reason, CallEndReason.declined);
    expect(callerRow.outgoing, isTrue);
    final calleeRow = CallRow.parse((await calleeDb.messages('chat-1')).single.body)!;
    expect(calleeRow.outgoing, isFalse);
  });

  test('nobody answering ends the call as missed on both sides', () async {
    await build(ringTimeout: const Duration(milliseconds: 40));
    await caller.dial(chatFor(callerDb));
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await settle();

    expect(caller.state.phase, CallPhase.ended);
    expect(caller.state.reason, CallEndReason.missed);
    expect(callee.state.phase, CallPhase.ended);
    expect(callee.state.reason, CallEndReason.missed);

    final missed = CallRow.parse((await calleeDb.messages('chat-1')).single.body)!;
    expect(missed.missed, isTrue);
    expect(missed.label(L10n('en')), 'Missed call');
    final unanswered = CallRow.parse((await callerDb.messages('chat-1')).single.body)!;
    expect(unanswered.unanswered, isTrue);
    expect(unanswered.label(L10n('en')), 'Call, no answer');
  });

  test('a second call while one is ringing is refused, not rung over', () async {
    await build();
    await caller.dial(chatFor(callerDb));
    await settle();
    expect(callee.state.phase, CallPhase.ringing);

    // A third identity calls the same phone while it is already ringing.
    await callee.handleSignal(
      CallSignalMessage(
        chatId: 'chat-1',
        callId: 'other-call',
        signal: CallSignal.offer,
        data: <String, dynamic>{'sdp': 'offer from a third phone'},
      ),
      from: 'alice-key',
    );
    await settle();

    expect(callee.state.callId, isNot('other-call'));
    expect(callee.state.phase, CallPhase.ringing);
    final decline = delivered.where((CallSignalMessage m) => m.callId == 'other-call' && m.signal == CallSignal.decline);
    expect(decline, hasLength(1));
  });

  test('a link that fails ends the call and says so', () async {
    await build();
    await caller.dial(chatFor(callerDb));
    await settle();
    await callee.accept();
    await settle();
    callerMedia.fail();
    await waitFor(() => caller.state.phase == CallPhase.ended);

    expect(caller.state.phase, CallPhase.ended);
    expect(caller.state.reason, CallEndReason.failed);
    expect(CallRow.parse((await callerDb.messages('chat-1')).single.body)!.failed, isTrue);
  });

  test('hanging up while it is still ringing is not a connected call', () async {
    await build();
    await caller.dial(chatFor(callerDb));
    await settle();
    await caller.hangUp();
    await waitFor(() => callee.state.phase == CallPhase.ended);

    expect(caller.state.phase, CallPhase.ended);
    expect(caller.state.reason, CallEndReason.missed);
    expect(caller.state.duration, Duration.zero);
    expect(callee.state.phase, CallPhase.ended);
    final row = CallRow.parse((await calleeDb.messages('chat-1')).single.body)!;
    expect(row.missed, isTrue);
  });

  test('a signal from somebody who is not the other side of the chat is ignored', () async {
    await build();
    await caller.dial(chatFor(callerDb));
    await settle();
    expect(callee.state.phase, CallPhase.ringing);

    await callee.handleSignal(
      CallSignalMessage(
        chatId: 'chat-1',
        callId: callee.state.callId ?? "",
        signal: CallSignal.hangup,
        data: <String, dynamic>{},
      ),
      from: 'a-third-identity',
    );
    await settle();

    expect(callee.state.phase, CallPhase.ringing, reason: 'H9: only the chat peer may end this call');
  });
}
