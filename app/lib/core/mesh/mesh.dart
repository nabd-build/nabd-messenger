// Mesh mode, the part that can be proven without a radio: store-carry-forward.
//
// A bundle is an envelope this phone agreed to carry for someone else. The
// payload was already sealed for its recipient by the sender, so a carrier holds
// ciphertext it cannot open. What a carrier can see is the recipient's public
// identity, which store-carry-forward routing cannot avoid (somebody has to know
// who a parcel is for), the hop count, and the time left on it.
//
// The rules here are the whole safety of the idea: a bundle dies at its TTL, a
// bundle dies at its hop limit, and the same bundle is never accepted twice, so
// two phones cannot keep handing each other the same envelope forever. The radio
// (Nearby Connections / BLE) is not built; this is the queue it would move.
import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../db/database.dart';

/// One sealed envelope in transit.
class MeshBundle {
  const MeshBundle({
    required this.id,
    required this.recipient,
    required this.sender,
    required this.payload,
    required this.hops,
    required this.maxHops,
    required this.expiresAt,
    required this.createdAt,
  });

  /// The envelope id. Two phones offering the same id is the same bundle.
  final String id;

  /// Who it is for: an identity key, not a phone number.
  final String recipient;

  /// Who it came from, so a recipient can show the path it took.
  final String sender;

  /// The sealed bytes, base64url. Opaque to every carrier.
  final String payload;

  /// How many phones have carried it so far.
  final int hops;

  /// The most phones it may pass through before it is dropped.
  final int maxHops;

  final DateTime expiresAt;
  final DateTime createdAt;

  /// A bundle may move on while it has hops left and time left.
  bool carryableAt(DateTime now) => hops < maxHops && expiresAt.isAfter(now);

  /// The next carrier's copy: one more hop, same payload and id.
  MeshBundle forwarded() => MeshBundle(
        id: id,
        recipient: recipient,
        sender: sender,
        payload: payload,
        hops: hops + 1,
        maxHops: maxHops,
        expiresAt: expiresAt,
        createdAt: createdAt,
      );

  Map<String, Object?> toRow() => <String, Object?>{
        'id': id,
        'recipient': recipient,
        'sender': sender,
        'payload': payload,
        'hops': hops,
        'max_hops': maxHops,
        'expires_at': expiresAt.millisecondsSinceEpoch,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  static MeshBundle fromRow(Map<String, Object?> row) => MeshBundle(
        id: row['id'] as String,
        recipient: row['recipient'] as String,
        sender: row['sender'] as String,
        payload: row['payload'] as String,
        hops: (row['hops'] as num).toInt(),
        maxHops: (row['max_hops'] as num).toInt(),
        expiresAt: DateTime.fromMillisecondsSinceEpoch((row['expires_at'] as num).toInt()),
        createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as num).toInt()),
      );

  /// What a carrier hands to the next phone: the same fields, as JSON.
  String toJson() => jsonEncode(<String, Object?>{
        'id': id,
        'to': recipient,
        'from': sender,
        'p': payload,
        'h': hops,
        'm': maxHops,
        'x': expiresAt.millisecondsSinceEpoch,
        'c': createdAt.millisecondsSinceEpoch,
      });

  /// Reads a bundle a peer offered. Returns null for anything malformed or
  /// already out of hops, because a stranger's bytes are not trusted input.
  static MeshBundle? fromJson(String raw, {DateTime? now}) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final bundle = MeshBundle(
        id: map['id'] as String,
        recipient: map['to'] as String,
        sender: map['from'] as String,
        payload: map['p'] as String,
        hops: (map['h'] as num).toInt(),
        maxHops: (map['m'] as num).toInt(),
        expiresAt: DateTime.fromMillisecondsSinceEpoch((map['x'] as num).toInt()),
        createdAt: DateTime.fromMillisecondsSinceEpoch((map['c'] as num).toInt()),
      );
      return bundle.carryableAt(now ?? DateTime.now()) ? bundle : null;
    } on Object {
      return null;
    }
  }
}

/// The bundles this phone is holding, in its own encrypted database.
class MeshStore {
  MeshStore(this.db);

  final NabdDatabase db;

  /// How long a bundle may sit on a carrier's phone by default.
  static const Duration defaultTtl = Duration(hours: 48);

  /// How many phones a bundle may pass through by default.
  static const int defaultMaxHops = 4;

  /// Takes a bundle in. Returns false when it was already known (the same id),
  /// which is what stops two phones passing one envelope back and forth.
  Future<bool> offer(MeshBundle bundle) async {
    final existing = await db.db.rawQuery(
      'SELECT id FROM mesh_bundles WHERE id = ? LIMIT 1',
      <Object?>[bundle.id],
    );
    if (existing.isNotEmpty) return false;
    await db.db.insert('mesh_bundles', bundle.toRow(), conflictAlgorithm: ConflictAlgorithm.ignore);
    return true;
  }

  /// Bundles addressed to [identity]: what this phone can deliver itself.
  Future<List<MeshBundle>> forRecipient(String identity, {DateTime? now}) async {
    final rows = await db.db.query(
      'mesh_bundles',
      where: 'recipient = ? AND expires_at > ?',
      whereArgs: <Object?>[identity, (now ?? DateTime.now()).millisecondsSinceEpoch],
      orderBy: 'created_at ASC',
    );
    return rows.map(MeshBundle.fromRow).toList();
  }

  /// Bundles this phone can hand to the next one: still alive, still with hops.
  Future<List<MeshBundle>> carryable({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final rows = await db.db.query(
      'mesh_bundles',
      where: 'expires_at > ? AND hops < max_hops',
      whereArgs: <Object?>[at.millisecondsSinceEpoch],
      orderBy: 'created_at ASC',
    );
    return rows.map(MeshBundle.fromRow).toList();
  }

  /// Moves a bundle one hop on, as the carrier does after handing it over.
  Future<void> markForwarded(MeshBundle bundle) async {
    final next = bundle.forwarded();
    if (!next.carryableAt(DateTime.now())) {
      await drop(next.id);
      return;
    }
    await db.db.update('mesh_bundles', next.toRow(), where: 'id = ?', whereArgs: <Object?>[next.id]);
  }

  /// Forgets a bundle: delivered, or refused.
  Future<void> drop(String id) => db.db.delete('mesh_bundles', where: 'id = ?', whereArgs: <Object?>[id]);

  /// Removes everything past its TTL. Returns how many went.
  Future<int> purgeExpired({DateTime? now}) => db.db.delete(
        'mesh_bundles',
        where: 'expires_at <= ?',
        whereArgs: <Object?>[(now ?? DateTime.now()).millisecondsSinceEpoch],
      );

  /// How many bundles are waiting. Used by the UI to say what it is carrying.
  Future<int> count() async {
    final rows = await db.db.rawQuery('SELECT COUNT(*) AS c FROM mesh_bundles');
    return (rows.first['c'] as num).toInt();
  }
}
