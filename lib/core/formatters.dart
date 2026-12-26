import 'package:intl/intl.dart';

import '../l10n/app_strings.dart';

/// Formatting helpers for times and sizes, in the app's current language
class Fmt {
  Fmt._();

  /// Message time, e.g. "10:42 PM" (or with the Arabic am/pm marker)
  static String time(DateTime t, AppStrings s) => DateFormat('h:mm a', s.localeName).format(t.toLocal());

  /// Calendar days from today: 0 = today, -1 = yesterday, 1 = tomorrow
  static int _daysFromToday(DateTime t, DateTime? now) {
    final local = t.toLocal();
    final n = (now ?? DateTime.now()).toLocal();
    // UTC dates, so a day with a clock change (23 or 25 hours) still counts as exactly one day
    return DateTime.utc(local.year, local.month, local.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
  }

  /// Day name: "Today", "Yesterday", "Friday" within a week, otherwise the date
  /// [withYear] always shows the full date instead of the weekday (used between messages in a chat)
  static String day(DateTime t, AppStrings s, {DateTime? now, bool withYear = false}) {
    final days = _daysFromToday(t, now);
    if (days == 0) return s.today;
    if (days == -1) return s.yesterday;
    if (days == 1) return s.tomorrow;
    if (withYear) return DateFormat('d MMMM yyyy', s.localeName).format(t.toLocal());
    if (days.abs() < 7) return DateFormat('EEEE', s.localeName).format(t.toLocal());
    return DateFormat('d/M/yyyy').format(t.toLocal());
  }

  /// "Tomorrow 9:00 AM" — for reminders and time capsules
  static String dayAndTime(DateTime t, AppStrings s, {DateTime? now}) => '${day(t, s, now: now)} ${time(t, s)}';

  /// Last-message time in the chat list: today => the time, otherwise => the day
  static String chatListTime(DateTime t, AppStrings s, {DateTime? now}) =>
      _daysFromToday(t, now) == 0 ? time(t, s) : day(t, s, now: now);

  /// Human-friendly "last seen"
  static String lastSeen(DateTime? t, AppStrings s, {DateTime? now}) {
    if (t == null) return '';
    final diff = (now ?? DateTime.now()).difference(t.toLocal());
    if (diff.inMinutes < 1) return s.lastSeenJustNow;
    if (diff.inMinutes < 60) return s.lastSeenMinutes(diff.inMinutes);
    final days = _daysFromToday(t, now);
    if (days == 0) return s.lastSeenToday(time(t, s));
    if (days == -1) return s.lastSeenYesterday(time(t, s));
    return s.lastSeenOn(day(t, s, now: now));
  }

  /// Voice note duration: 75 seconds => "1:15"
  static String duration(Duration d) {
    final m = d.inMinutes;
    // remainder(60) = the seconds left after the whole minutes
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// File size: bytes => KB / MB (divided by 1024 because 1 KB = 1024 bytes)
  static String bytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Time capsule countdown: "3 days 4 hours" or "12:05:09"
  static String countdown(Duration d, AppStrings s) {
    if (d.isNegative) return '00:00:00';
    if (d.inDays > 0) return s.daysAndHours(d.inDays, d.inHours.remainder(24));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }
}
