import 'package:chat_them/core/formatters.dart';
import 'package:chat_them/core/uuid_v7.dart';
import 'package:chat_them/data/chat_service.dart';
import 'package:chat_them/data/models.dart';
import 'package:chat_them/features/chat/widgets/composer.dart';
import 'package:chat_them/features/exclusive/compose_sheets.dart';
import 'package:chat_them/l10n/strings_ar.dart';
import 'package:chat_them/l10n/strings_en.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  const en = StringsEn();
  const ar = StringsAr();

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  group('UuidV7', () {
    test('valid format, version 7', () {
      final id = UuidV7.generate();
      expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    });

    test('sorted by time even within the same millisecond', () {
      final fixed = DateTime.utc(2026, 12, 6, 12);
      final ids = List.generate(500, (_) => UuidV7.generate(now: fixed));
      final sorted = [...ids]..sort();
      expect(ids, sorted);
      expect(ids.toSet().length, ids.length); // no duplicates
    });

    test('the time can be read back from the id', () {
      final t = DateTime.utc(2030, 1, 1, 10, 30);
      final id = UuidV7.generate(now: t);
      expect(UuidV7.timestampOf(id).millisecondsSinceEpoch, greaterThanOrEqualTo(t.millisecondsSinceEpoch));
    });
  });

  group('Fmt', () {
    test('duration, size and countdown', () {
      expect(Fmt.duration(const Duration(seconds: 75)), '1:15');
      expect(Fmt.bytes(512), '512 B');
      expect(Fmt.bytes(2048), '2.0 KB');
      expect(Fmt.bytes(5 * 1024 * 1024), '5.0 MB');
      expect(Fmt.countdown(const Duration(hours: 2, minutes: 3, seconds: 4), en), '02:03:04');
      expect(Fmt.countdown(const Duration(days: 3, hours: 1), en), '3 days 1 hour');
      expect(Fmt.countdown(const Duration(days: 3, hours: 5), ar), '3 يوم 5 ساعة');
    });

    test('chat list time in both languages', () {
      final now = DateTime(2026, 12, 6, 10);
      expect(Fmt.chatListTime(DateTime(2026, 12, 6, 9, 5), en, now: now), '9:05 AM');
      expect(Fmt.chatListTime(DateTime(2026, 12, 5, 22), en, now: now), 'Yesterday');
      expect(Fmt.chatListTime(DateTime(2026, 12, 5, 22), ar, now: now), 'امبارح');
      expect(Fmt.chatListTime(DateTime(2026, 12, 3, 22), en, now: now), 'Thursday');
      expect(Fmt.chatListTime(DateTime(2026, 11, 3), en, now: now), '3/11/2026');
    });

    test('future dates: tomorrow, this week, and a full date after that', () {
      final now = DateTime(2026, 12, 6, 10);
      expect(Fmt.dayAndTime(DateTime(2026, 12, 7, 9), en, now: now), 'Tomorrow 9:00 AM');
      expect(Fmt.dayAndTime(DateTime(2026, 12, 9, 9), en, now: now), 'Wednesday 9:00 AM');
      expect(Fmt.dayAndTime(DateTime(2027, 12, 6, 9), en, now: now), '6/12/2027 9:00 AM');
    });

    test('last seen: yesterday evening is not "today" even within 24 hours', () {
      final now = DateTime(2026, 12, 6, 10);
      expect(Fmt.lastSeen(DateTime(2026, 12, 6, 9, 59), en, now: now), 'Last seen 1 minute ago');
      expect(Fmt.lastSeen(DateTime(2026, 12, 6, 8), en, now: now), 'Last seen today at 8:00 AM');
      expect(Fmt.lastSeen(DateTime(2026, 12, 5, 22), en, now: now), 'Last seen yesterday at 10:00 PM');
    });
  });

  group('downsampleLevels', () {
    test('reduces to a fixed count and keeps the highest value', () {
      final levels = List.generate(400, (i) => i % 10 == 0 ? 1.0 : 0.1);
      final out = downsampleLevels(levels, 40);
      expect(out.length, 40);
      expect(out.every((v) => v == 1.0), isTrue);
    });

    test('no samples gives a quiet wave', () {
      expect(downsampleLevels([], 10), List.filled(10, 0.2));
    });
  });

  group('parseLatLng', () {
    test('plain coordinates', () => expect(parseLatLng('30.0444, 31.2357'), (30.0444, 31.2357)));
    test('q= link', () => expect(parseLatLng('https://maps.google.com/?q=21.4225,39.8262'), (21.4225, 39.8262)));
    test('@ link', () {
      expect(parseLatLng('https://www.google.com/maps/place/X/@40.4168,-3.7038,17z'), (40.4168, -3.7038));
    });
    test('out-of-range values are rejected', () => expect(parseLatLng('120.5, 10.2'), isNull));
    test('plain text', () => expect(parseLatLng('near home'), isNull));
  });

  group('UnlockException', () {
    test('server errors become clear messages in both languages', () {
      expect(UnlockException.fromServer('LOCKED_TIME').message(en), en.unlockTooEarly);
      expect(UnlockException.fromServer('LOCKED_TIME').message(ar), ar.unlockTooEarly);
      expect(UnlockException.fromServer('anything else').message(en), en.unlockFailed);
      final e = UnlockException.fromServer('LOCKED_DISTANCE:350');
      expect(e.remainingMeters, 350);
      expect(e.message(en), contains('350'));
      expect(e.message(ar), contains('350'));
    });
  });

  group('Models', () {
    test('ChatMessage from a database row and back', () {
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
      expect(m.preview(en), '⏳ Time capsule');
      expect(m.preview(ar), contains('كبسولة'));
    });

    test('ChatService.unwrapBroadcast gives every event the same shape', () {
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
