import 'dart:math';

/// مولّد UUIDv7 — معرّف فريد أوله الوقت بالملي ثانية.
///
/// ليه v7 مش v4 العشوائي؟
///  - لأن الـ id نفسه بيترتب حسب الوقت، فالرسايل بتترتب صح حتى قبل ما السيرفر يرد.
///  - والفهارس في الداتابيز بتبقى أسرع لأن الـ ids الجديدة بتتحط في الآخر.
///
/// الشكل (128 بت):
///   48 بت وقت | 4 بت نسخة (7) | 12 بت عشوائي | 2 بت variant | 62 بت عشوائي
class UuidV7 {
  UuidV7._();

  static final Random _random = Random.secure();

  // علشان لو اتعمل أكتر من id في نفس الملي ثانية يفضلوا مترتبين
  static int _lastMs = 0;
  static int _counter = 0;

  static String generate({DateTime? now}) {
    var ms = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;

    if (ms <= _lastMs) {
      // نفس الملي ثانية (أو الساعة رجعت لورا): نزود عداد 12 بت بدل العشوائي
      ms = _lastMs;
      _counter++;
      // 0xFFF = 4095 = أكبر رقم في 12 بت. لو عدّاه نعدي للملي ثانية اللي بعدها
      if (_counter > 0xFFF) {
        ms = ++_lastMs;
        _counter = 0;
      }
    } else {
      _lastMs = ms;
      // نبدأ العداد من رقم عشوائي صغير (أقل من 2048) علشان يفضل فيه مساحة يزيد
      _counter = _random.nextInt(0x800);
    }

    final bytes = List<int>.filled(16, 0);

    // أول 6 بايت = الوقت (48 بت). بنزحزح الرقم ونقطع كل 8 بت
    for (var i = 0; i < 6; i++) {
      bytes[i] = (ms >> (8 * (5 - i))) & 0xFF;
    }

    // البايت 6: أول 4 بت = النسخة 7 (0x70)، والـ 4 بت التانيين = أعلى جزء من العداد
    bytes[6] = 0x70 | ((_counter >> 8) & 0x0F);
    // البايت 7: باقي العداد (أقل 8 بت)
    bytes[7] = _counter & 0xFF;

    // البايت 8: أول بتين = variant (10)، والباقي عشوائي
    // & 0x3F بيمسح أول بتين، و | 0x80 بيحط 10
    bytes[8] = (_random.nextInt(256) & 0x3F) | 0x80;
    for (var i = 9; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    // الشكل المعروف: 8-4-4-4-12
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// استخراج الوقت من UUIDv7 (أول 12 حرف hex = 48 بت)
  static DateTime timestampOf(String uuid) {
    final hex = uuid.replaceAll('-', '').substring(0, 12);
    return DateTime.fromMillisecondsSinceEpoch(int.parse(hex, radix: 16), isUtc: true);
  }
}
