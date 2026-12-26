import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// =====================================================================
/// Local storage (offline-first) with SQLite
///
/// Two tables:
///  - messages: message cache (the server row + the decrypted content)
///    => The chat opens instantly without a connection, then we fetch only what is new.
///  - outbox: queue of messages not sent yet
///    => Write in the elevator, and it sends itself once the connection is back.
/// =====================================================================
class LocalStore {
  LocalStore(this.db);

  final Database db;

  static Future<LocalStore> open({String? path, DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await getDatabasesPath(), 'chat_them.db');
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: 2, onCreate: _create, onUpgrade: _upgrade),
    );
    return LocalStore(db);
  }

  /// Version 2: the cache key includes the account. The cache is rebuilt from the server,
  /// so it is simply recreated; messages waiting in the outbox are kept
  static Future<void> _upgrade(Database db, int from, int to) async {
    await db.execute('DROP TABLE IF EXISTS messages');
    await _createCache(db);
  }

  static Future<void> _createCache(Database db) async {
    await db.execute('''
      CREATE TABLE messages (
        id TEXT NOT NULL,
        conversation_id TEXT NOT NULL,
        owner_id TEXT NOT NULL,          -- cache owner (if one phone has several accounts)
        created_at TEXT NOT NULL,
        row_json TEXT NOT NULL,           -- the row exactly as the server sent it
        payload_json TEXT,                -- the decrypted content
        content_key TEXT                  -- content key (Base64) for media and shared notes
        -- Two accounts on one phone each keep their own copy of the same message
        ,PRIMARY KEY (owner_id, id)
      )''');
    // Index that makes fetching a conversation's messages in time order fast
    await db.execute('CREATE INDEX idx_msg_conv ON messages(owner_id, conversation_id, created_at)');
  }

  static Future<void> _create(Database db, int version) async {
    await _createCache(db);
    await db.execute('''
      CREATE TABLE outbox (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        conversation_id TEXT NOT NULL,
        rpc TEXT,                         -- set when the message is sent by a function (locked) instead of a plain insert
        row_json TEXT NOT NULL,
        payload_json TEXT,
        content_key TEXT,
        attempts INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )''');
  }

  // ------------------------------- Cache -------------------------------

  Future<void> upsertMessage(String ownerId, ChatMessage m) async {
    await db.insert(
      'messages',
      {
        'id': m.id,
        'conversation_id': m.conversationId,
        'owner_id': ownerId,
        'created_at': m.createdAt.toIso8601String(),
        'row_json': jsonEncode(m.toRow()),
        'payload_json': m.payload == null ? null : jsonEncode(m.payload),
        'content_key': m.contentKey == null ? null : base64Encode(m.contentKey!),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// The last [limit] messages in the conversation (or the ones before [before] when loading older ones)
  Future<List<ChatMessage>> messages(String ownerId, String conversationId, {int limit = 60, DateTime? before}) async {
    final rows = await db.query(
      'messages',
      where: 'owner_id = ? AND conversation_id = ?${before != null ? ' AND created_at < ?' : ''}',
      whereArgs: [ownerId, conversationId, if (before != null) before.toIso8601String()],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    // reversed so they come back oldest to newest (the way they are displayed)
    return rows.reversed.map(_fromCache).toList();
  }

  /// Last stored message of each conversation (for the offline chat list preview)
  Future<ChatMessage?> lastMessage(String ownerId, String conversationId) async {
    final rows = await db.query('messages',
        where: 'owner_id = ? AND conversation_id = ?',
        whereArgs: [ownerId, conversationId],
        orderBy: 'created_at DESC',
        limit: 1);
    return rows.isEmpty ? null : _fromCache(rows.first);
  }

  Future<DateTime?> newestTimestamp(String ownerId, String conversationId) async {
    final r = await db.rawQuery('SELECT MAX(created_at) AS t FROM messages WHERE owner_id = ? AND conversation_id = ?',
        [ownerId, conversationId]);
    final t = r.first['t'] as String?;
    return t == null ? null : DateTime.parse(t);
  }

  ChatMessage _fromCache(Map<String, Object?> r) {
    final m = ChatMessage.fromRow(jsonDecode(r['row_json'] as String) as Map<String, dynamic>);
    final pj = r['payload_json'] as String?;
    if (pj != null) m.payload = jsonDecode(pj) as Map<String, dynamic>;
    final ck = r['content_key'] as String?;
    if (ck != null) m.contentKey = base64Decode(ck);
    return m;
  }

  // ------------------------------- Outbox -------------------------------

  Future<void> enqueue(String ownerId, ChatMessage m, {String? rpc, Map<String, dynamic>? rowOverride}) async {
    await db.insert(
      'outbox',
      {
        'id': m.id,
        'owner_id': ownerId,
        'conversation_id': m.conversationId,
        'rpc': rpc,
        'row_json': jsonEncode(rowOverride ?? m.toRow()),
        'payload_json': m.payload == null ? null : jsonEncode(m.payload),
        'content_key': m.contentKey == null ? null : base64Encode(m.contentKey!),
        'created_at': m.createdAt.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<OutboxItem>> pending(String ownerId) async {
    final rows = await db.query('outbox', where: 'owner_id = ?', whereArgs: [ownerId], orderBy: 'created_at');
    return rows
        .map((r) => OutboxItem(
              id: r['id'] as String,
              conversationId: r['conversation_id'] as String,
              rpc: r['rpc'] as String?,
              row: jsonDecode(r['row_json'] as String) as Map<String, dynamic>,
              payload:
                  r['payload_json'] == null ? null : jsonDecode(r['payload_json'] as String) as Map<String, dynamic>,
              contentKey: r['content_key'] as String?,
              attempts: r['attempts'] as int,
            ))
        .toList();
  }

  Future<void> markAttempt(String id) => db.rawUpdate('UPDATE outbox SET attempts = attempts + 1 WHERE id = ?', [id]);

  Future<void> dequeue(String id) => db.delete('outbox', where: 'id = ?', whereArgs: [id]);

  /// Remove everything kept for one account (when it is deleted)
  Future<void> clearFor(String ownerId) async {
    await db.delete('messages', where: 'owner_id = ?', whereArgs: [ownerId]);
    await db.delete('outbox', where: 'owner_id = ?', whereArgs: [ownerId]);
  }

  Future<void> clearAll() async {
    await db.delete('messages');
    await db.delete('outbox');
  }
}

class OutboxItem {
  OutboxItem({
    required this.id,
    required this.conversationId,
    required this.rpc,
    required this.row,
    required this.payload,
    required this.contentKey,
    required this.attempts,
  });

  final String id;
  final String conversationId;
  final String? rpc;
  final Map<String, dynamic> row;
  final Map<String, dynamic>? payload;
  final String? contentKey;
  final int attempts;
}
