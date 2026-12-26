import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/uuid_v7.dart';
import '../crypto/e2ee.dart';
import '../crypto/key_store.dart';
import '../l10n/app_strings.dart';
import 'local_store.dart';
import 'media_service.dart';
import 'models.dart';

/// =====================================================================
/// ChatService — the heart of the app
/// Responsible for: fetching conversations and messages, encryption and decryption, the outbox,
/// and the user's private channel, which announces any new message in any conversation.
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

  /// Profile cache, so we don't fetch the same profile over and over
  final Map<String, Profile> _profiles = {};
  Map<String, Profile> get profiles => _profiles;

  /// Events for the UI: a message was sent from the outbox / an inbox event arrived
  final _sentCtrl = StreamController<ChatMessage>.broadcast();
  final _inboxCtrl = StreamController<Map<String, dynamic>>.broadcast();
  Stream<ChatMessage> get onSent => _sentCtrl.stream;
  Stream<Map<String, dynamic>> get onInbox => _inboxCtrl.stream;

  /// People I blocked. The server enforces it; this copy is for the screens
  final Set<String> blocked = {};

  RealtimeChannel? _userChannel;
  Timer? _flushTimer;
  bool _flushing = false;

  // ===================================================================
  // Start and stop
  // ===================================================================

  Future<void> start() async {
    await keys.ensureIdentity();
    await _loadBlocked();
    _subscribeUserChannel();
    // Every 8 seconds, try to flush the outbox (in case something is stuck because of the network)
    _flushTimer = Timer.periodic(const Duration(seconds: 8), (_) => flushOutbox());
    unawaited(flushOutbox());
  }

  Future<void> stop() async {
    _flushTimer?.cancel();
    if (_userChannel != null) await client.removeChannel(_userChannel!);
    _userChannel = null;
    _profiles.clear();
    blocked.clear();
    keys.clear();
  }

  /// The `user:<id>` channel — the server sends "inbox" on it when a message arrives in any conversation
  void _subscribeUserChannel() {
    _userChannel = client
        .channel('user:$myId', opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(
          event: 'inbox',
          callback: (raw) {
            final data = unwrapBroadcast(raw);
            _inboxCtrl.add(data);
            // "Delivered" mark (grey ✓✓): the phone received the message even if the chat is closed
            final conv = data['conversation_id'] as String?;
            final at = data['created_at'] as String?;
            if (conv != null && at != null && data['sender_id'] != myId && !blocked.contains(data['sender_id'])) {
              unawaited(markDelivered(conv, DateTime.parse(at)));
            }
          },
        )
        .subscribe((status, [error]) {
      // As soon as the connection is back => flush the outbox right away
      if (status == RealtimeSubscribeStatus.subscribed) unawaited(flushOutbox());
    });
  }

  /// Events coming from the database are wrapped: {event, payload: {...}}
  /// Events from phones may come unwrapped — this function normalizes both shapes
  static Map<String, dynamic> unwrapBroadcast(Map<String, dynamic> raw) {
    final inner = raw['payload'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return raw;
  }

  // ===================================================================
  // Profiles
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
    // ilike = case-insensitive search, and % means anything before/after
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
  // Safety: blocking, reporting, deleting the account
  // ===================================================================

  Future<void> _loadBlocked() async {
    try {
      final rows = await client.from('chat_blocks').select('blocked_id').eq('blocker_id', myId);
      blocked
        ..clear()
        ..addAll(rows.map((r) => r['blocked_id'] as String));
    } catch (_) {
      // Offline => the server still refuses the messages, so nothing gets through
    }
  }

  Future<void> block(String userId) async {
    await client.from('chat_blocks').upsert({'blocker_id': myId, 'blocked_id': userId}, ignoreDuplicates: true);
    blocked.add(userId);
  }

  Future<void> unblock(String userId) async {
    await client.from('chat_blocks').delete().eq('blocker_id', myId).eq('blocked_id', userId);
    blocked.remove(userId);
  }

  /// [message] is sent as readable text, because the server only has the encrypted copy
  Future<void> report(String userId, ReportReason reason, {String? conversationId, ChatMessage? message}) =>
      client.rpc('chat_report', params: {
        'p_user_id': userId,
        'p_reason': reason.name,
        'p_conversation_id': conversationId,
        'p_message_id': message?.id,
        'p_message_text': message?.text,
      });

  /// Deletes the account on the server, then everything this device kept about it
  Future<void> deleteAccount() async {
    final uid = myId;
    await client.functions.invoke('delete-account');
    await local.clearFor(uid);
    await media.clear();
    await keys.forget(uid);
  }

  // ===================================================================
  // Conversations
  // ===================================================================

  Future<List<ConversationSummary>> conversations() async {
    // One query fetches the conversations with their members (a PostgREST embedded relation)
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

    // Last message of each conversation (from the server) for the preview and unread count
    final lastIds = rows.map((r) => r['last_message_id']).whereType<String>().toList();
    final lastRows = lastIds.isEmpty
        ? <Map<String, dynamic>>[]
        : await client.from('chat_messages').select().inFilter('id', lastIds);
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

  /// Unread count = other people's messages after my read mark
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

  Future<void> markDelivered(String conversationId, DateTime until) => client
      .rpc('chat_mark_delivered', params: {'p_conversation_id': conversationId, 'p_until': until.toIso8601String()});

  Future<void> markRead(String conversationId, DateTime until) =>
      client.rpc('chat_mark_read', params: {'p_conversation_id': conversationId, 'p_until': until.toIso8601String()});

  // ===================================================================
  // Messages: fetching and decrypting
  // ===================================================================

  /// [after]: only fetch what is newer than this time (what the cache lacks)
  /// [before]: fetch older ones (when scrolling up)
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

  /// Decrypt a message (unless it is locked). Fills payload and contentKey
  Future<void> decrypt(ChatMessage m) async {
    if (m.payload != null || m.isDeleted || m.ciphertext == null) return;
    if (m.kind.isLocked) return; // Locked messages are only opened through unlock
    final key = await E2ee.unwrapMine(keys: m.keys, myUserId: myId, myPrivateKey: keys.privateKey);
    if (key == null) return;
    try {
      m.payload = await E2ee.decryptJson(m.ciphertext!, key);
      m.contentKey = key;
    } catch (_) {
      // Corrupt or tampered message (the mac does not match) => stays locked
    }
  }

  // ===================================================================
  // Sending (through the outbox)
  // ===================================================================

  /// Encrypts the content for every conversation member and returns a message ready for the outbox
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
    // Anyone without a public key (has never opened the app) won't be able to read it — we skip them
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

  /// Regular message => the outbox, then an immediate send attempt
  /// [encryptedUpload] if there is a file that must be uploaded first
  Future<void> enqueue(ChatMessage m, {String? encryptedUpload}) async {
    final row = m.toRow()
      ..remove('created_at')
      ..remove('deleted_at');
    if (encryptedUpload != null) row['_upload'] = encryptedUpload;
    await local.enqueue(myId, m, rowOverride: row);
    await local.upsertMessage(myId, m);
    unawaited(flushOutbox());
  }

  /// Locked message (place/capsule): the content is encrypted with a key that is handed to the server,
  /// so the server decides when to release it (a decision made on the phone could be cheated)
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

  /// Flush the outbox in order. If a message fails because of the network, stop and wait for the next round
  /// (to keep the order right). If it fails with a permanent error, it is dropped after 5 attempts.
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
            // upsert with ignoreDuplicates: avoids a duplicate if the message already arrived but the server's reply was lost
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
          // Permission or data errors won't be fixed by retrying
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
          // Move on to the next one: this error is about this message, not the network
        } catch (_) {
          // Probably no network => stop and try again later
          break;
        }
      }
    } finally {
      _flushing = false;
    }
  }

  // ===================================================================
  // Other message operations
  // ===================================================================

  Future<void> deleteForEveryone(String messageId) =>
      client.rpc('chat_delete_message', params: {'p_message_id': messageId});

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

  /// Open a locked message: the server returns the key if the condition is met
  /// Throws UnlockException with a clear reason if it is still locked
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

/// The same values as the check on chat_reports.reason
enum ReportReason { spam, abuse, illegal, other }

/// Reasons the server refuses to open a locked message
enum UnlockFailure { tooEarly, locationRequired, tooFar, unknown }

/// Why the message is still locked — turned into a message the user can understand
class UnlockException implements Exception {
  const UnlockException(this.reason, {this.remainingMeters});

  final UnlockFailure reason;
  final int? remainingMeters;

  factory UnlockException.fromServer(String raw) {
    if (raw.contains('LOCKED_TIME')) return const UnlockException(UnlockFailure.tooEarly);
    if (raw.contains('LOCATION_REQUIRED')) return const UnlockException(UnlockFailure.locationRequired);
    if (raw.contains('LOCKED_DISTANCE')) {
      // The message looks like "LOCKED_DISTANCE:350" — take the number after the :
      final meters = int.tryParse(raw.split('LOCKED_DISTANCE:').last.replaceAll(RegExp(r'[^0-9]'), ''));
      return UnlockException(UnlockFailure.tooFar, remainingMeters: meters);
    }
    return const UnlockException(UnlockFailure.unknown);
  }

  /// The explanation in the app's language
  String message(AppStrings s) => switch (reason) {
        UnlockFailure.tooEarly => s.unlockTooEarly,
        UnlockFailure.locationRequired => s.unlockNeedsLocation,
        UnlockFailure.tooFar => s.unlockTooFar(remainingMeters ?? '?'),
        UnlockFailure.unknown => s.unlockFailed,
      };

  @override
  String toString() => message(AppStrings.fallback);
}
