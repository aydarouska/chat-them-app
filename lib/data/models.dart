import 'dart:typed_data';

import '../l10n/app_strings.dart';

/// =====================================================================
/// Models — the shape of the data inside the app
/// Every model has a fromJson that reads the database row as Supabase returns it
/// =====================================================================

DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String).toUtc();

class Profile {
  const Profile({
    required this.id,
    required this.username,
    required this.displayName,
    this.about = '',
    this.avatarUrl,
    this.publicKey,
    this.lastSeenAt,
    this.showLastSeen = true,
  });

  final String id;
  final String username;
  final String displayName;
  final String about;
  final String? avatarUrl;
  final String? publicKey;
  final DateTime? lastSeenAt;
  final bool showLastSeen;

  /// The name shown: the display name, or the username if it is empty
  String get name => displayName.trim().isEmpty ? username : displayName;

  /// "@username". The invisible left-to-right mark keeps the @ before the name in the Arabic layout too
  String get handle => '\u200E@$username';

  /// The default "about" is written by the database in one language, so anyone who hasn't changed it
  /// sees it in the app's current language
  String aboutText(AppStrings s) => AppStrings.supported.any((l) => l.defaultAbout == about) ? s.defaultAbout : about;

  /// First letter for the avatar when there is no picture
  String get initial => name.isEmpty ? '?' : name.characters.first.toUpperCase();

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        username: j['username'] as String? ?? '',
        displayName: j['display_name'] as String? ?? '',
        about: j['about'] as String? ?? '',
        avatarUrl: j['avatar_url'] as String?,
        publicKey: j['public_key'] as String?,
        lastSeenAt: _date(j['last_seen_at']),
        showLastSeen: j['show_last_seen'] as bool? ?? true,
      );
}

/// Small extension that gets the first "character" correctly even with emoji and Arabic
extension on String {
  Iterable<String> get characters => runes.map(String.fromCharCode);
}

class Member {
  const Member({
    required this.userId,
    required this.role,
    required this.lastDeliveredAt,
    required this.lastReadAt,
    this.mutedUntil,
    this.liveTypingOptIn = false,
  });

  final String userId;
  final String role;
  final DateTime lastDeliveredAt;
  final DateTime lastReadAt;
  final DateTime? mutedUntil;
  final bool liveTypingOptIn;

  bool get isAdmin => role == 'owner' || role == 'admin';
  bool get isMuted => mutedUntil != null && mutedUntil!.isAfter(DateTime.now().toUtc());

  factory Member.fromJson(Map<String, dynamic> j) => Member(
        userId: j['user_id'] as String,
        role: j['role'] as String? ?? 'member',
        lastDeliveredAt: _date(j['last_delivered_at']) ?? DateTime.utc(1970),
        lastReadAt: _date(j['last_read_at']) ?? DateTime.utc(1970),
        mutedUntil: _date(j['muted_until']),
        liveTypingOptIn: j['live_typing_opt_in'] as bool? ?? false,
      );

  /// A modified copy (used when a live read mark arrives)
  Member copyWith({DateTime? lastDeliveredAt, DateTime? lastReadAt, bool? liveTypingOptIn}) => Member(
        userId: userId,
        role: role,
        lastDeliveredAt: lastDeliveredAt ?? this.lastDeliveredAt,
        lastReadAt: lastReadAt ?? this.lastReadAt,
        mutedUntil: mutedUntil,
        liveTypingOptIn: liveTypingOptIn ?? this.liveTypingOptIn,
      );
}

/// Message kinds — the same values as in the database
enum MessageKind {
  text,
  image,
  voice,
  file,
  geoLocked('geo_locked'),
  timeCapsule('time_capsule'),
  sharedNote('shared_note'),
  system;

  const MessageKind([this._db]);
  final String? _db;

  String get db => _db ?? name;

  static MessageKind parse(String v) => MessageKind.values.firstWhere((k) => k.db == v, orElse: () => MessageKind.text);

  bool get isLocked => this == geoLocked || this == timeCapsule;
}

/// Message status from the sender's side
enum DeliveryStatus { pending, failed, sent, delivered, read }

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.kind,
    required this.createdAt,
    this.ciphertext,
    this.keys = const {},
    this.payload,
    this.contentKey,
    this.mediaPath,
    this.mediaMeta = const {},
    this.lockInfo,
    this.replyTo,
    this.deletedAt,
    this.isLocal = false,
    this.failed = false,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final MessageKind kind;
  final DateTime createdAt;
  final String? ciphertext;
  final Map<String, dynamic> keys;

  /// The decrypted content (null = still locked or not encrypted for me)
  Map<String, dynamic>? payload;

  /// The unwrapped content key — needed to decrypt media and shared note operations
  Uint8List? contentKey;

  final String? mediaPath;
  final Map<String, dynamic> mediaMeta;
  final Map<String, dynamic>? lockInfo;
  final String? replyTo;
  final DateTime? deletedAt;

  /// true = still in the outbox, has not reached the server
  bool isLocal;
  bool failed;

  bool get isDeleted => deletedAt != null;
  String? get text => payload?['t'] as String?;

  /// The database row (to store in the cache or send)
  Map<String, dynamic> toRow() => {
        'id': id,
        'conversation_id': conversationId,
        'sender_id': senderId,
        'kind': kind.db,
        'ciphertext': ciphertext,
        'keys': keys,
        'media_path': mediaPath,
        'media_meta': mediaMeta,
        'lock_info': lockInfo,
        'reply_to': replyTo,
        'created_at': createdAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
      };

  factory ChatMessage.fromRow(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        conversationId: j['conversation_id'] as String,
        senderId: j['sender_id'] as String,
        kind: MessageKind.parse(j['kind'] as String),
        createdAt: _date(j['created_at']) ?? DateTime.now().toUtc(),
        ciphertext: j['ciphertext'] as String?,
        keys: Map<String, dynamic>.from(j['keys'] as Map? ?? const {}),
        mediaPath: j['media_path'] as String?,
        mediaMeta: Map<String, dynamic>.from(j['media_meta'] as Map? ?? const {}),
        lockInfo: j['lock_info'] == null ? null : Map<String, dynamic>.from(j['lock_info'] as Map),
        replyTo: j['reply_to'] as String?,
        deletedAt: _date(j['deleted_at']),
      );

  /// Short message preview (for the chat list and replies)
  String preview(AppStrings s) {
    if (isDeleted) return s.messageDeleted;
    switch (kind) {
      case MessageKind.text:
        return text ?? s.encryptedMessage;
      case MessageKind.image:
        final c = payload?['caption'] as String?;
        return '📷 ${c == null || c.isEmpty ? s.photo : c}';
      case MessageKind.voice:
        return '🎤 ${s.voiceMessage}';
      case MessageKind.file:
        return '📎 ${payload?['name'] ?? s.file}';
      case MessageKind.geoLocked:
        return '📍 ${s.geoLockedMessage}';
      case MessageKind.timeCapsule:
        return '⏳ ${s.timeCapsule}';
      case MessageKind.sharedNote:
        return '✍️ ${payload?['title'] ?? s.sharedNote}';
      case MessageKind.system:
        return text ?? '';
    }
  }
}

class ConversationSummary {
  ConversationSummary({
    required this.id,
    required this.kind,
    this.title,
    this.avatarUrl,
    this.lastMessageAt,
    this.lastMessage,
    required this.members,
    required this.profiles,
    this.unread = 0,
  });

  final String id;
  final String kind;
  final String? title;
  final String? avatarUrl;
  final DateTime? lastMessageAt;
  ChatMessage? lastMessage;
  final List<Member> members;
  final Map<String, Profile> profiles;
  int unread;

  bool get isGroup => kind == 'group';

  /// The other person in a direct chat
  Profile? other(String myId) {
    for (final m in members) {
      if (m.userId != myId) return profiles[m.userId];
    }
    return null;
  }

  String displayTitle(String myId, AppStrings s) => isGroup ? (title ?? s.group) : (other(myId)?.name ?? s.chat);
}
