import '../../trace/step_trace.dart';
import '../alu.dart';
import '../cpu_core.dart';
import '../instruction.dart';
import '../registers.dart';

/// MOV, XCHG, LEA, LDS/LES, PUSH/POP, PUSHF/POPF, LAHF/SAHF, CBW/CWD, XLAT,
/// IN/OUT, SALC and the string instructions.
mixin TransferOps on CpuCore {
  void execMov() {
    final source = ins.operands[1];
    if (ins.width == 64 || ins.operands[0].width == 64) {
      final dst = ins.operands[0];
      if (ins.mnemonic == Mnemonic.mov) return writeQ(dst, readQ(source));
      final value = read(source);
      writeQ(dst, ins.mnemonic == Mnemonic.movsx ? U64.extend(value, source.width) : BigInt.from(value));
      return;
    }
    final value = read(source);
    write(ins.operands[0], ins.mnemonic == Mnemonic.movsx ? Alu.signExtend(value, source.width) : value);
  }

  void execXchg() {
    if (ins.width == 64) {
      final a = readQ(ins.operands[0]);
      final b = readQ(ins.operands[1]);
      writeQ(ins.operands[0], b);
      writeQ(ins.operands[1], a);
      return;
    }
    final a = read(ins.operands[0]);
    final b = read(ins.operands[1]);
    write(ins.operands[0], b);
    write(ins.operands[1], a);
  }

  void execLea() {
    final src = ins.operands[1];
    if (src is! MemOperand) {
      _undefinedForm('LEA needs a memory operand');
      return;
    }
    // LEA computes the offset only: no segment, no memory access.
    if (is64) {
      final address = ea64(src);
      final dst = ins.operands[0];
      if (dst.width == 64) return writeQ(dst, address);
      write(dst, U64.low(address));
      return;
    }
    write(ins.operands[0], effectiveOffset(src));
  }

  void execLoadFarPointer() {
    final src = ins.operands[1];
    if (src is! MemOperand) {
      _undefinedForm('${ins.mnemonic.text} needs a memory operand');
      return;
    }
    final a = ea(src);
    final offset = rm16(a.segment, a.offset, via: a.via);
    final segment = rm16(a.segment, a.offset + 2, via: a.via);
    write(ins.operands[0], offset);
    wsreg(ins.mnemonic == Mnemonic.lds ? SegReg.ds : SegReg.es, segment);
  }

  void execPush() {
    final op = ins.operands[0];
    if (regs.model == CpuModel.i8086 && op is Reg16Operand && op.reg == Reg16.sp) {
      // The 8086 pushes SP *after* it was decremented.
      push((r16(Reg16.sp) - 2) & 0xFFFF, StackReason.data);
      return;
    }
    if (is64) return pushQ(readQ(op), StackReason.data, size: ins.width ~/ 8);
    push(read(op), StackReason.data, size: ins.width == 32 ? 4 : 2);
  }

  void execPop() {
    if (is64) {
      final value = popQ(StackReason.data, size: ins.width ~/ 8);
      return ins.width == 64 ? writeQ(ins.operands[0], value) : write(ins.operands[0], U64.low(value));
    }
    write(ins.operands[0], pop(StackReason.data, size: ins.width == 32 ? 4 : 2));
  }

  /// PUSHA / PUSHAD (80186 / 80386): AX, CX, DX, BX, the SP from before
  /// the instruction, BP, SI, DI.
  void execPusha() {
    final size = ins.width == 32 ? 4 : 2;
    final wide = size == 4;
    final spBefore = wide ? regs.get32(Reg16.sp) : regs.get16(Reg16.sp);
    for (final r in const [Reg16.ax, Reg16.cx, Reg16.dx, Reg16.bx, Reg16.sp, Reg16.bp, Reg16.si, Reg16.di]) {
      final value = r == Reg16.sp ? spBefore : (wide ? r32(r, RegRole.data) : r16(r));
      push(value, StackReason.data, size: size);
    }
  }

  /// POPA / POPAD: the reverse order; the saved SP is skipped.
  void execPopa() {
    final size = ins.width == 32 ? 4 : 2;
    for (final r in const [Reg16.di, Reg16.si, Reg16.bp, Reg16.sp, Reg16.bx, Reg16.dx, Reg16.cx, Reg16.ax]) {
      final value = pop(StackReason.data, size: size);
      if (r == Reg16.sp) continue;
      if (size == 4) {
        w32(r, value);
      } else {
        w16(r, value);
      }
    }
  }

  void execPushf() => push(flags, StackReason.flags, size: ins.width ~/ 8);

  void execPopf() {
    flags = pop(StackReason.flags, size: ins.width ~/ 8) & 0xFFFF;
    rec.defineFlags(Flag.writable);
  }

  void execLahf() => w8(Reg8.ah, flags & 0xFF);

  void execSahf() {
    final ah = r8(Reg8.ah);
    flags = (flags & 0xFF00) | (ah & 0xD5) | 0x02;
    rec.defineFlags(Flag.sf | Flag.zf | Flag.af | Flag.pf | Flag.cf);
  }

  /// CBW (AL → AX), with width 16 CWDE (AX → EAX), with width 32 CDQE
  /// (EAX → RAX).
  void execCbw() => ins.width == 32
      ? w64(Reg16.ax, U64.extend(r32(Reg16.ax, RegRole.data), 32))
      : ins.width == 16
      ? w32(Reg16.ax, Alu.signExtend(r16(Reg16.ax), 16) & 0xFFFFFFFF)
      : w16(Reg16.ax, Alu.signExtend(r8(Reg8.al), 8) & 0xFFFF);

  /// CWD (AX → DX:AX), with width 32 CDQ (EAX → EDX:EAX), with width 64
  /// CQO (RAX → RDX:RAX).
  void execCwd() => ins.width == 64
      ? w64(Reg16.dx, (r64(Reg16.ax) >> 63) == BigInt.one ? U64.mask : BigInt.zero)
      : ins.width == 32
      ? w32(Reg16.dx, (r32(Reg16.ax, RegRole.data) & 0x80000000) != 0 ? 0xFFFFFFFF : 0)
      : w16(Reg16.dx, (r16(Reg16.ax) & 0x8000) != 0 ? 0xFFFF : 0);

  void execXlat() {
    if (is64) {
      final address = U64.wrap(r64(Reg16.bx, RegRole.address) + BigInt.from(r8(Reg8.al, RegRole.address)));
      if (address >= BigInt.from(0x10000)) throw SegmentLimitSignal(U64.low(address), SegReg.ds, flat: true);
      rec.effectiveAddress = address.toInt();
      w8(Reg8.al, rm8(regs.seg(SegReg.ds), address.toInt(), via: SegReg.ds, purpose: AccessPurpose.table));
      return;
    }
    final bx = r16(Reg16.bx, RegRole.address);
    final al = r8(Reg8.al, RegRole.address);
    final via = ins.segmentOverride ?? SegReg.ds;
    final segment = sreg(via);
    final offset = (bx + al) & 0xFFFF;
    rec.effectiveAddress = offset;
    w8(Reg8.al, rm8(segment, offset, via: via, purpose: AccessPurpose.table));
  }

  void execSalc() => w8(Reg8.al, flag(Flag.cf) ? 0xFF : 0x00);

  int _portNumber(Operand op) => op is ImmOperand ? op.value : r16(Reg16.dx, RegRole.address);

  void execIn() {
    final port = _portNumber(ins.operands[1]);
    write(ins.operands[0], portIn(port, ins.width));
  }

  void execOut() {
    final port = _portNumber(ins.operands[0]);
    portOut(port, read(ins.operands[1]), ins.width);
  }

  // ---------------------------------------------------------------- strings

  /// One iteration of a string instruction. With a REP prefix, IP stays on
  /// the instruction until the repeat ends, so every iteration is its own
  /// step (as on real hardware, where interrupts can arrive between them).
  void execString() {
    if (is64) return _string64();
    final w = ins.width;
    final size = w ~/ 8;
    final delta = flag(Flag.df) ? -size : size;
    final rep = ins.rep;
    var cx = 0;
    if (rep != null) {
      cx = r16(Reg16.cx, RegRole.count);
      if (cx == 0) {
        rec.repeat = RepeatInfo(prefix: rep, cxBefore: 0, cxAfter: 0, finished: true);
        return;
      }
    }
    final srcVia = ins.segmentOverride ?? SegReg.ds;

    int readSource() {
      final si = r16(Reg16.si, RegRole.address);
      final seg = sreg(srcVia);
      return switch (w) {
        8 => rm8(seg, si, via: srcVia, purpose: AccessPurpose.string),
        32 => rm32(seg, si, via: srcVia, purpose: AccessPurpose.string),
        _ => rm16(seg, si, via: srcVia, purpose: AccessPurpose.string),
      };
    }

    int readDestination() {
      final di = r16(Reg16.di, RegRole.address);
      final es = sreg(SegReg.es);
      return switch (w) {
        8 => rm8(es, di, via: SegReg.es, purpose: AccessPurpose.string),
        32 => rm32(es, di, via: SegReg.es, purpose: AccessPurpose.string),
        _ => rm16(es, di, via: SegReg.es, purpose: AccessPurpose.string),
      };
    }

    void writeDestination(int value) {
      final di = r16(Reg16.di, RegRole.address);
      final es = sreg(SegReg.es);
      switch (w) {
        case 8:
          wm8(es, di, value, via: SegReg.es, purpose: AccessPurpose.string);
        case 32:
          wm32(es, di, value, via: SegReg.es, purpose: AccessPurpose.string);
        default:
          wm16(es, di, value, via: SegReg.es, purpose: AccessPurpose.string);
      }
    }

    void advance(Reg16 r) => w16(r, regs.get16(r) + delta);

    void compare(int a, int b) {
      final r = Alu.sub(a, b, 0, w, flags);
      flags = r.flags;
      rec.defineFlags(Flag.arithmetic);
      rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: a, b: b, result: r.result, carryBits: r.carryBits);
    }

    final Operand acc = switch (w) {
      8 => const Reg8Operand(Reg8.al),
      32 => const Reg16Operand(Reg16.ax, width: 32),
      _ => const Reg16Operand(Reg16.ax),
    };
    switch (ins.mnemonic) {
      case Mnemonic.movs:
        writeDestination(readSource());
        advance(Reg16.si);
        advance(Reg16.di);
      case Mnemonic.cmps:
        compare(readSource(), readDestination());
        advance(Reg16.si);
        advance(Reg16.di);
      case Mnemonic.scas:
        compare(read(acc), readDestination());
        advance(Reg16.di);
      case Mnemonic.lods:
        write(acc, readSource());
        advance(Reg16.si);
      case Mnemonic.stos:
        writeDestination(read(acc));
        advance(Reg16.di);
      default:
        throw StateError('not a string op: ${ins.mnemonic}');
    }

    if (rep != null) {
      final newCx = (cx - 1) & 0xFFFF;
      w16(Reg16.cx, newCx);
      final conditional = ins.mnemonic == Mnemonic.cmps || ins.mnemonic == Mnemonic.scas;
      final zf = flag(Flag.zf);
      final finished = newCx == 0 || (conditional && rep == RepPrefix.repe && !zf) || (conditional && rep == RepPrefix.repne && zf);
      if (!finished) nextIp = ins.offset;
      rec.repeat = RepeatInfo(prefix: rep, cxBefore: cx, cxAfter: newCx, finished: finished);
    }
  }

  /// String instructions in 64-bit mode: RSI, RDI and RCX are 64-bit and
  /// the addresses are flat; elements are 1, 2, 4 or 8 bytes.
  void _string64() {
    final w = ins.width;
    final size = w ~/ 8;
    final step = BigInt.from(flag(Flag.df) ? -size : size);
    final rep = ins.rep;
    var rcx = BigInt.zero;
    if (rep != null) {
      rcx = r64(Reg16.cx, RegRole.count);
      if (rcx == BigInt.zero) {
        rec.repeat = RepeatInfo(prefix: rep, cxBefore: 0, cxAfter: 0, finished: true);
        return;
      }
    }
    EffectiveAddress at(Reg16 pointer, SegReg via) {
      final address = r64(pointer, RegRole.address);
      if (address + BigInt.from(size) > BigInt.from(0x10000)) throw SegmentLimitSignal(U64.low(address), via, flat: true);
      return (segment: regs.seg(via), offset: address.toInt(), via: via);
    }

    BigInt load(EffectiveAddress a) => switch (w) {
      8 => BigInt.from(rm8(a.segment, a.offset, via: a.via, purpose: AccessPurpose.string)),
      16 => BigInt.from(rm16(a.segment, a.offset, via: a.via, purpose: AccessPurpose.string)),
      32 => BigInt.from(rm32(a.segment, a.offset, via: a.via, purpose: AccessPurpose.string)),
      _ => mem64(a, purpose: AccessPurpose.string),
    };
    void store(EffectiveAddress a, BigInt v) => switch (w) {
      8 => wm8(a.segment, a.offset, U64.low(v), via: a.via, purpose: AccessPurpose.string),
      16 => wm16(a.segment, a.offset, U64.low(v), via: a.via, purpose: AccessPurpose.string),
      32 => wm32(a.segment, a.offset, U64.low(v), via: a.via, purpose: AccessPurpose.string),
      _ => mem64(a, write: v, purpose: AccessPurpose.string),
    };
    void advance(Reg16 r) => w64(r, regs.get64(r) + step);
    final Operand acc = w == 8 ? const Reg8Operand(Reg8.al) : Reg16Operand(Reg16.ax, width: w);
    BigInt accumulator() => readQ(acc);
    void compare(BigInt a, BigInt b) {
      if (w == 64) {
        final r = Alu.sub64(a, b, 0, flags);
        flags = r.flags;
        rec.alu = AluOp(
          mnemonic: ins.mnemonic,
          width: 64,
          a: U64.low(a),
          b: U64.low(b),
          result: U64.low(r.result),
          wideA: a,
          wideB: b,
          wideResult: r.result,
        );
      } else {
        final r = Alu.sub(U64.low(a), U64.low(b), 0, w, flags);
        flags = r.flags;
        rec.alu = AluOp(mnemonic: ins.mnemonic, width: w, a: U64.low(a), b: U64.low(b), result: r.result, carryBits: r.carryBits);
      }
      rec.defineFlags(Flag.arithmetic);
    }

    switch (ins.mnemonic) {
      case Mnemonic.movs:
        store(at(Reg16.di, SegReg.es), load(at(Reg16.si, SegReg.ds)));
        advance(Reg16.si);
        advance(Reg16.di);
      case Mnemonic.cmps:
        compare(load(at(Reg16.si, SegReg.ds)), load(at(Reg16.di, SegReg.es)));
        advance(Reg16.si);
        advance(Reg16.di);
      case Mnemonic.scas:
        compare(accumulator(), load(at(Reg16.di, SegReg.es)));
        advance(Reg16.di);
      case Mnemonic.lods:
        writeQ(acc, load(at(Reg16.si, SegReg.ds)));
        advance(Reg16.si);
      case Mnemonic.stos:
        store(at(Reg16.di, SegReg.es), accumulator());
        advance(Reg16.di);
      default:
        throw StateError('not a string op: ${ins.mnemonic}');
    }
    if (rep != null) {
      final next = U64.wrap(rcx - BigInt.one);
      w64(Reg16.cx, next);
      final conditional = ins.mnemonic == Mnemonic.cmps || ins.mnemonic == Mnemonic.scas;
      final zf = flag(Flag.zf);
      final finished =
          next == BigInt.zero || (conditional && rep == RepPrefix.repe && !zf) || (conditional && rep == RepPrefix.repne && zf);
      if (!finished) nextIp = ins.offset;
      rec.repeat = RepeatInfo(prefix: rep, cxBefore: U64.low(rcx), cxAfter: U64.low(next), finished: finished);
    }
  }

  void _undefinedForm(String message) {
    rec.notices.add(
      EmuNotice(NoticeLevel.warning, 'cpu.undefined_form', '$message; the 8086 behaviour is undefined, so nothing was changed.'),
    );
  }
}
