import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';

/// Create a group: name + member selection
class NewGroupScreen extends ConsumerStatefulWidget {
  const NewGroupScreen({super.key});

  @override
  ConsumerState<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends ConsumerState<NewGroupScreen> {
  final _title = TextEditingController();
  final Map<String, Profile> _selected = {};
  List<Profile> _results = [];
  Timer? _debounce;
  bool _busy = false;

  void _onQuery(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final r = await ref.read(chatServiceProvider).searchUsers(q);
      if (mounted) setState(() => _results = r);
    });
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty || _selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.groupNeedsNameAndMember)));
      return;
    }
    setState(() => _busy = true);
    try {
      final id = await ref.read(chatServiceProvider).createGroup(_title.text.trim(), _selected.keys.toList());
      if (mounted) context.pushReplacement('/chat/$id');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.s.newGroup)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _title,
            decoration: InputDecoration(hintText: context.s.groupName, prefixIcon: const Icon(Icons.groups_rounded)),
          ),
        ),
        if (_selected.isNotEmpty)
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final p in _selected.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: InputChip(
                      avatar: Avatar(name: p.name, url: p.avatarUrl, radius: 12),
                      label: Text(p.name),
                      onDeleted: () => setState(() => _selected.remove(p.id)),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            onChanged: _onQuery,
            decoration: InputDecoration(hintText: context.s.addMembers, prefixIcon: const Icon(Icons.person_add_alt)),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: _results.length,
            itemBuilder: (_, i) {
              final p = _results[i];
              final picked = _selected.containsKey(p.id);
              return CheckboxListTile(
                value: picked,
                secondary: Avatar(name: p.name, url: p.avatarUrl),
                title: Text(p.name),
                subtitle: Text(p.handle),
                onChanged: (_) => setState(() => picked ? _selected.remove(p.id) : _selected[p.id] = p),
              );
            },
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _create,
        icon: const Icon(Icons.check_rounded),
        label: Text(context.s.createGroup(_selected.length)),
      ),
    );
  }
}
