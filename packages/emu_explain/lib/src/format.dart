/// Number formatting used in every explanation, so the UI and the text agree.
abstract final class Fmt {
  /// `0122h`
  static String w(int v) => '${(v & 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0')}h';

  /// `FFh`
  static String b(int v) => '${(v & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0')}h';

  /// `07122h`
  static String phys(int v) => '${(v & 0xFFFFF).toRadixString(16).toUpperCase().padLeft(5, '0')}h';

  /// `FF` (no suffix, for byte chips)
  static String byte(int v) => (v & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');

  /// `FF 00`
  static String bytes(List<int> v) => v.map(byte).join(' ');

  /// Value of the right width: `FFh` or `00FFh`.
  static String sized(int v, int width) => switch (width) { 8 => b(v), 32 => '${dword(v)}h', _ => w(v) };

  static String dword(int v) => (v & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0');

  static String pair(int high, int low, int width) =>
      '${sized(high, width).replaceAll('h', '')}${sized(low, width)}';

  /// `0700`
  static String seg(int v) => (v & 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');

  /// `0700:0122`
  static String segOff(int s, int o) => '${seg(s)}:${seg(o)}';

  static int signed(int v, int width) {
    final m = width == 8 ? 0xFF : (width == 32 ? 0xFFFFFFFF : 0xFFFF);
    final x = v & m;
    return x > (m >> 1) ? x - m - 1 : x;
  }

  static int ones(int v) {
    var n = 0;
    for (var x = v & 0xFF; x != 0; x >>= 1) {
      n += x & 1;
    }
    return n;
  }
}
