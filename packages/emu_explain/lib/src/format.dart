import 'package:emu_core/emu_core.dart';

/// Number formatting used in every explanation, so the UI and the text agree.
///
/// Values are `int`s, or [BigInt]s for 64-bit operands (x86-64 mode), which
/// stay exact in the browser build too.
abstract final class Fmt {
  static int _i(Object v) => v is BigInt ? U64.low(v) : v as int;

  /// `0122h`
  static String w(Object v) => '${(_i(v) & 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0')}h';

  /// `FFh`
  static String b(Object v) => '${(_i(v) & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0')}h';

  /// `07122h`
  static String phys(int v) => '${(v & 0xFFFFF).toRadixString(16).toUpperCase().padLeft(5, '0')}h';

  /// `FF` (no suffix, for byte chips)
  static String byte(Object v) => (_i(v) & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0');

  /// `FF 00`
  static String bytes(List<int> v) => v.map(byte).join(' ');

  /// Value of the right width: `FFh`, `00FFh`, `000000FFh` or 16 digits.
  static String sized(Object v, int width) => switch (width) {
    8 => b(v),
    32 => '${dword(v)}h',
    64 => '${qword(v)}h',
    _ => w(v),
  };

  static String dword(Object v) => (_i(v) & 0xFFFFFFFF).toRadixString(16).toUpperCase().padLeft(8, '0');

  /// `FFFFFFFFFFFFFFFF` (16 digits).
  static String qword(Object v) => U64.hex(v is BigInt ? v : BigInt.from(v as int));

  static String pair(Object high, Object low, int width) => '${sized(high, width).replaceAll('h', '')}${sized(low, width)}';

  /// `0700`
  static String seg(int v) => (v & 0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');

  /// `0700:0122`
  static String segOff(int s, int o) => '${seg(s)}:${seg(o)}';

  static int signed(int v, int width) {
    final m = width == 8 ? 0xFF : (width == 32 ? 0xFFFFFFFF : 0xFFFF);
    final x = v & m;
    return x > (m >> 1) ? x - m - 1 : x;
  }

  /// Signed decimal of any width (a [BigInt] for 64 bits).
  static Object signedAny(Object v, int width) =>
      width == 64 ? U64.signed(v is BigInt ? v : BigInt.from(v as int), 64) : signed(_i(v), width);

  /// Unsigned decimal of any width.
  static Object unsigned(Object v, int width) => width == 64
      ? (v is BigInt ? U64.wrap(v) : BigInt.from(v as int).toUnsigned(64))
      : _i(v) & (width == 32 ? 0xFFFFFFFF : (1 << width) - 1);

  /// Binary digits of the low [width] bits.
  static String bits(Object v, int width) =>
      (v is BigInt ? v.toUnsigned(width) : BigInt.from(v as int).toUnsigned(width)).toRadixString(2).padLeft(width, '0');

  static int ones(int v) {
    var n = 0;
    for (var x = v & 0xFF; x != 0; x >>= 1) {
      n += x & 1;
    }
    return n;
  }
}

/// The exact value of a traced ALU operation (BigInt in 64-bit mode).
extension AluValues on AluOp {
  Object get va => wideA ?? a;
  Object get vb => wideB ?? b;
  Object get vr => wideResult ?? result;
  Object get vu => wideUpper ?? upper ?? 0;
  Object get vdh => wideDividendHigh ?? dividendHigh ?? 0;
}

/// The exact value of a push / pop (8-byte pushes are BigInts).
extension StackValues on StackOp {
  Object get v => wideValue ?? value;
}

/// The exact value of a memory access (8-byte accesses are BigInts).
extension MemValues on MemAccess {
  static BigInt _le(List<int> b) {
    var v = BigInt.zero;
    for (var i = b.length - 1; i >= 0; i--) {
      v = (v << 8) | BigInt.from(b[i]);
    }
    return v;
  }

  Object get v => size == 8 ? _le(bytes) : value;
  Object? get oldV => oldBytes.isEmpty ? null : (size == 8 ? _le(oldBytes) : oldValue);
}
