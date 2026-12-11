// A one-off command line client that talks to the relay the same way the app
// does: real keys, real X3DH handshake, real double ratchet, real envelope.
// Nothing here is a mock, and nothing is stored anywhere except a small state
// file next to this script.
//
//   dart run tool/nabd_say.dart publish <relay>
//   dart run tool/nabd_say.dart send <relay> <their-code> <message>
//   dart run tool/nabd_say.dart read <relay>
//   dart run tool/nabd_say.dart reply <relay> <message>
//
// `send` keeps its identity and its ratchet state in .nabd_say_state.json so a
// later `read` can open the answer, and `reply` can answer back in the same
// session. Set NABD_SAY_STATE to use a different state file, which is how two
// throwaway identities talk to each other in a test.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';

/// Where the identity and the ratchet state live between runs.
String get _statePath => Platform.environment['NABD_SAY_STATE'] ?? '.nabd_say_state.json';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: dart run tool/nabd_say.dart publish <relay>');
    stderr.writeln('       dart run tool/nabd_say.dart send <relay> <their-code> <message>');
    stderr.writeln('       dart run tool/nabd_say.dart read <relay>');
    stderr.writeln('       dart run tool/nabd_say.dart reply <relay> <message>');
    exit(2);
  }
  final mode = args[0];
  final relayUrl = args[1];

  final state = await _loadState();
  final seed = state['seed'] != null
      ? b64uDecode(state['seed'] as String)
      : generateMasterSeed();
  final me = await PersonaKeys.derive(seed, 0);
  state['seed'] = b64u(seed);

  final relay = RelayClient(baseUrl: relayUrl);
  try {
    if (mode == 'publish') {
      await _publishKeys(relay, me, state);
      stdout.writeln('identity ${me.identity}');
    } else if (mode == 'send') {
      if (args.length < 4) {
        stderr.writeln('send needs their code and a message');
        exit(2);
      }
      final to = args[2].trim() == 'self' ? me.identity : args[2].trim();
      final text = args.sublist(3).join(' ');

      // Our own prekeys, so the other side can answer and so a reply can be
      // opened later.
      await _publishKeys(relay, me, state);

      final raw = await relay.fetchBundle(to);
      if (raw == null) {
        stderr.writeln('the relay has no prekey bundle for that code yet. '
            'The app publishes one when it starts, so ask them to open Nabd once.');
        exit(3);
      }
      final bundle = PreKeyBundle.fromJson(raw);
      final handshake = await x3dhInitiate(me: me, bundle: bundle);
      final sender = await ratchetInitSender(
        sharedSecret: handshake.sharedSecret,
        remoteRatchetKey: bundle.signedPreKey,
      );
      final chatId = 'say-${me.identity.substring(0, 8)}';
      final messageId = newNabdId();
      final payload = textPayload(chatId: chatId, messageId: messageId, body: text);
      final sealed = await ratchetEncrypt(
        state: sender,
        plaintext: utf8.encode(jsonEncode(payload)),
        associatedData: handshake.associatedData,
      );
      // Keep the ratchet state and the associated data: the other side answers
      // in this session, and without them a reply can never be opened.
      state['ratchet'] = sender.toJson();
      state['ad'] = b64u(handshake.associatedData);
      state['chat_id'] = chatId;
      state['peer'] = to;
      await _saveState(state);
      final envelope = WireEnvelope(
        type: WireType.init,
        from: me.identity,
        to: to,
        chatId: chatId,
        ratchet: sealed,
        associatedData: Uint8List.fromList(handshake.associatedData),
        dhIdentity: b64u(me.dh.publicKey),
        ephemeral: b64u(handshake.ephemeral.publicKey),
        signedPreKeyId: bundle.signedPreKeyId,
        oneTimePreKeyId: handshake.usedOneTimePreKeyId,
        signature: b64u(await signBytes(
          me.signing,
          initSigningBytes(
            from: me.identity,
            to: to,
            chatId: chatId,
            associatedData: Uint8List.fromList(handshake.associatedData),
            dhIdentity: b64u(me.dh.publicKey),
            ephemeral: b64u(handshake.ephemeral.publicKey),
            signedPreKeyId: bundle.signedPreKeyId,
            oneTimePreKeyId: handshake.usedOneTimePreKeyId,
          ),
        )),
      );
      await relay.sendEnvelope(
        to: to,
        id: messageId,
        ciphertext: envelope.encode(),
      );
      stdout.writeln('sent to $to through $relayUrl');
      stdout.writeln('from ${me.identity}');
    } else if (mode == 'read') {
      await relay.authenticate(me.signing);
      final waiting = await relay.fetchEnvelopes();
      if (waiting.isEmpty) {
        stdout.writeln('nothing waiting');
        return;
      }
      final spk = state['spk'] == null
          ? null
          : DhKeyPair.fromJson(state['spk'] as Map<String, dynamic>);
      var openedCount = 0;
      for (final item in waiting) {
        final opened = WireEnvelope.decode(item.ciphertext);
        if (opened.to != me.identity) continue;
        final Uint8List plain;
        if (opened.type == WireType.init) {
          // First contact: answer the handshake and keep the receiving state.
          final dhIdentity = opened.dhIdentity;
          final ephemeral = opened.ephemeral;
          if (spk == null || dhIdentity == null || ephemeral == null) {
            stderr.writeln('cannot open ${item.id}: a first-contact envelope with no keys to answer it');
            continue;
          }
          final shared = await x3dhRespond(
            myDhIdentity: me.dh,
            mySignedPreKey: spk,
            myOneTimePreKey: null,
            initiatorDhIdentity: b64uDecode(dhIdentity),
            initiatorEphemeral: b64uDecode(ephemeral),
          );
          final receiver = await ratchetInitReceiver(
            sharedSecret: shared,
            ownRatchetKey: spk,
          );
          plain = await ratchetDecrypt(
            state: receiver,
            message: opened.ratchet,
            associatedData: Uint8List.fromList(opened.associatedData),
          );
          state['ratchet'] = receiver.toJson();
        } else {
          // A reply inside a session we already started.
          final saved = state['ratchet'];
          if (saved == null) {
            stderr.writeln('cannot open ${item.id}: this peer answered in a session whose state is not in $_statePath');
            continue;
          }
          final session = RatchetState.fromJson(saved as Map<String, dynamic>);
          plain = await ratchetDecrypt(
            state: session,
            message: opened.ratchet,
            associatedData: Uint8List.fromList(opened.associatedData),
          );
          state['ratchet'] = session.toJson();
        }
        state['peer'] = opened.from;
        state['chat_id'] = opened.chatId;
        state['ad'] = b64u(opened.associatedData);
        await _saveState(state);
        final decodedText = utf8.decode(plain);
        String? body;
        try {
          final decoded = jsonDecode(decodedText);
          if (decoded is Map<String, dynamic> && decoded['b'] is String) {
            body = decoded['b'] as String;
          }
        } on FormatException {
          body = null;
        }
        stdout.writeln(body ?? decodedText);
        openedCount += 1;
        await relay.ackEnvelopes(<String>[item.id]);
      }
      if (openedCount == 0) exit(4);
    } else if (mode == 'reply') {
      if (args.length < 3) {
        stderr.writeln('reply needs a message');
        exit(2);
      }
      final saved = state['ratchet'];
      final peer = state['peer'] as String?;
      final chatId = state['chat_id'] as String?;
      final ad = state['ad'] as String?;
      if (saved == null || peer == null || chatId == null || ad == null) {
        stderr.writeln('no session to answer in yet: run send, or read what they sent first');
        exit(2);
      }
      final session = RatchetState.fromJson(saved as Map<String, dynamic>);
      final payload = textPayload(
        chatId: chatId,
        messageId: newNabdId(),
        body: args.sublist(2).join(' '),
      );
      final sealed = await ratchetEncrypt(
        state: session,
        plaintext: utf8.encode(jsonEncode(payload)),
        associatedData: b64uDecode(ad),
      );
      final envelope = WireEnvelope(
        type: WireType.message,
        from: me.identity,
        to: peer,
        chatId: chatId,
        ratchet: sealed,
        associatedData: b64uDecode(ad),
      );
      await relay.authenticate(me.signing);
      await relay.sendEnvelope(to: peer, id: newNabdId(), ciphertext: envelope.encode());
      state['ratchet'] = session.toJson();
      await _saveState(state);
      stdout.writeln('replied to $peer through $relayUrl');
    } else {
      stderr.writeln('unknown mode $mode');
      exit(2);
    }
  } finally {
    relay.close();
  }
}

/// Publishes this identity's prekey bundle, generating its prekeys the first
/// time and reusing them afterwards.
Future<void> _publishKeys(
  RelayClient relay,
  PersonaKeys me,
  Map<String, dynamic> state,
) async {
  final spk = state['spk'] != null
      ? DhKeyPair.fromJson(state['spk'] as Map<String, dynamic>)
      : await generateDhKeyPair();
  final opk = state['opk'] != null
      ? DhKeyPair.fromJson(state['opk'] as Map<String, dynamic>)
      : await generateDhKeyPair();
  state['spk'] = spk.toJson();
  state['opk'] = opk.toJson();
  await _saveState(state);

  await relay.authenticate(me.signing);
  final spkSig = await signBytes(me.signing, spk.publicKey);
  await relay.publishBundle(<String, dynamic>{
    'identity_key': b64u(me.signing.publicKey),
    'dh_identity': b64u(me.dh.publicKey),
    'spk_id': 1,
    'spk': b64u(spk.publicKey),
    'spk_sig': b64u(spkSig),
    'dhi_sig': b64u(await signBytes(
      me.signing,
      dhIdentitySigningBytes(dhIdentity: me.dh.publicKey, signedPreKey: spk.publicKey),
    )),
    'opks': <Map<String, dynamic>>[
      <String, dynamic>{'id': 1, 'pub': b64u(opk.publicKey)},
    ],
  });
}

Future<Map<String, dynamic>> _loadState() async {
  final file = File(_statePath);
  if (!file.existsSync()) return <String, dynamic>{};
  return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
}

Future<void> _saveState(Map<String, dynamic> state) async {
  await File(_statePath).writeAsString(const JsonEncoder.withIndent('  ').convert(state));
}
