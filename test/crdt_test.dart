import 'package:chat_them/features/exclusive/crdt.dart';
import 'package:flutter_test/flutter_test.dart';

/// CRDT tests: the goal is that every phone reaches the same result no matter what
void main() {
  group('HybridClock', () {
    test('stamps always grow, even if the clock stands still', () {
      final clock = HybridClock('a', now: () => 1000);
      final s1 = clock.tick();
      final s2 = clock.tick();
      expect(s2.compareTo(s1), greaterThan(0));
    });

    test('after seeing a stamp from the future, my stamps come after it', () {
      final slow = HybridClock('slow', now: () => 1000); // this clock is behind
      final fast = HybridClock('fast', now: () => 9000);
      final remote = fast.tick();
      slow.observe(remote);
      expect(slow.tick().compareTo(remote), greaterThan(0));
    });
  });

  group('SharedNoteDoc', () {
    List<NoteOp> scenario() {
      final a = HybridClock('alice', now: () => 1000);
      final b = HybridClock('bob', now: () => 1000);
      return [
        NoteOp(item: 'i1', field: 'text', value: 'Milk', stamp: a.tick()),
        NoteOp(item: 'i1', field: 'pos', value: 1, stamp: a.tick()),
        NoteOp(item: 'i2', field: 'text', value: 'Bread', stamp: b.tick()),
        NoteOp(item: 'i2', field: 'pos', value: 2, stamp: b.tick()),
        // Both edit the same item at the same time
        NoteOp(item: 'i1', field: 'text', value: 'Whole milk', stamp: a.tick()),
        NoteOp(item: 'i1', field: 'text', value: 'Skimmed milk', stamp: b.tick()),
        NoteOp(item: 'i2', field: 'done', value: true, stamp: a.tick()),
      ];
    }

    List<String> render(SharedNoteDoc d) => d.items.map((i) => '${i.text}|${i.done}').toList();

    test('same result in any arrival order (commutative)', () {
      final ops = scenario();
      final forward = SharedNoteDoc()..applyAll(ops);
      final backward = SharedNoteDoc()..applyAll(ops.reversed);
      final shuffled = SharedNoteDoc()..applyAll([...ops]..shuffle());
      expect(render(backward), render(forward));
      expect(render(shuffled), render(forward));
    });

    test('an operation that arrives twice changes nothing (idempotent)', () {
      final ops = scenario();
      final once = SharedNoteDoc()..applyAll(ops);
      final twice = SharedNoteDoc()
        ..applyAll(ops)
        ..applyAll(ops);
      expect(render(twice), render(once));
    });

    test('conflicts resolve the same way everywhere: same time => the higher actor wins', () {
      final d = SharedNoteDoc()..applyAll(scenario());
      // alice and bob edited in the same millisecond; "bob" > "alice" alphabetically, so bob wins
      expect(d.items.first.text, 'Skimmed milk');
      expect(d.items.last.done, isTrue);
    });

    test('deleting hides the item, and the order follows the position', () {
      final c = HybridClock('x', now: () => 5);
      final d = SharedNoteDoc()
        ..applyAll([
          NoteOp(item: 'b', field: 'text', value: 'Second', stamp: c.tick()),
          NoteOp(item: 'b', field: 'pos', value: 2, stamp: c.tick()),
          NoteOp(item: 'a', field: 'text', value: 'First', stamp: c.tick()),
          NoteOp(item: 'a', field: 'pos', value: 1, stamp: c.tick()),
        ]);
      expect(d.items.map((i) => i.text), ['First', 'Second']);
      d.apply(NoteOp(item: 'a', field: 'deleted', value: true, stamp: c.tick()));
      expect(d.items.map((i) => i.text), ['Second']);
      expect(d.nextPos(), 3);
    });

    test('a snapshot rebuilds the same state', () {
      final d = SharedNoteDoc()..applyAll(scenario());
      final rebuilt = SharedNoteDoc()..applyAll(d.snapshot());
      expect(render(rebuilt), render(d));
    });

    test('operation to JSON and back', () {
      const op = NoteOp(item: 'i', field: 'done', value: true, stamp: '000000000000001:00000:a');
      final back = NoteOp.fromJson(op.toJson());
      expect(back.item, op.item);
      expect(back.value, true);
      expect(back.stamp, op.stamp);
    });
  });
}
