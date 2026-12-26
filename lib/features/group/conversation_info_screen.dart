import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../crypto/e2ee.dart';
import '../../data/models.dart';
import '../chat/chat_controller.dart';

/// Conversation info: members and roles, mute, safety number, leaving
class ConversationInfoScreen extends ConsumerWidget {
  const ConversationInfoScreen({super.key, required this.conversationId});
  final String conversationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.watch(chatControllerProvider(conversationId));
    final chat = ctrl.chat;
    final myId = ctrl.myId;
    final me = ctrl.members[myId];
    final amAdmin = me?.isAdmin ?? false;
    final otherId = ctrl.members.keys.where((id) => id != myId).firstOrNull;
    final other = otherId == null ? null : chat.profiles[otherId];
    final title = ctrl.isGroup ? (ctrl.title ?? 'جروب') : (other?.name ?? '');
    final client = ref.read(supabaseProvider);

    Future<void> rpc(String fn, Map<String, dynamic> params) async {
      try {
        await client.rpc(fn, params: params);
        // Reload the members so the screen updates
        ref.invalidate(chatControllerProvider(conversationId));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }

    // Member order: the owner, then admins, then everyone else, each group sorted by name
    final members = ctrl.members.values.toList()
      ..sort((a, b) {
        int rank(Member m) => m.role == 'owner' ? 0 : (m.role == 'admin' ? 1 : 2);
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : (chat.profiles[a.userId]?.name ?? '').compareTo(chat.profiles[b.userId]?.name ?? '');
      });

    return Scaffold(
      appBar: AppBar(title: Text(ctrl.isGroup ? 'معلومات الجروب' : 'معلومات الشات')),
      body: ListView(children: [
        const SizedBox(height: 24),
        Center(child: Avatar(name: title, url: other?.avatarUrl, isGroup: ctrl.isGroup, radius: 48)),
        const SizedBox(height: 12),
        Center(child: Text(title, style: Theme.of(context).textTheme.headlineSmall)),
        if (other != null) ...[
          Center(child: Text('@${other.username}')),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(other.about, textAlign: TextAlign.center),
          ),
        ],
        if (ctrl.isGroup) Center(child: Text('${members.length} عضو')),
        const SizedBox(height: 12),
        const Divider(),

        // ---------------- Mute ----------------
        ListTile(
          leading: Icon(me?.isMuted ?? false ? Icons.volume_off_rounded : Icons.volume_up_rounded),
          title: Text(me?.isMuted ?? false ? 'الإشعارات مكتومة' : 'كتم الإشعارات'),
          onTap: () async {
            final choice = await showModalBottomSheet<Duration?>(
              context: context,
              builder: (ctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final (label, d) in [
                    ('8 ساعات', const Duration(hours: 8)),
                    ('أسبوع', const Duration(days: 7)),
                    ('على طول', const Duration(days: 36500)), // 100 years = practically forever
                    ('إلغاء الكتم', Duration.zero),
                  ])
                    ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, d)),
                ]),
              ),
            );
            if (choice == null) return;
            await rpc('chat_set_mute', {
              'p_conversation_id': conversationId,
              'p_until': choice == Duration.zero ? null : DateTime.now().toUtc().add(choice).toIso8601String(),
            });
          },
        ),

        // ---------------- Safety number ----------------
        if (!ctrl.isGroup && other?.publicKey != null)
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('بصمة الأمان (التشفير)'),
            subtitle: const Text('قارنوا الرقم ده على موبايلاتكم للتأكد إن مفيش حد في النص'),
            onTap: () async {
              final mine = await E2ee.publicKeyOf(chat.keys.privateKey);
              final number = await E2ee.safetyNumber(mine, other!.publicKey!);
              if (!context.mounted) return;
              await showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('🔐 بصمة الأمان'),
                  content: Text(number,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 20, letterSpacing: 2, fontFamily: 'monospace')),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
                ),
              );
            },
          ),

        // ---------------- Members ----------------
        if (ctrl.isGroup) ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('الأعضاء', style: Theme.of(context).textTheme.titleMedium),
          ),
          if (amAdmin)
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_add_alt_1_rounded)),
              title: const Text('ضيف أعضاء'),
              onTap: () async {
                final picked = await showDialog<Profile>(context: context, builder: (_) => const _PickUserDialog());
                if (picked != null) {
                  await rpc('chat_add_group_members', {
                    'p_conversation_id': conversationId,
                    'p_member_ids': [picked.id]
                  });
                }
              },
            ),
          for (final m in members)
            ListTile(
              leading: Avatar(name: chat.profiles[m.userId]?.name ?? '?', url: chat.profiles[m.userId]?.avatarUrl),
              title: Text(m.userId == myId ? 'إنت' : (chat.profiles[m.userId]?.name ?? '')),
              subtitle: Text('@${chat.profiles[m.userId]?.username ?? ''}'),
              trailing: m.role == 'member'
                  ? null
                  : Chip(label: Text(m.role == 'owner' ? 'المالك' : 'أدمن'), visualDensity: VisualDensity.compact),
              onLongPress: !amAdmin || m.userId == myId || m.role == 'owner'
                  ? null
                  : () async {
                      final action = await showModalBottomSheet<String>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            ListTile(
                              title: Text(m.role == 'admin' ? 'شيل الأدمن' : 'خليه أدمن'),
                              onTap: () => Navigator.pop(ctx, 'role'),
                            ),
                            ListTile(
                              title: const Text('شيله من الجروب', style: TextStyle(color: Colors.redAccent)),
                              onTap: () => Navigator.pop(ctx, 'remove'),
                            ),
                          ]),
                        ),
                      );
                      if (action == 'role') {
                        await rpc('chat_set_member_role', {
                          'p_conversation_id': conversationId,
                          'p_user_id': m.userId,
                          'p_role': m.role == 'admin' ? 'member' : 'admin',
                        });
                      } else if (action == 'remove') {
                        await rpc('chat_remove_group_member', {'p_conversation_id': conversationId, 'p_user_id': m.userId});
                      }
                    },
            ),
          const Divider(),
          if (me?.role != 'owner')
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
              title: const Text('اخرج من الجروب', style: TextStyle(color: Colors.redAccent)),
              onTap: () async {
                await client
                    .rpc('chat_remove_group_member', params: {'p_conversation_id': conversationId, 'p_user_id': myId});
                if (context.mounted) context.go('/');
              },
            ),
        ],
        const SizedBox(height: 24),
        const Center(child: Text('🔒 الرسايل والميديا متشفرة من طرف لطرف')),
        const SizedBox(height: 24),
      ]),
    );
  }
}

/// Small dialog to search for a user and pick them
class _PickUserDialog extends ConsumerStatefulWidget {
  const _PickUserDialog();

  @override
  ConsumerState<_PickUserDialog> createState() => _PickUserDialogState();
}

class _PickUserDialogState extends ConsumerState<_PickUserDialog> {
  List<Profile> _results = [];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('ضيف عضو'),
      content: SizedBox(
        width: 320,
        height: 360,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: const InputDecoration(hintText: 'اسم المستخدم', prefixIcon: Icon(Icons.search)),
            onChanged: (q) async {
              final r = await ref.read(chatServiceProvider).searchUsers(q);
              if (mounted) setState(() => _results = r);
            },
          ),
          Expanded(
            child: ListView(children: [
              for (final p in _results)
                ListTile(
                  leading: Avatar(name: p.name, url: p.avatarUrl, radius: 18),
                  title: Text(p.name),
                  subtitle: Text('@${p.username}'),
                  onTap: () => Navigator.pop(context, p),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
