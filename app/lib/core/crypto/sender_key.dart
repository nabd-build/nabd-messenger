// Sender keys for group messages, following the "Sender Keys" section of
// Signal's group messaging design: each member owns a symmetric chain and hands
// its starting key to every other member over an existing pairwise session.
import 'dart:typed_data';

import 'bytes.dart';
import 'kdf.dart';

/// The secret one member hands to the others so they can read its messages.
class SenderKeyDistribution {
  const SenderKeyDistribution({
    required this.groupId,
    required this.senderIdentity,
    required this.chainKey,
    required this.iteration,
  });

  final String groupId;
  final String senderIdentity;
  final Uint8List chainKey;
  final int iteration;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'group': groupId,
        'sender': senderIdentity,
        'chain_key': b64u(chainKey),
        'iteration': iteration,
      };

  static SenderKeyDistribution fromJson(Map<String, dynamic> json) => SenderKeyDistribution(
        groupId: json['group'] as String,
        senderIdentity: json['sender'] as String,
        chainKey: b64uDecode(json['chain_key'] as String),
        iteration: (json['iteration'] as num).toInt(),
      );
}

/// A member's sending or receiving chain for one group.
class SenderKeyState {
  SenderKeyState({
    required this.groupId,
    required this.senderIdentity,
    required this.chainKey,
    this.iteration = 0,
    this.maxSkip = 1000,
  });

  final String groupId;
  final String senderIdentity;
  Uint8List chainKey;
  int iteration;
  int maxSkip;

  SenderKeyDistribution toDistribution() => SenderKeyDistribution(
        groupId: groupId,
        senderIdentity: senderIdentity,
        chainKey: chainKey,
        iteration: iteration,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'group': groupId,
        'sender': senderIdentity,
        'chain_key': b64u(chainKey),
        'iteration': iteration,
        'max_skip': maxSkip,
      };

  static SenderKeyState fromJson(Map<String, dynamic> json) => SenderKeyState(
        groupId: json['group'] as String,
        senderIdentity: json['sender'] as String,
        chainKey: b64uDecode(json['chain_key'] as String),
        iteration: (json['iteration'] as num).toInt(),
        maxSkip: (json['max_skip'] as num?)?.toInt() ?? 1000,
      );

  /// Creates a brand-new sending chain for [senderIdentity].
  static SenderKeyState fresh({
    required String groupId,
    required String senderIdentity,
    int maxSkip = 1000,
  }) =>
      SenderKeyState(
        groupId: groupId,
        senderIdentity: senderIdentity,
        chainKey: randomBytes(32),
        maxSkip: maxSkip,
      );
}

/// One encrypted group message.
class GroupMessage {
  const GroupMessage({
    required this.groupId,
    required this.senderIdentity,
    required this.iteration,
    required this.nonce,
    required this.ciphertext,
  });

  final String groupId;
  final String senderIdentity;
  final int iteration;
  final Uint8List nonce;
  final Uint8List ciphertext;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'group': groupId,
        'sender': senderIdentity,
        'iteration': iteration,
        'nonce': b64u(nonce),
        'ct': b64u(ciphertext),
      };

  static GroupMessage fromJson(Map<String, dynamic> json) => GroupMessage(
        groupId: json['group'] as String,
        senderIdentity: json['sender'] as String,
        iteration: (json['iteration'] as num).toInt(),
        nonce: b64uDecode(json['nonce'] as String),
        ciphertext: b64uDecode(json['ct'] as String),
      );
}

/// Encrypts a group message and advances the sender's chain.
Future<GroupMessage> senderKeyEncrypt({
  required SenderKeyState state,
  required List<int> plaintext,
}) async {
  final (key, nonce) = _derive(state.chainKey);
  final iteration = state.iteration;
  // Advance before the await, not after. Two sends that overlap would otherwise
  // both read the same chain key and seal two different messages with the same
  // key and nonce, which is the one failure a ratchet must never have.
  state.chainKey = _advance(state.chainKey);
  state.iteration += 1;
  final sealed = await aeadSeal(
    key: key,
    nonce: nonce,
    plaintext: plaintext,
    aad: senderKeyAad(state.groupId, state.senderIdentity, iteration),
  );
  return GroupMessage(
    groupId: state.groupId,
    senderIdentity: state.senderIdentity,
    iteration: iteration,
    nonce: nonce,
    ciphertext: sealed,
  );
}

/// Decrypts a group message, advancing over skipped iterations as needed.
Future<Uint8List> senderKeyDecrypt({
  required SenderKeyState state,
  required GroupMessage message,
}) async {
  if (message.iteration < state.iteration) {
    throw StateError('group message key already used or too old');
  }
  if (message.iteration - state.iteration > state.maxSkip) {
    throw StateError('refusing to skip more than ${state.maxSkip} group messages');
  }
  // Walk forward on a copy and only keep the walk once the tag verifies, so a
  // forged message cannot burn the receiving chain.
  var chainKey = state.chainKey;
  var iteration = state.iteration;
  while (iteration < message.iteration) {
    chainKey = _advance(chainKey);
    iteration += 1;
  }
  final (key, nonce) = _derive(chainKey);
  final clear = await aeadOpen(
    key: key,
    nonce: nonce,
    sealed: message.ciphertext,
    aad: senderKeyAad(state.groupId, message.senderIdentity, message.iteration),
  );
  state.chainKey = _advance(chainKey);
  state.iteration = iteration + 1;
  return clear;
}

/// Associated data binding a group message to its group, sender and position.
Uint8List senderKeyAad(String groupId, String senderIdentity, int iteration) =>
    concatBytes([
      utf8Bytes('nabd/v1/group|$groupId|$senderIdentity|$iteration'),
    ]);

Uint8List _advance(Uint8List chainKey) => hmacSha256(chainKey, const <int>[0x02]);

(Uint8List, Uint8List) _derive(Uint8List chainKey) {
  final messageKey = hmacSha256(chainKey, const <int>[0x01]);
  final material = hkdfSha256(
    ikm: messageKey,
    salt: Uint8List(32),
    info: utf8Bytes('nabd/v1/group-message-key'),
    length: 32 + aeadNonceLength,
  );
  return (
    Uint8List.sublistView(material, 0, 32),
    Uint8List.sublistView(material, 32, 32 + aeadNonceLength),
  );
}
