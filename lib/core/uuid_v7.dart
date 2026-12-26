import 'dart:math';

/// UUIDv7 generator — a unique id that starts with the time in milliseconds.
///
/// Why v7 rather than the random v4?
///  - Because the id itself sorts by time, so messages are ordered correctly even before the server replies.
///  - Database indexes are also faster because new ids are always appended at the end.
///
/// Layout (128 bits):
///   48 bits time | 4 bits version (7) | 12 bits random | 2 bits variant | 62 bits random
class UuidV7 {
  UuidV7._();

  static final Random _random = Random.secure();

  // Keeps ids ordered when more than one is created in the same millisecond
  static int _lastMs = 0;
  static int _counter = 0;

  static String generate({DateTime? now}) {
    var ms = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;

    if (ms <= _lastMs) {
      // Same millisecond (or the clock went backwards): increment a 12-bit counter instead of using random bits
      ms = _lastMs;
      _counter++;
      // 0xFFF = 4095 = the largest 12-bit number. Past it, we move on to the next millisecond
      if (_counter > 0xFFF) {
        ms = ++_lastMs;
        _counter = 0;
      }
    } else {
      _lastMs = ms;
      // Start the counter from a small random number (below 2048) to leave room to increment
      _counter = _random.nextInt(0x800);
    }

    final bytes = List<int>.filled(16, 0);

    // First 6 bytes = the time (48 bits), filled from the last byte to the first.
    // Dividing by 256 instead of shifting: on the web, >> only works on 32 bits and would cut the time
    var rest = ms;
    for (var i = 5; i >= 0; i--) {
      bytes[i] = rest % 256;
      rest ~/= 256;
    }

    // Byte 6: first 4 bits = version 7 (0x70), other 4 bits = the high part of the counter
    bytes[6] = 0x70 | ((_counter >> 8) & 0x0F);
    // Byte 7: the rest of the counter (low 8 bits)
    bytes[7] = _counter & 0xFF;

    // Byte 8: first two bits = variant (10), the rest is random
    // & 0x3F clears the first two bits, and | 0x80 sets them to 10
    bytes[8] = (_random.nextInt(256) & 0x3F) | 0x80;
    for (var i = 9; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    // The familiar format: 8-4-4-4-12
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Extract the time from a UUIDv7 (first 12 hex characters = 48 bits)
  static DateTime timestampOf(String uuid) {
    final hex = uuid.replaceAll('-', '').substring(0, 12);
    return DateTime.fromMillisecondsSinceEpoch(int.parse(hex, radix: 16), isUtc: true);
  }
}
