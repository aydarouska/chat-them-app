import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/uuid_v7.dart';
import '../../crypto/e2ee.dart';
import '../../data/models.dart';
import '../../l10n/app_strings.dart';
import '../chat/chat_controller.dart';
import 'crdt.dart';

/// =====================================================================
/// ✍️ Shared note — a live list inside the chat that everyone can edit at the same moment
/// - Every edit = a small CRDT operation, encrypted with the note message's key (E2EE)
/// - Operations are stored in chat_note_ops and arrive live on the conversation's channel
/// - Every phone merges on its own, and everyone gets the same result without conflicts
/// =====================================================================
class SharedNoteScreen extends ConsumerStatefulWidget {
  const SharedNoteScreen({super.key, required this.conversationId, required this.noteId});
  final String conversationId;
  final String noteId;

  @override
  ConsumerState<SharedNoteScreen> createState() => _SharedNoteScreenState();
}

class _SharedNoteScreenState extends ConsumerState<SharedNoteScreen> {
  final _doc = SharedNoteDoc();
  late final HybridClock _clock;
  final _input = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;
  bool _loading = true;
  bool _keyMissing = false;
  String? _error;

  ChatController get _ctrl => ref.read(chatControllerProvider(widget.conversationId));
  ChatMessage? get _note => _ctrl.byId(widget.noteId);

  @override
  void initState() {
    super.initState();
    // Device name in the clock = the user id (breaks the tie if two people edit in the same millisecond)
    _clock = HybridClock(_ctrl.myId);
    _load();
  }

  Future<void> _load() async {
    try {
      final key = _note?.contentKey;
      if (key == null) {
        _keyMissing = true;
        return;
      }

      // Listen for new operations first, so nothing is missed while loading the old ones
      _sub = _ctrl.noteOps.where((r) => r['note_id'] == widget.noteId).listen((r) => _ingest(r, key));

      final rows = await _ctrl.chat.client.from('chat_note_ops').select().eq('note_id', widget.noteId).order('id');
      for (final r in rows) {
        await _ingest(r, key, notify: false);
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Decrypt an operation and merge it
  Future<void> _ingest(Map<String, dynamic> row, List<int> key, {bool notify = true}) async {
    try {
      final json = await E2ee.decryptJson(row['ciphertext'] as String, key);
      final op = NoteOp.fromJson(json);
      _clock.observe(op.stamp);
      final changed = _doc.apply(op);
      if (changed && notify && mounted) setState(() {});
    } catch (_) {
      // Corrupt operation => ignore it
    }
  }

  /// Apply my operation right away (optimistic), then send it
  Future<void> _emit(List<NoteOp> ops) async {
    final key = _note?.contentKey;
    if (key == null) return;
    setState(() => _doc.applyAll(ops));
    final rows = <Map<String, dynamic>>[];
    for (final op in ops) {
      rows.add({
        'note_id': widget.noteId,
        'conversation_id': widget.conversationId,
        'author_id': _ctrl.myId,
        'ciphertext': await E2ee.encryptJson(op.toJson(), key),
      });
    }
    try {
      await _ctrl.chat.client.from('chat_note_ops').insert(rows);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.notSent(e))));
    }
  }

  void _add() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final id = UuidV7.generate();
    _input.clear();
    _emit([
      NoteOp(item: id, field: 'text', value: text, stamp: _clock.tick()),
      NoteOp(item: id, field: 'pos', value: _doc.nextPos(), stamp: _clock.tick()),
    ]);
  }

  void _toggle(NoteItem item) => _emit([NoteOp(item: item.id, field: 'done', value: !item.done, stamp: _clock.tick())]);

  void _delete(NoteItem item) => _emit([NoteOp(item: item.id, field: 'deleted', value: true, stamp: _clock.tick())]);

  Future<void> _edit(NoteItem item) async {
    final c = TextEditingController(text: item.text);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.s.edit),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.s.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(context.s.save)),
        ],
      ),
    );
    if (v != null && v.isNotEmpty && v != item.text) {
      await _emit([NoteOp(item: item.id, field: 'text', value: v, stamp: _clock.tick())]);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // watch keeps the controller alive for as long as the screen is open
    ref.watch(chatControllerProvider(widget.conversationId));
    final items = _doc.items;
    final done = items.where((i) => i.done).length;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_note?.payload?['title'] as String? ?? context.s.sharedNote),
          Text(context.s.noteStatus(done, items.length),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ]),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _keyMissing || _error != null
              ? Center(child: Text(_keyMissing ? context.s.noteKeyMissing : _error!))
              : Column(children: [
                  if (items.isNotEmpty)
                    // Progress bar = done ÷ total
                    LinearProgressIndicator(value: done / items.length, minHeight: 3),
                  Expanded(
                    child: items.isEmpty
                        ? Center(child: Text(context.s.addFirstItem))
                        : ListView.builder(
                            itemCount: items.length,
                            itemBuilder: (_, i) {
                              final item = items[i];
                              return Dismissible(
                                key: ValueKey(item.id),
                                direction: DismissDirection.endToStart,
                                background: Container(
                                  color: Colors.redAccent,
                                  alignment: AlignmentDirectional.centerEnd,
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  child: const Icon(Icons.delete_outline, color: Colors.white),
                                ),
                                onDismissed: (_) => _delete(item),
                                child: CheckboxListTile(
                                  value: item.done,
                                  onChanged: (_) => _toggle(item),
                                  controlAffinity: ListTileControlAffinity.leading,
                                  title: GestureDetector(
                                    onLongPress: () => _edit(item),
                                    child: Text(
                                      item.text,
                                      style: TextStyle(
                                        decoration: item.done ? TextDecoration.lineThrough : null,
                                        color: item.done ? scheme.onSurfaceVariant : null,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            onSubmitted: (_) => _add(),
                            decoration: InputDecoration(hintText: context.s.newItem),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(onPressed: _add, icon: const Icon(Icons.add_rounded)),
                      ]),
                    ),
                  ),
                ]),
    );
  }
}
