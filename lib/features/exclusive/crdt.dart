/// =====================================================================
/// CRDT للورقة المشتركة (Conflict-free Replicated Data Type)
///
/// المشكلة: اتنين بيعدلوا نفس القايمة في نفس اللحظة من غير نت كويس.
/// مين يكسب؟ وإزاي الاتنين يوصلوا لنفس النتيجة من غير سيرفر يحكم؟
///
/// الحل: LWW-Map (Last-Writer-Wins) مع ساعة هجينة (Hybrid Logical Clock):
///  - كل تعديل = عملية صغيرة: (البند، الخانة، القيمة، الختم الزمني)
///  - لكل خانة في كل بند: العملية صاحبة أكبر ختم هي اللي بتكسب
///  - النتيجة واحدة عند الكل مهما كان ترتيب وصول العمليات أو اتكررت كام مرة
///    (تبادلية + تجميعية + متكررة بأمان) => ده تعريف الـ CRDT
/// =====================================================================
library;

/// ساعة هجينة: الوقت الفعلي + عداد + اسم الجهاز
/// ليه مش الوقت بس؟ لأن ساعات الموبايلات مش متزامنة، والعداد بيضمن
/// إن أي عملية بعد ما شفت عملية تانية ختمها أكبر منها (حتى لو ساعتي متأخرة).
class HybridClock {
  HybridClock(this.actor, {int Function()? now}) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String actor;
  final int Function() _now;
  int _ms = 0;
  int _counter = 0;

  /// ختم لعملية جديدة عندي
  String tick() {
    final wall = _now();
    if (wall > _ms) {
      _ms = wall;
      _counter = 0;
    } else {
      // الساعة ماتحركتش (أو رجعت لورا) => نزود العداد
      _counter++;
    }
    return encode(_ms, _counter, actor);
  }

  /// لما توصلني عملية من حد تاني: ساعتي لازم تبقى بعدها
  void observe(String stamp) {
    final s = decode(stamp);
    if (s.ms > _ms) {
      _ms = s.ms;
      _counter = s.counter;
    } else if (s.ms == _ms && s.counter > _counter) {
      _counter = s.counter;
    }
  }

  /// الشكل: 000001733478000000:00003:actor
  /// الأصفار على الشمال علشان المقارنة كنص (compareTo) تطلع نفس مقارنة الأرقام
  static String encode(int ms, int counter, String actor) =>
      '${ms.toString().padLeft(15, '0')}:${counter.toString().padLeft(5, '0')}:$actor';

  static ({int ms, int counter, String actor}) decode(String s) {
    final parts = s.split(':');
    return (ms: int.parse(parts[0]), counter: int.parse(parts[1]), actor: parts.sublist(2).join(':'));
  }
}

/// عملية واحدة على الورقة
class NoteOp {
  const NoteOp({required this.item, required this.field, required this.value, required this.stamp});

  final String item; // id البند
  final String field; // text | done | deleted | pos
  final Object? value;
  final String stamp;

  Map<String, dynamic> toJson() => {'i': item, 'f': field, 'v': value, 's': stamp};

  factory NoteOp.fromJson(Map<String, dynamic> j) =>
      NoteOp(item: j['i'] as String, field: j['f'] as String, value: j['v'], stamp: j['s'] as String);
}

/// بند في القايمة بعد الدمج
class NoteItem {
  NoteItem(this.id, this.text, this.done, this.pos);
  final String id;
  final String text;
  final bool done;
  final double pos;
}

/// حالة الورقة كلها
class SharedNoteDoc {
  // البند => الخانة => (القيمة، الختم)
  final Map<String, Map<String, ({Object? value, String stamp})>> _state = {};

  /// تطبيق عملية — بترجع true لو غيّرت حاجة
  bool apply(NoteOp op) {
    final fields = _state.putIfAbsent(op.item, () => {});
    final current = fields[op.field];
    // القاعدة الوحيدة: الختم الأكبر يكسب. ولو نفس العملية وصلت تاني (نفس الختم) مفيش تغيير
    if (current != null && current.stamp.compareTo(op.stamp) >= 0) return false;
    fields[op.field] = (value: op.value, stamp: op.stamp);
    return true;
  }

  void applyAll(Iterable<NoteOp> ops) {
    for (final op in ops) {
      apply(op);
    }
  }

  /// البنود الظاهرة مترتبة بالمكان (pos)، والمحذوفة مستخبية
  List<NoteItem> get items {
    final out = <NoteItem>[];
    _state.forEach((id, f) {
      if (f['deleted']?.value == true) return;
      final text = f['text']?.value as String?;
      if (text == null) return; // بند لسه ماوصلش نصه
      out.add(NoteItem(
        id,
        text,
        f['done']?.value == true,
        (f['pos']?.value as num?)?.toDouble() ?? 0,
      ));
    });
    // لو مكانين متساويين (اتضافوا في نفس اللحظة) نرتب بالـ id علشان النتيجة تبقى واحدة عند الكل
    out.sort((a, b) {
      final c = a.pos.compareTo(b.pos);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return out;
  }

  /// مكان بند جديد في الآخر: أكبر مكان + 1
  double nextPos() {
    final list = items;
    return list.isEmpty ? 1 : list.last.pos + 1;
  }

  /// "لقطة" مختصرة: الحالة الحالية في شكل عمليات (بنحتاجها لو حبينا نضغط السجل)
  List<NoteOp> snapshot() => [
        for (final e in _state.entries)
          for (final f in e.value.entries)
            NoteOp(item: e.key, field: f.key, value: f.value.value, stamp: f.value.stamp),
      ];
}
