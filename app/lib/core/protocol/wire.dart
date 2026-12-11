// The wire format between two devices, carried inside a relay envelope.
//
// Outer layer (this file): who it is for, which ratchet message it carries, and
// for the very first message the X3DH material needed to answer it. Inner layer
// (payloads below): the actual content, sealed by the Double Ratchet.
import 'dart:convert';
import 'dart:typed_data';

import '../crypto/bytes.dart';
import '../crypto/double_ratchet.dart';

/// What kind of outer envelope this is.
enum WireType {
  /// First message of a session: carries X3DH material.
  init,

  /// A normal ratchet message.
  message,
}

/// An envelope as it travels to the relay.
class WireEnvelope {
  const WireEnvelope({
    required this.type,
    required this.from,
    required this.to,
    required this.chatId,
    required this.ratchet,
    required this.associatedData,
    this.dhIdentity,
    this.ephemeral,
    this.signedPreKeyId,
    this.oneTimePreKeyId,
    this.signature,
  });

  final WireType type;
  final String from;
  final String to;
  final String chatId;
  final RatchetMessage ratchet;
  final Uint8List associatedData;

  /// Sender's X25519 identity key (init only).
  final String? dhIdentity;

  /// Sender's ephemeral X25519 key (init only).
  final String? ephemeral;
  final int? signedPreKeyId;
  final int? oneTimePreKeyId;

  /// The sender's Ed25519 signature over [initSigningBytes], init only.
  ///
  /// Without this the `from` field would be a claim rather than a fact: anyone
  /// could put somebody else's identity in it and reset that person's session.
  final String? signature;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': 1,
        't': type == WireType.init ? 'i' : 'm',
        'from': from,
        'to': to,
        'chat': chatId,
        'ad': b64u(associatedData),
        'r': ratchet.toJson(),
        if (dhIdentity != null) 'dhi': dhIdentity,
        if (ephemeral != null) 'ek': ephemeral,
        if (signedPreKeyId != null) 'spk': signedPreKeyId,
        if (oneTimePreKeyId != null) 'opk': oneTimePreKeyId,
        if (signature != null) 'sig': signature,
      };

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));

  /// A stable name for this envelope, independent of how it was serialised.
  ///
  /// Hashing the transport bytes was not enough: the same message re-encoded
  /// with its keys in another order is different bytes, so a repeat got past
  /// the dedupe and only failed later in the ratchet. This key is built from
  /// the fields that identify the message itself, so a re-serialised copy is
  /// recognised as the copy it is.
  String dedupeKey() {
    final header = ratchet.header;
    if (type == WireType.init) {
      return 'init:$from\n${dhIdentity ?? ''}\n${ephemeral ?? ''}';
    }
    return 'msg:$from\n${b64u(header.dh)}\n${header.count}\n${b64u(ratchet.nonce)}';
  }

  static WireEnvelope decode(Uint8List bytes) {
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final version = (json['v'] as num?)?.toInt() ?? 0;
    if (version != 1) {
      throw FormatException('unsupported wire version $version');
    }
    final type = json['t'] as String?;
    return WireEnvelope(
      type: type == 'i' ? WireType.init : WireType.message,
      from: json['from'] as String,
      to: json['to'] as String,
      chatId: json['chat'] as String? ?? '',
      associatedData: b64uDecode(json['ad'] as String),
      ratchet: RatchetMessage.fromJson(json['r'] as Map<String, dynamic>),
      dhIdentity: json['dhi'] as String?,
      ephemeral: json['ek'] as String?,
      signedPreKeyId: (json['spk'] as num?)?.toInt(),
      oneTimePreKeyId: (json['opk'] as num?)?.toInt(),
      signature: json['sig'] as String?,
    );
  }
}

/// The exact bytes an init envelope's signature covers.
///
/// Every field is base64url or an integer, so a newline can never appear inside
/// one, which makes joining them with newlines unambiguous. The version prefix
/// keeps a signature made for one shape of envelope from being replayed against
/// another, and the fields cover the routing (from, to, chat) as well as the
/// handshake material, so a signed init cannot be re-addressed to someone else.
Uint8List initSigningBytes({
  required String from,
  required String to,
  required String chatId,
  required Uint8List associatedData,
  required String dhIdentity,
  required String ephemeral,
  required int signedPreKeyId,
  required int? oneTimePreKeyId,
}) =>
    Uint8List.fromList(utf8.encode(<String>[
      'nabd-init-v1',
      from,
      to,
      chatId,
      b64u(associatedData),
      dhIdentity,
      ephemeral,
      '$signedPreKeyId',
      oneTimePreKeyId == null ? '' : '$oneTimePreKeyId',
    ].join('\n')));

/// Content kinds carried inside the ratchet.
abstract final class PayloadKind {
  static const String text = 'text';
  static const String media = 'media';
  static const String reaction = 'reaction';
  static const String edit = 'edit';
  static const String delete = 'delete';
  static const String receipt = 'receipt';
  static const String typing = 'typing';
  static const String senderKey = 'ske';
  static const String group = 'group';
  static const String call = 'call';
  static const String capsule = 'capsule';
  static const String location = 'location';
  static const String checkin = 'checkin';
  static const String presence = 'presence';
  static const String status = 'status';
}

/// Builds the plaintext for a text message.
Map<String, dynamic> textPayload({
  required String chatId,
  required String messageId,
  required String body,
  String? replyTo,
  String urgency = 'normal',
  int? disappearSeconds,
}) =>
    <String, dynamic>{
      'k': PayloadKind.text,
      'c': chatId,
      'i': messageId,
      'b': body,
      'r': ?replyTo,
      'u': urgency,
      if (disappearSeconds != null && disappearSeconds > 0) 'd': disappearSeconds,
    };

/// Builds the plaintext for an attachment message.
Map<String, dynamic> mediaPayload({
  required String chatId,
  required String messageId,
  required String kind,
  required Map<String, dynamic> media,
  String caption = '',
  String urgency = 'normal',
  int? disappearSeconds,
}) =>
    <String, dynamic>{
      'k': PayloadKind.media,
      'c': chatId,
      'i': messageId,
      'm': kind,
      'a': media,
      'b': caption,
      'u': urgency,
      if (disappearSeconds != null && disappearSeconds > 0) 'd': disappearSeconds,
    };

/// Builds a read/delivery receipt.
Map<String, dynamic> receiptPayload({
  required String chatId,
  required String messageId,
  required String status,
}) =>
    <String, dynamic>{'k': PayloadKind.receipt, 'c': chatId, 'i': messageId, 's': status};

/// Builds a typing indicator. Never stored anywhere.
Map<String, dynamic> typingPayload({required String chatId, required bool on}) =>
    <String, dynamic>{'k': PayloadKind.typing, 'c': chatId, 'on': on};

/// Builds a reaction.
Map<String, dynamic> reactionPayload({
  required String chatId,
  required String messageId,
  required String emoji,
}) =>
    <String, dynamic>{'k': PayloadKind.reaction, 'c': chatId, 'i': messageId, 'e': emoji};

/// Builds an edit.
Map<String, dynamic> editPayload({
  required String chatId,
  required String messageId,
  required String body,
}) =>
    <String, dynamic>{'k': PayloadKind.edit, 'c': chatId, 'i': messageId, 'b': body};

/// Builds a delete-for-everyone.
Map<String, dynamic> deletePayload({required String chatId, required String messageId}) =>
    <String, dynamic>{'k': PayloadKind.delete, 'c': chatId, 'i': messageId};

/// Builds a call signalling message (SDP offer/answer or ICE candidate).
Map<String, dynamic> callPayload({
  required String chatId,
  required String callId,
  required String signal,
  required Map<String, dynamic> data,
}) =>
    <String, dynamic>{'k': PayloadKind.call, 'c': chatId, 'id': callId, 's': signal, 'd': data};

/// A time-locked or place-locked capsule (feature C).
Map<String, dynamic> capsulePayload({
  required String chatId,
  required String messageId,
  required String mode,
  required String body,
  int? unlockAt,
  String? placeLabel,
  double? placeLat,
  double? placeLon,
  int? placeRadius,
}) =>
    <String, dynamic>{
      'k': PayloadKind.capsule,
      'c': chatId,
      'i': messageId,
      'mode': mode,
      'b': body,
      'at': ?unlockAt,
      'place': ?placeLabel,
      if (placeLat != null && placeLon != null) 'plat': placeLat,
      if (placeLat != null && placeLon != null) 'plon': placeLon,
      'prad': ?placeRadius,
    };

/// A safety check-in release (feature H).
Map<String, dynamic> checkinPayload({
  required String chatId,
  required String messageId,
  required String note,
  double? lat,
  double? lon,
  String? capturedAt,
}) =>
    <String, dynamic>{
      'k': PayloadKind.checkin,
      'c': chatId,
      'i': messageId,
      'note': note,
      if (lat != null && lon != null)
        'loc': <String, dynamic>{'lat': lat, 'lon': lon, 'at': ?capturedAt},
    };

/// One person's sender-key distribution for a group.
Map<String, dynamic> senderKeyPayload({
  required String chatId,
  required String groupId,
  required String chainKey,
  required int iteration,
}) =>
    <String, dynamic>{
      'k': PayloadKind.senderKey,
      'c': chatId,
      'g': groupId,
      'ck': chainKey,
      'it': iteration,
    };

/// A group message sealed with the sender's group chain.
Map<String, dynamic> groupPayload({
  required String chatId,
  required String groupId,
  required String senderIdentity,
  required int iteration,
  required String nonce,
  required String ciphertext,
  required String innerKind,
  String title = '',
}) =>
    <String, dynamic>{
      'k': PayloadKind.group,
      if (title.isNotEmpty) 't': title,
      'c': chatId,
      'g': groupId,
      's': senderIdentity,
      'it': iteration,
      'n': nonce,
      'ct': ciphertext,
      'ik': innerKind,
    };

/// A status update: a short post that lives for 24 hours.
Map<String, dynamic> statusPayload({
  required String chatId,
  required String statusId,
  required String body,
  required int expiresAtSeconds,
  String kind = 'text',
  Map<String, dynamic>? media,
}) =>
    <String, dynamic>{
      'k': PayloadKind.status,
      'c': chatId,
      'i': statusId,
      'b': body,
      'x': expiresAtSeconds,
      'sk': kind,
      'a': ?media,
    };
