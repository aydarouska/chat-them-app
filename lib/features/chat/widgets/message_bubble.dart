import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formatters.dart';
import '../../../core/providers.dart';
import '../../../core/theme.dart';
import '../../../data/media_service.dart';
import '../../../data/models.dart';
import '../../../l10n/app_strings.dart';
import '../../exclusive/locked_bubble.dart';
import '../chat_controller.dart';
import 'voice_player.dart';

/// Message bubble — shows any message kind + the reply + time + read marks + reactions
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.controller,
    required this.onLongPress,
    this.showSender = false,
  });

  final ChatMessage message;
  final ChatController controller;
  final VoidCallback onLongPress;
  final bool showSender;

  bool get mine => message.senderId == controller.myId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reactions = controller.reactions[message.id] ?? const {};
    final sender = controller.chat.profiles[message.senderId];
    final reply = controller.byId(message.replyTo);

    return Align(
      // My messages at the end (right in English, left in Arabic) and other people's at the start, like WhatsApp
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        // The bubble never exceeds 78% of the screen width, for comfortable reading
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onLongPress: message.isDeleted ? null : onLongPress,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                decoration: BoxDecoration(
                  color: mine ? AppTheme.myBubble(context) : AppTheme.otherBubble(context),
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: const Radius.circular(18),
                    topEnd: const Radius.circular(18),
                    // The corner on the sender's side is smaller (the "tail" shape)
                    bottomStart: Radius.circular(mine ? 18 : 4),
                    bottomEnd: Radius.circular(mine ? 4 : 18),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showSender && !mine && sender != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(sender.name,
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: scheme.primary)),
                      ),
                    if (reply != null) _ReplyPreview(reply: reply, controller: controller),
                    _Content(message: message, controller: controller, mine: mine),
                    const SizedBox(height: 2),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(Fmt.time(message.createdAt, context.s),
                          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                      if (mine) ...[
                        const SizedBox(width: 4),
                        StatusTicks(status: controller.statusOf(message)),
                      ],
                    ]),
                  ],
                ),
              ),
            ),
            if (reactions.isNotEmpty)
              Transform.translate(
                offset: const Offset(0, -6),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text(_reactionSummary(reactions), style: const TextStyle(fontSize: 13)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Group the reactions: ❤️2 😂1
  String _reactionSummary(Map<String, String> r) {
    final counts = <String, int>{};
    for (final e in r.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    return counts.entries.map((e) => e.value > 1 ? '${e.key}${e.value}' : e.key).join(' ');
  }
}

/// ✓ / ✓✓ / blue ✓✓ / clock / exclamation mark
class StatusTicks extends StatelessWidget {
  const StatusTicks({super.key, required this.status});
  final DeliveryStatus status;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    switch (status) {
      case DeliveryStatus.pending:
        return Icon(Icons.schedule_rounded, size: 14, color: grey);
      case DeliveryStatus.failed:
        return const Icon(Icons.error_outline_rounded, size: 14, color: Colors.redAccent);
      case DeliveryStatus.sent:
        return Icon(Icons.done_rounded, size: 16, color: grey);
      case DeliveryStatus.delivered:
        return Icon(Icons.done_all_rounded, size: 16, color: grey);
      case DeliveryStatus.read:
        return const Icon(Icons.done_all_rounded, size: 16, color: AppTheme.readTick);
    }
  }
}

class _ReplyPreview extends StatelessWidget {
  const _ReplyPreview({required this.reply, required this.controller});
  final ChatMessage reply;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name =
        reply.senderId == controller.myId ? context.s.you : (controller.chat.profiles[reply.senderId]?.name ?? '');
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: BorderDirectional(start: BorderSide(color: scheme.primary, width: 3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(name, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600, fontSize: 12)),
        Text(reply.preview(context.s),
            maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
      ]),
    );
  }
}

/// The content itself, by kind
class _Content extends StatelessWidget {
  const _Content({required this.message, required this.controller, required this.mine});
  final ChatMessage message;
  final ChatController controller;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (message.isDeleted) {
      return Text(context.s.messageDeleted,
          style: TextStyle(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant));
    }
    if (message.kind.isLocked) return LockedBubble(message: message, controller: controller, mine: mine);
    if (message.payload == null) {
      return Text(context.s.cannotDecrypt,
          style: TextStyle(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant));
    }

    switch (message.kind) {
      case MessageKind.text:
      case MessageKind.system:
        return SelectableText(message.text ?? '', style: const TextStyle(fontSize: 15.5, height: 1.35));
      case MessageKind.image:
        return _ImageContent(message: message);
      case MessageKind.voice:
        return VoicePlayer(message: message, mine: mine);
      case MessageKind.file:
        return _FileContent(message: message);
      case MessageKind.sharedNote:
        return _NoteContent(message: message, conversationId: controller.conversationId);
      case MessageKind.geoLocked:
      case MessageKind.timeCapsule:
        return const SizedBox.shrink();
    }
  }
}

class _ImageContent extends ConsumerStatefulWidget {
  const _ImageContent({required this.message});
  final ChatMessage message;

  @override
  ConsumerState<_ImageContent> createState() => _ImageContentState();
}

class _ImageContentState extends ConsumerState<_ImageContent> {
  // Keep the Future once so the image isn't loaded again on every rebuild
  late final Future<File?> _file = ref.read(mediaServiceProvider).fileFor(widget.message);

  ChatMessage get message => widget.message;

  @override
  Widget build(BuildContext context) {
    final w = (message.mediaMeta['w'] as num?)?.toDouble() ?? 1;
    final h = (message.mediaMeta['h'] as num?)?.toDouble() ?? 1;
    final caption = message.payload?['caption'] as String?;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        // Reserve the image's space at its real aspect ratio before it loads => the chat doesn't jump
        child: AspectRatio(
          aspectRatio: (w / h).clamp(0.6, 1.8),
          child: FutureBuilder<File?>(
            future: _file,
            builder: (context, snap) {
              if (snap.data == null) {
                return Container(
                  color: Colors.black12,
                  alignment: Alignment.center,
                  child: snap.connectionState == ConnectionState.waiting
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : const Icon(Icons.broken_image_outlined),
                );
              }
              return GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                    backgroundColor: Colors.black,
                    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
                    body: Center(child: InteractiveViewer(child: Image.file(snap.data!))),
                  ),
                )),
                child: Hero(tag: message.id, child: Image.file(snap.data!, fit: BoxFit.cover)),
              );
            },
          ),
        ),
      ),
      if (caption != null && caption.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(caption)),
    ]);
  }
}

class _FileContent extends ConsumerWidget {
  const _FileContent({required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = message.payload?['name'] as String? ?? context.s.file;
    final size = (message.mediaMeta['size'] as num?)?.toInt() ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final file = await ref.read(mediaServiceProvider).fileFor(message);
        if (file != null && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.savedTo(file.path))));
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(
              child: Text(MediaService.extensionFor(message).toUpperCase(), style: const TextStyle(fontSize: 10))),
          const SizedBox(width: 10),
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(Fmt.bytes(size), style: const TextStyle(fontSize: 12)),
            ]),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.download_rounded),
        ]),
      ),
    );
  }
}

class _NoteContent extends StatelessWidget {
  const _NoteContent({required this.message, required this.conversationId});
  final ChatMessage message;
  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.edit_note_rounded, color: scheme.primary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(message.payload?['title'] as String? ?? context.s.sharedNote,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        ),
      ]),
      const SizedBox(height: 4),
      Text(context.s.noteExplain, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
      const SizedBox(height: 6),
      FilledButton.tonalIcon(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
        onPressed: message.isLocal ? null : () => context.push('/chat/$conversationId/note/${message.id}'),
        icon: const Icon(Icons.open_in_new_rounded, size: 18),
        label: Text(context.s.openNote),
      ),
    ]);
  }
}
