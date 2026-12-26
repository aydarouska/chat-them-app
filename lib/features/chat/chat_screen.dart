import 'dart:async';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/demo_accounts.dart';
import '../../core/formatters.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';
import '../exclusive/compose_sheets.dart';
import '../exclusive/tone_check.dart';
import '../safety/safety_sheets.dart';
import 'chat_controller.dart';
import 'widgets/composer.dart';
import 'widgets/message_bubble.dart';

/// Conversation screen
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.conversationId});
  final String conversationId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> with WidgetsBindingObserver {
  final _scroll = ScrollController();

  ChatController get c => ref.read(chatControllerProvider(widget.conversationId));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(() {
      // The list is reversed (newest at the bottom), so maxScrollExtent = the oldest messages at the top
      // Load older messages when we get within 300 pixels of the top
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) c.loadOlder();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // App in the background = the chat is not visible => don't mark messages as read
    c.setVisible(state == AppLifecycleState.resumed);
  }

  /// Short message at the bottom of the screen; [text] picks it from the current language's texts
  void _snack(String Function(AppStrings s) text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text(context.s))));
  }

  // ------------------------------- Sending -------------------------------

  Future<bool> _sendText(String text) async {
    var toSend = text;
    if (ref.read(settingsProvider).toneCheck) {
      final decided = await toneGate(context, ref.read(supabaseProvider), text);
      if (decided == null) return false; // The user will edit it themselves
      toSend = decided;
    }
    await c.sendText(toSend);
    _jumpToBottom();
    return true;
  }

  void _jumpToBottom() {
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  Future<void> _onAttach(AttachAction a) async {
    try {
      switch (a) {
        case AttachAction.image:
        case AttachAction.camera:
          // Compression happens here: max width 1600 pixels at 80% quality (takes a photo from 4MB to about 250KB)
          final x = await ImagePicker().pickImage(
            source: a == AttachAction.camera ? ImageSource.camera : ImageSource.gallery,
            maxWidth: 1600,
            maxHeight: 1600,
            imageQuality: 80,
          );
          if (x == null) return;
          final bytes = await x.readAsBytes();
          // Get the image dimensions so its place in the chat is reserved before it loads
          final img = await ui.instantiateImageCodec(bytes).then((codec) => codec.getNextFrame());
          await c.sendImage(bytes, width: img.image.width, height: img.image.height);
        case AttachAction.file:
          final files = await FilePicker.pickFiles();
          if (files.isEmpty) return;
          final f = files.first;
          final bytes = await f.xFile.readAsBytes();
          // 50 MB = the same limit as the bucket on the server
          if (bytes.length > 50 * 1024 * 1024) return _snack((s) => s.fileTooLarge);
          await c.sendFile(bytes, name: f.name);
        case AttachAction.geo:
          final d = await showGeoLockSheet(context);
          if (d == null) return;
          await c.sendGeoLocked(d.text, lat: d.lat, lng: d.lng, radiusM: d.radius, label: d.label);
        case AttachAction.capsule:
          final d = await showTimeCapsuleSheet(context);
          if (d == null) return;
          await c.sendTimeCapsule(d.text, d.unlockAt);
        case AttachAction.note:
          final title = await showNewNoteDialog(context);
          if (title == null) return;
          await c.createSharedNote(title);
      }
      _jumpToBottom();
    } catch (e) {
      _snack((s) => s.somethingWentWrong(e));
    }
  }

  // ------------------------------- Message menu -------------------------------

  Future<void> _showActions(ChatMessage m) async {
    final mine = m.senderId == c.myId;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final e in const ['❤️', '😂', '😮', '😢', '🙏', '👍'])
                  InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => Navigator.pop(ctx, 'react:$e'),
                    child:
                        Padding(padding: const EdgeInsets.all(8), child: Text(e, style: const TextStyle(fontSize: 28))),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (m.failed)
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: Text(context.s.resend),
              onTap: () => Navigator.pop(ctx, 'retry'),
            ),
          ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: Text(context.s.reply),
              onTap: () => Navigator.pop(ctx, 'reply')),
          if (m.text != null)
            ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(context.s.copy),
                onTap: () => Navigator.pop(ctx, 'copy')),
          if (!mine)
            ListTile(
              leading: const Icon(Icons.alarm_add_rounded),
              title: Text(context.s.replyLater),
              onTap: () => Navigator.pop(ctx, 'later'),
            ),
          if (!mine && m.kind != MessageKind.system)
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: Text(context.s.reportMessage),
              onTap: () => Navigator.pop(ctx, 'report'),
            ),
          if (mine && c.isGroup)
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(context.s.whoRead),
              onTap: () => Navigator.pop(ctx, 'receipts'),
            ),
          if (mine && !m.isLocal && !DemoAccounts.isReadyMessage(m.id))
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              title: Text(context.s.deleteForEveryone, style: const TextStyle(color: Colors.redAccent)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
        ]),
      ),
    );
    if (action == null || !mounted) return;

    if (action.startsWith('react:')) return c.react(m, action.substring(6));
    switch (action) {
      case 'retry':
        await c.retry(m);
      case 'reply':
        c.setReplyTo(m);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text ?? ''));
        _snack((s) => s.copied);
      case 'later':
        final at = await showReplyLaterPicker(context);
        if (at == null) return;
        await ref.read(supabaseProvider).from('chat_reminders').upsert({
          'user_id': c.myId,
          'message_id': m.id,
          'conversation_id': m.conversationId,
          'remind_at': at.toUtc().toIso8601String(),
          'done': false,
          'notified': false,
        }, onConflict: 'user_id,message_id');
        _snack((s) => s.willRemindYou(Fmt.dayAndTime(at, s)));
      case 'report':
        await showReportSheet(context, c.chat, m.senderId, conversationId: m.conversationId, message: m);
      case 'receipts':
        _showReceipts(m);
      case 'delete':
        await c.deleteForEveryone(m);
    }
  }

  void _showReceipts(ChatMessage m) {
    final r = c.receiptsOf(m);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
              leading: const Icon(Icons.done_all_rounded, color: Colors.lightBlue),
              title: Text(context.s.readBy(r.read.length))),
          for (final p in r.read)
            ListTile(leading: Avatar(name: p.name, url: p.avatarUrl, radius: 18), title: Text(p.name)),
          const Divider(),
          ListTile(leading: const Icon(Icons.done_all_rounded), title: Text(context.s.deliveredTo(r.delivered.length))),
          for (final p in r.delivered)
            ListTile(leading: Avatar(name: p.name, url: p.avatarUrl, radius: 18), title: Text(p.name)),
        ]),
      ),
    );
  }

  // ------------------------------- UI -------------------------------

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.watch(chatControllerProvider(widget.conversationId));
    final online = ref.watch(onlineProvider);
    final myId = ctrl.myId;
    final profiles = ctrl.chat.profiles;
    final other = ctrl.isGroup ? null : profiles[ctrl.members.keys.firstWhere((id) => id != myId, orElse: () => myId)];
    final title = ctrl.isGroup ? (ctrl.title ?? context.s.group) : (other?.name ?? '...');

    // The line under the name: typing / online / last seen / members
    String subtitle;
    final typing = ctrl.typingNames;
    if (typing.isNotEmpty) {
      subtitle = ctrl.isGroup ? context.s.typingNames(typing.join(context.s.listSeparator)) : context.s.typing;
    } else if (ctrl.isGroup) {
      subtitle = ctrl.members.values
          .map((m) => profiles[m.userId]?.name ?? '')
          .where((n) => n.isNotEmpty)
          .join(context.s.listSeparator);
    } else if (other != null && online.isOnline(other.id)) {
      subtitle = context.s.onlineNow;
    } else {
      subtitle = (other?.showLastSeen ?? false) ? Fmt.lastSeen(other?.lastSeenAt, context.s) : '';
    }

    final items = ctrl.visibleMessages.reversed.toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () => context.push('/chat/${widget.conversationId}/info'),
          child: Row(children: [
            Avatar(
              name: title,
              url: other?.avatarUrl,
              isGroup: ctrl.isGroup,
              radius: 20,
              online: other != null && online.isOnline(other.id),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17)),
                if (subtitle.isNotEmpty)
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: typing.isNotEmpty
                            ? Theme.of(context).colorScheme.secondary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      )),
              ]),
            ),
          ]),
        ),
        actions: [
          if (!ctrl.isGroup)
            IconButton(
              tooltip: context.s.liveTyping,
              isSelected: ctrl.myLiveTypingOptIn,
              icon: const Icon(Icons.visibility_off_outlined),
              selectedIcon: const Icon(Icons.visibility_rounded),
              onPressed: () async {
                final enable = !ctrl.myLiveTypingOptIn;
                await ctrl.setLiveTyping(enable);
                _snack((s) => enable ? s.liveTypingOn : s.liveTypingOff);
              },
            ),
          IconButton(
            icon: const Icon(Icons.info_outline_rounded),
            onPressed: () => context.push('/chat/${widget.conversationId}/info'),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ctrl.loading && items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? EmptyState(
                      icon: Icons.lock_outline_rounded,
                      title: context.s.emptyChatTitle,
                      subtitle: context.s.emptyChatHint,
                    )
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final m = items[i];
                        // Day separator: shown if the previous message (the one above) is from another day
                        final older = i + 1 < items.length ? items[i + 1] : null;
                        final newDay = older == null || !_sameDay(older.createdAt, m.createdAt);
                        // In groups, the sender's name only shows on the first of a run of messages from the same person
                        final showSender = ctrl.isGroup && (older == null || older.senderId != m.senderId || newDay);
                        return Column(children: [
                          if (newDay) _DayChip(m.createdAt),
                          MessageBubble(
                            key: ValueKey(m.id),
                            message: m,
                            controller: ctrl,
                            showSender: showSender,
                            onLongPress: () => _showActions(m),
                          ),
                        ]);
                      },
                    ),
        ),
        if (ctrl.liveDraft != null && ctrl.liveDraft!.isNotEmpty)
          _LiveDraftBanner(text: ctrl.liveDraft!, name: other?.name ?? ''),
        if (ctrl.blockedByMe)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(context.s.chatBlockedByMe, textAlign: TextAlign.center),
                TextButton(
                  onPressed: () async {
                    try {
                      await ctrl.setBlocked(other!.id, false);
                    } catch (e) {
                      _snack((s) => s.somethingWentWrong(e));
                    }
                  },
                  child: Text(context.s.unblock),
                ),
              ]),
            ),
          )
        else
          Composer(
            onSendText: _sendText,
            onChanged: ctrl.onComposerChanged,
            onAttach: _onAttach,
            onVoice: (file, ms, wave) async {
              await ctrl.sendVoice(await file.readAsBytes(), durationMs: ms, waveform: wave);
              await file.delete();
              _jumpToBottom();
            },
            replyTo: ctrl.replyTo,
            replyName: ctrl.replyTo == null
                ? null
                : (ctrl.replyTo!.senderId == myId ? context.s.yourself : profiles[ctrl.replyTo!.senderId]?.name),
            onCancelReply: () => ctrl.setReplyTo(null),
          ),
      ]),
    );
  }

  bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip(this.at);
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final label = Fmt.day(at, context.s, withYear: true);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Chip(label: Text(label, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact),
    );
  }
}

/// 👀 The other person's live draft (when both have the feature on)
class _LiveDraftBanner extends StatelessWidget {
  const _LiveDraftBanner({required this.text, required this.name});
  final String text;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 150),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.tertiary.withValues(alpha: 0.4), style: BorderStyle.solid),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.s.typingNow(name), style: TextStyle(fontSize: 12, color: scheme.tertiary)),
          const SizedBox(height: 2),
          Text(text, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontStyle: FontStyle.italic)),
        ]),
      ),
    );
  }
}
