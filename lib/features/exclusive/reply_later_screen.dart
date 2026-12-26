import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';
import '../home/chat_list_controller.dart';

/// =====================================================================
/// ⏰ "Reply later" — every message you said you would answer, in one place
/// The reminder arrives as a notification on time (pg_cron on the server, every minute),
/// even if the app is closed.
/// =====================================================================
class _Reminder {
  _Reminder(this.id, this.remindAt, this.message, this.conversationId);
  final String id;
  final DateTime remindAt;
  final ChatMessage? message;
  final String conversationId;
}

final _remindersProvider = FutureProvider.autoDispose<List<_Reminder>>((ref) async {
  final chat = ref.read(chatServiceProvider);
  final rows =
      await chat.client.from('chat_reminders').select().eq('user_id', chat.myId).eq('done', false).order('remind_at');
  final ids = rows.map((r) => r['message_id'] as String).toList();
  final msgRows =
      ids.isEmpty ? <Map<String, dynamic>>[] : await chat.client.from('chat_messages').select().inFilter('id', ids);
  final byId = <String, ChatMessage>{};
  for (final r in msgRows) {
    final m = ChatMessage.fromRow(r);
    await chat.decrypt(m);
    byId[m.id] = m;
  }
  await chat.fetchProfiles(byId.values.map((m) => m.senderId));
  return rows
      .map((r) => _Reminder(
            r['id'] as String,
            DateTime.parse(r['remind_at'] as String),
            byId[r['message_id']],
            r['conversation_id'] as String,
          ))
      .toList();
});

class ReplyLaterScreen extends ConsumerWidget {
  const ReplyLaterScreen({super.key});

  Future<void> _done(WidgetRef ref, String id) async {
    await ref.read(supabaseProvider).from('chat_reminders').update({'done': true}).eq('id', id);
    ref.invalidate(_remindersProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_remindersProvider);
    final chat = ref.read(chatServiceProvider);
    final convs = {for (final c in ref.watch(chatListProvider).items) c.id: c};

    return Scaffold(
      appBar: AppBar(title: Text('⏰ ${context.s.replyLater}')),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.alarm_on_rounded,
              title: context.s.noReminders,
              subtitle: context.s.noRemindersHint,
            );
          }
          final now = DateTime.now().toUtc();
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) {
              final r = list[i];
              final due = !r.remindAt.isAfter(now);
              final sender = r.message == null ? null : chat.profiles[r.message!.senderId];
              final conv = convs[r.conversationId];
              return Dismissible(
                key: ValueKey(r.id),
                onDismissed: (_) => _done(ref, r.id),
                background: Container(
                  color: Colors.green,
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: const Icon(Icons.check_rounded, color: Colors.white),
                ),
                child: ListTile(
                  leading: Avatar(name: sender?.name ?? '?', url: sender?.avatarUrl),
                  title: Text(
                    conv == null ? (sender?.name ?? '') : conv.displayTitle(chat.myId, context.s),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(r.message?.preview(context.s) ?? context.s.message,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(due ? Icons.notifications_active_rounded : Icons.schedule_rounded,
                        size: 18, color: due ? Colors.orange : null),
                    Text(Fmt.chatListTime(r.remindAt, context.s), style: const TextStyle(fontSize: 11)),
                  ]),
                  onTap: () async {
                    await context.push('/chat/${r.conversationId}');
                    if (!context.mounted) return;
                    // On return: ask the user whether they have replied
                    final replied = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(context.s.didYouReply),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(context.s.notYet)),
                          FilledButton(
                            style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(context.s.yesDone),
                          ),
                        ],
                      ),
                    );
                    if (replied == true) await _done(ref, r.id);
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
