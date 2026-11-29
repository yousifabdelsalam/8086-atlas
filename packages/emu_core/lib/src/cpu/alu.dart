import 'registers.dart';

/// Result of one ALU computation.
final class AluResult {
  const AluResult(this.result, this.flags, {this.carryBits = 0});

  final int result;

  /// The complete FLAGS value after the operation.
  final int flags;

  /// Carry (or borrow) into each bit, bit `width` = carry out.
  final int carryBits;
}

/// Pure 8086 arithmetic. Every function takes the incoming FLAGS so that
/// flags the operation does not touch are preserved exactly.
abstract final class Alu {
  static int mask(int width) => switch (width) {
    8 => 0xFF,
    32 => 0xFFFFFFFF,
    _ => 0xFFFF,
  };
  static int signBit(int width) => switch (width) {
    8 => 0x80,
    32 => 0x80000000,
    _ => 0x8000,
  };

  static bool parityEven(int value) {
    var v = value & 0xFF;
    v ^= v >> 4;
    v ^= v >> 2;
    v ^= v >> 1;
    return (v & 1) == 0;
  }

  /// SF, ZF and PF for [result].
  static int szp(int result, int width) {
    final r = result & mask(width);
    var f = 0;
    if (r == 0) f |= Flag.zf;
    if ((r & signBit(width)) != 0) f |= Flag.sf;
    if (parityEven(r)) f |= Flag.pf;
    return f;
  }

  static int _set(int flags, int clearMask, int setBits) => (flags & ~clearMask) | setBits;

  /// ADD / ADC.
  static AluResult add(int a, int b, int carryIn, int width, int flags) {
    final m = mask(width);
    final raw = (a & m) + (b & m) + carryIn;
    final r = raw & m;
    var f = szp(r, width);
    if (raw > m) f |= Flag.cf;
    if (((a ^ b ^ r) & 0x10) != 0) f |= Flag.af;
    if (((a ^ r) & (b ^ r) & signBit(width)) != 0) f |= Flag.of;
    return AluResult(
      r,
      _set(flags, Flag.arithmetic, f),
      carryBits: width == 32 ? ((a ^ b ^ raw) & m) + (raw > m ? 0x100000000 : 0) : (a ^ b ^ raw) & ((m << 1) | 1),
    );
  }

  /// SUB / SBB / CMP / NEG (as 0 − b).
  static AluResult sub(int a, int b, int borrowIn, int width, int flags) {
    final m = mask(width);
    final raw = (a & m) - (b & m) - borrowIn;
    final r = raw & m;
    var f = szp(r, width);
    if (raw < 0) f |= Flag.cf;
    if (((a ^ b ^ r) & 0x10) != 0) f |= Flag.af;
    if (((a ^ b) & (a ^ r) & signBit(width)) != 0) f |= Flag.of;
    return AluResult(
      r,
      _set(flags, Flag.arithmetic, f),
      carryBits: width == 32 ? ((a ^ b ^ raw) & m) + (raw < 0 ? 0x100000000 : 0) : (a ^ b ^ raw) & ((m << 1) | 1),
    );
  }

  /// INC: like ADD 1 but CF is preserved.
  static AluResult inc(int a, int width, int flags) {
    final r = add(a, 1, 0, width, flags);
    return AluResult(r.result, (r.flags & ~Flag.cf) | (flags & Flag.cf), carryBits: r.carryBits);
  }

  /// DEC: like SUB 1 but CF is preserved.
  static AluResult dec(int a, int width, int flags) {
    final r = sub(a, 1, 0, width, flags);
    return AluResult(r.result, (r.flags & ~Flag.cf) | (flags & Flag.cf), carryBits: r.carryBits);
  }

  /// AND / OR / XOR / TEST: CF = OF = 0, AF = 0 (undefined on the 8086).
  static AluResult logic(int result, int width, int flags) {
    final r = result & mask(width);
    return AluResult(r, _set(flags, Flag.arithmetic, szp(r, width)));
  }

  /// One shift or rotate by [count] (the 8086 does not mask the count).
  ///
  /// [op] is the `reg` field of the D0–D3 ModRM: 0 ROL, 1 ROR, 2 RCL, 3 RCR,
  /// 4 SHL, 5 SHR, 6 SETMO, 7 SAR. A count of 0 changes nothing.
  static AluResult shift(int op, int value, int count, int width, int flags) {
    if (count == 0) return AluResult(value & mask(width), flags);
    final m = mask(width);
    final sign = signBit(width);
    var r = value & m;
    var cf = (flags & Flag.cf) != 0;
    var of = (flags & Flag.of) != 0;
    for (var i = 0; i < count; i++) {
      switch (op) {
        case 0: // ROL
          cf = (r & sign) != 0;
          r = ((r << 1) | (cf ? 1 : 0)) & m;
          of = ((r & sign) != 0) != cf;
        case 1: // ROR
          cf = (r & 1) != 0;
          r = (r >> 1) | (cf ? sign : 0);
          of = ((r & sign) != 0) != ((r & (sign >> 1)) != 0);
        case 2: // RCL
          final out = (r & sign) != 0;
          r = ((r << 1) | (cf ? 1 : 0)) & m;
          cf = out;
          of = ((r & sign) != 0) != cf;
        case 3: // RCR
          of = ((r & sign) != 0) != cf;
          final out = (r & 1) != 0;
          r = (r >> 1) | (cf ? sign : 0);
          cf = out;
        case 4: // SHL / SAL
          cf = (r & sign) != 0;
          r = (r << 1) & m;
          of = ((r & sign) != 0) != cf;
        case 5: // SHR
          of = (r & sign) != 0;
          cf = (r & 1) != 0;
          r >>= 1;
        case 6: // SETMO (undocumented): result all ones
          r = m;
          cf = false;
          of = false;
        default: // SAR
          cf = (r & 1) != 0;
          r = (r >> 1) | (r & sign);
          of = false;
      }
    }
    var f = flags & ~(Flag.cf | Flag.of);
    if (cf) f |= Flag.cf;
    if (of) f |= Flag.of;
    if (op >= 4) {
      // Shifts also set SF, ZF, PF. AF is undefined; we clear it.
      f = _set(f, Flag.sf | Flag.zf | Flag.pf | Flag.af, szp(r, width));
    }
    return AluResult(r, f);
  }

  // ------------------------------------------------- 64-bit (x86-64 mode)
  //
  // Exact on every platform: JavaScript numbers cannot hold 64-bit values,
  // so these work on BigInt.

  static final BigInt _sign64 = BigInt.one << 63;
  static final BigInt _x10 = BigInt.from(0x10);

  static int szp64(BigInt result) {
    final r = U64.wrap(result);
    var f = 0;
    if (r == BigInt.zero) f |= Flag.zf;
    if ((r & _sign64) != BigInt.zero) f |= Flag.sf;
    if (parityEven(U64.low(r) & 0xFF)) f |= Flag.pf;
    return f;
  }

  static ({BigInt result, int flags}) add64(BigInt a, BigInt b, int carryIn, int flags) {
    final raw = a + b + BigInt.from(carryIn);
    final r = U64.wrap(raw);
    var f = szp64(r);
    if (raw > U64.mask) f |= Flag.cf;
    if (((a ^ b ^ r) & _x10) != BigInt.zero) f |= Flag.af;
    if (((a ^ r) & (b ^ r) & _sign64) != BigInt.zero) f |= Flag.of;
    return (result: r, flags: _set(flags, Flag.arithmetic, f));
  }

  static ({BigInt result, int flags}) sub64(BigInt a, BigInt b, int borrowIn, int flags) {
    final raw = a - b - BigInt.from(borrowIn);
    final r = U64.wrap(raw);
    var f = szp64(r);
    if (raw < BigInt.zero) f |= Flag.cf;
    if (((a ^ b ^ r) & _x10) != BigInt.zero) f |= Flag.af;
    if (((a ^ b) & (a ^ r) & _sign64) != BigInt.zero) f |= Flag.of;
    return (result: r, flags: _set(flags, Flag.arithmetic, f));
  }

  static ({BigInt result, int flags}) logic64(BigInt result, int flags) {
    final r = U64.wrap(result);
    return (result: r, flags: _set(flags, Flag.arithmetic, szp64(r)));
  }

  /// Shift / rotate of a 64-bit value; [count] is already masked to 0–63.
  static ({BigInt result, int flags}) shift64(int op, BigInt value, int count, int flags) {
    var r = U64.wrap(value);
    if (count == 0) return (result: r, flags: flags);
    var cf = (flags & Flag.cf) != 0;
    var of = (flags & Flag.of) != 0;
    bool top(BigInt v) => (v & _sign64) != BigInt.zero;
    bool low(BigInt v) => (v & BigInt.one) != BigInt.zero;
    for (var i = 0; i < count; i++) {
      switch (op) {
        case 0: // ROL
          cf = top(r);
          r = U64.wrap((r << 1) | (cf ? BigInt.one : BigInt.zero));
          of = top(r) != cf;
        case 1: // ROR
          cf = low(r);
          r = (r >> 1) | (cf ? _sign64 : BigInt.zero);
          of = top(r) != ((r & (_sign64 >> 1)) != BigInt.zero);
        case 2: // RCL
          final out = top(r);
          r = U64.wrap((r << 1) | (cf ? BigInt.one : BigInt.zero));
          cf = out;
          of = top(r) != cf;
        case 3: // RCR
          of = top(r) != cf;
          final out = low(r);
          r = (r >> 1) | (cf ? _sign64 : BigInt.zero);
          cf = out;
        case 4: // SHL / SAL
          cf = top(r);
          r = U64.wrap(r << 1);
          of = top(r) != cf;
        case 5: // SHR
          of = top(r);
          cf = low(r);
          r = r >> 1;
        default: // SAR
          cf = low(r);
          r = (r >> 1) | (r & _sign64);
          of = false;
      }
    }
    var f = flags & ~(Flag.cf | Flag.of);
    if (cf) f |= Flag.cf;
    if (of) f |= Flag.of;
    if (op >= 4) f = _set(f, Flag.sf | Flag.zf | Flag.pf | Flag.af, szp64(r));
    return (result: r, flags: f);
  }

  static int signExtend(int value, int width) {
    final sign = signBit(width);
    final m = mask(width);
    final v = value & m;
    return (v & sign) != 0 ? v - (m + 1) : v;
  }
}
