import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'chat_list_controller.dart';

/// Home screen: the chat list
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(chatListProvider);
    final online = ref.watch(onlineProvider);
    final myId = ref.read(chatServiceProvider).myId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat Them', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'ارد بعدين',
            icon: const Icon(Icons.alarm_rounded),
            onPressed: () => context.push('/reply-later'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => context.push(v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: '/new-group', child: Text('جروب جديد')),
              PopupMenuItem(value: '/settings', child: Text('الإعدادات')),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              onChanged: list.setQuery,
              decoration: const InputDecoration(hintText: 'دوّر في الشاتات', prefixIcon: Icon(Icons.search)),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: list.refresh,
        child: Builder(builder: (context) {
          if (list.loading) return const Center(child: CircularProgressIndicator());
          if (list.error != null && list.items.isEmpty) {
            return ListView(children: [
              const SizedBox(height: 120),
              EmptyState(icon: Icons.wifi_off_rounded, title: 'مش قادرين نجيب الشاتات', subtitle: list.error),
            ]);
          }
          final items = list.visible;
          if (items.isEmpty) {
            return ListView(children: const [
              SizedBox(height: 120),
              EmptyState(
                icon: Icons.chat_bubble_outline_rounded,
                title: 'لسه مفيش شاتات',
                subtitle: 'دوس على الزرار تحت وابدأ أول محادثة',
              ),
            ]);
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1, indent: 84),
            itemBuilder: (_, i) => _ConversationTile(
              c: items[i],
              myId: myId,
              online: !items[i].isGroup && online.isOnline(items[i].other(myId)?.id ?? ''),
              // Refresh the unread count when coming back from a chat
              onReturn: list.refresh,
            ),
          );
        }),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'شات جديد',
        onPressed: () => context.push('/new-chat'),
        child: const Icon(Icons.edit_rounded),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({required this.c, required this.myId, required this.online, required this.onReturn});
  final ConversationSummary c;
  final Future<void> Function() onReturn;
  final String myId;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = c.lastMessage;
    final other = c.other(myId);
    final mine = last?.senderId == myId;
    // In groups, show the sender's name before the preview
    final senderPrefix = c.isGroup && last != null && !mine ? '${c.profiles[last.senderId]?.name ?? ''}: ' : '';
    final muted = c.members.where((m) => m.userId == myId).firstOrNull?.isMuted ?? false;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Avatar(
        name: c.displayTitle(myId),
        url: c.isGroup ? c.avatarUrl : other?.avatarUrl,
        isGroup: c.isGroup,
        online: online,
        radius: 26,
      ),
      title: Row(children: [
        Expanded(
          child: Text(c.displayTitle(myId),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        if (c.lastMessageAt != null)
          Text(Fmt.chatListTime(c.lastMessageAt!),
              style: TextStyle(fontSize: 12, color: c.unread > 0 ? scheme.secondary : scheme.onSurfaceVariant)),
      ]),
      subtitle: Row(children: [
        if (mine) Icon(Icons.done_all_rounded, size: 16, color: scheme.onSurfaceVariant),
        if (mine) const SizedBox(width: 4),
        Expanded(
          child: Text(
            last == null ? 'ابدأ المحادثة 👋' : '$senderPrefix${last.preview()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (muted) Icon(Icons.volume_off_rounded, size: 16, color: scheme.onSurfaceVariant),
        const SizedBox(width: 6),
        CountBadge(c.unread),
      ]),
      onTap: () => context.push('/chat/${c.id}').then((_) => onReturn()),
    );
  }
}
