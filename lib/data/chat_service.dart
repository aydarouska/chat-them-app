import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/uuid_v7.dart';
import '../crypto/e2ee.dart';
import '../crypto/key_store.dart';
import 'local_store.dart';
import 'media_service.dart';
import 'models.dart';

/// =====================================================================
/// ChatService — قلب التطبيق
/// مسؤول عن: جلب المحادثات والرسايل، التشفير وفكه، الطابور (Outbox)،
/// وقناة المستخدم الخاصة اللي بتبلغه بأي رسالة جديدة في أي محادثة.
/// =====================================================================
class ChatService {
  ChatService({
    required this.client,
    required this.keys,
    required this.local,
    required this.media,
  });

  final SupabaseClient client;
  final KeyStore keys;
  final LocalStore local;
  final MediaService media;

  String get myId => client.auth.currentUser!.id;

  /// كاش البروفايلات علشان مانجيبش نفس البروفايل كل شوية
  final Map<String, Profile> _profiles = {};
  Map<String, Profile> get profiles => _profiles;

  /// أحداث للواجهة: رسالة اتبعتت من الطابور / وصل حدث في الـ inbox
  final _sentCtrl = StreamController<ChatMessage>.broadcast();
  final _inboxCtrl = StreamController<Map<String, dynamic>>.broadcast();
  Stream<ChatMessage> get onSent => _sentCtrl.stream;
  Stream<Map<String, dynamic>> get onInbox => _inboxCtrl.stream;

  RealtimeChannel? _userChannel;
  Timer? _flushTimer;
  bool _flushing = false;

  // ===================================================================
  // التشغيل والإيقاف
  // ===================================================================

  Future<void> start() async {
    await keys.ensureIdentity();
    _subscribeUserChannel();
    // كل 8 ثواني نجرب نفضي الطابور (لو فيه حاجة متعلقة بسبب النت)
    _flushTimer = Timer.periodic(const Duration(seconds: 8), (_) => flushOutbox());
    unawaited(flushOutbox());
  }

  Future<void> stop() async {
    _flushTimer?.cancel();
    if (_userChannel != null) await client.removeChannel(_userChannel!);
    _userChannel = null;
    _profiles.clear();
    keys.clear();
  }

  /// قناة `user:<id>` — السيرفر بيبعت عليها "inbox" لما توصل رسالة في أي محادثة
  void _subscribeUserChannel() {
    _userChannel = client
        .channel('user:$myId', opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(
          event: 'inbox',
          callback: (raw) {
            final data = unwrapBroadcast(raw);
            _inboxCtrl.add(data);
            // علامة "وصلت" (✓✓ رمادي): الموبايل استلم الرسالة حتى لو الشات مقفول
            final conv = data['conversation_id'] as String?;
            final at = data['created_at'] as String?;
            if (conv != null && at != null && data['sender_id'] != myId) {
              unawaited(markDelivered(conv, DateTime.parse(at)));
            }
          },
        )
        .subscribe((status, [error]) {
      // أول ما الاتصال يرجع => نفضي الطابور فورًا
      if (status == RealtimeSubscribeStatus.subscribed) unawaited(flushOutbox());
    });
  }

  /// الأحداث اللي جاية من الداتابيز بتبقى ملفوفة: {event, payload: {...}}
  /// والأحداث من الموبايلات ممكن تيجي مباشرة — الدالة دي بتوحد الشكلين
  static Map<String, dynamic> unwrapBroadcast(Map<String, dynamic> raw) {
    final inner = raw['payload'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return raw;
  }

  // ===================================================================
  // البروفايلات
  // ===================================================================

  Future<Profile> me() async => (await fetchProfiles([myId]))[myId]!;

  Future<Map<String, Profile>> fetchProfiles(Iterable<String> ids, {bool refresh = false}) async {
    final missing = ids.where((id) => refresh || !_profiles.containsKey(id)).toSet().toList();
    if (missing.isNotEmpty) {
      final rows = await client.from('chat_profiles').select().inFilter('id', missing);
      for (final r in rows) {
        final p = Profile.fromJson(r);
        _profiles[p.id] = p;
      }
    }
    return {
      for (final id in ids)
        if (_profiles[id] != null) id: _profiles[id]!
    };
  }

  Future<List<Profile>> searchUsers(String q) async {
    final query = q.trim().toLowerCase();
    if (query.length < 2) return [];
    // ilike = بحث من غير ما يفرق بين كابيتال وسمول، و % يعني أي حاجة قبل/بعد
    final rows = await client
        .from('chat_profiles')
        .select()
        .or('username.ilike.%$query%,display_name.ilike.%$query%')
        .neq('id', myId)
        .limit(25);
    return rows.map((r) {
      final p = Profile.fromJson(r);
      _profiles[p.id] = p;
      return p;
    }).toList();
  }

  Future<void> updateMyProfile(Map<String, dynamic> values) async {
    await client.from('chat_profiles').update(values).eq('id', myId);
    await fetchProfiles([myId], refresh: true);
  }

  // ===================================================================
  // المحادثات
  // ===================================================================

  Future<List<ConversationSummary>> conversations() async {
    // استعلام واحد بيجيب المحادثات ومعاها الأعضاء (علاقة embedded في PostgREST)
    final rows = await client
        .from('chat_conversations')
        .select('*, chat_conversation_members(*)')
        .order('last_message_at', ascending: false, nullsFirst: false);

    final memberIds = <String>{};
    for (final r in rows) {
      for (final m in (r['chat_conversation_members'] as List)) {
        memberIds.add(m['user_id'] as String);
      }
    }
    final profiles = await fetchProfiles(memberIds);

    // آخر رسالة في كل محادثة (من السيرفر) علشان المعاينة وعدد غير المقروء
    final lastIds = rows.map((r) => r['last_message_id']).whereType<String>().toList();
    final lastRows =
        lastIds.isEmpty ? <Map<String, dynamic>>[] : await client.from('chat_messages').select().inFilter('id', lastIds);
    final lastById = {for (final r in lastRows) r['id'] as String: ChatMessage.fromRow(r)};

    final result = <ConversationSummary>[];
    for (final r in rows) {
      final members =
          (r['chat_conversation_members'] as List).map((m) => Member.fromJson(Map<String, dynamic>.from(m))).toList();
      final last = lastById[r['last_message_id']];
      if (last != null) await decrypt(last);
      final summary = ConversationSummary(
        id: r['id'] as String,
        kind: r['kind'] as String,
        title: r['title'] as String?,
        avatarUrl: r['avatar_url'] as String?,
        lastMessageAt: r['last_message_at'] == null ? null : DateTime.parse(r['last_message_at'] as String),
        lastMessage: last,
        members: members,
        profiles: profiles,
      );
      summary.unread = await unreadCount(summary);
      result.add(summary);
    }
    return result;
  }

  /// عدد الرسايل اللي ماتقرتش = رسايل الآخرين بعد علامة القراءة بتاعتي
  Future<int> unreadCount(ConversationSummary c) async {
    final mine = c.members.where((m) => m.userId == myId).firstOrNull;
    if (mine == null || c.lastMessageAt == null || !c.lastMessageAt!.isAfter(mine.lastReadAt)) return 0;
    final res = await client
        .from('chat_messages')
        .select('id')
        .eq('conversation_id', c.id)
        .neq('sender_id', myId)
        .gt('created_at', mine.lastReadAt.toIso8601String())
        .limit(100)
        .count(CountOption.exact);
    return res.count;
  }

  Future<String> openDirect(String otherUserId) async =>
      await client.rpc('chat_create_direct_conversation', params: {'p_other_user': otherUserId}) as String;

  Future<String> createGroup(String title, List<String> memberIds) async =>
      await client.rpc('chat_create_group', params: {'p_title': title, 'p_member_ids': memberIds}) as String;

  Future<List<Member>> members(String conversationId) async {
    final rows = await client.from('chat_conversation_members').select().eq('conversation_id', conversationId);
    final list = rows.map(Member.fromJson).toList();
    await fetchProfiles(list.map((m) => m.userId));
    return list;
  }

  Future<Map<String, dynamic>> conversationRow(String id) async =>
      await client.from('chat_conversations').select().eq('id', id).single();

  Future<void> markDelivered(String conversationId, DateTime until) =>
      client.rpc('chat_mark_delivered', params: {'p_conversation_id': conversationId, 'p_until': until.toIso8601String()});

  Future<void> markRead(String conversationId, DateTime until) =>
      client.rpc('chat_mark_read', params: {'p_conversation_id': conversationId, 'p_until': until.toIso8601String()});

  // ===================================================================
  // الرسايل: جلب وفك تشفير
  // ===================================================================

  /// [after]: هات الأحدث من الوقت ده بس (اللي مش في الكاش)
  /// [before]: هات الأقدم (لما تسحب لفوق)
  Future<List<ChatMessage>> fetchMessages(String conversationId,
      {DateTime? after, DateTime? before, int limit = 50}) async {
    var q = client.from('chat_messages').select().eq('conversation_id', conversationId);
    if (after != null) q = q.gt('created_at', after.toIso8601String());
    if (before != null) q = q.lt('created_at', before.toIso8601String());
    final rows = await q.order('created_at', ascending: false).limit(limit);

    final list = rows.map(ChatMessage.fromRow).toList().reversed.toList();
    for (final m in list) {
      await decrypt(m);
      await local.upsertMessage(myId, m);
    }
    return list;
  }

  /// فك تشفير رسالة (لو مش مقفولة). بيملا payload و contentKey
  Future<void> decrypt(ChatMessage m) async {
    if (m.payload != null || m.isDeleted || m.ciphertext == null) return;
    if (m.kind.isLocked) return; // المقفولة بتتفك بـ unlock بس
    final key = await E2ee.unwrapMine(keys: m.keys, myUserId: myId, myPrivateKey: keys.privateKey);
    if (key == null) return;
    try {
      m.payload = await E2ee.decryptJson(m.ciphertext!, key);
      m.contentKey = key;
    } catch (_) {
      // رسالة بايظة أو متلاعب فيها (الـ mac مش مطابق) => تفضل مقفولة
    }
  }

  // ===================================================================
  // الإرسال (عن طريق الطابور)
  // ===================================================================

  /// بيشفر المحتوى لكل أعضاء المحادثة ويرجع رسالة جاهزة للطابور
  Future<ChatMessage> buildMessage({
    required String conversationId,
    required MessageKind kind,
    required Map<String, dynamic> payload,
    required List<Member> members,
    String? mediaPath,
    Map<String, dynamic> mediaMeta = const {},
    String? replyTo,
    String? id,
  }) async {
    final contentKey = await E2ee.newContentKey();
    final ids = members.map((m) => m.userId).toSet()..add(myId);
    final profiles = await fetchProfiles(ids);
    // اللي ماعندوش مفتاح عام (لسه مافتحش التطبيق ولا مرة) مش هيقدر يقرا — بنتخطاه
    final recipients = <String, String>{
      for (final p in profiles.values)
        if (p.publicKey != null) p.id: p.publicKey!,
    };
    final wrapped = await E2ee.wrapForRecipients(
      contentKey: contentKey,
      myPrivateKey: keys.privateKey,
      recipients: recipients,
    );

    return ChatMessage(
      id: id ?? UuidV7.generate(),
      conversationId: conversationId,
      senderId: myId,
      kind: kind,
      createdAt: DateTime.now().toUtc(),
      ciphertext: await E2ee.encryptJson(payload, contentKey),
      keys: wrapped,
      payload: payload,
      contentKey: contentKey,
      mediaPath: mediaPath,
      mediaMeta: mediaMeta,
      replyTo: replyTo,
      isLocal: true,
    );
  }

  /// رسالة عادية => الطابور ثم محاولة إرسال فورية
  /// [encryptedUpload] لو فيه ملف لازم يترفع الأول
  Future<void> enqueue(ChatMessage m, {String? encryptedUpload}) async {
    final row = m.toRow()
      ..remove('created_at')
      ..remove('deleted_at');
    if (encryptedUpload != null) row['_upload'] = encryptedUpload;
    await local.enqueue(myId, m, rowOverride: row);
    await local.upsertMessage(myId, m);
    unawaited(flushOutbox());
  }

  /// رسالة مقفولة (مكان/كبسولة): المحتوى بيتشفر بمفتاح بيتسلم للسيرفر
  /// علشان السيرفر هو اللي يقرر إمتى يسلمه (بدل ما الموبايل يقرر ويتغش)
  Future<ChatMessage> enqueueLocked({
    required String conversationId,
    required MessageKind kind,
    required String text,
    required Map<String, dynamic> lockInfo,
  }) async {
    final contentKey = await E2ee.newContentKey();
    final payload = {'t': text};
    final m = ChatMessage(
      id: UuidV7.generate(),
      conversationId: conversationId,
      senderId: myId,
      kind: kind,
      createdAt: DateTime.now().toUtc(),
      ciphertext: await E2ee.encryptJson(payload, contentKey),
      payload: payload,
      contentKey: contentKey,
      lockInfo: lockInfo,
      isLocal: true,
    );
    await local.enqueue(myId, m, rpc: 'chat_send_locked_message', rowOverride: {
      'p_id': m.id,
      'p_conversation_id': conversationId,
      'p_kind': kind.db,
      'p_ciphertext': m.ciphertext,
      'p_content_key': base64Encode(contentKey),
      'p_lock_info': lockInfo,
    });
    await local.upsertMessage(myId, m);
    unawaited(flushOutbox());
    return m;
  }

  /// تفريغ الطابور بالترتيب. لو رسالة فشلت بسبب النت بنوقف ونستنى الدورة الجاية
  /// (علشان الترتيب يفضل صح). لو فشلت بسبب خطأ دائم بعد 5 محاولات بنشيلها.
  Future<void> flushOutbox() async {
    if (_flushing || client.auth.currentUser == null) return;
    _flushing = true;
    try {
      for (final item in await local.pending(myId)) {
        try {
          if (item.rpc != null) {
            await client.rpc(item.rpc!, params: item.row);
          } else {
            final row = Map<String, dynamic>.from(item.row);
            final upload = row.remove('_upload') as String?;
            if (upload != null && row['media_path'] != null) {
              await media.upload(encryptedPath: upload, storagePath: row['media_path'] as String);
            }
            // upsert مع ignoreDuplicates: لو الرسالة وصلت قبل كده ورد السيرفر ضاع، ماتتكررش
            await client.from('chat_messages').upsert(row, onConflict: 'id', ignoreDuplicates: true);
          }
          await local.dequeue(item.id);

          final sent = ChatMessage.fromRow({
            ...item.row,
            if (item.rpc != null) ...{
              'id': item.row['p_id'],
              'conversation_id': item.row['p_conversation_id'],
              'sender_id': myId,
              'kind': item.row['p_kind'],
              'ciphertext': item.row['p_ciphertext'],
              'lock_info': item.row['p_lock_info'],
            },
            'created_at': UuidV7.timestampOf(item.id).toIso8601String(),
          });
          sent.payload = item.payload;
          if (item.contentKey != null) sent.contentKey = base64Decode(item.contentKey!);
          _sentCtrl.add(sent);
        } on PostgrestException {
          // أخطاء الصلاحيات أو البيانات مش هتتحل بالتكرار
          await local.markAttempt(item.id);
          if (item.attempts >= 4) {
            await local.dequeue(item.id);
            _sentCtrl.add(ChatMessage.fromRow({
              ...item.row,
              'id': item.id,
              'conversation_id': item.conversationId,
              'sender_id': myId,
              'kind': item.row['kind'] ?? item.row['p_kind'] ?? 'text',
              'created_at': UuidV7.timestampOf(item.id).toIso8601String(),
            })
              ..failed = true
              ..isLocal = true);
          }
          // نكمل على اللي بعدها: الخطأ ده خاص بالرسالة دي مش بالنت
        } catch (_) {
          // غالبًا مفيش نت => نوقف ونجرب بعدين
          break;
        }
      }
    } finally {
      _flushing = false;
    }
  }

  // ===================================================================
  // عمليات تانية على الرسايل
  // ===================================================================

  Future<void> deleteForEveryone(String messageId) => client.rpc('chat_delete_message', params: {'p_message_id': messageId});

  Future<void> react(String messageId, String? emoji) async {
    if (emoji == null) {
      await client.from('chat_reactions').delete().eq('message_id', messageId).eq('user_id', myId);
    } else {
      await client.from('chat_reactions').upsert({'message_id': messageId, 'user_id': myId, 'emoji': emoji});
    }
  }

  Future<Map<String, Map<String, String>>> reactionsFor(List<String> messageIds) async {
    if (messageIds.isEmpty) return {};
    final rows = await client.from('chat_reactions').select().inFilter('message_id', messageIds);
    final out = <String, Map<String, String>>{};
    for (final r in rows) {
      out.putIfAbsent(r['message_id'] as String, () => {})[r['user_id'] as String] = r['emoji'] as String;
    }
    return out;
  }

  /// فتح رسالة مقفولة: السيرفر بيرجع المفتاح لو الشرط اتحقق
  /// بيرمي UnlockException بسبب واضح لو لسه مقفولة
  Future<void> unlock(ChatMessage m, {double? lat, double? lng}) async {
    try {
      final key = await client.rpc('chat_unlock_message', params: {
        'p_message_id': m.id,
        'p_lat': lat,
        'p_lng': lng,
      }) as String;
      final k = base64Decode(key);
      m.payload = await E2ee.decryptJson(m.ciphertext!, k);
      m.contentKey = Uint8List.fromList(k);
      await local.upsertMessage(myId, m);
    } on PostgrestException catch (e) {
      throw UnlockException.fromServer(e.message);
    }
  }
}

/// سبب إن الرسالة لسه مقفولة — بنترجمه لرسالة مفهومة للمستخدم
class UnlockException implements Exception {
  UnlockException(this.message, {this.remainingMeters});

  final String message;
  final int? remainingMeters;

  factory UnlockException.fromServer(String raw) {
    if (raw.contains('LOCKED_TIME')) return UnlockException('لسه ميعادها ماجاش ⏳');
    if (raw.contains('LOCATION_REQUIRED')) return UnlockException('محتاجين موقعك علشان نفتحها');
    if (raw.contains('LOCKED_DISTANCE')) {
      // الرسالة شكلها "LOCKED_DISTANCE:350" — بناخد الرقم اللي بعد :
      final meters = int.tryParse(raw.split('LOCKED_DISTANCE:').last.replaceAll(RegExp(r'[^0-9]'), ''));
      return UnlockException('لسه فاضلك ${meters ?? '?'} متر توصل للمكان 📍', remainingMeters: meters);
    }
    return UnlockException('مش قادرين نفتح الرسالة دلوقتي');
  }

  @override
  String toString() => message;
}
