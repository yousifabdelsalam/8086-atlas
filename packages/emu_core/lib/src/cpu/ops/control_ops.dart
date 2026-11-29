import '../../machine/status.dart';
import '../../trace/step_trace.dart';
import '../cpu_core.dart';
import '../instruction.dart';
import '../registers.dart';

/// Jumps, calls, returns, loops, interrupts, HLT and flag-control
/// instructions.
mixin ControlOps on CpuCore {
  void _flow(FlowKind kind, {required bool taken, int? segment, required int target, String? condition, bool far = false}) {
    rec.flow = ControlFlow(
      kind: kind,
      taken: taken,
      targetSegment: segment ?? regs.seg(SegReg.cs),
      targetOffset: target & 0xFFFF,
      fallThrough: ins.nextOffset,
      conditionText: condition,
      far: far,
    );
  }

  void execJmp() {
    final target = read(ins.operands[0]);
    nextIp = target;
    _flow(FlowKind.jump, taken: true, target: target);
  }

  void execCall() {
    final target = read(ins.operands[0]);
    push(ins.nextOffset, StackReason.returnAddress, size: is64 ? 8 : 2);
    nextIp = target;
    _flow(FlowKind.call, taken: true, target: target);
  }

  ({int segment, int offset})? _farTarget() {
    final op = ins.operands[0];
    if (op is FarOperand) return (segment: op.segment, offset: op.offset);
    if (op is MemOperand) {
      final a = ea(op);
      final offset = rm16(a.segment, a.offset, via: a.via);
      final segment = rm16(a.segment, a.offset + 2, via: a.via);
      return (segment: segment, offset: offset);
    }
    rec.notices.add(
      const EmuNotice(
        NoticeLevel.warning,
        'cpu.undefined_form',
        'A far jump/call through a register is undefined on the 8086; '
            'nothing was changed.',
      ),
    );
    return null;
  }

  void execJmpFar() {
    final t = _farTarget();
    if (t == null) return;
    wsreg(SegReg.cs, t.segment);
    nextIp = t.offset;
    _flow(FlowKind.jump, taken: true, segment: t.segment, target: t.offset, far: true);
  }

  void execCallFar() {
    final t = _farTarget();
    if (t == null) return;
    push(sreg(SegReg.cs, RegRole.stack), StackReason.returnSegment);
    push(ins.nextOffset, StackReason.returnAddress);
    wsreg(SegReg.cs, t.segment);
    nextIp = t.offset;
    _flow(FlowKind.call, taken: true, segment: t.segment, target: t.offset, far: true);
  }

  void _release() {
    if (ins.operands.isEmpty) return;
    final bytes = (ins.operands[0] as ImmOperand).value;
    if (is64) {
      w64(Reg16.sp, regs.get64(Reg16.sp) + BigInt.from(bytes));
    } else {
      w16(Reg16.sp, regs.get16(Reg16.sp) + bytes);
    }
    rec.stackRelease = bytes;
  }

  void execRet() {
    final ip = pop(StackReason.returnAddress, size: is64 ? 8 : 2);
    _release();
    nextIp = ip;
    _flow(FlowKind.ret, taken: true, target: ip);
  }

  void execRetf() {
    final ip = pop(StackReason.returnAddress);
    final cs = pop(StackReason.returnSegment);
    _release();
    wsreg(SegReg.cs, cs);
    nextIp = ip;
    _flow(FlowKind.ret, taken: true, segment: cs, target: ip, far: true);
  }

  void execIret() {
    final ip = pop(StackReason.interruptReturnAddress);
    final cs = pop(StackReason.interruptReturnSegment);
    flags = pop(StackReason.flags);
    rec.defineFlags(Flag.writable);
    wsreg(SegReg.cs, cs);
    nextIp = ip;
    _flow(FlowKind.iret, taken: true, segment: cs, target: ip, far: true);
  }

  void execInt() {
    final vector = (ins.operands[0] as ImmOperand).value;
    interrupt(vector, returnIp: ins.nextOffset);
  }

  void execInto() {
    if (flag(Flag.of)) {
      interrupt(4, returnIp: ins.nextOffset);
    } else {
      _flow(FlowKind.interrupt, taken: false, target: ins.nextOffset, condition: 'OF = 0');
    }
  }

  void execJcc() {
    final (taken, text) = _condition(ins.condition!);
    final target = (ins.operands[0] as RelOperand).target;
    if (taken) nextIp = target;
    _flow(FlowKind.branch, taken: taken, target: target, condition: text);
  }

  void execSetcc() {
    final (met, text) = _condition(ins.condition!);
    rec.testedCondition = text;
    write(ins.operands.single, met ? 1 : 0);
  }

  void execLoop() {
    final target = (ins.operands[0] as RelOperand).target;
    if (ins.width == 64) return _loop64(target);
    final wide = ins.width == 32;
    final counter = wide ? 'ECX' : 'CX';
    final cx = wide ? r32(Reg16.cx, RegRole.count) : r16(Reg16.cx, RegRole.count);
    if (ins.mnemonic == Mnemonic.jcxz) {
      final taken = cx == 0;
      if (taken) nextIp = target;
      _flow(
        FlowKind.branch,
        taken: taken,
        target: target,
        condition: '$counter = ${hexText(cx, pad: wide ? 8 : 4)}',
      );
      return;
    }
    final newCx = (cx - 1) & (wide ? 0xFFFFFFFF : 0xFFFF);
    if (wide) {
      w32(Reg16.cx, newCx);
    } else {
      w16(Reg16.cx, newCx);
    }
    final zf = flag(Flag.zf);
    final taken = switch (ins.mnemonic) {
      Mnemonic.loope => newCx != 0 && zf,
      Mnemonic.loopne => newCx != 0 && !zf,
      _ => newCx != 0,
    };
    if (taken) nextIp = target;
    final zfText = ins.mnemonic == Mnemonic.loop ? '' : ', ZF = ${zf ? 1 : 0}';
    _flow(
      FlowKind.loop,
      taken: taken,
      target: target,
      condition: '$counter = ${hexText(newCx, pad: wide ? 8 : 4)}$zfText',
    );
  }

  /// LOOP / LOOPE / LOOPNE / JRCXZ with the 64-bit RCX.
  void _loop64(int target) {
    final rcx = r64(Reg16.cx, RegRole.count);
    if (ins.mnemonic == Mnemonic.jcxz) {
      final taken = rcx == BigInt.zero;
      if (taken) nextIp = target;
      _flow(FlowKind.branch, taken: taken, target: target, condition: 'RCX = ${U64.hex(rcx)}h');
      return;
    }
    final next = U64.wrap(rcx - BigInt.one);
    w64(Reg16.cx, next);
    final zf = flag(Flag.zf);
    final nonZero = next != BigInt.zero;
    final taken = switch (ins.mnemonic) {
      Mnemonic.loope => nonZero && zf,
      Mnemonic.loopne => nonZero && !zf,
      _ => nonZero,
    };
    if (taken) nextIp = target;
    final zfText = ins.mnemonic == Mnemonic.loop ? '' : ', ZF = ${zf ? 1 : 0}';
    _flow(FlowKind.loop, taken: taken, target: target, condition: 'RCX = ${U64.hex(next)}h$zfText');
  }

  (bool, String) _condition(int cc) {
    int bit(int mask) => flag(mask) ? 1 : 0;
    final (bool value, String text) = switch (cc >> 1) {
      0 => (flag(Flag.of), 'OF = ${bit(Flag.of)}'),
      1 => (flag(Flag.cf), 'CF = ${bit(Flag.cf)}'),
      2 => (flag(Flag.zf), 'ZF = ${bit(Flag.zf)}'),
      3 => (flag(Flag.cf) || flag(Flag.zf), 'CF = ${bit(Flag.cf)}, ZF = ${bit(Flag.zf)}'),
      4 => (flag(Flag.sf), 'SF = ${bit(Flag.sf)}'),
      5 => (flag(Flag.pf), 'PF = ${bit(Flag.pf)}'),
      6 => (flag(Flag.sf) != flag(Flag.of), 'SF = ${bit(Flag.sf)}, OF = ${bit(Flag.of)}'),
      _ => (flag(Flag.zf) || flag(Flag.sf) != flag(Flag.of), 'ZF = ${bit(Flag.zf)}, SF = ${bit(Flag.sf)}, OF = ${bit(Flag.of)}'),
    };
    return ((cc & 1) == 1 ? !value : value, text);
  }

  void execHlt() {
    rec.statusChange = MachineStatus.halted;
    rec.flow = ControlFlow(
      kind: FlowKind.halt,
      taken: true,
      targetSegment: regs.seg(SegReg.cs),
      targetOffset: ins.nextOffset,
      fallThrough: ins.nextOffset,
    );
  }

  void execFlagOp() {
    switch (ins.mnemonic) {
      case Mnemonic.clc:
        setFlag(Flag.cf, on: false);
        rec.defineFlags(Flag.cf);
      case Mnemonic.stc:
        setFlag(Flag.cf, on: true);
        rec.defineFlags(Flag.cf);
      case Mnemonic.cmc:
        setFlag(Flag.cf, on: !flag(Flag.cf));
        rec.defineFlags(Flag.cf);
      case Mnemonic.cld:
        setFlag(Flag.df, on: false);
        rec.defineFlags(Flag.df);
      case Mnemonic.std:
        setFlag(Flag.df, on: true);
        rec.defineFlags(Flag.df);
      case Mnemonic.cli:
        setFlag(Flag.ifl, on: false);
        rec.defineFlags(Flag.ifl);
      case Mnemonic.sti:
        setFlag(Flag.ifl, on: true);
        rec.defineFlags(Flag.ifl);
      default:
        throw StateError('not a flag op: ${ins.mnemonic}');
    }
  }
}
