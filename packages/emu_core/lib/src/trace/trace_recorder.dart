import '../cpu/instruction.dart';
import '../cpu/registers.dart';
import '../machine/status.dart';
import 'step_trace.dart';

/// Collects what happens *during* one step: the trace parts and the minimal
/// reverse data needed to undo it. One recorder per step.
final class TraceRecorder {
  TraceRecorder();

  final List<RegRead> regReads = [];
  final List<RegWrite> regWrites = [];
  final List<MemAccess> memAccesses = [];
  final List<PortAccess> portAccesses = [];
  final List<StackOp> stackOps = [];
  final List<EmuNotice> notices = [];

  int? effectiveAddress;
  AluOp? alu;
  ControlFlow? flow;
  String? testedCondition;
  ServiceCall? service;
  RepeatInfo? repeat;
  int stackRelease = 0;
  int flagsDefined = 0;
  int flagsUndefined = 0;

  /// New machine status requested by the instruction (HLT, INT 20h…).
  MachineStatus? statusChange;

  /// Undo data: physical address / previous byte pairs, in write order.
  final List<int> memoryUndo = [];

  /// Undo data: port / previous latch pairs, in write order.
  final List<int> portUndo = [];

  /// Keyboard read index before the first key was consumed.
  int? keyboardIndexBefore;

  void readReg(CpuRegister register, RegPart part, RegRole role, int value, {BigInt? wide}) {
    for (final r in regReads) {
      if (r.register == register && r.part == part && r.role == role) return;
    }
    regReads.add(RegRead(register, part, role, value, wide: wide));
  }

  static int _rank(RegPart p) => switch (p) {
    RegPart.low || RegPart.high => 0,
    RegPart.full => 1,
    RegPart.doubleword => 2,
    RegPart.quadword => 3,
  };

  void writeReg(CpuRegister register, RegPart part, int oldValue, int newValue, {BigInt? oldWide, BigInt? newWide}) {
    for (var i = 0; i < regWrites.length; i++) {
      final w = regWrites[i];
      if (w.register == register && (oldWide != null || w.oldWide != null)) {
        // 64-bit mode: keep the first old and the last new whole register.
        final before = w.oldWide ?? oldWide!;
        final after = newWide ?? w.newWide!;
        final p = w.part == part
            ? part
            : (_rank(w.part) == 0 && _rank(part) == 0 ? RegPart.full : (_rank(w.part) >= _rank(part) ? w.part : part));
        int pick(BigInt v) => p == RegPart.doubleword || p == RegPart.quadword ? U64.low(v) : U64.low(v) & 0xFFFF;
        regWrites[i] = RegWrite(register, p, pick(before), pick(after), oldWide: before, newWide: after);
        return;
      }
      if (w.register == register) {
        final wide = part == RegPart.doubleword || w.part == RegPart.doubleword;
        final old = wide && w.part != RegPart.doubleword ? (oldValue & 0xFFFF0000) | w.oldValue : w.oldValue;
        final next = wide && part != RegPart.doubleword ? (w.newValue & 0xFFFF0000) | newValue : newValue;
        regWrites[i] = RegWrite(register, wide ? RegPart.doubleword : (w.part == part ? part : RegPart.full), old, next);
        return;
      }
    }
    regWrites.add(RegWrite(register, part, oldValue, newValue, oldWide: oldWide, newWide: newWide));
  }

  void defineFlags(int defined, {int undefined = 0}) {
    flagsDefined |= defined;
    flagsUndefined |= undefined;
  }

  StepTrace build({
    required int stepIndex,
    required DecodedInstruction decoded,
    required int csAfter,
    required int ipAfter,
    required int flagsBefore,
    required int flagsAfter,
    ScreenDelta? screen,
  }) {
    return StepTrace(
      stepIndex: stepIndex,
      csBefore: decoded.segment,
      ipBefore: decoded.offset,
      csAfter: csAfter,
      ipAfter: ipAfter,
      bytes: decoded.bytes,
      decoded: decoded,
      regReads: List.unmodifiable(regReads),
      regWrites: List.unmodifiable(regWrites),
      memAccesses: List.unmodifiable(memAccesses),
      portAccesses: List.unmodifiable(portAccesses),
      effectiveAddress: effectiveAddress,
      alu: alu,
      flags: FlagsDelta(before: flagsBefore, after: flagsAfter, defined: flagsDefined, undefined: flagsUndefined),
      stack: stackOps.isEmpty && stackRelease == 0 ? null : StackEffect(List.unmodifiable(stackOps), extraRelease: stackRelease),
      flow: flow,
      testedCondition: testedCondition,
      screen: screen,
      service: service,
      repeat: repeat,
      notices: List.unmodifiable(notices),
    );
  }
}
