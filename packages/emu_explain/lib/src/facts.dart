import 'package:emu_core/emu_core.dart';

import 'anchors.dart';
import 'context.dart';
import 'format.dart';

/// Instruction families; each has one insight template and one beat template.
enum Family {
  move,
  moveRead,
  moveWrite,
  alu,
  mulDiv,
  push,
  pop,

  /// PUSHA / PUSHAD and POPA / POPAD: all eight general registers.
  pushAll,
  popAll,
  call,
  ret,
  branch,
  setCondition,
  loop,
  jump,
  string,
  interrupt,
  iret,
  port,
  exchange,
  lea,
  flagOp,
  convert,
  halt,
  other,
}

/// Facts about one trace that both builders need, computed once.
final class Facts {
  Facts(this.trace, this.context);

  final StepTrace trace;
  final ExplainContext context;

  DecodedInstruction get decoded => trace.decoded;
  String get instruction => decoded.text;
  Mnemonic get mnemonic => decoded.mnemonic;
  int get width => decoded.width == 0 ? 16 : decoded.width;
  bool get isMultiply => mnemonic == Mnemonic.mul || mnemonic == Mnemonic.imul;

  /// x86-64 64-bit mode: flat addresses, RIP / RSP, 8-byte stack slots.
  bool get is64 => decoded.mode64;

  /// Where a memory access is, as the program sees it: the physical
  /// address in real mode, the flat 64-bit address in 64-bit mode.
  String placeOf(MemAccess a) => is64 ? '${Fmt.qword(a.offset)}h' : Fmt.phys(a.physical);

  /// A stack pointer value: `FFFEh`, or 16 digits for RSP.
  String sp(int v) => is64 ? '${Fmt.qword(v)}h' : Fmt.w(v);
  bool get usesCarryInput => const {Mnemonic.adc, Mnemonic.sbb, Mnemonic.rcl, Mnemonic.rcr}.contains(mnemonic);

  String dividendHex(AluOp alu) => alu.width >= 32 ? Fmt.pair(alu.vdh, alu.va, alu.width) : Fmt.sized(alu.a, alu.width * 2);

  late final int? line = context.lineFor(trace.csBefore, trace.ipBefore);
  late final String codeAnchor = line == null ? Anchors.codeNext : Anchors.codeLine(line!);

  late final MemAccess? dataRead = trace.operandAccesses.where((a) => a.kind == AccessKind.read).firstOrNull;
  late final MemAccess? dataWrite = trace.operandAccesses.where((a) => a.kind == AccessKind.write).firstOrNull;

  late final List<RegRead> addressRegs = trace.readsWithRole(RegRole.address).toList();

  List<({RegRead read, int scale})> get addressTerms {
    final mem = decoded.memoryOperand;
    if (mem == null || mem.addressWidth != 32) return [for (final read in addressRegs) (read: read, scale: 1)];
    RegRead? readOf(Reg16? register) => addressRegs.where((read) => read.register == register?.register).firstOrNull;
    return [
      if (readOf(mem.base) case final read?) (read: read, scale: 1),
      if (readOf(mem.index) case final read?) (read: read, scale: mem.indexScale),
    ];
  }

  static String addressTermName(RegRead read, int scale) =>
      '${read.register.labelFor(switch (read.part) {
        RegPart.quadword => 64,
        RegPart.doubleword => 32,
        _ => 16,
      })}${scale == 1 ? '' : '*$scale'}';

  /// The value of an address register as it took part (`0010`, `00000010`,
  /// `0000000000000010`).
  static String readText(RegRead r) => switch (r.part) {
    RegPart.quadword => Fmt.qword(r.wide ?? r.value),
    RegPart.doubleword => Fmt.dword(r.value),
    _ => Fmt.seg(r.value),
  };

  late final Family family = _classify();

  Family _classify() {
    switch (mnemonic) {
      case Mnemonic.mov || Mnemonic.movsx || Mnemonic.movzx:
        if (dataRead != null) return Family.moveRead;
        if (dataWrite != null) return Family.moveWrite;
        return Family.move;
      case Mnemonic.xlat:
        return Family.moveRead;
      case Mnemonic.add ||
          Mnemonic.adc ||
          Mnemonic.sub ||
          Mnemonic.sbb ||
          Mnemonic.cmp ||
          Mnemonic.and ||
          Mnemonic.or ||
          Mnemonic.xor ||
          Mnemonic.test ||
          Mnemonic.inc ||
          Mnemonic.dec ||
          Mnemonic.neg ||
          Mnemonic.not ||
          Mnemonic.rol ||
          Mnemonic.ror ||
          Mnemonic.rcl ||
          Mnemonic.rcr ||
          Mnemonic.shl ||
          Mnemonic.shr ||
          Mnemonic.sar ||
          Mnemonic.setmo ||
          Mnemonic.xadd:
        return Family.alu;
      case Mnemonic.mul || Mnemonic.imul || Mnemonic.div || Mnemonic.idiv:
        return trace.flow?.kind == FlowKind.interrupt ? Family.interrupt : Family.mulDiv;
      case Mnemonic.push || Mnemonic.pushf:
        return Family.push;
      case Mnemonic.pop || Mnemonic.popf:
        return Family.pop;
      case Mnemonic.pusha:
        return Family.pushAll;
      case Mnemonic.popa:
        return Family.popAll;
      case Mnemonic.call || Mnemonic.callFar:
        return Family.call;
      case Mnemonic.ret || Mnemonic.retf:
        return Family.ret;
      case Mnemonic.jcc || Mnemonic.jcxz:
        return Family.branch;
      case Mnemonic.setcc:
        return Family.setCondition;
      case Mnemonic.loop || Mnemonic.loope || Mnemonic.loopne:
        return Family.loop;
      case Mnemonic.jmp || Mnemonic.jmpFar:
        return Family.jump;
      case Mnemonic.movs || Mnemonic.cmps || Mnemonic.scas || Mnemonic.lods || Mnemonic.stos:
        return Family.string;
      case Mnemonic.int_ || Mnemonic.into:
        return Family.interrupt;
      case Mnemonic.iret:
        return Family.iret;
      case Mnemonic.in_ || Mnemonic.out:
        return Family.port;
      case Mnemonic.xchg:
        return Family.exchange;
      case Mnemonic.lea || Mnemonic.lds || Mnemonic.les:
        return Family.lea;
      case Mnemonic.clc ||
          Mnemonic.stc ||
          Mnemonic.cmc ||
          Mnemonic.cld ||
          Mnemonic.std ||
          Mnemonic.cli ||
          Mnemonic.sti ||
          Mnemonic.sahf ||
          Mnemonic.lahf:
        return Family.flagOp;
      case Mnemonic.cbw ||
          Mnemonic.cwd ||
          Mnemonic.daa ||
          Mnemonic.das ||
          Mnemonic.aaa ||
          Mnemonic.aas ||
          Mnemonic.aam ||
          Mnemonic.aad ||
          Mnemonic.salc:
        return Family.convert;
      case Mnemonic.hlt:
        return Family.halt;
      default:
        return Family.other;
    }
  }

  // --------------------------------------------------------------- operands

  /// Short spoken name of an operand: `CX`, `memory`, `1234h`, `arr`.
  String nameOf(Operand o) => switch (o) {
    Reg8Operand(:final reg) => reg.label,
    Reg16Operand() => o.toString(),
    SegOperand(:final seg) => seg.label,
    ImmOperand(:final value) => Fmt.sized(o.wide ?? value, o.width == 0 ? 16 : o.width),
    MemOperand() => _memoryName(),
    RelOperand(:final target) => labelAt(trace.csBefore, target) ?? Fmt.w(target),
    FarOperand(:final segment, :final offset) => Fmt.segOff(segment, offset),
  };

  String _memoryName() {
    final a = dataRead ?? dataWrite;
    if (a == null) return 'memory';
    return context.variableAt(a.physical) ?? '[${Fmt.w(a.offset)}]';
  }

  String? labelAt(int cs, int offset) => context.labelFor(cs, offset);

  /// The anchor of an operand (register part, memory byte, code for immediates).
  String anchorOf(Operand o) => switch (o) {
    Reg8Operand(:final reg) => Anchors.reg8(reg),
    Reg16Operand(:final reg) => Anchors.reg(reg.register),
    SegOperand(:final seg) => Anchors.reg(seg.register),
    MemOperand() => Anchors.mem((dataRead ?? dataWrite)?.physical ?? 0),
    _ => codeAnchor,
  };

  /// Value an operand had before the step (a BigInt for 64-bit operands).
  Object? valueBefore(Operand o) {
    switch (o) {
      case Reg8Operand(:final reg):
        final r = _readOf(reg.parent.register);
        return r == null ? null : (reg.isHigh ? r >> 8 : r & 0xFF);
      case Reg16Operand(:final reg, width: 64):
        return _wideOf(reg.register);
      case Reg16Operand(:final reg):
        return _readOf(reg.register);
      case SegOperand(:final seg):
        return _readOf(seg.register);
      case ImmOperand(:final value):
        return o.wide ?? value;
      case MemOperand():
        final a = dataRead ?? dataWrite;
        if (a == null) return null;
        return a.kind == AccessKind.read ? a.v : a.oldV;
      default:
        return null;
    }
  }

  /// The whole 64-bit register before the step (x86-64 mode).
  BigInt? _wideOf(CpuRegister r) {
    for (final read in trace.regReads) {
      if (read.register == r && read.wide != null) return read.wide;
    }
    return trace.writeOf(r)?.oldWide;
  }

  int? _readOf(CpuRegister r) {
    for (final read in trace.regReads) {
      if (read.register == r) return read.value;
    }
    final w = trace.writeOf(r);
    return w?.oldValue;
  }

  /// The main register written (not SP, unless it is the operand).
  RegWrite? get mainWrite {
    for (final w in trace.regWrites) {
      if (w.register != CpuRegister.sp || decoded.operands.any((o) => o is Reg16Operand && o.reg == Reg16.sp)) {
        return w;
      }
    }
    return null;
  }

  /// `value of the written part` for a register write (a BigInt for a
  /// 64-bit register).
  static Object partValue(RegWrite w, {bool old = false}) {
    final v = old ? w.oldValue : w.newValue;
    return switch (w.part) {
      RegPart.quadword => (old ? w.oldWide : w.newWide) ?? v,
      RegPart.doubleword => v,
      RegPart.full => v & 0xFFFF,
      RegPart.low => v & 0xFF,
      RegPart.high => (v >> 8) & 0xFF,
    };
  }

  static String partName(RegWrite w) => switch (w.part) {
    RegPart.full => w.register.labelFor(16),
    RegPart.doubleword => w.register.labelFor(32),
    RegPart.quadword => w.register.labelFor(64),
    RegPart.low => w.register.index < 4 ? '${w.register.label[0]}L' : (w.register.isNew ? '${w.register.label}B' : '${w.register.label}L'),
    RegPart.high => '${w.register.label[0]}H',
  };

  static int partWidth(RegWrite w) => switch (w.part) {
    RegPart.full => 16,
    RegPart.doubleword => 32,
    RegPart.quadword => 64,
    _ => 8,
  };

  /// In 64-bit mode a 32-bit register write also cleared bits 32–63.
  static bool clearedUpper(RegWrite w) =>
      w.part == RegPart.doubleword && w.oldWide != null && U64.high(w.oldWide!) != 0 && U64.high(w.newWide!) == 0;
}
