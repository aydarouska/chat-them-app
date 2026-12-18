import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// =====================================================================
/// التخزين المحلي (Offline-first) بـ SQLite
///
/// جدولين:
///  - messages: كاش للرسايل (الصف من السيرفر + المحتوى بعد فكه)
///    => الشات بيفتح فورًا من غير نت، وبعدين بنجيب الجديد بس.
///  - outbox: طابور الرسايل اللي لسه ماتبعتتش
///    => تكتب وإنت في الأسانسير، وأول ما النت يرجع تتبعت لوحدها.
/// =====================================================================
class LocalStore {
  LocalStore(this.db);

  final Database db;

  static Future<LocalStore> open({String? path, DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await getDatabasesPath(), 'chat_them.db');
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: 1, onCreate: _create),
    );
    return LocalStore(db);
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        owner_id TEXT NOT NULL,          -- صاحب الكاش (لو أكتر من حساب على نفس الموبايل)
        created_at TEXT NOT NULL,
        row_json TEXT NOT NULL,           -- الصف زي ما جه من السيرفر
        payload_json TEXT,                -- المحتوى بعد فك التشفير
        content_key TEXT                  -- مفتاح المحتوى (Base64) للميديا والورقة المشتركة
      )''');
    // فهرس علشان جلب رسايل محادثة مترتبة بالوقت يبقى سريع
    await db.execute('CREATE INDEX idx_msg_conv ON messages(owner_id, conversation_id, created_at)');
    await db.execute('''
      CREATE TABLE outbox (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        conversation_id TEXT NOT NULL,
        rpc TEXT,                         -- لو الرسالة بتتبعت بدالة (مقفولة) بدل insert عادي
        row_json TEXT NOT NULL,
        payload_json TEXT,
        content_key TEXT,
        attempts INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )''');
  }

  // ------------------------------- الكاش -------------------------------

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

  /// آخر [limit] رسالة في المحادثة (أو اللي قبل [before] للتحميل لورا)
  Future<List<ChatMessage>> messages(String ownerId, String conversationId, {int limit = 60, DateTime? before}) async {
    final rows = await db.query(
      'messages',
      where: 'owner_id = ? AND conversation_id = ?${before != null ? ' AND created_at < ?' : ''}',
      whereArgs: [ownerId, conversationId, if (before != null) before.toIso8601String()],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    // reversed علشان ترجع من الأقدم للأحدث (زي ما بتتعرض)
    return rows.reversed.map(_fromCache).toList();
  }

  /// آخر رسالة متخزنة في كل محادثة (لمعاينة قايمة الشاتات من غير نت)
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

  // ------------------------------- الطابور -------------------------------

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
