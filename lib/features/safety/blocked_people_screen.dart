import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';

/// The people I blocked, with a button to unblock each one
class BlockedPeopleScreen extends ConsumerStatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  ConsumerState<BlockedPeopleScreen> createState() => _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends ConsumerState<BlockedPeopleScreen> {
  List<Profile>? _people;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final chat = ref.read(chatServiceProvider);
    final found = await chat.fetchProfiles(chat.blocked);
    if (mounted) setState(() => _people = found.values.toList());
  }

  Future<void> _unblock(Profile p) async {
    try {
      await ref.read(chatServiceProvider).unblock(p.id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.somethingWentWrong(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return Scaffold(
      appBar: AppBar(title: Text(context.s.blockedPeople)),
      body: people == null
          ? const Center(child: CircularProgressIndicator())
          : people.isEmpty
              ? EmptyState(icon: Icons.block_rounded, title: context.s.noBlockedPeople)
              : ListView(children: [
                  for (final p in people)
                    ListTile(
                      leading: Avatar(name: p.name, url: p.avatarUrl),
                      title: Text(p.name),
                      subtitle: Text(p.handle),
                      trailing: TextButton(onPressed: () => _unblock(p), child: Text(context.s.unblock)),
                    ),
                ]),
    );
  }
}
