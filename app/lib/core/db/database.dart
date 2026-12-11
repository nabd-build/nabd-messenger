// The local, encrypted database.
//
// Everything the app knows lives here: it is the source of truth for the UI and
// it is encrypted with SQLCipher using a key derived on the device. The relay
// never sees any of it. Search uses FTS5, which ships with SQLCipher.
import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../models/models.dart';

/// Schema version. Bumped only with a migration in [_migrate].
const int nabdSchemaVersion = 4;

const String _schema = '''
CREATE TABLE personas (
  persona_index INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  bio TEXT NOT NULL DEFAULT '',
  avatar_path TEXT,
  relay_url TEXT NOT NULL DEFAULT '',
  quiet_start INTEGER,
  quiet_end INTEGER,
  active INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE TABLE contacts (
  identity TEXT NOT NULL,
  persona_index INTEGER NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  username TEXT NOT NULL DEFAULT '',
  avatar_path TEXT,
  safety_number TEXT NOT NULL DEFAULT '',
  verified INTEGER NOT NULL DEFAULT 0,
  blocked INTEGER NOT NULL DEFAULT 0,
  emergency INTEGER NOT NULL DEFAULT 0,
  relay_url TEXT NOT NULL DEFAULT '',
  request_pending INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (identity, persona_index)
);
CREATE TABLE chats (
  id TEXT PRIMARY KEY,
  persona_index INTEGER NOT NULL,
  kind TEXT NOT NULL,
  peer_identity TEXT,
  group_id TEXT,
  title TEXT NOT NULL DEFAULT '',
  avatar_path TEXT,
  muted INTEGER NOT NULL DEFAULT 0,
  pinned INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0,
  disappearing_seconds INTEGER NOT NULL DEFAULT 0,
  unread INTEGER NOT NULL DEFAULT 0,
  last_message_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX chats_persona ON chats(persona_index, archived, last_message_at DESC);
CREATE TABLE messages (
  id TEXT PRIMARY KEY,
  chat_id TEXT NOT NULL,
  sender_identity TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'text',
  body TEXT NOT NULL DEFAULT '',
  media TEXT,
  sent_at INTEGER,
  received_at INTEGER,
  status TEXT NOT NULL DEFAULT 'pending',
  reply_to TEXT,
  edited_at INTEGER,
  deleted INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER,
  urgency TEXT NOT NULL DEFAULT 'normal',
  reactions TEXT NOT NULL DEFAULT '{}',
  outgoing INTEGER NOT NULL DEFAULT 1,
  starred INTEGER NOT NULL DEFAULT 0,
  transcript TEXT
);
CREATE INDEX messages_chat ON messages(chat_id, sent_at DESC);
CREATE VIRTUAL TABLE messages_fts USING fts5(message_id UNINDEXED, body);
CREATE TABLE outbox (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  chat_id TEXT NOT NULL,
  message_id TEXT NOT NULL,
  peer_identity TEXT NOT NULL,
  payload TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  next_attempt_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE sessions (
  peer_identity TEXT NOT NULL,
  persona_index INTEGER NOT NULL,
  state TEXT NOT NULL,
  associated_data TEXT NOT NULL DEFAULT '',
  established INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (peer_identity, persona_index)
);
CREATE TABLE prekeys (
  persona_index INTEGER NOT NULL,
  kind TEXT NOT NULL,
  key_id INTEGER NOT NULL,
  priv TEXT NOT NULL,
  pub TEXT NOT NULL,
  used INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (persona_index, kind, key_id)
);
CREATE TABLE seen_envelopes (
  id TEXT PRIMARY KEY,
  seen_at INTEGER NOT NULL
);
CREATE TABLE envelope_attempts (
  id TEXT PRIMARY KEY,
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL
);
CREATE TABLE parked_envelopes (
  id TEXT PRIMARY KEY,
  from_identity TEXT NOT NULL DEFAULT '',
  ciphertext TEXT NOT NULL DEFAULT '',
  payload TEXT NOT NULL DEFAULT '',
  chat_id TEXT NOT NULL DEFAULT '',
  error TEXT NOT NULL DEFAULT '',
  parked_at INTEGER NOT NULL
);
CREATE TABLE sender_keys (
  persona_index INTEGER NOT NULL DEFAULT 0,
  group_id TEXT NOT NULL,
  sender_identity TEXT NOT NULL,
  state TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (persona_index, group_id, sender_identity)
);
CREATE TABLE groups (
  id TEXT PRIMARY KEY,
  persona_index INTEGER NOT NULL,
  title TEXT NOT NULL,
  avatar_path TEXT,
  invite_token TEXT,
  members TEXT NOT NULL DEFAULT '[]',
  admins TEXT NOT NULL DEFAULT '[]',
  created_at INTEGER NOT NULL
);
CREATE TABLE statuses (
  id TEXT PRIMARY KEY,
  persona_index INTEGER NOT NULL,
  author_identity TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'text',
  body TEXT NOT NULL DEFAULT '',
  media TEXT,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX statuses_expiry ON statuses(expires_at);
CREATE TABLE capsules (
  id TEXT PRIMARY KEY,
  chat_id TEXT NOT NULL,
  message_id TEXT NOT NULL,
  mode TEXT NOT NULL,
  unlock_at INTEGER,
  place_lat REAL,
  place_lon REAL,
  place_radius INTEGER,
  place_label TEXT,
  released INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE TABLE checkins (
  id TEXT PRIMARY KEY,
  persona_index INTEGER NOT NULL DEFAULT 0,
  deadline_at INTEGER NOT NULL,
  contacts TEXT NOT NULL DEFAULT '[]',
  note TEXT NOT NULL DEFAULT '',
  location TEXT,
  confirmed_at INTEGER,
  released_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE TABLE media_cache (
  blob_id TEXT PRIMARY KEY,
  path TEXT NOT NULL,
  mime TEXT,
  byte_size INTEGER,
  key_b64 TEXT,
  nonce_b64 TEXT,
  created_at INTEGER NOT NULL
);
CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
CREATE TABLE mesh_bundles (
  id TEXT PRIMARY KEY,
  recipient TEXT NOT NULL,
  sender TEXT NOT NULL,
  payload TEXT NOT NULL,
  hops INTEGER NOT NULL DEFAULT 0,
  max_hops INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX mesh_bundles_recipient ON mesh_bundles(recipient);
CREATE INDEX mesh_bundles_expiry ON mesh_bundles(expires_at);
''';

/// Thin, typed wrapper over the encrypted SQLite database.
class NabdDatabase {
  NabdDatabase._(this.db);

  final Database db;

  /// Opens (and if needed creates) the encrypted database at [path].
  static Future<NabdDatabase> open({
    required String path,
    required String password,
  }) async {
    final database = await openDatabase(
      path,
      password: password,
      version: nabdSchemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        await _migrate(db, oldVersion, newVersion);
      },
    );
    return NabdDatabase._(database);
  }

  /// Opens an unencrypted in-memory database. Used by tests only.
  ///
  /// [factory] lets a test on the Dart VM pass `databaseFactoryFfi` from
  /// `sqflite_common_ffi`, because the SQLCipher plugin's own factory needs a
  /// device. The app never passes it, so the plugin stays the only path in
  /// production.
  static Future<NabdDatabase> openInMemory({DatabaseFactory? factory}) async {
    // Same pragma as the on-disk database: a test that skips it would let
    // orphan rows through that production rejects.
    Future<void> configure(Database db) => db.execute('PRAGMA foreign_keys = ON');
    final database = factory == null
        ? await openDatabase(
            inMemoryDatabasePath,
            version: nabdSchemaVersion,
            onConfigure: configure,
            onCreate: (db, version) async {
              await _createSchema(db);
            },
          )
        : await factory.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(
              version: nabdSchemaVersion,
              // Each open must be its own database: with the default single
              // instance, two "devices" in one test process share one
              // connection to :memory: and quietly become one database.
              singleInstance: false,
              onConfigure: configure,
              onCreate: (db, version) async {
                await _createSchema(db);
              },
            ),
          );
    return NabdDatabase._(database);
  }

  static Future<void> _createSchema(Database db) async {
    for (final statement in _schema.split(';')) {
      final trimmed = statement.trim();
      if (trimmed.isEmpty) continue;
      await db.execute('$trimmed;');
    }
  }

  static Future<void> _migrate(Database db, int from, int to) async {
    // An old database must keep working instead of asking the user to start
    // over, so each step adds only what it needs.
    if (from < 1) {
      await _createSchema(db);
    }
    if (from == 1) {
      await db.execute('''
CREATE TABLE mesh_bundles (
  id TEXT PRIMARY KEY,
  recipient TEXT NOT NULL,
  sender TEXT NOT NULL,
  payload TEXT NOT NULL,
  hops INTEGER NOT NULL DEFAULT 0,
  max_hops INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
)''');
      await db.execute('CREATE INDEX mesh_bundles_recipient ON mesh_bundles(recipient)');
      await db.execute('CREATE INDEX mesh_bundles_expiry ON mesh_bundles(expires_at)');
    }
    if (from < 4) {
      // Group keys and check-ins were not tied to a persona, so a decoy space
      // could read the real one's group chains and check-ins. Rows that are
      // already there belong to the first persona, which is where they were
      // written from.
      await db.execute('''
CREATE TABLE IF NOT EXISTS sender_keys_v4 (
  persona_index INTEGER NOT NULL DEFAULT 0,
  group_id TEXT NOT NULL,
  sender_identity TEXT NOT NULL,
  state TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (persona_index, group_id, sender_identity)
)''');
      await db.execute(
        'INSERT OR REPLACE INTO sender_keys_v4(persona_index, group_id, sender_identity, state, updated_at) '
        'SELECT 0, group_id, sender_identity, state, updated_at FROM sender_keys',
      );
      await db.execute('DROP TABLE sender_keys');
      await db.execute('ALTER TABLE sender_keys_v4 RENAME TO sender_keys');
      final checkinColumns = await db.rawQuery('PRAGMA table_info(checkins)');
      final hasPersona = checkinColumns.any((c) => c['name'] == 'persona_index');
      if (!hasPersona) {
        await db.execute('ALTER TABLE checkins ADD COLUMN persona_index INTEGER NOT NULL DEFAULT 0');
      }
      await db.execute('CREATE INDEX IF NOT EXISTS checkins_persona ON checkins(persona_index, deadline_at)');
    }
    if (from < 3) {
      // A message that could not be read used to be dropped on the floor. Now
      // it is retried a few times and then kept here, with the reason, so it
      // can be read again instead of vanishing.
      await db.execute('''
CREATE TABLE IF NOT EXISTS envelope_attempts (
  id TEXT PRIMARY KEY,
  attempts INTEGER NOT NULL DEFAULT 0,
  last_error TEXT NOT NULL DEFAULT '',
  updated_at INTEGER NOT NULL
)''');
      await db.execute('''
CREATE TABLE IF NOT EXISTS parked_envelopes (
  id TEXT PRIMARY KEY,
  from_identity TEXT NOT NULL DEFAULT '',
  ciphertext TEXT NOT NULL DEFAULT '',
  payload TEXT NOT NULL DEFAULT '',
  chat_id TEXT NOT NULL DEFAULT '',
  error TEXT NOT NULL DEFAULT '',
  parked_at INTEGER NOT NULL
)''');
    }
  }

  Future<void> close() => db.close();

  // ---------------------------------------------------------------- settings

  Future<String?> getSetting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: <Object?>[key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) => db.insert(
        'settings',
        <String, Object?>{'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  // ---------------------------------------------------------------- personas

  Future<List<Persona>> personas() async {
    final rows = await db.query('personas', orderBy: 'persona_index ASC');
    return rows.map(Persona.fromMap).toList();
  }

  Future<Persona?> activePersona() async {
    final rows = await db.query('personas', where: 'active = 1', limit: 1);
    if (rows.isEmpty) return null;
    return Persona.fromMap(rows.first);
  }

  Future<void> upsertPersona(Persona persona) => db.insert(
        'personas',
        persona.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> setActivePersona(int index) async {
    await db.transaction((txn) async {
      await txn.update('personas', <String, Object?>{'active': 0});
      await txn.update('personas', <String, Object?>{'active': 1},
          where: 'persona_index = ?', whereArgs: <Object?>[index]);
    });
  }

  Future<void> deletePersona(int index) async {
    await db.delete('personas', where: 'persona_index = ?', whereArgs: <Object?>[index]);
    await db.delete('contacts', where: 'persona_index = ?', whereArgs: <Object?>[index]);
    await db.delete('chats', where: 'persona_index = ?', whereArgs: <Object?>[index]);
  }

  // ---------------------------------------------------------------- contacts

  Future<List<Contact>> contacts({required int personaIndex, bool includeRequests = false}) async {
    final rows = await db.query(
      'contacts',
      where: includeRequests ? 'persona_index = ?' : 'persona_index = ? AND request_pending = 0',
      whereArgs: <Object?>[personaIndex],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Contact.fromMap).toList();
  }

  Future<Contact?> contact(String identity, int personaIndex) async {
    final rows = await db.query(
      'contacts',
      where: 'identity = ? AND persona_index = ?',
      whereArgs: <Object?>[identity, personaIndex],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Contact.fromMap(rows.first);
  }

  Future<void> upsertContact(Contact contact) => db.insert(
        'contacts',
        contact.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> setContactFlag(String identity, int personaIndex, String column, bool value) =>
      db.update(
        'contacts',
        <String, Object?>{column: value ? 1 : 0},
        where: 'identity = ? AND persona_index = ?',
        whereArgs: <Object?>[identity, personaIndex],
      );

  Future<void> deleteContact(String identity, int personaIndex) => db.delete(
        'contacts',
        where: 'identity = ? AND persona_index = ?',
        whereArgs: <Object?>[identity, personaIndex],
      );

  // ------------------------------------------------------------------- chats

  Future<List<Chat>> chats({required int personaIndex, bool archived = false}) async {
    final rows = await db.query(
      'chats',
      where: 'persona_index = ? AND archived = ?',
      whereArgs: <Object?>[personaIndex, archived ? 1 : 0],
      orderBy: 'pinned DESC, COALESCE(last_message_at, created_at) DESC',
    );
    return rows.map(Chat.fromMap).toList();
  }

  /// The newest message of every chat, so the conversation list can show what
  /// was said last instead of a raw identity code.
  Future<Map<String, ChatPreview>> chatPreviews({required int personaIndex}) async {
    final rows = await db.rawQuery(
      '''
SELECT m.chat_id, m.kind, m.body, m.outgoing, m.deleted, m.status, m.media,
       c.mode AS capsule_mode, c.unlock_at AS capsule_unlock_at
FROM messages m
JOIN chats ch ON ch.id = m.chat_id
LEFT JOIN capsules c ON c.message_id = m.id
WHERE ch.persona_index = ?
  AND m.id = (
    SELECT m2.id FROM messages m2 WHERE m2.chat_id = m.chat_id
    ORDER BY COALESCE(m2.sent_at, 0) DESC, COALESCE(m2.received_at, 0) DESC LIMIT 1
  )
''',
      <Object?>[personaIndex],
    );
    final out = <String, ChatPreview>{};
    for (final row in rows) {
      final chatId = row['chat_id'] as String;
      final unlock = (row['capsule_unlock_at'] as num?)?.toInt();
      out[chatId] = ChatPreview(
        chatId: chatId,
        kind: row['kind'] as String? ?? 'text',
        body: row['body'] as String? ?? '',
        outgoing: (row['outgoing'] as num?)?.toInt() == 1,
        deleted: (row['deleted'] as num?)?.toInt() == 1,
        capsuleMode: row['capsule_mode'] as String?,
        capsuleUnlockAt: unlock == null ? null : DateTime.fromMillisecondsSinceEpoch(unlock),
        status: messageStatusFromString(row['status'] as String?),
        durationMs: _durationFromMedia(row['media'] as String?),
      );
    }
    return out;
  }

  int? _durationFromMedia(String? media) {
    if (media == null || media.isEmpty) return null;
    try {
      final decoded = jsonDecode(media);
      if (decoded is Map<String, dynamic>) {
        final value = decoded['duration_ms'];
        if (value is num) return value.toInt();
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  Future<Chat?> chat(String id) async {
    final rows = await db.query('chats', where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    if (rows.isEmpty) return null;
    return Chat.fromMap(rows.first);
  }

  Future<Chat?> directChatFor(String peerIdentity, int personaIndex) async {
    final rows = await db.query(
      'chats',
      where: 'persona_index = ? AND kind = ? AND peer_identity = ?',
      whereArgs: <Object?>[personaIndex, 'direct', peerIdentity],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Chat.fromMap(rows.first);
  }

  Future<void> upsertChat(Chat chat) => db.insert(
        'chats',
        chat.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> updateChat(String id, Map<String, Object?> values) =>
      db.update('chats', values, where: 'id = ?', whereArgs: <Object?>[id]);

  Future<void> deleteChat(String id) async {
    await db.delete('messages', where: 'chat_id = ?', whereArgs: <Object?>[id]);
    await db.delete('outbox', where: 'chat_id = ?', whereArgs: <Object?>[id]);
    await db.delete('chats', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  // ---------------------------------------------------------------- messages

  Future<void> insertMessage(Message message) async {
    await db.insert('messages', message.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    await db.insert(
      'messages_fts',
      <String, Object?>{'message_id': message.id, 'body': message.body},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    // Writing your own message clears the badge. An incoming message must
    // leave the count alone: it is incremented below. Passing null here used to
    // set the column to NULL and break the NOT NULL constraint, so every
    // incoming message failed to store.
    final chatUpdate = <String, Object?>{
      'last_message_at': (message.sentAt ?? DateTime.now()).millisecondsSinceEpoch,
    };
    if (message.outgoing) {
      chatUpdate['unread'] = 0;
    }
    await db.update(
      'chats',
      chatUpdate,
      where: 'id = ?',
      whereArgs: <Object?>[message.chatId],
    );
    if (!message.outgoing) {
      await db.rawUpdate(
        'UPDATE chats SET unread = unread + 1 WHERE id = ?',
        <Object?>[message.chatId],
      );
    }
  }

  /// One page of a conversation, newest first. Callers page with [before].
  Future<List<Message>> messages(String chatId, {DateTime? before, int limit = 50}) async {
    final rows = await db.query(
      'messages',
      where: before == null ? 'chat_id = ?' : 'chat_id = ? AND sent_at < ?',
      whereArgs: <Object?>[chatId, if (before != null) before.millisecondsSinceEpoch],
      orderBy: 'sent_at DESC',
      limit: limit,
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<Message?> message(String id) async {
    final rows = await db.query('messages', where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    if (rows.isEmpty) return null;
    return Message.fromMap(rows.first);
  }

  Future<void> updateMessage(String id, Map<String, Object?> values) async {
    await db.update('messages', values, where: 'id = ?', whereArgs: <Object?>[id]);
    if (values.containsKey('body')) {
      await db.update(
        'messages_fts',
        <String, Object?>{'body': values['body']},
        where: 'message_id = ?',
        whereArgs: <Object?>[id],
      );
    }
  }

  Future<void> markChatRead(String chatId) =>
      db.update('chats', <String, Object?>{'unread': 0}, where: 'id = ?', whereArgs: <Object?>[chatId]);

  /// Full-text search across one persona's conversations.
  Future<List<Message>> search(String query, {required int personaIndex, int limit = 50}) async {
    if (query.trim().isEmpty) return <Message>[];
    final rows = await db.rawQuery(
      '''SELECT m.* FROM messages_fts f
         JOIN messages m ON m.id = f.message_id
         JOIN chats c ON c.id = m.chat_id
         WHERE messages_fts MATCH ? AND c.persona_index = ?
         ORDER BY m.sent_at DESC LIMIT ?''',
      <Object?>['${query.trim()}*', personaIndex, limit],
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<void> toggleStar(String messageId, bool starred) => db.update(
        'messages',
        <String, Object?>{'starred': starred ? 1 : 0},
        where: 'id = ?',
        whereArgs: <Object?>[messageId],
      );

  Future<List<Message>> starred({required int personaIndex}) async {
    final rows = await db.rawQuery(
      '''SELECT m.* FROM messages m JOIN chats c ON c.id = m.chat_id
         WHERE m.starred = 1 AND c.persona_index = ? ORDER BY m.sent_at DESC''',
      <Object?>[personaIndex],
    );
    return rows.map(Message.fromMap).toList();
  }

  /// Messages that should disappear, so a timer can delete them.
  Future<List<Message>> expiredMessages(DateTime now) async {
    final rows = await db.query(
      'messages',
      where: 'expires_at IS NOT NULL AND expires_at <= ?',
      whereArgs: <Object?>[now.millisecondsSinceEpoch],
    );
    return rows.map(Message.fromMap).toList();
  }

  Future<void> purgeExpiredMessages(DateTime now) async {
    final expired = await expiredMessages(now);
    for (final m in expired) {
      await db.delete('messages', where: 'id = ?', whereArgs: <Object?>[m.id]);
      await db.delete('messages_fts', where: 'message_id = ?', whereArgs: <Object?>[m.id]);
    }
  }

  /// "On this day" for Memory Lane (feature I): same calendar day, earlier years.
  Future<List<Message>> onThisDay(DateTime day, {required int personaIndex}) async {
    final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
    final rows = await db.rawQuery(
      '''SELECT m.* FROM messages m JOIN chats c ON c.id = m.chat_id
         WHERE c.persona_index = ?
           AND strftime('%m-%d', m.sent_at / 1000, 'unixepoch') = ?
           AND m.sent_at < ?
         ORDER BY m.sent_at DESC LIMIT 50''',
      <Object?>[personaIndex, '${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}', start],
    );
    return rows.map(Message.fromMap).toList();
  }

  // ------------------------------------------------------------------ outbox

  Future<int> enqueueOutbox({
    required String chatId,
    required String messageId,
    required String peerIdentity,
    required Map<String, dynamic> payload,
    DateTime? nextAttemptAt,
  }) =>
      db.insert('outbox', <String, Object?>{
        'chat_id': chatId,
        'message_id': messageId,
        'peer_identity': peerIdentity,
        'payload': jsonEncode(payload),
        'attempts': 0,
        'next_attempt_at': (nextAttemptAt ?? DateTime.now()).millisecondsSinceEpoch,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

  Future<List<Map<String, Object?>>> dueOutbox({int limit = 50}) => db.query(
        'outbox',
        where: 'next_attempt_at <= ?',
        whereArgs: <Object?>[DateTime.now().millisecondsSinceEpoch],
        orderBy: 'id ASC',
        limit: limit,
      );

  Future<void> deleteOutbox(int id) => db.delete('outbox', where: 'id = ?', whereArgs: <Object?>[id]);

  /// Saves what a queued row has already been sealed into, so a retry sends the
  /// same bytes instead of sealing again under a new ratchet counter.
  Future<void> updateOutboxPayload(int id, String payload) => db.update(
        'outbox',
        <String, Object?>{'payload': payload},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  /// Drops a message that has not left the phone yet: its outbox rows and the
  /// row itself, so a send the user called back leaves nothing behind.
  Future<int> deleteQueuedMessage(String messageId) async {
    final removed = await db.delete('outbox', where: 'message_id = ?', whereArgs: <Object?>[messageId]);
    await db.delete('messages', where: 'id = ?', whereArgs: <Object?>[messageId]);
    await db.delete('messages_fts', where: 'message_id = ?', whereArgs: <Object?>[messageId]);
    return removed;
  }

  Future<void> retryOutbox(int id, int attempts, DateTime nextAttemptAt) => db.update(
        'outbox',
        <String, Object?>{'attempts': attempts, 'next_attempt_at': nextAttemptAt.millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  /// How many queued messages are due now. Cheaper than reading them when the
  /// only question is whether there is anything to do.
  Future<int> dueOutboxCount() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM outbox WHERE next_attempt_at <= ?',
      <Object?>[DateTime.now().millisecondsSinceEpoch],
    );
    return (rows.first['c'] as num).toInt();
  }

  Future<int> outboxCount() async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM outbox');
    return (rows.first['c'] as num).toInt();
  }

  // ---------------------------------------------------------------- sessions

  Future<Map<String, Object?>?> sessionRow(String peerIdentity, int personaIndex) async {
    final rows = await db.query(
      'sessions',
      where: 'peer_identity = ? AND persona_index = ?',
      whereArgs: <Object?>[peerIdentity, personaIndex],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> saveSession({
    required String peerIdentity,
    required int personaIndex,
    required String state,
    required String associatedData,
    bool established = true,
  }) =>
      db.insert(
        'sessions',
        <String, Object?>{
          'peer_identity': peerIdentity,
          'persona_index': personaIndex,
          'state': state,
          'associated_data': associatedData,
          'established': established ? 1 : 0,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> deleteSession(String peerIdentity, int personaIndex) => db.delete(
        'sessions',
        where: 'peer_identity = ? AND persona_index = ?',
        whereArgs: <Object?>[peerIdentity, personaIndex],
      );

  // ----------------------------------------------------------------- prekeys

  Future<void> savePreKey({
    required int personaIndex,
    required String kind,
    required int keyId,
    required String priv,
    required String pub,
  }) =>
      db.insert(
        'prekeys',
        <String, Object?>{
          'persona_index': personaIndex,
          'kind': kind,
          'key_id': keyId,
          'priv': priv,
          'pub': pub,
          'used': 0,
          'created_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> preKeys(int personaIndex, String kind, {bool unusedOnly = false}) =>
      db.query(
        'prekeys',
        where: unusedOnly
            ? 'persona_index = ? AND kind = ? AND used = 0'
            : 'persona_index = ? AND kind = ?',
        whereArgs: <Object?>[personaIndex, kind],
        orderBy: 'key_id ASC',
      );

  Future<void> markPreKeyUsed(int personaIndex, String kind, int keyId) => db.update(
        'prekeys',
        <String, Object?>{'used': 1},
        where: 'persona_index = ? AND kind = ? AND key_id = ?',
        whereArgs: <Object?>[personaIndex, kind, keyId],
      );

  Future<int> nextPreKeyId(int personaIndex, String kind) async {
    final rows = await db.rawQuery(
      'SELECT MAX(key_id) AS m FROM prekeys WHERE persona_index = ? AND kind = ?',
      <Object?>[personaIndex, kind],
    );
    final max = rows.first['m'];
    return max == null ? 1 : (max as num).toInt() + 1;
  }

  // ------------------------------------------------------- envelope dedupe

  Future<bool> hasSeenEnvelope(String id) async {
    final rows = await db.query('seen_envelopes', where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> markEnvelopeSeen(String id) => db.insert(
        'seen_envelopes',
        <String, Object?>{'id': id, 'seen_at': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

  /// Counts one failed attempt at opening an envelope and returns the new
  /// count. A transient failure is retried on the next poll; a message that
  /// keeps failing is parked rather than lost.
  Future<int> bumpEnvelopeAttempt(String id, String error) async {
    final rows = await db.query('envelope_attempts', where: 'id = ?', whereArgs: <Object?>[id], limit: 1);
    final attempts = (rows.isEmpty ? 0 : (rows.first['attempts'] as num).toInt()) + 1;
    await db.insert(
      'envelope_attempts',
      <String, Object?>{
        'id': id,
        'attempts': attempts,
        'last_error': error,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return attempts;
  }

  Future<void> clearEnvelopeAttempts(String id) =>
      db.delete('envelope_attempts', where: 'id = ?', whereArgs: <Object?>[id]);

  /// Keeps a message that could not be read or routed. Either [ciphertext] (it
  /// never opened) or [payload] (it opened but routing threw) is set.
  Future<void> parkEnvelope({
    required String id,
    required String fromIdentity,
    required String error,
    String ciphertext = '',
    String payload = '',
    String chatId = '',
  }) =>
      db.insert(
        'parked_envelopes',
        <String, Object?>{
          'id': id,
          'from_identity': fromIdentity,
          'ciphertext': ciphertext,
          'payload': payload,
          'chat_id': chatId,
          'error': error,
          'parked_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> parkedEnvelopes() =>
      db.query('parked_envelopes', orderBy: 'parked_at ASC');

  Future<int> parkedEnvelopeCount() async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM parked_envelopes');
    return (rows.first['n'] as num).toInt();
  }

  Future<void> deleteParkedEnvelope(String id) =>
      db.delete('parked_envelopes', where: 'id = ?', whereArgs: <Object?>[id]);

  // ------------------------------------------------------------ sender keys

  Future<void> saveSenderKey({
    required int personaIndex,
    required String groupId,
    required String senderIdentity,
    required String state,
  }) =>
      db.insert(
        'sender_keys',
        <String, Object?>{
          'persona_index': personaIndex,
          'group_id': groupId,
          'sender_identity': senderIdentity,
          'state': state,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<String?> senderKey(int personaIndex, String groupId, String senderIdentity) async {
    final rows = await db.query(
      'sender_keys',
      where: 'persona_index = ? AND group_id = ? AND sender_identity = ?',
      whereArgs: <Object?>[personaIndex, groupId, senderIdentity],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['state'] as String?;
  }

  // ----------------------------------------------------------------- groups

  Future<void> upsertGroup(Map<String, Object?> group) => db.insert(
        'groups',
        group,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> groups(int personaIndex) =>
      db.query('groups', where: 'persona_index = ?', whereArgs: <Object?>[personaIndex]);

  // ---------------------------------------------------------------- statuses

  Future<void> insertStatus(Map<String, Object?> status) => db.insert(
        'statuses',
        status,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> activeStatuses(DateTime now) => db.query(
        'statuses',
        where: 'expires_at > ?',
        whereArgs: <Object?>[now.millisecondsSinceEpoch],
        orderBy: 'created_at DESC',
      );

  Future<List<Map<String, Object?>>> statuses(int personaIndex, {DateTime? now}) {
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return db.query(
      'statuses',
      where: 'persona_index = ? AND expires_at > ?',
      whereArgs: <Object?>[personaIndex, at],
      orderBy: 'created_at DESC',
    );
  }

  Future<void> purgeExpiredStatuses(DateTime now) =>
      db.delete('statuses', where: 'expires_at <= ?', whereArgs: <Object?>[now.millisecondsSinceEpoch]);

  // ---------------------------------------------------------------- capsules

  Future<void> insertCapsule(Map<String, Object?> capsule) => db.insert(
        'capsules',
        capsule,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> capsulesForChat(String chatId) =>
      db.query('capsules', where: 'chat_id = ?', whereArgs: <Object?>[chatId]);

  Future<void> markCapsuleReleased(String id) => db.update(
        'capsules',
        <String, Object?>{'released': 1},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  // ---------------------------------------------------------------- checkins

  Future<void> insertCheckin(Map<String, Object?> checkin) => db.insert(
        'checkins',
        checkin,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<List<Map<String, Object?>>> openCheckins(int personaIndex, DateTime now) => db.query(
        'checkins',
        where: 'persona_index = ? AND confirmed_at IS NULL AND released_at IS NULL AND deadline_at > ?',
        whereArgs: <Object?>[personaIndex, now.millisecondsSinceEpoch],
        orderBy: 'deadline_at ASC',
      );

  Future<void> confirmCheckin(String id) => db.update(
        'checkins',
        <String, Object?>{'confirmed_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  Future<Map<String, Object?>?> checkin(int personaIndex, String id) async {
    final rows = await db.query(
      'checkins',
      where: 'persona_index = ? AND id = ?',
      whereArgs: <Object?>[personaIndex, id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Check-ins still waiting for an answer, whether or not the deadline passed.
  Future<List<Map<String, Object?>>> activeCheckins(int personaIndex) => db.query(
        'checkins',
        where: 'persona_index = ? AND confirmed_at IS NULL AND released_at IS NULL',
        whereArgs: <Object?>[personaIndex],
        orderBy: 'deadline_at ASC',
      );

  /// Check-ins whose deadline has passed and that nobody confirmed.
  Future<List<Map<String, Object?>>> dueCheckins(int personaIndex, DateTime now) => db.query(
        'checkins',
        where: 'persona_index = ? AND confirmed_at IS NULL AND released_at IS NULL AND deadline_at <= ?',
        whereArgs: <Object?>[personaIndex, now.millisecondsSinceEpoch],
        orderBy: 'deadline_at ASC',
      );

  Future<void> markCheckinReleased(String id) => db.update(
        'checkins',
        <String, Object?>{'released_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );

  /// Forgets a message's media: its cache row and the pointer to the blob.
  Future<void> forgetMedia(String messageId) async {
    final rows = await db.query('messages', columns: <String>['media'], where: 'id = ?', whereArgs: <Object?>[messageId], limit: 1);
    final raw = rows.isEmpty ? null : rows.first['media'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        final media = jsonDecode(raw);
        if (media is Map && media['blob'] is String) {
          await db.delete('media_cache', where: 'blob_id = ?', whereArgs: <Object?>[media['blob']]);
        }
      } on FormatException {
        // A media column we cannot read still gets cleared below.
      }
    }
    await db.update('messages', <String, Object?>{'media': null}, where: 'id = ?', whereArgs: <Object?>[messageId]);
  }

  // ------------------------------------------------------------- media cache

  Future<void> cacheMedia(Map<String, Object?> media) => db.insert(
        'media_cache',
        media,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<Map<String, Object?>?> cachedMedia(String blobId) async {
    final rows = await db.query('media_cache', where: 'blob_id = ?', whereArgs: <Object?>[blobId], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Everything, for an encrypted backup export.
  Future<Map<String, List<Map<String, Object?>>>> exportAll() async {
    const tables = <String>[
      'personas',
      'contacts',
      'chats',
      'messages',
      'sessions',
      'prekeys',
      'sender_keys',
      'groups',
      'statuses',
      'capsules',
      'checkins',
      'settings',
    ];
    final out = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      out[table] = await db.query(table);
    }
    return out;
  }

  /// Restores a backup produced by [exportAll].
  Future<void> importAll(Map<String, dynamic> data) async {
    await db.transaction((txn) async {
      for (final entry in data.entries) {
        final table = entry.key;
        final rows = entry.value;
        if (rows is! List) continue;
        await txn.delete(table);
        for (final row in rows) {
          if (row is Map) {
            await txn.insert(table, row.cast<String, Object?>());
          }
        }
      }
    });
  }
}
