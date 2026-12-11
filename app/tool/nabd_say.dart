// A one-off command line client that talks to the relay the same way the app
// does: real keys, real X3DH handshake, real double ratchet, real envelope.
// Nothing here is a mock, and nothing is stored anywhere except a small state
// file next to this script.
//
//   dart run tool/nabd_say.dart send <relay> <their-code> <message>
//   dart run tool/nabd_say.dart read <relay>
//
// `send` keeps its identity in .nabd_say_state.json so a later `read` can open
// the reply.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';

const String _statePath = '.nabd_say_state.json';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: dart run tool/nabd_say.dart send <relay> <their-code> <message>');
    stderr.writeln('       dart run tool/nabd_say.dart read <relay>');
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
    if (mode == 'send') {
      if (args.length < 4) {
        stderr.writeln('send needs their code and a message');
        exit(2);
      }
      final to = args[2].trim() == 'self' ? me.identity : args[2].trim();
      final text = args.sublist(3).join(' ');

      // Our own prekeys, so the other side can answer and so a reply can be
      // opened later.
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
        'opks': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'pub': b64u(opk.publicKey)},
        ],
      });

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
      );
      await relay.sendEnvelope(
        to: to,
        id: messageId,
        ciphertext: envelope.encode(),
      );
      state['chat_id'] = chatId;
      state['peer'] = to;
      await _saveState(state);
      stdout.writeln('sent to $to through $relayUrl');
      stdout.writeln('from ${me.identity}');
    } else if (mode == 'read') {
      await relay.authenticate(me.signing);
      final waiting = await relay.fetchEnvelopes();
      if (waiting.isEmpty) {
        stdout.writeln('nothing waiting');
        return;
      }
      final spk = DhKeyPair.fromJson(state['spk'] as Map<String, dynamic>);
      for (final item in waiting) {
        final opened = WireEnvelope.decode(item.ciphertext);
        final shared = await x3dhRespond(
          myDhIdentity: me.dh,
          mySignedPreKey: spk,
          myOneTimePreKey: null,
          initiatorDhIdentity: b64uDecode(opened.dhIdentity!),
          initiatorEphemeral: b64uDecode(opened.ephemeral!),
        );
        final receiver = await ratchetInitReceiver(
          sharedSecret: shared,
          ownRatchetKey: spk,
        );
        final plain = await ratchetDecrypt(
          state: receiver,
          message: opened.ratchet,
          associatedData: Uint8List.fromList(opened.associatedData),
        );
        stdout.writeln(utf8.decode(plain));
        await relay.ackEnvelopes(<String>[item.id]);
      }
    } else {
      stderr.writeln('unknown mode $mode');
      exit(2);
    }
  } finally {
    relay.close();
  }
}

Future<Map<String, dynamic>> _loadState() async {
  final file = File(_statePath);
  if (!file.existsSync()) return <String, dynamic>{};
  return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
}

Future<void> _saveState(Map<String, dynamic> state) async {
  await File(_statePath).writeAsString(const JsonEncoder.withIndent('  ').convert(state));
}
