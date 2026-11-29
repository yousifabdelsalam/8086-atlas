import '../../trace/step_trace.dart';
import '../alu.dart';
import '../cpu_core.dart';
import '../instruction.dart';
import '../registers.dart';

/// ADD…CMP, INC, DEC, NEG, MUL, IMUL, DIV, IDIV, BCD adjusts, logic and
/// shifts: everything that goes through the ALU.
mixin ArithmeticOps on CpuCore {
  /// The eight two-operand ALU families (00–3F, 80–83).
  void execBinaryAlu() {
    if (ins.width == 64) return _binary64();
    final dst = ins.operands[0];
    final src = ins.operands[1];
    final w = ins.width;
    final a = read(dst);
    final b = read(src);
    final carry = flag(Flag.cf) ? 1 : 0;
    final mnemonic = ins.mnemonic;
    final AluResult r;
    var carryIn = 0;
    switch (mnemonic) {
      case Mnemonic.add:
        r = Alu.add(a, b, 0, w, flags);
      case Mnemonic.adc:
        carryIn = carry;
        r = Alu.add(a, b, carry, w, flags);
      case Mnemonic.sub || Mnemonic.cmp:
        r = Alu.sub(a, b, 0, w, flags);
      case Mnemonic.sbb:
        carryIn = carry;
        r = Alu.sub(a, b, carry, w, flags);
      case Mnemonic.and:
        r = Alu.logic(a & b, w, flags);
      case Mnemonic.or:
        r = Alu.logic(a | b, w, flags);
      case Mnemonic.xor:
        r = Alu.logic(a ^ b, w, flags);
      default:
        throw StateError('not a binary ALU op: $mnemonic');
    }
    final isLogic = mnemonic == Mnemonic.and || mnemonic == Mnemonic.or || mnemonic == Mnemonic.xor;
    flags = r.flags;
    rec.defineFlags(isLogic ? Flag.arithmetic & ~Flag.af : Flag.arithmetic, undefined: isLogic ? Flag.af : 0);
    rec.alu = AluOp(mnemonic: mnemonic, width: w, a: a, b: b, carryIn: carryIn, result: r.result, carryBits: r.carryBits);
    if (mnemonic != Mnemonic.cmp) write(dst, r.result);
  }

  /// XADD (80486): the destination gets the sum, the source gets the old
  /// destination. Flags as for ADD.
  void execXadd() {
    final dst = ins.operands[0];
    final src = ins.operands[1];
    final w = ins.width;
    if (w == 64) {
      final a = readQ(dst);
      final b = readQ(src);
      final r = Alu.add64(a, b, 0, flags);
      flags = r.flags;
      rec.defineFlags(Flag.arithmetic);
      rec.alu = _op64(Mnemonic.xadd, a, b, r.result);
      writeQ(src, a);
      writeQ(dst, r.result);
      return;
    }
    final a = read(dst);
    final b = read(src);
    final r = Alu.add(a, b, 0, w, flags);
    flags = r.flags;
    rec.defineFlags(Flag.arithmetic);
    rec.alu = AluOp(mnemonic: Mnemonic.xadd, width: w, a: a, b: b, result: r.result, carryBits: r.carryBits);
    write(src, a);
    write(dst, r.result);
  }

  void execTest() {
    final w = ins.width;
    if (w == 64) {
      final a = readQ(ins.operands[0]);
      final b = readQ(ins.operands[1]);
      final r = Alu.logic64(a & b, flags);
      flags = r.flags;
      rec.defineFlags(Flag.arithmetic & ~Flag.af, undefined: Flag.af);
      rec.alu = _op64(Mnemonic.test, a, b, r.result);
      return;
    }
    final a = read(ins.operands[0]);
    final b = read(ins.operands[1]);
    final r = Alu.logic(a & b, w, flags);
    flags = r.flags;
    rec.defineFlags(Flag.arithmetic & ~Flag.af, undefined: Flag.af);
    rec.alu = AluOp(mnemonic: Mnemonic.test, width: w, a: a, b: b, result: r.result);
  }

  void execIncDec() {
    final dst = ins.operands[0];
    final w = dst.width;
    if (w == 64) {
      final a = readQ(dst);
      final before = flags;
      final r = ins.mnemonic == Mnemonic.inc ? Alu.add64(a, BigInt.one, 0, before) : Alu.sub64(a, BigInt.one, 0, before);
      flags = (r.flags & ~Flag.cf) | (before & Flag.cf);
      rec.defineFlags(Flag.arithmetic & ~Flag.cf);
      rec.alu = _op64(ins.mnemonic, a, BigInt.one, r.result);
      writeQ(dst, r.result);
      return;
    }
    final a = read(dst);
    final r = ins.mnemonic == Mnemonic.inc ? Alu.inc(a, w, flags) : Alu.dec(a, w, flags);
    flags = r.flags;
    rec.defineFlags(Flag.arithmetic & ~Flag.cf);
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: a, b: 1, result: r.result, carryBits: r.carryBits);
    write(dst, r.result);
  }

  void execNeg() {
    final dst = ins.operands[0];
    final w = ins.width;
    if (w == 64) {
      final a = readQ(dst);
      final r = Alu.sub64(BigInt.zero, a, 0, flags);
      flags = r.flags;
      rec.defineFlags(Flag.arithmetic);
      rec.alu = _op64(Mnemonic.neg, BigInt.zero, a, r.result);
      writeQ(dst, r.result);
      return;
    }
    final a = read(dst);
    final r = Alu.sub(0, a, 0, w, flags);
    flags = r.flags;
    rec.defineFlags(Flag.arithmetic);
    rec.alu = AluOp(mnemonic: Mnemonic.neg, width: w, a: 0, b: a, result: r.result, carryBits: r.carryBits);
    write(dst, r.result);
  }

  void execNot() {
    final dst = ins.operands[0];
    final w = ins.width;
    if (w == 64) {
      final a = readQ(dst);
      final result = U64.wrap(~a);
      rec.alu = _op64(Mnemonic.not, a, BigInt.zero, result);
      writeQ(dst, result);
      return;
    }
    final a = read(dst);
    final result = ~a & Alu.mask(w);
    rec.alu = AluOp(mnemonic: Mnemonic.not, width: w, a: a, b: 0, result: result);
    write(dst, result);
  }

  // ------------------------------------------------------- multiply/divide

  void execMul() {
    final w = ins.width;
    final b = read(ins.operands[0]);
    final signed = ins.mnemonic == Mnemonic.imul;
    if (w == 64) return _mulQuadword(signed: signed);
    if (w == 32) {
      _mulDoubleword(b, signed: signed);
      return;
    }
    final int product;
    final int a;
    if (w == 8) {
      a = r8(Reg8.al);
      product = signed ? Alu.signExtend(a, 8) * Alu.signExtend(b, 8) : a * b;
      w16(Reg16.ax, product & 0xFFFF);
    } else {
      a = r16(Reg16.ax);
      product = signed ? Alu.signExtend(a, 16) * Alu.signExtend(b, 16) : a * b;
      w16(Reg16.dx, (product >> 16) & 0xFFFF);
      w16(Reg16.ax, product & 0xFFFF);
    }
    final lowMask = Alu.mask(w);
    final overflow = signed ? product != Alu.signExtend(product & lowMask, w) : (product >> w) != 0;
    setFlag(Flag.cf, on: overflow);
    setFlag(Flag.of, on: overflow);
    rec.defineFlags(Flag.cf | Flag.of, undefined: Flag.sf | Flag.zf | Flag.af | Flag.pf);
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: a, b: b, result: product & lowMask, upper: (product >> w) & lowMask);
  }

  void execDiv() {
    final w = ins.width;
    final signed = ins.mnemonic == Mnemonic.idiv;
    if (w == 64) return _divQuadword(signed: signed);
    final divisor = read(ins.operands[0]);
    if (w == 32) {
      _divDoubleword(divisor, signed: signed);
      return;
    }
    final int dividend = w == 8 ? r16(Reg16.ax) : (r16(Reg16.dx) << 16) | r16(Reg16.ax);
    rec.defineFlags(0, undefined: Flag.arithmetic);

    int quotient;
    int remainder;
    if (signed) {
      final sd = w == 8 ? Alu.signExtend(dividend, 16) : (dividend >= 0x80000000 ? dividend - 0x100000000 : dividend);
      final sv = Alu.signExtend(divisor, w);
      if (sv == 0) return _divideError();
      quotient = sd ~/ sv;
      remainder = sd.remainder(sv);
      // The 8086 cannot return the most negative quotient (−128 / −32768).
      final limit = w == 8 ? 127 : 32767;
      final minimum = regs.model == CpuModel.i8086 ? -limit : -limit - 1;
      if (quotient > limit || quotient < minimum) return _divideError();
    } else {
      if (divisor == 0) return _divideError();
      quotient = dividend ~/ divisor;
      remainder = dividend % divisor;
      if (quotient > Alu.mask(w)) return _divideError();
    }
    final m = Alu.mask(w);
    if (w == 8) {
      w16(Reg16.ax, ((remainder & m) << 8) | (quotient & m));
    } else {
      w16(Reg16.ax, quotient & m);
      w16(Reg16.dx, remainder & m);
    }
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: dividend, b: divisor, result: quotient & m, upper: remainder & m);
  }

  void _mulDoubleword(int b, {required bool signed}) {
    final a = r32(Reg16.ax, RegRole.data);
    final product = _wideOperand(a, signed: signed) * _wideOperand(b, signed: signed);
    final low = product.toUnsigned(32).toInt();
    final high = (product >> 32).toUnsigned(32).toInt();
    w32(Reg16.ax, low);
    w32(Reg16.dx, high);
    final overflow = signed ? product != product.toSigned(32) : high != 0;
    setFlag(Flag.cf, on: overflow);
    setFlag(Flag.of, on: overflow);
    rec.defineFlags(Flag.cf | Flag.of, undefined: Flag.sf | Flag.zf | Flag.af | Flag.pf);
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: 32, a: a, b: b, result: low, upper: high);
  }

  void _divDoubleword(int b, {required bool signed}) {
    final low = r32(Reg16.ax, RegRole.data);
    final high = r32(Reg16.dx, RegRole.data);
    final dividend = (_wideOperand(high, signed: signed) << 32) | BigInt.from(low);
    final divisor = _wideOperand(b, signed: signed);
    rec.defineFlags(0, undefined: Flag.arithmetic);
    if (divisor == BigInt.zero) return _divideError();
    final quotient = dividend ~/ divisor;
    if (quotient != (signed ? quotient.toSigned(32) : quotient.toUnsigned(32))) return _divideError();
    final result = quotient.toUnsigned(32).toInt();
    final remainder = dividend.remainder(divisor).toUnsigned(32).toInt();
    w32(Reg16.ax, result);
    w32(Reg16.dx, remainder);
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: 32, a: low, b: b, result: result, upper: remainder, dividendHigh: high);
  }

  // ------------------------------------------------- 64-bit (x86-64 mode)

  AluOp _op64(Mnemonic mnemonic, BigInt a, BigInt b, BigInt result, {BigInt? upper}) => AluOp(
    mnemonic: mnemonic,
    width: 64,
    a: U64.low(a),
    b: U64.low(b),
    result: U64.low(result),
    upper: upper == null ? null : U64.low(upper),
    wideA: U64.wrap(a),
    wideB: U64.wrap(b),
    wideResult: U64.wrap(result),
    wideUpper: upper == null ? null : U64.wrap(upper),
  );

  void _binary64() {
    final dst = ins.operands[0];
    final src = ins.operands[1];
    final a = readQ(dst);
    final b = readQ(src);
    final carry = flag(Flag.cf) ? 1 : 0;
    final mnemonic = ins.mnemonic;
    final ({BigInt result, int flags}) r = switch (mnemonic) {
      Mnemonic.add => Alu.add64(a, b, 0, flags),
      Mnemonic.adc => Alu.add64(a, b, carry, flags),
      Mnemonic.sub || Mnemonic.cmp => Alu.sub64(a, b, 0, flags),
      Mnemonic.sbb => Alu.sub64(a, b, carry, flags),
      Mnemonic.and => Alu.logic64(a & b, flags),
      Mnemonic.or => Alu.logic64(a | b, flags),
      Mnemonic.xor => Alu.logic64(a ^ b, flags),
      _ => throw StateError('not a binary ALU op: $mnemonic'),
    };
    final isLogic = mnemonic == Mnemonic.and || mnemonic == Mnemonic.or || mnemonic == Mnemonic.xor;
    flags = r.flags;
    rec.defineFlags(isLogic ? Flag.arithmetic & ~Flag.af : Flag.arithmetic, undefined: isLogic ? Flag.af : 0);
    final op = _op64(mnemonic, a, b, r.result);
    rec.alu = mnemonic == Mnemonic.adc || mnemonic == Mnemonic.sbb
        ? AluOp(
            mnemonic: mnemonic,
            width: 64,
            a: op.a,
            b: op.b,
            result: op.result,
            carryIn: carry,
            wideA: op.wideA,
            wideB: op.wideB,
            wideResult: op.wideResult,
          )
        : op;
    if (mnemonic != Mnemonic.cmp) writeQ(dst, r.result);
  }

  /// MUL / IMUL r/m64: RDX:RAX = RAX × operand (128-bit product).
  void _mulQuadword({required bool signed}) {
    final b = readQ(ins.operands[0]);
    final a = r64(Reg16.ax);
    final product = signed ? U64.signed(a, 64) * U64.signed(b, 64) : a * b;
    final low = U64.wrap(product);
    final high = U64.wrap(product >> 64);
    w64(Reg16.ax, low);
    w64(Reg16.dx, high);
    final overflow = signed ? product != U64.signed(low, 64) : high != BigInt.zero;
    setFlag(Flag.cf, on: overflow);
    setFlag(Flag.of, on: overflow);
    rec.defineFlags(Flag.cf | Flag.of, undefined: Flag.sf | Flag.zf | Flag.af | Flag.pf);
    rec.alu = _op64(ins.mnemonic, a, b, low, upper: high);
  }

  /// DIV / IDIV r/m64: RDX:RAX ÷ operand → quotient in RAX, remainder in RDX.
  void _divQuadword({required bool signed}) {
    final b = readQ(ins.operands[0]);
    final low = r64(Reg16.ax);
    final high = r64(Reg16.dx);
    rec.defineFlags(0, undefined: Flag.arithmetic);
    final dividend = (high << 64) | low;
    final n = signed ? dividend.toSigned(128) : dividend;
    final d = signed ? U64.signed(b, 64) : b;
    if (d == BigInt.zero) return _divideError();
    final q = n ~/ d;
    final r = n.remainder(d);
    final fits = signed ? q == q.toSigned(64) : q <= U64.mask;
    if (!fits) return _divideError();
    w64(Reg16.ax, U64.wrap(q));
    w64(Reg16.dx, U64.wrap(r));
    rec.alu = AluOp(
      mnemonic: ins.mnemonic,
      width: 64,
      a: U64.low(low),
      b: U64.low(b),
      result: U64.low(U64.wrap(q)),
      upper: U64.low(U64.wrap(r)),
      dividendHigh: U64.low(high),
      wideA: low,
      wideB: b,
      wideResult: U64.wrap(q),
      wideUpper: U64.wrap(r),
      wideDividendHigh: high,
    );
  }

  // Keep all 64 result bits in both the Windows and JavaScript builds.
  static BigInt _wideOperand(int value, {required bool signed}) => signed ? BigInt.from(value).toSigned(32) : BigInt.from(value);

  /// Divide overflow raises INT 0. The 8086 pushes the address of the *next*
  /// instruction (later CPUs push the faulting one).
  void _divideError() {
    rec.notices.add(const EmuNotice(NoticeLevel.warning, 'cpu.divide_error', 'Division by zero or quotient too large: INT 0 raised.'));
    interrupt(0, returnIp: regs.model == CpuModel.i8086 ? ins.nextOffset : ins.offset);
  }

  // ------------------------------------------------------------------- BCD

  void execDaa({required bool subtract}) {
    final oldAl = r8(Reg8.al);
    final oldCf = flag(Flag.cf);
    var al = oldAl;
    var cf = false;
    var af = false;
    if ((al & 0x0F) > 9 || flag(Flag.af)) {
      final raw = subtract ? al - 6 : al + 6;
      cf = oldCf || raw < 0 || raw > 0xFF;
      al = raw & 0xFF;
      af = true;
    }
    if (oldAl > 0x99 || oldCf) {
      al = (subtract ? al - 0x60 : al + 0x60) & 0xFF;
      cf = true;
    } else if (!subtract) {
      cf = false;
    }
    w8(Reg8.al, al);
    _setBcdFlags(al, cf: cf, af: af);
    rec.defineFlags(Flag.arithmetic & ~Flag.of, undefined: Flag.of);
  }

  void execAaa({required bool subtract}) {
    final al = r8(Reg8.al);
    final ah = r8(Reg8.ah);
    if ((al & 0x0F) > 9 || flag(Flag.af)) {
      final newAl = (subtract ? al - 6 : al + 6) & 0x0F;
      final newAh = (subtract ? ah - 1 : ah + 1) & 0xFF;
      w16(Reg16.ax, (newAh << 8) | newAl);
      setFlag(Flag.af, on: true);
      setFlag(Flag.cf, on: true);
    } else {
      w8(Reg8.al, al & 0x0F);
      setFlag(Flag.af, on: false);
      setFlag(Flag.cf, on: false);
    }
    rec.defineFlags(Flag.af | Flag.cf, undefined: Flag.of | Flag.sf | Flag.zf | Flag.pf);
  }

  void execAam() {
    final base = read(ins.operands[0]);
    final al = r8(Reg8.al);
    if (base == 0) return _divideError();
    final result = ((al ~/ base) << 8) | (al % base);
    w16(Reg16.ax, result);
    flags = (flags & ~(Flag.sf | Flag.zf | Flag.pf)) | Alu.szp(result & 0xFF, 8);
    rec.defineFlags(Flag.sf | Flag.zf | Flag.pf, undefined: Flag.of | Flag.af | Flag.cf);
  }

  void execAad() {
    final base = read(ins.operands[0]);
    final al = r8(Reg8.al);
    final ah = r8(Reg8.ah);
    final r = Alu.add(al, (ah * base) & 0xFF, 0, 8, flags);
    w16(Reg16.ax, r.result);
    flags = r.flags;
    rec.defineFlags(Flag.sf | Flag.zf | Flag.pf, undefined: Flag.of | Flag.af | Flag.cf);
  }

  void _setBcdFlags(int al, {required bool cf, required bool af}) {
    var f = flags & ~(Flag.cf | Flag.af | Flag.sf | Flag.zf | Flag.pf);
    f |= Alu.szp(al, 8);
    if (cf) f |= Flag.cf;
    if (af) f |= Flag.af;
    flags = f;
  }

  // ---------------------------------------------------------------- shifts

  static const _shiftOrder = [
    Mnemonic.rol, Mnemonic.ror, Mnemonic.rcl, Mnemonic.rcr, //
    Mnemonic.shl, Mnemonic.shr, Mnemonic.setmo, Mnemonic.sar,
  ];

  void execShift() {
    final dst = ins.operands[0];
    final w = ins.width;
    final countOperand = ins.operands[1];
    final rawCount = countOperand is ImmOperand ? countOperand.value : read(countOperand, RegRole.count);
    final count = regs.model.hasDoubleword ? rawCount & (w == 64 ? 63 : 31) : rawCount;
    final op = _shiftOrder.indexOf(ins.mnemonic);
    if (w == 64) {
      final a = readQ(dst);
      final r = Alu.shift64(op, a, count, flags);
      rec.alu = AluOp(
        mnemonic: ins.mnemonic,
        width: 64,
        a: U64.low(a),
        b: count,
        result: U64.low(r.result),
        wideA: a,
        wideB: BigInt.from(count),
        wideResult: r.result,
      );
      if (count == 0) return;
      flags = r.flags;
      final isRotate = op < 4;
      final defined = isRotate ? Flag.cf | Flag.of : Flag.cf | Flag.of | Flag.sf | Flag.zf | Flag.pf;
      rec.defineFlags(count == 1 ? defined : defined & ~Flag.of, undefined: (count == 1 ? 0 : Flag.of) | (isRotate ? 0 : Flag.af));
      writeQ(dst, r.result);
      return;
    }
    final a = read(dst);
    final r = Alu.shift(op, a, count, w, flags);
    rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: a, b: count, result: r.result);
    if (count == 0) return;
    flags = r.flags;
    final isRotate = op < 4;
    final defined = isRotate ? Flag.cf | Flag.of : Flag.cf | Flag.of | Flag.sf | Flag.zf | Flag.pf;
    rec.defineFlags(count == 1 ? defined : defined & ~Flag.of, undefined: (count == 1 ? 0 : Flag.of) | (isRotate ? 0 : Flag.af));
    write(dst, r.result);
  }
}
