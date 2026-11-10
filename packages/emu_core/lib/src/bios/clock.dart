/// A time of day as DOS and the BIOS report it.
final class EmuTime {
  const EmuTime(this.hour, this.minute, this.second, [this.hundredths = 0]);

  final int hour;
  final int minute;
  final int second;
  final int hundredths;

  /// BIOS timer ticks since midnight (18.2065 Hz, 1573040 per day).
  int get biosTicks {
    final seconds = hour * 3600 + minute * 60 + second + hundredths / 100;
    return (seconds * 1573040 / 86400).floor();
  }
}

/// Source of the time of day. Injected so the core never reads the real clock
/// on its own: the same inputs always give the same state.
abstract interface class EmuClock {
  EmuTime now();
}

/// A clock that always returns the same time. The default for tests and for
/// replay.
final class FixedClock implements EmuClock {
  const FixedClock([this.time = const EmuTime(9, 0, 0)]);
  final EmuTime time;

  @override
  EmuTime now() => time;
}
