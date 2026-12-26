/// =====================================================================
/// CRDT for the shared note (Conflict-free Replicated Data Type)
///
/// The problem: two people edit the same list at the same moment on a poor connection.
/// Who wins? And how do both reach the same result without a server to judge?
///
/// The solution: an LWW-Map (Last-Writer-Wins) with a Hybrid Logical Clock:
///  - Every edit = a small operation: (item, field, value, timestamp)
///  - For each field of each item: the operation with the largest timestamp wins
///  - Everyone gets the same result whatever order the operations arrive in, or however often they repeat
///    (commutative + associative + idempotent) => the definition of a CRDT
/// =====================================================================
library;

/// Hybrid clock: physical time + counter + device name
/// Why not time alone? Because phone clocks are not in sync, and the counter guarantees
/// that any operation made after I saw another one has a larger timestamp (even if my clock is behind).
class HybridClock {
  HybridClock(this.actor, {int Function()? now}) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String actor;
  final int Function() _now;
  int _ms = 0;
  int _counter = 0;

  /// Timestamp for a new operation of mine
  String tick() {
    final wall = _now();
    if (wall > _ms) {
      _ms = wall;
      _counter = 0;
    } else {
      // The clock did not move (or went backwards) => increment the counter
      _counter++;
    }
    return encode(_ms, _counter, actor);
  }

  /// When an operation arrives from someone else: my clock must move past it
  void observe(String stamp) {
    final s = decode(stamp);
    if (s.ms > _ms) {
      _ms = s.ms;
      _counter = s.counter;
    } else if (s.ms == _ms && s.counter > _counter) {
      _counter = s.counter;
    }
  }

  /// Format: 000001733478000000:00003:actor
  /// The leading zeros make comparing as text (compareTo) match comparing as numbers
  static String encode(int ms, int counter, String actor) =>
      '${ms.toString().padLeft(15, '0')}:${counter.toString().padLeft(5, '0')}:$actor';

  static ({int ms, int counter, String actor}) decode(String s) {
    final parts = s.split(':');
    return (ms: int.parse(parts[0]), counter: int.parse(parts[1]), actor: parts.sublist(2).join(':'));
  }
}

/// One operation on the note
class NoteOp {
  const NoteOp({required this.item, required this.field, required this.value, required this.stamp});

  final String item; // Item id
  final String field; // text | done | deleted | pos
  final Object? value;
  final String stamp;

  Map<String, dynamic> toJson() => {'i': item, 'f': field, 'v': value, 's': stamp};

  factory NoteOp.fromJson(Map<String, dynamic> j) =>
      NoteOp(item: j['i'] as String, field: j['f'] as String, value: j['v'], stamp: j['s'] as String);
}

/// A list item after merging
class NoteItem {
  NoteItem(this.id, this.text, this.done, this.pos);
  final String id;
  final String text;
  final bool done;
  final double pos;
}

/// The state of the whole note
class SharedNoteDoc {
  // item => field => (value, timestamp)
  final Map<String, Map<String, ({Object? value, String stamp})>> _state = {};

  /// Apply an operation — returns true if it changed anything
  bool apply(NoteOp op) {
    final fields = _state.putIfAbsent(op.item, () => {});
    final current = fields[op.field];
    // The only rule: the largest timestamp wins. If the same operation arrives again (same timestamp), nothing changes
    if (current != null && current.stamp.compareTo(op.stamp) >= 0) return false;
    fields[op.field] = (value: op.value, stamp: op.stamp);
    return true;
  }

  void applyAll(Iterable<NoteOp> ops) {
    for (final op in ops) {
      apply(op);
    }
  }

  /// Visible items sorted by position (pos), with deleted ones hidden
  List<NoteItem> get items {
    final out = <NoteItem>[];
    _state.forEach((id, f) {
      if (f['deleted']?.value == true) return;
      final text = f['text']?.value as String?;
      if (text == null) return; // An item whose text has not arrived yet
      out.add(NoteItem(
        id,
        text,
        f['done']?.value == true,
        (f['pos']?.value as num?)?.toDouble() ?? 0,
      ));
    });
    // If two positions are equal (added at the same moment), sort by id so everyone gets the same result
    out.sort((a, b) {
      final c = a.pos.compareTo(b.pos);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  /// Position of a new item at the end: the largest position + 1
  double nextPos() {
    final list = items;
    return list.isEmpty ? 1 : list.last.pos + 1;
  }

  /// Compact "snapshot": the current state as operations (needed if we want to compact the log)
  List<NoteOp> snapshot() => [
        for (final e in _state.entries)
          for (final f in e.value.entries)
            NoteOp(item: e.key, field: f.key, value: f.value.value, stamp: f.value.stamp),
      ];
}
