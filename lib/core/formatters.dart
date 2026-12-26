import 'package:intl/intl.dart';

/// Arabic formatting helpers for times and sizes
class Fmt {
  Fmt._();

  /// Message time, e.g. "10:42 PM" (with the Arabic am/pm marker)
  static String time(DateTime t) => DateFormat('h:mm a', 'ar').format(t.toLocal());

  /// Last-message time in the chat list: today => the time, yesterday => "yesterday", otherwise => the date
  static String chatListTime(DateTime t, {DateTime? now}) {
    final local = t.toLocal();
    final n = (now ?? DateTime.now()).toLocal();
    final today = DateTime(n.year, n.month, n.day);
    final day = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(day).inDays;
    if (diffDays == 0) return time(local);
    if (diffDays == 1) return 'امبارح';
    if (diffDays < 7) return DateFormat('EEEE', 'ar').format(local);
    return DateFormat('d/M/yyyy').format(local);
  }

  /// Human-friendly "last seen"
  static String lastSeen(DateTime? t, {DateTime? now}) {
    if (t == null) return '';
    final diff = (now ?? DateTime.now()).difference(t.toLocal());
    if (diff.inMinutes < 1) return 'آخر ظهور من لحظات';
    if (diff.inMinutes < 60) return 'آخر ظهور من ${diff.inMinutes} دقيقة';
    if (diff.inHours < 24) return 'آخر ظهور النهارده ${time(t)}';
    return 'آخر ظهور ${chatListTime(t, now: now)}';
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
  static String countdown(Duration d) {
    if (d.isNegative) return '00:00:00';
    if (d.inDays > 0) return '${d.inDays} يوم ${d.inHours.remainder(24)} ساعة';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }
}
