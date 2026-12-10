// Drives the real app on an emulator: create an identity, add a second
// identity as a contact, send a message, and see the reply arrive.
//
// The second identity is the app's own crypto running inside the test, so this
// exercises the UI, the database, the relay client and the protocol together
// without needing a second phone.
//
// Needs a relay: --dart-define=NABD_RELAY_URL=http://10.0.2.2:8080 (the
// emulator's address for the host's loopback).
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:nabd/app.dart';
import 'package:nabd/core/crypto/bytes.dart';
import 'package:nabd/core/crypto/double_ratchet.dart';
import 'package:nabd/core/crypto/keys.dart';
import 'package:nabd/core/crypto/x3dh.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/net/relay_client.dart';
import 'package:nabd/core/protocol/wire.dart';
import 'package:nabd/core/state/app_controller.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('create an identity, add a contact and exchange a message',
      (WidgetTester tester) async {
    expect(defaultRelayUrl, isNot('https://relay.nabd.chat'),
        reason: 'run with --dart-define=NABD_RELAY_URL=http://10.0.2.2:8080');

    final peer = _Peer(await PersonaKeys.derive(generateMasterSeed(), 0));
    await peer.publish();

    // The app's main() wraps this in a ProviderScope; the test builds the tree
    // itself, so it has to add the same scope.
    await tester.pumpWidget(const ProviderScope(child: NabdApp()));

    // Onboarding: create identity, name it, confirm the recovery phrase.
    // Each screen is found by the words on its button in any of the app's three
    // languages, because "the next FilledButton" is ambiguous: the button that
    // got us here is still on screen while the next step is being prepared.
    await _waitFor(tester, _textAny(<String Function(L10n)>[(l) => l.createIdentity]),
        reason: 'the welcome screen never appeared');
    await tester.tap(_textAny(<String Function(L10n)>[(l) => l.createIdentity]).first);
    await tester.pump(const Duration(milliseconds: 500));

    await _waitFor(tester, find.byType(TextField), reason: 'the name step never appeared');
    await tester.enterText(find.byType(TextField).first, 'Tester');
    await tester.pump(const Duration(milliseconds: 300));
    await _waitFor(tester, _textAny(<String Function(L10n)>[(l) => l.continueLabel]),
        reason: 'the continue button never appeared');
    await tester.tap(_textAny(<String Function(L10n)>[(l) => l.continueLabel]).first);
    await tester.pump(const Duration(milliseconds: 800));

    await _waitFor(tester, _textAny(<String Function(L10n)>[(l) => l.recoveryConfirm]),
        reason: 'the recovery phrase step never appeared');
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(_textAny(<String Function(L10n)>[(l) => l.recoveryConfirm]).first);
    await tester.pump(const Duration(seconds: 1));

    final addContact = find.byIcon(Icons.person_add_alt);
    await _waitFor(tester, addContact,
        timeout: const Duration(seconds: 90),
        reason: 'the chat list never appeared after creating the identity');
    await tester.tap(addContact);
    await tester.pump(const Duration(milliseconds: 500));

    await _waitFor(tester, find.byType(TextField), reason: 'the add-contact form never appeared');
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), 'Peer');
    await tester.enterText(fields.at(1), peer.keys.identity);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(_textAny(<String Function(L10n)>[(l) => l.addAction]).first);
    await tester.pump(const Duration(seconds: 1));

    final chatTile = find.text('Peer');
    await _waitFor(tester, chatTile, reason: 'the new contact never showed up as a chat');
    // Tap the row, not the label: a tap on a Text does not always reach the
    // tile's own gesture handler.
    await tester.tap(find.ancestor(of: chatTile.first, matching: find.byType(ListTile)).first);
    await tester.pump(const Duration(seconds: 1));

    await _waitFor(tester, find.byIcon(Icons.send), reason: 'the chat composer never appeared');
    await tester.enterText(find.byType(TextField).last, 'salam from the emulator');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump(const Duration(seconds: 2));

    final received = await peer.waitForMessage(const Duration(seconds: 45));
    expect(received, 'salam from the emulator');
    await peer.reply('salam back');

    var seen = false;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(seconds: 1));
      if (find.text('salam back').evaluate().isNotEmpty) {
        seen = true;
        break;
      }
    }
    expect(seen, isTrue, reason: 'the reply never appeared in the chat');
    peer.close();
  });
}

/// Matches a Text widget whose label is the given string in any language the
/// app ships. The app's default locale is Arabic, so hard-coding English would
/// silently find nothing.
Finder _textAny(List<String Function(L10n)> pick) {
  final values = <String>{};
  for (final code in <String>['ar', 'en', 'fr']) {
    for (final f in pick) {
      values.add(f(L10n(code)));
    }
  }
  return find.byWidgetPredicate(
    (Widget w) => w is Text && w.data != null && values.contains(w.data),
  );
}

/// Pumps until the finder matches something, or fails with [reason].
Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 60),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 300));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsWidgets, reason: reason ?? 'timed out waiting for a widget');
}

/// A second identity that talks to the same relay, kept in memory.
class _Peer {
  _Peer(this.keys);

  final PersonaKeys keys;
  final RelayClient relay = RelayClient(baseUrl: defaultRelayUrl);
  RatchetState? _state;
  List<int> _ad = const <int>[];
  DhKeyPair? _spk;
  DhKeyPair? _opk;
  String? _chatId;
  String? _peerIdentity;

  Future<void> publish() async {
    await relay.authenticate(keys.signing);
    final spk = await generateDhKeyPair();
    final opk = await generateDhKeyPair();
    final signature = await signBytes(keys.signing, spk.publicKey);
    await relay.publishBundle(<String, dynamic>{
      'identity_key': b64u(keys.signing.publicKey),
      'dh_identity': b64u(keys.dh.publicKey),
      'spk_id': 1,
      'spk': b64u(spk.publicKey),
      'spk_sig': b64u(signature),
      'opks': <Map<String, dynamic>>[
        <String, dynamic>{'id': 1, 'pub': b64u(opk.publicKey)},
      ],
    });
    _spk = spk;
    _opk = opk;
  }

  Future<String> waitForMessage(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final waiting = await relay.fetchEnvelopes();
      for (final envelope in waiting) {
        final opened = await _open(WireEnvelope.decode(envelope.ciphertext));
        await relay.ackEnvelopes(<String>[envelope.id]);
        if (opened['k'] == 'text') return opened['b'] as String;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw StateError('the peer never received a message');
  }

  Future<void> reply(String body) async {
    final payload = textPayload(chatId: _chatId!, messageId: 'reply-1', body: body);
    final message = await ratchetEncrypt(
      state: _state!,
      plaintext: utf8.encode(jsonEncode(payload)),
      associatedData: _ad,
    );
    final envelope = WireEnvelope(
      type: WireType.message,
      from: keys.identity,
      to: _peerIdentity!,
      chatId: _chatId!,
      ratchet: message,
      associatedData: Uint8List.fromList(_ad),
    );
    await relay.sendEnvelope(
      to: _peerIdentity!,
      id: 'reply-1',
      ciphertext: envelope.encode(),
    );
  }

  Future<Map<String, dynamic>> _open(WireEnvelope envelope) async {
    _peerIdentity = envelope.from;
    _chatId = envelope.chatId;
    if (envelope.type == WireType.init) {
      final shared = await x3dhRespond(
        myDhIdentity: keys.dh,
        mySignedPreKey: _spk!,
        myOneTimePreKey: _opk,
        initiatorDhIdentity: b64uDecode(envelope.dhIdentity!),
        initiatorEphemeral: b64uDecode(envelope.ephemeral!),
      );
      final state = await ratchetInitReceiver(sharedSecret: shared, ownRatchetKey: _spk!);
      final plain = await ratchetDecrypt(
        state: state,
        message: envelope.ratchet,
        associatedData: envelope.associatedData,
      );
      _state = state;
      _ad = envelope.associatedData;
      return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    }
    final plain = await ratchetDecrypt(
      state: _state!,
      message: envelope.ratchet,
      associatedData: _ad,
    );
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }

  void close() => relay.close();
}
