import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/uuid_v7.dart';
import '../../crypto/e2ee.dart';
import '../../data/chat_service.dart';
import '../../data/models.dart';

/// =====================================================================
/// ChatController — حالة شاشة محادثة واحدة
/// - الرسايل (من الكاش فورًا، وبعدين الجديد من السيرفر، وبعدين لايف)
/// - مين بيكتب، والمسودة اللايف، وعلامات القراءة، والرياكشنز
/// كل ده على قناة واحدة `conv:<id>` (Broadcast + private)
/// =====================================================================
class ChatController extends ChangeNotifier {
  ChatController(this.chat, this.conversationId);

  final ChatService chat;
  final String conversationId;

  String get myId => chat.myId;

  bool loading = true;
  String? error;
  String kind = 'direct';
  String? title;

  final Map<String, Member> members = {};
  final List<ChatMessage> messages = [];
  final Map<String, ChatMessage> _byId = {};

  /// رسالة => (مستخدم => إيموجي)
  final Map<String, Map<String, String>> reactions = {};

  /// مين بيكتب دلوقتي => إمتى نشيل المؤشر لو مفيش تحديث
  final Map<String, DateTime> _typing = {};

  /// "شوف وهو بيكتب": آخر مسودة وصلت من الطرف التاني
  String? liveDraft;

  ChatMessage? replyTo;
  bool hasMoreOlder = true;
  bool _loadingOlder = false;
  bool _visible = true;

  RealtimeChannel? _channel;
  StreamSubscription<ChatMessage>? _sentSub;
  Timer? _typingCleaner;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _draftDebounce;
  Uint8List? _draftKey;

  /// عمليات الورقة المشتركة اللي بتوصل لايف (شاشة الورقة بتسمع عليها)
  final _noteOps = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get noteOps => _noteOps.stream;

  bool get isGroup => kind == 'group';
  bool _disposed = false;

  // ===================================================================
  // التحميل
  // ===================================================================

  Future<void> init() async {
    try {
      // 1) الكاش => الشات بيظهر في أقل من ثانية حتى من غير نت
      _merge(await chat.local.messages(myId, conversationId));
      _notify();

      // 2) بيانات المحادثة والأعضاء
      final row = await chat.conversationRow(conversationId);
      kind = row['kind'] as String;
      title = row['title'] as String?;
      for (final m in await chat.members(conversationId)) {
        members[m.userId] = m;
      }

      // 3) الجديد بس من السيرفر (بعد آخر رسالة في الكاش)
      final newest = await chat.local.newestTimestamp(myId, conversationId);
      final fresh = await chat.fetchMessages(conversationId, after: newest);
      _merge(fresh);
      if (newest == null && fresh.length < 50) hasMoreOlder = false;

      reactions.addAll(await chat.reactionsFor(messages.map((m) => m.id).toList()));

      _subscribe();
      _sentSub = chat.onSent.where((m) => m.conversationId == conversationId).listen(_onSent);
      _typingCleaner = Timer.periodic(const Duration(seconds: 1), (_) => _cleanTyping());
      unawaited(_markReadIfVisible());
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> loadOlder() async {
    if (_loadingOlder || !hasMoreOlder || messages.isEmpty) return;
    _loadingOlder = true;
    try {
      final before = messages.first.createdAt;
      // الأول من الكاش، ولو مش كفاية من السيرفر
      var older = await chat.local.messages(myId, conversationId, before: before, limit: 40);
      if (older.length < 40) {
        older = await chat.fetchMessages(conversationId, before: before, limit: 40);
        if (older.length < 40) hasMoreOlder = false;
      }
      _merge(older);
      reactions.addAll(await chat.reactionsFor(older.map((m) => m.id).toList()));
    } finally {
      _loadingOlder = false;
      _notify();
    }
  }

  /// دمج رسايل في القايمة: لو موجودة نحدثها، ولو جديدة نضيفها، وبعدين نرتب
  void _merge(Iterable<ChatMessage> incoming) {
    for (final m in incoming) {
      final existing = _byId[m.id];
      if (existing != null) {
        // نحافظ على المحتوى المفكوك لو النسخة الجديدة لسه مافكتش
        m.payload ??= existing.payload;
        m.contentKey ??= existing.contentKey;
        messages[messages.indexOf(existing)] = m;
      } else {
        messages.add(m);
      }
      _byId[m.id] = m;
    }
    // الترتيب بالوقت، ولو الوقت متساوي بالـ id (UUIDv7 مترتب أصلًا)
    messages.sort((a, b) {
      final c = a.createdAt.compareTo(b.createdAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  }

  ChatMessage? byId(String? id) => id == null ? null : _byId[id];

  // ===================================================================
  // الـ Realtime
  // ===================================================================

  void _subscribe() {
    _channel = chat.client
        .channel('conv:$conversationId', opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(event: 'message', callback: (raw) => _onRemoteMessage(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'message_update', callback: (raw) => _onRemoteMessage(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'receipt', callback: (raw) => _onReceipt(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'reaction', callback: (raw) => _onReaction(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'typing', callback: (raw) => _onTyping(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'draft', callback: (raw) => _onDraft(ChatService.unwrapBroadcast(raw)))
        .onBroadcast(event: 'note_op', callback: (raw) => _noteOps.add(ChatService.unwrapBroadcast(raw)))
        .subscribe((status, [err]) {
      // لو الاتصال رجع بعد انقطاع => نجيب اللي فاتنا
      if (status == RealtimeSubscribeStatus.subscribed && !loading) unawaited(_catchUp());
    });
  }

  Future<void> _catchUp() async {
    final last = messages.where((m) => !m.isLocal).lastOrNull?.createdAt;
    _merge(await chat.fetchMessages(conversationId, after: last));
    _notify();
    unawaited(_markReadIfVisible());
  }

  Future<void> _onRemoteMessage(Map<String, dynamic> row) async {
    final m = ChatMessage.fromRow(row);
    final existing = _byId[m.id];
    if (existing != null && existing.payload != null && !m.isDeleted) {
      m.payload = existing.payload;
      m.contentKey = existing.contentKey;
    } else {
      await chat.decrypt(m);
    }
    await chat.local.upsertMessage(myId, m);
    _merge([m]);
    // الرسالة وصلت للطرف التاني => شيل مؤشر "بيكتب" بتاعه
    _typing.remove(m.senderId);
    if (m.senderId != myId) liveDraft = null;
    _notify();
    if (m.senderId != myId) unawaited(_markReadIfVisible());
  }

  void _onSent(ChatMessage m) {
    final existing = _byId[m.id];
    if (existing != null) {
      existing.isLocal = m.failed;
      existing.failed = m.failed;
    } else {
      _merge([m..isLocal = false]);
    }
    _notify();
  }

  void _onReceipt(Map<String, dynamic> d) {
    final uid = d['user_id'] as String?;
    final current = members[uid];
    if (uid == null || current == null) return;
    members[uid] = current.copyWith(
      lastDeliveredAt: DateTime.tryParse(d['last_delivered_at'] as String? ?? '')?.toUtc(),
      lastReadAt: DateTime.tryParse(d['last_read_at'] as String? ?? '')?.toUtc(),
      liveTypingOptIn: d['live_typing_opt_in'] as bool?,
    );
    _draftKey = null; // لو حد غيّر الإعداد نحسب المفتاح من جديد
    _notify();
  }

  void _onReaction(Map<String, dynamic> d) {
    final msgId = d['message_id'] as String;
    final uid = d['user_id'] as String;
    final map = reactions.putIfAbsent(msgId, () => {});
    if (d['op'] == 'DELETE') {
      map.remove(uid);
    } else {
      map[uid] = d['emoji'] as String;
    }
    _notify();
  }

  void _onTyping(Map<String, dynamic> d) {
    final uid = d['user_id'] as String?;
    if (uid == null || uid == myId) return;
    // المؤشر بيفضل 4 ثواني من آخر إشارة (اللي بيكتب بيبعت كل 2.5 ثانية)
    _typing[uid] = DateTime.now().add(const Duration(seconds: 4));
    _notify();
  }

  void _cleanTyping() {
    final now = DateTime.now();
    final before = _typing.length;
    _typing.removeWhere((_, until) => until.isBefore(now));
    if (_typing.isEmpty && liveDraft != null) liveDraft = null;
    if (before != _typing.length) _notify();
  }

  /// أسماء اللي بيكتبوا دلوقتي
  List<String> get typingNames =>
      _typing.keys.map((id) => chat.profiles[id]?.name ?? '').where((n) => n.isNotEmpty).toList();

  // ===================================================================
  // "بيكتب..." و "شوف وهو بيكتب"
  // ===================================================================

  /// بتتنادى مع كل تغيير في خانة الكتابة
  void onComposerChanged(String text) {
    final now = DateTime.now();
    // Throttle: إشارة واحدة كل 2.5 ثانية بالكتير — مش مع كل حرف (توفير للنت والسيرفر)
    if (text.isNotEmpty && now.difference(_lastTypingSent) > const Duration(milliseconds: 2500)) {
      _lastTypingSent = now;
      unawaited(_channel?.sendBroadcastMessage(event: 'typing', payload: {'user_id': myId}));
    }
    if (liveTypingActive) {
      // Debounce: نستنى 150 ملي ثانية من آخر حرف قبل ما نبعت المسودة
      _draftDebounce?.cancel();
      _draftDebounce = Timer(const Duration(milliseconds: 150), () => _sendDraft(text));
    }
  }

  Member? get _other => members.values.where((m) => m.userId != myId).firstOrNull;
  Member? get _me => members[myId];

  /// الميزة شغالة بس في الشات الفردي ولما الطرفين موافقين
  bool get liveTypingActive => !isGroup && (_me?.liveTypingOptIn ?? false) && (_other?.liveTypingOptIn ?? false);

  bool get myLiveTypingOptIn => _me?.liveTypingOptIn ?? false;

  Future<void> setLiveTyping(bool enabled) async {
    await chat.client.rpc('chat_set_live_typing', params: {'p_conversation_id': conversationId, 'p_enabled': enabled});
    final me = _me;
    if (me != null) members[myId] = me.copyWith(liveTypingOptIn: enabled);
    _notify();
  }

  /// المسودة بتتشفر بمفتاح مشترك بيني وبين الطرف التاني (السيرفر مايشوفهاش)
  Future<Uint8List?> _liveKey() async {
    if (_draftKey != null) return _draftKey;
    final other = _other;
    final pub = other == null ? null : chat.profiles[other.userId]?.publicKey;
    if (pub == null) return null;
    return _draftKey = await E2ee.deriveSharedKey(
      myPrivateKey: chat.keys.privateKey,
      theirPublicKey: pub,
      info: 'live-draft:$conversationId',
    );
  }

  Future<void> _sendDraft(String text) async {
    final key = await _liveKey();
    if (key == null) return;
    // نقص المسودة لأول 500 حرف — ده معاينة مش رسالة
    final c =
        base64Encode(await E2ee.encryptBytes(utf8.encode(text.length > 500 ? text.substring(0, 500) : text), key));
    await _channel?.sendBroadcastMessage(event: 'draft', payload: {'user_id': myId, 'c': c});
  }

  Future<void> _onDraft(Map<String, dynamic> d) async {
    if (d['user_id'] == myId || !liveTypingActive) return;
    final key = await _liveKey();
    if (key == null) return;
    try {
      liveDraft = utf8.decode(await E2ee.decryptBytes(base64Decode(d['c'] as String), key));
      _typing[d['user_id'] as String] = DateTime.now().add(const Duration(seconds: 4));
      _notify();
    } catch (_) {}
  }

  // ===================================================================
  // علامات القراءة
  // ===================================================================

  void setVisible(bool v) {
    _visible = v;
    if (v) unawaited(_markReadIfVisible());
  }

  Future<void> _markReadIfVisible() async {
    if (!_visible) return;
    final lastOther = messages.where((m) => m.senderId != myId && !m.isLocal).lastOrNull;
    final me = _me;
    if (lastOther == null || me == null || !lastOther.createdAt.isAfter(me.lastReadAt)) return;
    members[myId] = me.copyWith(lastReadAt: lastOther.createdAt, lastDeliveredAt: lastOther.createdAt);
    try {
      await chat.markRead(conversationId, lastOther.createdAt);
    } catch (_) {}
  }

  /// حالة رسالتي: ✓ اتبعتت / ✓✓ وصلت للكل / ✓✓ زرقا اتقرت من الكل
  DeliveryStatus statusOf(ChatMessage m) {
    if (m.failed) return DeliveryStatus.failed;
    if (m.isLocal) return DeliveryStatus.pending;
    final others = members.values.where((x) => x.userId != m.senderId).toList();
    if (others.isEmpty) return DeliveryStatus.sent;
    // !isBefore = الوقت أكبر من أو يساوي وقت الرسالة
    if (others.every((x) => !x.lastReadAt.isBefore(m.createdAt))) return DeliveryStatus.read;
    if (others.every((x) => !x.lastDeliveredAt.isBefore(m.createdAt))) return DeliveryStatus.delivered;
    return DeliveryStatus.sent;
  }

  /// للجروب: مين قرا ومين وصلته بس
  ({List<Profile> read, List<Profile> delivered}) receiptsOf(ChatMessage m) {
    final read = <Profile>[];
    final delivered = <Profile>[];
    for (final x in members.values) {
      if (x.userId == m.senderId) continue;
      final p = chat.profiles[x.userId];
      if (p == null) continue;
      if (!x.lastReadAt.isBefore(m.createdAt)) {
        read.add(p);
      } else if (!x.lastDeliveredAt.isBefore(m.createdAt)) {
        delivered.add(p);
      }
    }
    return (read: read, delivered: delivered);
  }

  // ===================================================================
  // الإرسال
  // ===================================================================

  List<Member> get _memberList => members.values.toList();

  void setReplyTo(ChatMessage? m) {
    replyTo = m;
    _notify();
  }

  Future<void> _push(ChatMessage m, {String? upload}) async {
    _merge([m]);
    replyTo = null;
    _notify();
    await chat.enqueue(m, encryptedUpload: upload);
  }

  Future<void> sendText(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final m = await chat.buildMessage(
      conversationId: conversationId,
      kind: MessageKind.text,
      payload: {'t': t},
      members: _memberList,
      replyTo: replyTo?.id,
    );
    await _push(m);
  }

  /// صورة: بتتضغط في الشاشة قبل ما توصل هنا
  Future<void> sendImage(Uint8List bytes, {required int width, required int height, String caption = ''}) async {
    final id = UuidV7.generate();
    final prepared = await chat.media.prepare(messageId: id, clearBytes: bytes, ext: 'jpg');
    final m = await chat.buildMessage(
      id: id,
      conversationId: conversationId,
      kind: MessageKind.image,
      payload: {'mk': prepared.mediaKey, if (caption.isNotEmpty) 'caption': caption},
      members: _memberList,
      mediaPath: '$conversationId/$id',
      mediaMeta: {'w': width, 'h': height, 'size': bytes.length},
      replyTo: replyTo?.id,
    );
    await _push(m, upload: prepared.encryptedPath);
  }

  /// فويس نوت: الموجة (waveform) بتتبعت كأرقام صغيرة علشان تترسم من غير تحميل الصوت
  Future<void> sendVoice(Uint8List bytes, {required int durationMs, required List<double> waveform}) async {
    final id = UuidV7.generate();
    final prepared = await chat.media.prepare(messageId: id, clearBytes: bytes, ext: 'm4a');
    final m = await chat.buildMessage(
      id: id,
      conversationId: conversationId,
      kind: MessageKind.voice,
      payload: {'mk': prepared.mediaKey},
      members: _memberList,
      mediaPath: '$conversationId/$id',
      // بنقرب كل قيمة لرقمين عشريين علشان الحجم يبقى صغير
      mediaMeta: {
        'duration_ms': durationMs,
        'waveform': waveform.map((v) => double.parse(v.toStringAsFixed(2))).toList(),
      },
      replyTo: replyTo?.id,
    );
    await _push(m, upload: prepared.encryptedPath);
  }

  Future<void> sendFile(Uint8List bytes, {required String name}) async {
    final id = UuidV7.generate();
    final ext = name.contains('.') ? name.split('.').last : 'bin';
    final prepared = await chat.media.prepare(messageId: id, clearBytes: bytes, ext: ext);
    final m = await chat.buildMessage(
      id: id,
      conversationId: conversationId,
      kind: MessageKind.file,
      payload: {'mk': prepared.mediaKey, 'name': name},
      members: _memberList,
      mediaPath: '$conversationId/$id',
      mediaMeta: {'size': bytes.length},
      replyTo: replyTo?.id,
    );
    await _push(m, upload: prepared.encryptedPath);
  }

  Future<void> sendGeoLocked(String text,
      {required double lat, required double lng, required int radiusM, String label = ''}) async {
    final m = await chat.enqueueLocked(
      conversationId: conversationId,
      kind: MessageKind.geoLocked,
      text: text,
      lockInfo: {'lat': lat, 'lng': lng, 'radius_m': radiusM, if (label.isNotEmpty) 'label': label},
    );
    _merge([m]);
    _notify();
  }

  Future<void> sendTimeCapsule(String text, DateTime unlockAt) async {
    final m = await chat.enqueueLocked(
      conversationId: conversationId,
      kind: MessageKind.timeCapsule,
      text: text,
      lockInfo: {'unlock_at': unlockAt.toUtc().toIso8601String()},
    );
    _merge([m]);
    _notify();
  }

  Future<ChatMessage> createSharedNote(String noteTitle) async {
    final m = await chat.buildMessage(
      conversationId: conversationId,
      kind: MessageKind.sharedNote,
      payload: {'title': noteTitle},
      members: _memberList,
    );
    await _push(m);
    return m;
  }

  Future<void> retry(ChatMessage m) async {
    m.failed = false;
    _notify();
    await chat.flushOutbox();
  }

  Future<void> react(ChatMessage m, String emoji) async {
    final mine = reactions[m.id]?[myId];
    // نفس الإيموجي تاني = شيله
    final next = mine == emoji ? null : emoji;
    final map = reactions.putIfAbsent(m.id, () => {});
    next == null ? map.remove(myId) : map[myId] = next;
    _notify();
    await chat.react(m.id, next);
  }

  Future<void> deleteForEveryone(ChatMessage m) => chat.deleteForEveryone(m.id);

  Future<void> unlock(ChatMessage m, {double? lat, double? lng}) async {
    await chat.unlock(m, lat: lat, lng: lng);
    _notify();
  }

  // ===================================================================

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sentSub?.cancel();
    _typingCleaner?.cancel();
    _draftDebounce?.cancel();
    _noteOps.close();
    if (_channel != null) chat.client.removeChannel(_channel!);
    super.dispose();
  }
}

final chatControllerProvider = ChangeNotifierProvider.autoDispose.family<ChatController, String>((ref, id) {
  return ChatController(ref.read(chatServiceProvider), id)..init();
});
