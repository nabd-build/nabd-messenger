// The call signalling payloads: what a newer peer may send that this one has to
// ignore, and what the ICE configuration looks like with and without a relay.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/call/call_signals.dart';
import 'package:nabd/core/protocol/wire.dart';

void main() {
  group('call signals', () {
    test('a signal survives the trip through a ratchet payload', () {
      const message = CallSignalMessage(
        chatId: 'chat-1',
        callId: 'call-1',
        signal: CallSignal.offer,
        data: <String, dynamic>{'sdp': 'v=0', 'turn': true},
      );
      final decoded = CallSignalMessage.fromPayload(message.toPayload());
      expect(decoded, isNotNull);
      expect(decoded!.chatId, 'chat-1');
      expect(decoded.callId, 'call-1');
      expect(decoded.signal, CallSignal.offer);
      expect(decoded.data['sdp'], 'v=0');
      expect(decoded.peerHasTurn, isTrue);
    });

    test('a text payload is not a call signal', () {
      final payload = textPayload(chatId: 'chat-1', messageId: 'm1', body: 'hello');
      expect(CallSignalMessage.fromPayload(payload), isNull);
    });

    test('an unknown signal is ignored rather than crashing an older peer', () {
      final payload = callPayload(
        chatId: 'chat-1',
        callId: 'call-1',
        signal: 'video-upgrade',
        data: const <String, dynamic>{},
      );
      expect(CallSignalMessage.fromPayload(payload), isNull);
    });

    test('a signal with no call id is ignored', () {
      final payload = callPayload(
        chatId: 'chat-1',
        callId: '',
        signal: CallSignal.ice,
        data: const <String, dynamic>{'candidate': 'candidate:1'},
      );
      expect(CallSignalMessage.fromPayload(payload), isNull);
    });

    test('every signal this version sends is one it also accepts', () {
      for (final String signal in <String>[
        CallSignal.offer,
        CallSignal.answer,
        CallSignal.ice,
        CallSignal.decline,
        CallSignal.hangup,
      ]) {
        expect(CallSignal.known, contains(signal));
        final decoded = CallSignalMessage.fromPayload(
          callPayload(chatId: 'c', callId: 'i', signal: signal, data: const <String, dynamic>{}),
        );
        expect(decoded?.signal, signal);
      }
    });
  });

  group('ice configuration', () {
    test('the default is free STUN and nothing else', () {
      expect(IceConfig.stunOnly.servers, hasLength(2));
      expect(IceConfig.stunOnly.turnConfigured, isFalse);
      expect(IceConfig.stunOnly.servers.first['urls'], 'stun:stun.cloudflare.com:3478');
    });

    test('a configured relay is added and reported as configured', () {
      final ice = IceConfig.withTurn(
        url: 'turn:relay.example.org:3478',
        username: 'nabd',
        credential: 'secret',
      );
      expect(ice.turnConfigured, isTrue);
      expect(ice.servers, hasLength(3));
      expect(ice.servers.last['urls'], 'turn:relay.example.org:3478');
      expect(ice.servers.last['username'], 'nabd');
    });

    test('an empty relay address leaves the call on STUN', () {
      final ice = IceConfig.withTurn(url: '   ', username: 'a', credential: 'b');
      expect(ice.turnConfigured, isFalse);
      expect(ice.servers, hasLength(2));
    });

    test('several relay addresses become one ICE server entry', () {
      final ice = IceConfig.withTurn(
        url: 'turn:relay.example.org:3478 turns:relay.example.org:443',
        username: 'nabd',
        credential: 'secret',
      );
      expect(ice.servers.last['urls'], <String>[
        'turn:relay.example.org:3478',
        'turns:relay.example.org:443',
      ]);
    });
  });
}
