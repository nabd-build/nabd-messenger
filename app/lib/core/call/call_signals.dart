// Call signalling, carried inside the same sealed ratchet as a message.
//
// There is no second service and no second connection: an offer, an answer, an
// ICE candidate and a hang-up are ordinary payloads addressed to one contact,
// sealed by the same Double Ratchet as a text message. The relay only ever sees
// ciphertext, and the media itself never touches it.
//
// The payload shape is fixed by docs/CALLS.md, so a second implementation can
// interoperate without reading this file.
import '../protocol/wire.dart';

/// The signals this app sends and understands.
abstract final class CallSignal {
  /// Caller to callee: here is my session description and my media.
  static const String offer = 'offer';

  /// Callee to caller: accepted, here is my session description.
  static const String answer = 'answer';

  /// Either side, any time: one ICE candidate.
  static const String ice = 'ice';

  /// Callee to caller: I will not take this call.
  static const String decline = 'decline';

  /// Either side: the call is over. Carries a reason.
  static const String hangup = 'hangup';

  /// Every signal this version understands. Anything else is ignored, so a
  /// newer peer cannot crash an older one.
  static const Set<String> known = <String>{offer, answer, ice, decline, hangup};
}

/// Why a call ended, as it travels in a hang-up and as it is stored locally.
abstract final class CallEndReason {
  /// The person hung up while the call was up.
  static const String hangup = 'hangup';

  /// Nobody answered in time.
  static const String missed = 'missed';

  /// The callee refused it.
  static const String declined = 'declined';

  /// The network never came up.
  static const String failed = 'failed';
}

/// One signalling message, decoded from a ratchet payload.
class CallSignalMessage {
  const CallSignalMessage({
    required this.chatId,
    required this.callId,
    required this.signal,
    required this.data,
  });

  final String chatId;
  final String callId;
  final String signal;
  final Map<String, dynamic> data;

  Map<String, dynamic> toPayload() => callPayload(
        chatId: chatId,
        callId: callId,
        signal: signal,
        data: data,
      );

  /// Reads a payload that arrived inside the ratchet. Returns null when it is
  /// not a call signal this version understands, so the caller can ignore it.
  static CallSignalMessage? fromPayload(Map<String, dynamic> payload) {
    if (payload['k'] != PayloadKind.call) return null;
    final chatId = payload['c'] as String? ?? '';
    final callId = payload['id'] as String? ?? '';
    final signal = payload['s'] as String? ?? '';
    if (chatId.isEmpty || callId.isEmpty) return null;
    if (!CallSignal.known.contains(signal)) return null;
    final raw = payload['d'];
    return CallSignalMessage(
      chatId: chatId,
      callId: callId,
      signal: signal,
      data: raw is Map<String, dynamic> ? raw : const <String, dynamic>{},
    );
  }

  /// True when the offer was made by a peer that also has a TURN relay to
  /// offer, which is what makes a relayed call possible when a direct path
  /// fails.
  bool get peerHasTurn => data['turn'] == true;
}

/// The ICE servers a call may use.
///
/// Free STUN is the default: it costs nothing, needs no account, and is enough
/// whenever the two phones can reach each other directly. TURN is opt-in,
/// because the only free relays that work today are ones a person runs
/// themselves.
class IceConfig {
  const IceConfig({required this.servers, this.turnConfigured = false});

  /// The `iceServers` list handed to WebRTC.
  final List<Map<String, dynamic>> servers;

  /// True when at least one TURN relay is configured. Shown in the call screen
  /// and in the docs so nobody has to guess whether a failed call could have
  /// been relayed.
  final bool turnConfigured;

  /// Free, no account, no key.
  static const List<String> stunUrls = <String>[
    'stun:stun.cloudflare.com:3478',
    'stun:stun.l.google.com:19302',
  ];

  /// STUN only: what a call uses unless a TURN relay is configured.
  static const IceConfig stunOnly = IceConfig(
    servers: <Map<String, dynamic>>[
      <String, dynamic>{'urls': 'stun:stun.cloudflare.com:3478'},
      <String, dynamic>{'urls': 'stun:stun.l.google.com:19302'},
    ],
  );

  /// STUN plus one TURN relay the person configured themselves.
  factory IceConfig.withTurn({
    required String url,
    required String username,
    required String credential,
  }) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return stunOnly;
    final urls = trimmed
        .split(RegExp(r'[\s,]+'))
        .where((String u) => u.isNotEmpty)
        .toList();
    return IceConfig(
      servers: <Map<String, dynamic>>[
        for (final String stun in stunUrls) <String, dynamic>{'urls': stun},
        <String, dynamic>{
          'urls': urls.length == 1 ? urls.first : urls,
          'username': username,
          'credential': credential,
        },
      ],
      turnConfigured: true,
    );
  }
}
