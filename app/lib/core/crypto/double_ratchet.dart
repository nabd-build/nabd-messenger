// The Double Ratchet, following Signal's published specification.
//
// Primitives are ChaCha20-Poly1305 (RFC 8439) for authenticated encryption and
// HKDF-SHA256 (RFC 5869) for the root and chain key derivation. Nothing here is
// invented: the state machine, the KDF labels and the header layout follow the
// spec, with app-specific info strings (docs/PROTOCOL.md).
import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';
import 'keys.dart';
import 'kdf.dart';

/// How many message keys a single jump may skip before the ratchet refuses.
/// This is the one bound in the ratchet, and it exists to stop a hostile header
/// from making the device derive unbounded keys. It is configurable by the user.
const int defaultMaxSkip = 1000;

/// The public header that travels with every ratchet message.
class RatchetHeader {
  const RatchetHeader({required this.dh, required this.previousCount, required this.count});

  /// Sender's current ratchet public key.
  final Uint8List dh;

  /// Number of messages in the sender's previous sending chain.
  final int previousCount;

  /// Message number in the current sending chain.
  final int count;

  Uint8List encode() => concatBytes([dh, uint32(previousCount), uint32(count)]);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'dh': b64u(dh),
        'pn': previousCount,
        'n': count,
      };

  static RatchetHeader fromJson(Map<String, dynamic> json) => RatchetHeader(
        dh: b64uDecode(json['dh'] as String),
        previousCount: (json['pn'] as num).toInt(),
        count: (json['n'] as num).toInt(),
      );
}

/// One encrypted ratchet message.
class RatchetMessage {
  const RatchetMessage({required this.header, required this.nonce, required this.ciphertext});

  final RatchetHeader header;
  final Uint8List nonce;
  final Uint8List ciphertext;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'header': header.toJson(),
        'nonce': b64u(nonce),
        'ct': b64u(ciphertext),
      };

  static RatchetMessage fromJson(Map<String, dynamic> json) => RatchetMessage(
        header: RatchetHeader.fromJson(json['header'] as Map<String, dynamic>),
        nonce: b64uDecode(json['nonce'] as String),
        ciphertext: b64uDecode(json['ct'] as String),
      );
}

/// The full ratchet state for one peer. It is serialised into the encrypted
/// local database, so a restart continues the same chains.
class RatchetState {
  RatchetState({
    required this.selfKey,
    required this.rootKey,
    this.remoteKey,
    this.sendChain,
    this.recvChain,
    this.sendCount = 0,
    this.recvCount = 0,
    this.previousSendCount = 0,
    Map<String, Uint8List>? skipped,
    this.maxSkip = defaultMaxSkip,
  }) : skipped = skipped ?? <String, Uint8List>{};

  DhKeyPair selfKey;
  Uint8List rootKey;
  Uint8List? remoteKey;
  Uint8List? sendChain;
  Uint8List? recvChain;
  int sendCount;
  int recvCount;
  int previousSendCount;
  final Map<String, Uint8List> skipped;
  int maxSkip;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'self': selfKey.toJson(),
        'root': b64u(rootKey),
        if (remoteKey != null) 'remote': b64u(remoteKey!),
        if (sendChain != null) 'send': b64u(sendChain!),
        if (recvChain != null) 'recv': b64u(recvChain!),
        'ns': sendCount,
        'nr': recvCount,
        'pn': previousSendCount,
        'skipped': skipped.map((k, v) => MapEntry<String, String>(k, b64u(v))),
        'max_skip': maxSkip,
      };

  /// Takes on the state of [other], field by field. Used after a message has
  /// been decrypted on a copy: the copy becomes the session only then.
  void copyFrom(RatchetState other) {
    selfKey = other.selfKey;
    rootKey = other.rootKey;
    remoteKey = other.remoteKey;
    sendChain = other.sendChain;
    recvChain = other.recvChain;
    sendCount = other.sendCount;
    recvCount = other.recvCount;
    previousSendCount = other.previousSendCount;
    skipped
      ..clear()
      ..addAll(other.skipped);
    maxSkip = other.maxSkip;
  }

  static RatchetState fromJson(Map<String, dynamic> json) => RatchetState(
        selfKey: DhKeyPair.fromJson(json['self'] as Map<String, dynamic>),
        rootKey: b64uDecode(json['root'] as String),
        remoteKey: json['remote'] == null ? null : b64uDecode(json['remote'] as String),
        sendChain: json['send'] == null ? null : b64uDecode(json['send'] as String),
        recvChain: json['recv'] == null ? null : b64uDecode(json['recv'] as String),
        sendCount: (json['ns'] as num).toInt(),
        recvCount: (json['nr'] as num).toInt(),
        previousSendCount: (json['pn'] as num).toInt(),
        skipped: (json['skipped'] as Map<String, dynamic>? ?? <String, dynamic>{})
            .map((k, v) => MapEntry<String, Uint8List>(k, b64uDecode(v as String))),
        maxSkip: (json['max_skip'] as num?)?.toInt() ?? defaultMaxSkip,
      );
}

/// Initialises the ratchet on the side that sent the first message.
Future<RatchetState> ratchetInitSender({
  required Uint8List sharedSecret,
  required Uint8List remoteRatchetKey,
}) async {
  final selfKey = await generateDhKeyPair();
  final dh = await dhSharedSecret(selfKey, remoteRatchetKey);
  final (root, chain) = _kdfRoot(sharedSecret, dh);
  return RatchetState(
    selfKey: selfKey,
    rootKey: root,
    remoteKey: Uint8List.fromList(remoteRatchetKey),
    sendChain: chain,
  );
}

/// Initialises the ratchet on the side that receives the first message. Its
/// ratchet key is the signed prekey the initiator already used for X3DH.
Future<RatchetState> ratchetInitReceiver({
  required Uint8List sharedSecret,
  required DhKeyPair ownRatchetKey,
}) async =>
    RatchetState(selfKey: ownRatchetKey, rootKey: Uint8List.fromList(sharedSecret));

/// Encrypts one message and advances the sending chain.
Future<RatchetMessage> ratchetEncrypt({
  required RatchetState state,
  required List<int> plaintext,
  required List<int> associatedData,
}) async {
  final chain = state.sendChain;
  if (chain == null) {
    throw StateError('ratchet has no sending chain yet');
  }
  final (messageKey, nextChain) = _kdfChain(chain);
  state.sendChain = nextChain;
  final header = RatchetHeader(
    dh: state.selfKey.publicKey,
    previousCount: state.previousSendCount,
    count: state.sendCount,
  );
  state.sendCount += 1;
  final (key, nonce) = _expandMessageKey(messageKey);
  final sealed = await aeadSeal(
    key: key,
    nonce: nonce,
    plaintext: plaintext,
    aad: concatBytes([associatedData, header.encode()]),
  );
  return RatchetMessage(header: header, nonce: nonce, ciphertext: sealed);
}

/// Decrypts one message, ratcheting forward as needed and tolerating messages
/// that arrive out of order or late.
Future<Uint8List> ratchetDecrypt({
  required RatchetState state,
  required RatchetMessage message,
  required List<int> associatedData,
}) async {
  final header = message.header;
  final aad = concatBytes([associatedData, header.encode()]);
  final skippedKey = '${b64u(header.dh)}:${header.count}';
  final cached = state.skipped[skippedKey];
  if (cached != null) {
    final (key, nonce) = _expandMessageKey(cached);
    final clear = await aeadOpen(
      key: key,
      nonce: nonce,
      sealed: message.ciphertext,
      aad: aad,
    );
    // The key is spent only once the message it opened is really that message.
    state.skipped.remove(skippedKey);
    return clear;
  }

  // Everything below moves the ratchet: skipping keys, and a whole DH ratchet
  // when the header names a new key. All of it runs on a copy that is kept only
  // if the tag verifies, so a forged header cannot desync a live session by
  // burning the receiving chain and the DH ratchet for nothing.
  final work = RatchetState.fromJson(jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>);
  final remote = work.remoteKey;
  if (remote == null || !constantTimeEquals(remote, header.dh)) {
    await _skipMessageKeys(work, header.previousCount);
    await _dhRatchet(work, header.dh);
  }
  await _skipMessageKeys(work, header.count);
  final chain = work.recvChain;
  if (chain == null) {
    throw StateError('ratchet has no receiving chain');
  }
  final (messageKey, nextChain) = _kdfChain(chain);
  work.recvChain = nextChain;
  work.recvCount += 1;
  final (key, nonce) = _expandMessageKey(messageKey);
  final clear = await aeadOpen(
    key: key,
    nonce: nonce,
    sealed: message.ciphertext,
    aad: aad,
  );
  state.copyFrom(work);
  return clear;
}

Future<void> _dhRatchet(RatchetState state, Uint8List remoteKey) async {
  state.previousSendCount = state.sendCount;
  state.sendCount = 0;
  state.recvCount = 0;
  state.remoteKey = Uint8List.fromList(remoteKey);

  final recvDh = await dhSharedSecret(state.selfKey, remoteKey);
  final (rootAfterRecv, recvChain) = _kdfRoot(state.rootKey, recvDh);
  state.rootKey = rootAfterRecv;
  state.recvChain = recvChain;

  final newSelf = await generateDhKeyPair();
  final sendDh = await dhSharedSecret(newSelf, remoteKey);
  final (rootAfterSend, sendChain) = _kdfRoot(state.rootKey, sendDh);
  state.selfKey = newSelf;
  state.rootKey = rootAfterSend;
  state.sendChain = sendChain;
}

Future<void> _skipMessageKeys(RatchetState state, int until) async {
  final chain = state.recvChain;
  if (chain == null) return;
  if (until - state.recvCount > state.maxSkip) {
    throw StateError('refusing to skip more than ${state.maxSkip} messages');
  }
  var current = chain;
  final remote = state.remoteKey;
  if (remote == null) return;
  while (state.recvCount < until) {
    final (messageKey, nextChain) = _kdfChain(current);
    state.skipped['${b64u(remote)}:${state.recvCount}'] = messageKey;
    current = nextChain;
    state.recvCount += 1;
  }
  state.recvChain = current;
}

(Uint8List, Uint8List) _kdfRoot(Uint8List rootKey, Uint8List dhOutput) {
  final material = hkdfSha256(
    ikm: dhOutput,
    salt: rootKey,
    info: utf8.encode('nabd/v1/ratchet-root'),
    length: 64,
  );
  return (
    Uint8List.sublistView(material, 0, 32),
    Uint8List.sublistView(material, 32, 64),
  );
}

(Uint8List, Uint8List) _kdfChain(Uint8List chainKey) {
  final messageKey = hmacSha256(chainKey, const <int>[0x01]);
  final nextChain = hmacSha256(chainKey, const <int>[0x02]);
  return (messageKey, nextChain);
}

(Uint8List, Uint8List) _expandMessageKey(Uint8List messageKey) {
  final material = hkdfSha256(
    ikm: messageKey,
    salt: Uint8List(32),
    info: utf8.encode('nabd/v1/message-key'),
    length: 32 + aeadNonceLength,
  );
  return (
    Uint8List.sublistView(material, 0, 32),
    Uint8List.sublistView(material, 32, 32 + aeadNonceLength),
  );
}
