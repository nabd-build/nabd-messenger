// The audio side of a call, behind one small interface.
//
// Two implementations exist: the real one on WebRTC, and a fake used by the
// tests so the call state machine can be exercised without a microphone. The
// real one is deliberately thin: it owns the peer connection, the microphone
// and the speaker, and it says nothing about who is calling whom.
//
// DTLS-SRTP is not something this file turns on: it is what WebRTC always does
// for an audio track, so the media is end to end encrypted and the relay (or a
// TURN server, if one is configured) only ever forwards ciphertext.
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'call_signals.dart';

/// How the media link is doing, in the app's own words.
enum CallLinkState { connecting, connected, failed, closed }

/// What the media link has actually carried. Used by the call screen and by the
/// self test, which prints these numbers instead of claiming a call works.
class CallMediaStats {
  const CallMediaStats({
    required this.bytesSent,
    required this.bytesReceived,
    required this.link,
    this.selectedPair,
  });

  final int bytesSent;
  final int bytesReceived;
  final CallLinkState link;

  /// The candidate pair ICE settled on, for example `host` or `relay`, or null
  /// when ICE has not chosen one yet.
  final String? selectedPair;
}

/// The audio side of one call.
abstract class CallMediaEngine {
  /// Sets up the microphone and produces the SDP offer that starts a call.
  Future<String> createOffer(IceConfig ice);

  /// Sets up the microphone, takes the caller's offer and returns the answer.
  Future<String> acceptOffer(IceConfig ice, String offerSdp);

  /// Applies the callee's answer.
  Future<void> setAnswer(String sdp);

  /// Adds one candidate from the other side. Safe to call before the remote
  /// description is set: the controller holds those back until it is.
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate);

  /// Called for every candidate this side gathers.
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  /// Called whenever the media link changes state.
  void Function(CallLinkState state)? onLinkState;

  /// Mutes or unmutes the microphone without tearing the call down.
  Future<void> setMuted(bool muted);

  /// Routes the call audio to the loudspeaker or back to the earpiece.
  Future<void> setSpeaker(bool on);

  /// What the link has carried so far.
  Future<CallMediaStats> stats();

  /// Ends the call and releases the microphone.
  Future<void> close();
}

/// The real engine: WebRTC with an audio-only stream.
class WebRtcCallMedia implements CallMediaEngine {
  /// Where the device steps are reported, when somebody is watching.
  void Function(String step)? onTrace;

  rtc.RTCPeerConnection? _pc;
  rtc.MediaStream? _stream;
  bool _closed = false;

  @override
  void Function(Map<String, dynamic> candidate)? onLocalCandidate;

  @override
  void Function(CallLinkState state)? onLinkState;

  Future<rtc.RTCPeerConnection> _open(IceConfig ice) async {
    final existing = _pc;
    if (existing != null) return existing;
    onTrace?.call('opening a peer connection');
    final pc = await rtc.createPeerConnection(<String, dynamic>{
      'iceServers': ice.servers,
      'sdpSemantics': 'unified-plan',
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      'iceTransportPolicy': 'all',
    });
    pc.onIceCandidate = (rtc.RTCIceCandidate candidate) {
      final value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      onLocalCandidate?.call(<String, dynamic>{
        'candidate': value,
        'mid': candidate.sdpMid,
        'line': candidate.sdpMLineIndex,
      });
    };
    pc.onConnectionState = (rtc.RTCPeerConnectionState state) {
      final mapped = switch (state) {
        rtc.RTCPeerConnectionState.RTCPeerConnectionStateConnected => CallLinkState.connected,
        rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed => CallLinkState.failed,
        rtc.RTCPeerConnectionState.RTCPeerConnectionStateClosed => CallLinkState.closed,
        _ => CallLinkState.connecting,
      };
      _lastLink = mapped;
      onLinkState?.call(mapped);
    };
    _pc = pc;
    onTrace?.call('peer connection open, capturing the microphone');
    await _openMicrophone(pc);
    onTrace?.call('microphone captured');
    return pc;
  }

  /// Captures the microphone once and attaches it to the peer connection. Echo
  /// cancellation and noise suppression are on: a phone held to an ear without
  /// them is unusable.
  Future<void> _openMicrophone(rtc.RTCPeerConnection pc) async {
    if (_stream != null) return;
    final stream = await rtc.navigator.mediaDevices.getUserMedia(<String, dynamic>{
      'audio': <String, dynamic>{
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
        'googAutoGainControl': true,
        'googEchoCancellation': true,
        'googNoiseSuppression': true,
      },
      'video': false,
    });
    _stream = stream;
    for (final rtc.MediaStreamTrack track in stream.getAudioTracks()) {
      await pc.addTrack(track, stream);
    }
  }

  @override
  Future<String> createOffer(IceConfig ice) async {
    final pc = await _open(ice);
    final offer = await pc.createOffer(<String, dynamic>{});
    await pc.setLocalDescription(offer);
    return offer.sdp ?? '';
  }

  @override
  Future<String> acceptOffer(IceConfig ice, String offerSdp) async {
    final pc = await _open(ice);
    await pc.setRemoteDescription(rtc.RTCSessionDescription(offerSdp, 'offer'));
    final answer = await pc.createAnswer(<String, dynamic>{});
    await pc.setLocalDescription(answer);
    return answer.sdp ?? '';
  }

  @override
  Future<void> setAnswer(String sdp) async {
    final pc = _pc;
    if (pc == null) throw StateError('no peer connection to answer');
    await pc.setRemoteDescription(rtc.RTCSessionDescription(sdp, 'answer'));
  }

  @override
  Future<void> addRemoteCandidate(Map<String, dynamic> candidate) async {
    final pc = _pc;
    if (pc == null) return;
    final value = candidate['candidate'] as String?;
    if (value == null || value.isEmpty) return;
    await pc.addCandidate(rtc.RTCIceCandidate(
      value,
      candidate['mid'] as String?,
      (candidate['line'] as num?)?.toInt(),
    ));
  }

  @override
  Future<void> setMuted(bool muted) async {
    final stream = _stream;
    if (stream == null) return;
    for (final rtc.MediaStreamTrack track in stream.getAudioTracks()) {
      track.enabled = !muted;
    }
  }

  @override
  Future<void> setSpeaker(bool on) async {
    await rtc.Helper.setSpeakerphoneOn(on);
  }

  @override
  Future<CallMediaStats> stats() async {
    final pc = _pc;
    if (pc == null) {
      return const CallMediaStats(bytesSent: 0, bytesReceived: 0, link: CallLinkState.closed);
    }
    var sent = 0;
    var received = 0;
    String? pair;
    try {
      final reports = await pc.getStats();
      for (final report in reports) {
        final Map<dynamic, dynamic> values = report.values;
        final type = report.type;
        if (type == 'outbound-rtp') {
          final kind = values['kind'] ?? values['mediaType'];
          if (kind == null || kind == 'audio') sent += _int(values['bytesSent']);
        } else if (type == 'inbound-rtp') {
          final kind = values['kind'] ?? values['mediaType'];
          if (kind == null || kind == 'audio') received += _int(values['bytesReceived']);
        } else if (type == 'candidate-pair') {
          final state = values['state'];
          if (state == 'succeeded' && values['nominated'] == true) {
            pair = '${values['localCandidateId'] ?? ''}->${values['remoteCandidateId'] ?? ''}';
          }
        }
      }
    } on Object {
      // Stats are a report, never a reason to fail a call.
    }
    return CallMediaStats(
      bytesSent: sent,
      bytesReceived: received,
      link: _lastLink,
      selectedPair: pair,
    );
  }

  CallLinkState _lastLink = CallLinkState.connecting;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _lastLink = CallLinkState.closed;
    final stream = _stream;
    _stream = null;
    if (stream != null) {
      for (final rtc.MediaStreamTrack track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    }
    final pc = _pc;
    _pc = null;
    if (pc != null) {
      await pc.close();
      await pc.dispose();
    }
  }

  static int _int(Object? value) => value is num ? value.toInt() : 0;
}
