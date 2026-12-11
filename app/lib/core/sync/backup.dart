// Encrypted backup: one file, one passphrase, no cloud account.
//
// The file is a small JSON header plus an AEAD-sealed body holding the database
// tables and the master seed, so a restore can bring an identity back on a new
// phone. The passphrase is stretched with Argon2id (64 MiB, 3 passes, one lane)
// over a random salt; there is no server involved and no recovery if the
// passphrase is lost. Backups written before this used HKDF, which is fast and
// therefore cheap to attack, and version 1 files are still readable.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../crypto/argon2.dart';
import '../crypto/bytes.dart';
import '../crypto/kdf.dart';
import '../db/database.dart';

/// The result of writing a backup.
class BackupResult {
  const BackupResult({required this.path, required this.byteSize});
  final String path;
  final int byteSize;
}

/// Creates and restores encrypted backups.
class BackupService {
  BackupService({
    required this.db,
    required this.masterSeed,
    this.memoryKiB = defaultMemoryKiB,
    this.iterations = defaultIterations,
  });

  final NabdDatabase db;
  final Uint8List masterSeed;

  /// Argon2id memory cost, in kibibytes. 64 MiB, as the review asked.
  static const int defaultMemoryKiB = 65536;

  /// Argon2id passes. Three, as the review asked.
  static const int defaultIterations = 3;

  /// Overridable so a test does not have to spend 64 MiB and three passes on
  /// every run; production always uses the defaults.
  final int memoryKiB;
  final int iterations;

  static const int _version = 2;

  /// Writes an encrypted backup to [path] and returns its size.
  Future<BackupResult> export({required String path, required String passphrase}) async {
    final payload = <String, dynamic>{
      'version': _version,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'master_seed': b64u(masterSeed),
      'tables': await db.exportAll(),
    };
    final plaintext = utf8.encode(jsonEncode(payload));
    final salt = randomBytes(16);
    final key = await _deriveKey(passphrase, salt, memoryKiB: memoryKiB, iterations: iterations);
    final nonce = randomBytes(aeadNonceLength);
    final sealed = await aeadSeal(key: key, nonce: nonce, plaintext: plaintext);
    final file = <String, dynamic>{
      'nabd_backup': _version,
      'kdf': 'argon2id',
      'kdf_memory_kib': memoryKiB,
      'kdf_iterations': iterations,
      'salt': b64u(salt),
      'nonce': b64u(nonce),
      'body': b64u(sealed),
    };
    final bytes = utf8.encode(jsonEncode(file));
    final out = File(path);
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes, flush: true);
    return BackupResult(path: path, byteSize: bytes.length);
  }

  /// Reads and applies a backup. Throws when the passphrase is wrong.
  Future<void> import({required String path, required String passphrase}) async {
    final raw = await File(path).readAsBytes();
    final file = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    final version = (file['nabd_backup'] as num?)?.toInt() ?? 0;
    if (version != 1 && version != _version) {
      throw FormatException('unsupported backup version $version');
    }
    final salt = b64uDecode(file['salt'] as String);
    final nonce = b64uDecode(file['nonce'] as String);
    final body = b64uDecode(file['body'] as String);
    final Uint8List key;
    if (version == 1) {
      // Version 1 stretched the passphrase with HKDF. Those files still open,
      // and the next export writes version 2.
      key = _deriveKeyV1(passphrase, salt);
    } else {
      // The file says how hard it was to open. Bounded, because a file is not
      // a trustworthy place to ask this phone for an unbounded amount of work.
      final memory = ((file['kdf_memory_kib'] as num?)?.toInt() ?? defaultMemoryKiB).clamp(8, 1048576);
      final passes = ((file['kdf_iterations'] as num?)?.toInt() ?? defaultIterations).clamp(1, 16);
      key = await _deriveKey(passphrase, salt, memoryKiB: memory, iterations: passes);
    }
    final plain = await aeadOpen(key: key, nonce: nonce, sealed: body);
    final payload = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;

    // A backup carries the identity seed it was made with. Importing it into a
    // device that has a different identity would restore history whose keys no
    // longer match, so refuse instead of half-restoring: restore that identity
    // from its twelve words first, then import.
    final seedB64 = payload['master_seed'];
    if (seedB64 is String) {
      final seed = b64uDecode(seedB64);
      if (!constantTimeEquals(seed, masterSeed)) {
        throw StateError('this backup belongs to a different identity');
      }
    }

    final tables = payload['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const FormatException('backup has no tables');
    }
    await db.importAll(tables);
  }

  Future<Uint8List> _deriveKey(
    String passphrase,
    Uint8List salt, {
    required int memoryKiB,
    required int iterations,
  }) =>
      argon2id(
        password: utf8Bytes(passphrase),
        salt: salt,
        memoryKiB: memoryKiB,
        iterations: iterations,
        parallelism: 1,
        tagLength: 32,
      );

  Uint8List _deriveKeyV1(String passphrase, Uint8List salt) => hkdfSha256(
        ikm: utf8Bytes(passphrase),
        salt: salt,
        info: utf8Bytes('nabd/v1/backup-key'),
        length: 32,
      );
}
