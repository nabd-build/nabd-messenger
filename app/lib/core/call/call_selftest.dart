// A real call, run by one phone against itself.
//
// Two identities, two real WebRTC peer connections, real audio capture, and the
// signalling crossing the actual relay inside the app's own sealed ratchets.
// Nothing here is a mock: the only thing that is not real is that both ends live
// in one process on one device, which is what lets a person with a single phone
// prove that a call connects at all.
//
// Every stage is printed with a NABD-CALL prefix so a device log can be read as
// a record of what happened, rather than a screenshot of a ringing screen.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../crypto/bytes.dart';
import '../crypto/keys.dart';
import '../db/database.dart';
import '../models/models.dart';
import '../net/relay_client.dart';
import '../protocol/wire.dart';
import '../sync/session_manager.dart';
import 'call_controller.dart';
import 'call_signals.dart';
import 'media_engine.dart';

/// One line of the call self test.
class CallStage {
  const CallStage(this.label, this.ok, this.detail);

  final String label;
  final bool ok;
  final String detail;
}

/// What the call self test found.
class CallSelfTestReport {
  const CallSelfTestReport({
    required this.stages,
    required this.elapsed,
    this.bytesSent = 0,
    this.bytesReceived = 0,
  });

  final List<CallStage> stages;
  final Duration elapsed;
  final int bytesSent;
  final int bytesReceived;

  bool get connected => stages.any((CallStage s) => s.label == 'Connected' && s.ok);
  bool get allPassed => stages.every((CallStage s) => s.ok);

  /// The lines this test printed, in order.
  List<String> get lines => <String>[
        for (final CallStage stage in stages)
          'NABD-CALL ${stage.ok ? 'ok  ' : 'FAIL'} ${stage.label}: ${stage.detail}',
      ];
}

/// Runs one call between two identities through [relayUrl].
class CallSelfTest {
  CallSelfTest({
    required this.relayUrl,
    this.networkTimeout = const Duration(seconds: 30),
    this.log,
  });

  final String relayUrl;
  final Duration networkTimeout;

  /// How long one step may take before it is named as the step that failed.
  /// Short on purpose: a hang is the thing being looked for, so waiting four
  /// minutes to say "something" is worse than waiting forty-five seconds to say
  /// which step.
  static const Duration stepTimeout = Duration(seconds: 45);

  /// Where each stage is printed. Defaults to the device log.
  final void Function(String line)? log;

  Future<CallSelfTestReport> run() async {
    final started = DateTime.now();
    final stages = <CallStage>[];
    final void Function(String line) emit = log ?? debugPrint;
    void stage(String label, bool ok, String detail) {
      stages.add(CallStage(label, ok, detail));
      emit('NABD-CALL ${ok ? 'ok  ' : 'FAIL'} $label: $detail');
    }

    const String chatId = 'call-selftest';
    final seed = generateMasterSeed();
    final alice = await PersonaKeys.derive(seed, 0);
    final bob = await PersonaKeys.derive(seed, 1);
    final dbA = await NabdDatabase.openInMemory();
    final dbB = await NabdDatabase.openInMemory();
    final relayA = RelayClient(baseUrl: relayUrl);
    final relayB = RelayClient(baseUrl: relayUrl);
    final mediaA = WebRtcCallMedia();
    final mediaB = WebRtcCallMedia();
    CallController? caller;
    CallController? callee;
    final timers = <Timer>[];
    var running = true;

    try {
      await dbA.upsertChat(Chat(
        id: chatId,
        personaIndex: 0,
        kind: 'direct',
        peerIdentity: bob.identity,
        title: 'Self test caller',
        createdAt: DateTime.now(),
      ));
      await dbB.upsertChat(Chat(
        id: chatId,
        personaIndex: 0,
        kind: 'direct',
        peerIdentity: alice.identity,
        title: 'Self test callee',
        createdAt: DateTime.now(),
      ));

      final peerA = _Peer(
        name: 'A',
        keys: alice,
        db: dbA,
        relay: relayA,
        peerIdentity: bob.identity,
        log: emit,
      );
      final peerB = _Peer(
        name: 'B',
        keys: bob,
        db: dbB,
        relay: relayB,
        peerIdentity: alice.identity,
        log: emit,
      );

      await _step('Published A', peerA.start);
      await _step('Published B', peerB.start);
      stage('Identities', true, 'two identities published their prekey bundles');

      mediaA.onTrace = (String step) => emit('NABD-CALL step A: $step');
      mediaB.onTrace = (String step) => emit('NABD-CALL step B: $step');
      caller = CallController(
        db: dbA,
        selfIdentity: alice.identity,
        sendSignal: peerA.send,
        mediaFactory: () => mediaA,
        ice: () async => IceConfig.stunOnly,
        ringTimeout: const Duration(seconds: 30),
        connectTimeout: const Duration(seconds: 25),
        trace: (String step) => emit('NABD-CALL step A: $step'),
      );
      callee = CallController(
        db: dbB,
        selfIdentity: bob.identity,
        sendSignal: peerB.send,
        mediaFactory: () => mediaB,
        ice: () async => IceConfig.stunOnly,
        ringTimeout: const Duration(seconds: 30),
        connectTimeout: const Duration(seconds: 25),
        trace: (String step) => emit('NABD-CALL step B: $step'),
      );

      // Poll both sides the way the app does while a call is live.
      timers.add(Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (running) unawaited(peerA.poll(callee!));
      }));
      timers.add(Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (running) unawaited(peerB.poll(caller!));
      }));

      await _step('Dialled', () => caller!.dial(Chat(
            id: chatId,
            personaIndex: 0,
            kind: 'direct',
            peerIdentity: bob.identity,
            title: 'Self test callee',
            createdAt: DateTime.now(),
          )));
      stage('Dialled', caller.state.phase == CallPhase.dialing, 'offer sealed and posted to the relay');

      await _step(
        'Rang',
        () => _waitFor(() => callee!.state.phase == CallPhase.ringing, stepTimeout),
      );
      stage('Rang', true, 'the other identity rang from the signal it read out of the relay');

      await _step('Answered', () => callee!.accept());
      stage('Answered', callee.state.phase == CallPhase.connecting, 'answer sealed and posted back');

      await _step(
        'Connected',
        () => _waitFor(
          () => caller!.state.phase == CallPhase.connected && callee!.state.phase == CallPhase.connected,
          stepTimeout,
        ),
      );
      stage(
        'Connected',
        true,
        'ICE and DTLS came up on both ends after ${DateTime.now().difference(started).inMilliseconds} ms',
      );

      // Let media flow for a few seconds, then read what actually crossed.
      await Future<void>.delayed(const Duration(seconds: 6));
      final statsA = await mediaA.stats();
      final statsB = await mediaB.stats();
      final sent = statsA.bytesSent + statsB.bytesSent;
      final received = statsA.bytesReceived + statsB.bytesReceived;
      stage(
        'Media',
        sent > 0 || received > 0,
        'bytes sent $sent, bytes received $received, '
            'A link ${statsA.link.name}, B link ${statsB.link.name}',
      );

      await caller.hangUp();
      await _waitFor(
        () => caller!.state.phase == CallPhase.ended && callee!.state.phase == CallPhase.ended,
        const Duration(seconds: 10),
      );
      final rowsA = await dbA.messages(chatId);
      final rowsB = await dbB.messages(chatId);
      stage(
        'Hung up',
        rowsA.length == 1 && rowsB.length == 1,
        'both sides wrote one call row (${rowsA.length} and ${rowsB.length})',
      );

      return CallSelfTestReport(
        stages: stages,
        elapsed: DateTime.now().difference(started),
        bytesSent: sent,
        bytesReceived: received,
      );
    } on Object catch (error) {
      stage('Call', false, _plain(error));
      return CallSelfTestReport(
        stages: stages,
        elapsed: DateTime.now().difference(started),
      );
    } finally {
      running = false;
      for (final Timer timer in timers) {
        timer.cancel();
      }
      caller?.dispose();
      callee?.dispose();
      await mediaA.close();
      await mediaB.close();
      relayA.close();
      relayB.close();
      await dbA.close();
      await dbB.close();
    }
  }

  /// Runs one step, and if it does not finish in [stepTimeout] says so by name.
  Future<void> _step(String name, Future<void> Function() body) async {
    try {
      await body().timeout(stepTimeout);
    } on TimeoutException {
      throw TimeoutException('step "$name" did not finish in ${stepTimeout.inSeconds}s');
    }
  }

  Future<void> _waitFor(bool Function() condition, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('the call did not reach the expected state in ${timeout.inSeconds}s');
  }

  static String _plain(Object error) {
    final text = error.toString();
    return text.length > 200 ? text.substring(0, 200) : text;
  }
}

/// One identity on the relay, with its own database, keys and session store.
class _Peer {
  _Peer({
    required this.name,
    required this.keys,
    required this.db,
    required this.relay,
    required this.peerIdentity,
    required this.log,
  }) : sessions = SessionManager(db: db, personaIndex: 0, keys: keys);

  final String name;
  final PersonaKeys keys;
  final NabdDatabase db;
  final RelayClient relay;
  final String peerIdentity;
  final void Function(String line) log;
  final SessionManager sessions;

  bool _polling = false;

  Future<void> start() async {
    await relay.authenticate(keys.signing);
    await sessions.publishBundle(relay);
  }

  /// Seals one call signal and posts it, the same way a message goes out.
  Future<void> send(String chatId, String callId, String signal, Map<String, dynamic> data) async {
    final sealed = await sessions.seal(
      relay: relay,
      peerIdentity: peerIdentity,
      chatId: chatId,
      payload: callPayload(chatId: chatId, callId: callId, signal: signal, data: data),
    );
    await relay.sendEnvelope(to: peerIdentity, id: newNabdId(), ciphertext: sealed);
  }

  /// Reads whatever is waiting and hands any call signal to [target].
  Future<void> poll(CallController target) async {
    if (_polling) return;
    _polling = true;
    try {
      final envelopes = await relay.fetchEnvelopes();
      if (envelopes.isEmpty) return;
      final acked = <String>[];
      for (final envelope in envelopes) {
        try {
          final opened = await sessions.open(WireEnvelope.decode(envelope.ciphertext));
          final message = CallSignalMessage.fromPayload(opened.payload);
          if (message != null) target.handleSignal(message, from: opened.peerIdentity);
        } on Object catch (error) {
          log('NABD-CALL warn $name could not open an envelope: $error');
        }
        acked.add(envelope.id);
      }
      await relay.ackEnvelopes(acked);
    } on SocketException {
      // Offline for a moment: the next tick tries again.
    } on Object catch (error) {
      log('NABD-CALL warn $name poll failed: $error');
    } finally {
      _polling = false;
    }
  }
}
