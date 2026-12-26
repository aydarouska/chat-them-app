import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/demo_accounts.dart';
import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';

/// Search for a user and start a direct chat with them
class NewChatScreen extends ConsumerStatefulWidget {
  const NewChatScreen({super.key});

  @override
  ConsumerState<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends ConsumerState<NewChatScreen> {
  List<Profile> _results = [];
  bool _searching = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    unawaited(_suggest());
  }

  /// Demo visitors don't know any usernames, so show them the other demo people right away
  Future<void> _suggest() async {
    final chat = ref.read(chatServiceProvider);
    if (!DemoAccounts.isDemo(chat.myId)) return;
    final others = DemoAccounts.all.map((a) => a.id).where((id) => id != chat.myId);
    final found = await chat.fetchProfiles(others);
    // Not if they have already typed a search
    if (mounted && _debounce == null) setState(() => _results = found.values.toList());
  }

  void _onQuery(String q) {
    // Wait 300 ms after the last character before asking the server (not on every character)
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _searching = true);
      try {
        final r = await ref.read(chatServiceProvider).searchUsers(q);
        if (mounted) setState(() => _results = r);
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  Future<void> _open(Profile p) async {
    final id = await ref.read(chatServiceProvider).openDirect(p.id);
    if (mounted) context.pushReplacement('/chat/$id');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.s.newChat)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            onChanged: _onQuery,
            decoration: InputDecoration(hintText: context.s.searchPeople, prefixIcon: const Icon(Icons.search)),
          ),
        ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.group_add_rounded)),
          title: Text(context.s.newGroup),
          onTap: () => context.pushReplacement('/new-group'),
        ),
        const Divider(height: 1),
        if (_searching) const LinearProgressIndicator(),
        Expanded(
          child: _results.isEmpty
              ? EmptyState(icon: Icons.person_search_rounded, title: context.s.findFriends)
              : ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (_, i) {
                    final p = _results[i];
                    return ListTile(
                      leading: Avatar(name: p.name, url: p.avatarUrl),
                      title: Text(p.name),
                      subtitle:
                          Text('${p.handle} · ${p.aboutText(context.s)}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => _open(p),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
