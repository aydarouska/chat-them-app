import 'package:chat_them/features/exclusive/crdt.dart';
import 'package:flutter_test/flutter_test.dart';

/// CRDT tests: the goal is that every phone reaches the same result no matter what
void main() {
  group('HybridClock', () {
    test('الأختام بتزيد دايمًا حتى لو الساعة واقفة', () {
      final clock = HybridClock('a', now: () => 1000);
      final s1 = clock.tick();
      final s2 = clock.tick();
      expect(s2.compareTo(s1), greaterThan(0));
    });

    test('بعد ما أشوف ختم من المستقبل، أختامي بتبقى بعده', () {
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
        NoteOp(item: 'i1', field: 'text', value: 'لبن', stamp: a.tick()),
        NoteOp(item: 'i1', field: 'pos', value: 1, stamp: a.tick()),
        NoteOp(item: 'i2', field: 'text', value: 'عيش', stamp: b.tick()),
        NoteOp(item: 'i2', field: 'pos', value: 2, stamp: b.tick()),
        // Both edit the same item at the same time
        NoteOp(item: 'i1', field: 'text', value: 'لبن كامل الدسم', stamp: a.tick()),
        NoteOp(item: 'i1', field: 'text', value: 'لبن خالي الدسم', stamp: b.tick()),
        NoteOp(item: 'i2', field: 'done', value: true, stamp: a.tick()),
      ];
    }

    List<String> render(SharedNoteDoc d) => d.items.map((i) => '${i.text}|${i.done}').toList();

    test('نفس النتيجة بأي ترتيب وصول (تبادلية)', () {
      final ops = scenario();
      final forward = SharedNoteDoc()..applyAll(ops);
      final backward = SharedNoteDoc()..applyAll(ops.reversed);
      final shuffled = SharedNoteDoc()..applyAll([...ops]..shuffle());
      expect(render(backward), render(forward));
      expect(render(shuffled), render(forward));
    });

    test('العملية لو وصلت مرتين مابتغيرش حاجة (idempotent)', () {
      final ops = scenario();
      final once = SharedNoteDoc()..applyAll(ops);
      final twice = SharedNoteDoc()
        ..applyAll(ops)
        ..applyAll(ops);
      expect(render(twice), render(once));
    });

    test('التعارض بيتحل بشكل محدد: نفس الوقت => الـ actor الأكبر يكسب عند الكل', () {
      final d = SharedNoteDoc()..applyAll(scenario());
      // alice and bob edited in the same millisecond; "bob" > "alice" alphabetically, so bob wins
      expect(d.items.first.text, 'لبن خالي الدسم');
      expect(d.items.last.done, isTrue);
    });

    test('الحذف بيخفي البند، والترتيب بالمكان', () {
      final c = HybridClock('x', now: () => 5);
      final d = SharedNoteDoc()
        ..applyAll([
          NoteOp(item: 'b', field: 'text', value: 'تاني', stamp: c.tick()),
          NoteOp(item: 'b', field: 'pos', value: 2, stamp: c.tick()),
          NoteOp(item: 'a', field: 'text', value: 'أول', stamp: c.tick()),
          NoteOp(item: 'a', field: 'pos', value: 1, stamp: c.tick()),
        ]);
      expect(d.items.map((i) => i.text), ['أول', 'تاني']);
      d.apply(NoteOp(item: 'a', field: 'deleted', value: true, stamp: c.tick()));
      expect(d.items.map((i) => i.text), ['تاني']);
      expect(d.nextPos(), 3);
    });

    test('اللقطة (snapshot) بتعيد بناء نفس الحالة', () {
      final d = SharedNoteDoc()..applyAll(scenario());
      final rebuilt = SharedNoteDoc()..applyAll(d.snapshot());
      expect(render(rebuilt), render(d));
    });

    test('تحويل العملية لـ JSON والعكس', () {
      const op = NoteOp(item: 'i', field: 'done', value: true, stamp: '000000000000001:00000:a');
      final back = NoteOp.fromJson(op.toJson());
      expect(back.item, op.item);
      expect(back.value, true);
      expect(back.stamp, op.stamp);
    });
  });
}
