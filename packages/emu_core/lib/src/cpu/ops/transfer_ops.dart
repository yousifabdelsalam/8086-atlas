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
    final value = read(source);
    write(ins.operands[0], ins.mnemonic == Mnemonic.movsx ? Alu.signExtend(value, source.width) : value);
  }

  void execXchg() {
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
    push(read(op), StackReason.data, size: ins.width == 32 ? 4 : 2);
  }

  void execPop() => write(ins.operands[0], pop(StackReason.data, size: ins.width == 32 ? 4 : 2));

  void execPushf() => push(flags, StackReason.flags);

  void execPopf() {
    flags = pop(StackReason.flags);
    rec.defineFlags(Flag.writable);
  }

  void execLahf() => w8(Reg8.ah, flags & 0xFF);

  void execSahf() {
    final ah = r8(Reg8.ah);
    flags = (flags & 0xFF00) | (ah & 0xD5) | 0x02;
    rec.defineFlags(Flag.sf | Flag.zf | Flag.af | Flag.pf | Flag.cf);
  }

  void execCbw() =>
      w16(Reg16.ax, Alu.signExtend(r8(Reg8.al), 8) & 0xFFFF);

  void execCwd() =>
      w16(Reg16.dx, (r16(Reg16.ax) & 0x8000) != 0 ? 0xFFFF : 0);

  void execXlat() {
    final bx = r16(Reg16.bx, RegRole.address);
    final al = r8(Reg8.al, RegRole.address);
    final via = ins.segmentOverride ?? SegReg.ds;
    final segment = sreg(via);
    final offset = (bx + al) & 0xFFFF;
    rec.effectiveAddress = offset;
    w8(Reg8.al, rm8(segment, offset, via: via, purpose: AccessPurpose.table));
  }

  void execSalc() => w8(Reg8.al, flag(Flag.cf) ? 0xFF : 0x00);

  int _portNumber(Operand op) => op is ImmOperand
      ? op.value
      : r16(Reg16.dx, RegRole.address);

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
      return w == 8
          ? rm8(seg, si, via: srcVia, purpose: AccessPurpose.string)
          : rm16(seg, si, via: srcVia, purpose: AccessPurpose.string);
    }

    int readDestination() {
      final di = r16(Reg16.di, RegRole.address);
      final es = sreg(SegReg.es);
      return w == 8
          ? rm8(es, di, via: SegReg.es, purpose: AccessPurpose.string)
          : rm16(es, di, via: SegReg.es, purpose: AccessPurpose.string);
    }

    void writeDestination(int value) {
      final di = r16(Reg16.di, RegRole.address);
      final es = sreg(SegReg.es);
      if (w == 8) {
        wm8(es, di, value, via: SegReg.es, purpose: AccessPurpose.string);
      } else {
        wm16(es, di, value, via: SegReg.es, purpose: AccessPurpose.string);
      }
    }

    void advance(Reg16 r) => w16(r, regs.get16(r) + delta);

    void compare(int a, int b) {
      final r = Alu.sub(a, b, 0, w, flags);
      flags = r.flags;
      rec.defineFlags(Flag.arithmetic);
      rec.alu = AluOp(
        mnemonic: ins.mnemonic,
        width: w,
        a: a,
        b: b,
        result: r.result,
        carryBits: r.carryBits,
      );
    }

    final acc = w == 8 ? const Reg8Operand(Reg8.al) : const Reg16Operand(Reg16.ax);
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
      final conditional =
          ins.mnemonic == Mnemonic.cmps || ins.mnemonic == Mnemonic.scas;
      final zf = flag(Flag.zf);
      final finished = newCx == 0 ||
          (conditional && rep == RepPrefix.repe && !zf) ||
          (conditional && rep == RepPrefix.repne && zf);
      if (!finished) nextIp = ins.offset;
      rec.repeat = RepeatInfo(
        prefix: rep,
        cxBefore: cx,
        cxAfter: newCx,
        finished: finished,
      );
    }
  }

  void _undefinedForm(String message) {
    rec.notices.add(EmuNotice(
      NoticeLevel.warning,
      'cpu.undefined_form',
      '$message; the 8086 behaviour is undefined, so nothing was changed.',
    ));
  }
}
