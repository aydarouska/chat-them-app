import 'package:chat_them/core/formatters.dart';
import 'package:chat_them/core/uuid_v7.dart';
import 'package:chat_them/data/chat_service.dart';
import 'package:chat_them/data/models.dart';
import 'package:chat_them/features/chat/widgets/composer.dart';
import 'package:chat_them/features/exclusive/compose_sheets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ar'));

  group('UuidV7', () {
    test('الشكل صحيح والنسخة 7', () {
      final id = UuidV7.generate();
      expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    });

    test('مترتبة حسب الوقت حتى في نفس الملي ثانية', () {
      final fixed = DateTime.utc(2026, 12, 6, 12);
      final ids = List.generate(500, (_) => UuidV7.generate(now: fixed));
      final sorted = [...ids]..sort();
      expect(ids, sorted);
      expect(ids.toSet().length, ids.length); // no duplicates
    });

    test('نقدر نطلع الوقت من الـ id', () {
      final t = DateTime.utc(2030, 1, 1, 10, 30);
      final id = UuidV7.generate(now: t);
      expect(UuidV7.timestampOf(id).millisecondsSinceEpoch, greaterThanOrEqualTo(t.millisecondsSinceEpoch));
    });
  });

  group('Fmt', () {
    test('المدة والحجم والعداد', () {
      expect(Fmt.duration(const Duration(seconds: 75)), '1:15');
      expect(Fmt.bytes(512), '512 B');
      expect(Fmt.bytes(2048), '2.0 KB');
      expect(Fmt.bytes(5 * 1024 * 1024), '5.0 MB');
      expect(Fmt.countdown(const Duration(hours: 2, minutes: 3, seconds: 4)), '02:03:04');
      expect(Fmt.countdown(const Duration(days: 3, hours: 5)), '3 يوم 5 ساعة');
    });

    test('وقت قايمة الشاتات: امبارح', () {
      final now = DateTime(2026, 12, 6, 10);
      expect(Fmt.chatListTime(DateTime(2026, 12, 5, 22), now: now), 'امبارح');
    });
  });

  group('downsampleLevels', () {
    test('بيصغر لعدد ثابت وبياخد أعلى قيمة', () {
      final levels = List.generate(400, (i) => i % 10 == 0 ? 1.0 : 0.1);
      final out = downsampleLevels(levels, 40);
      expect(out.length, 40);
      expect(out.every((v) => v == 1.0), isTrue);
    });

    test('لو مفيش عينات بيرجع موجة هادية', () {
      expect(downsampleLevels([], 10), List.filled(10, 0.2));
    });
  });

  group('parseLatLng', () {
    test('إحداثيات مباشرة', () => expect(parseLatLng('30.0444, 31.2357'), (30.0444, 31.2357)));
    test('لينك q=', () => expect(parseLatLng('https://maps.google.com/?q=21.4225,39.8262'), (21.4225, 39.8262)));
    test('لينك @', () {
      expect(parseLatLng('https://www.google.com/maps/place/X/@40.4168,-3.7038,17z'), (40.4168, -3.7038));
    });
    test('قيم برا المدى مرفوضة', () => expect(parseLatLng('120.5, 10.2'), isNull));
    test('كلام عادي', () => expect(parseLatLng('عند البيت'), isNull));
  });

  group('UnlockException', () {
    test('ترجمة أخطاء السيرفر', () {
      expect(UnlockException.fromServer('LOCKED_TIME').message, contains('ميعادها'));
      final e = UnlockException.fromServer('LOCKED_DISTANCE:350');
      expect(e.remainingMeters, 350);
      expect(e.message, contains('350'));
    });
  });

  group('Models', () {
    test('ChatMessage من صف الداتابيز وللصف', () {
      final m = ChatMessage.fromRow({
        'id': 'id1',
        'conversation_id': 'c1',
        'sender_id': 'u1',
        'kind': 'time_capsule',
        'created_at': '2026-12-06T10:00:00Z',
        'keys': {},
        'media_meta': {},
        'lock_info': {'unlock_at': '2027-01-01T00:00:00Z'},
      });
      expect(m.kind, MessageKind.timeCapsule);
      expect(m.kind.isLocked, isTrue);
      expect(m.toRow()['kind'], 'time_capsule');
      expect(m.preview(), contains('كبسولة'));
    });

    test('ChatService.unwrapBroadcast بيوحد شكل الأحداث', () {
      expect(
          ChatService.unwrapBroadcast({
            'event': 'x',
            'payload': {'a': 1}
          }),
          {'a': 1});
      expect(ChatService.unwrapBroadcast({'a': 1}), {'a': 1});
    });
  });
}
