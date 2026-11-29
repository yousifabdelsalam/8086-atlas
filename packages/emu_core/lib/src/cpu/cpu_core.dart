import '../bios/clock.dart';
import '../bios/keyboard.dart';
import '../bios/services.dart';
import '../io/io.dart';
import '../machine/status.dart';
import '../memory/memory.dart';
import '../trace/step_trace.dart';
import '../trace/trace_recorder.dart';
import 'instruction.dart';
import 'registers.dart';

/// Raised inside a step when a native service must wait for a key. The
/// machine catches it, rolls the partial step back, and reports the wait.
final class StepBlockedSignal implements Exception {
  const StepBlockedSignal(this.call);
  final ServiceCall call;
}

final class SegmentLimitSignal implements Exception {
  const SegmentLimitSignal(this.offset, this.segment, {this.flat = false});
  final int offset;
  final SegReg segment;

  /// 64-bit mode: the flat address is outside the 64 KB program space.
  final bool flat;
}

/// Reads one byte from an I/O port. Injected by the machine so that replayed
/// steps see exactly the values recorded the first time.
typedef PortReader = int Function(int port);

/// Resolved memory operand address.
typedef EffectiveAddress = ({int segment, int offset, SegReg via});

/// Shared plumbing for the executor: every register, memory, stack and port
/// access goes through these helpers so it is recorded in the trace and can be
/// undone. Instruction families are mixins on this class.
abstract class CpuCore implements ServiceHost {
  CpuCore({
    required this.regs,
    required this.memory,
    required this.ports,
    required this.services,
    required this.keyboard,
    required this.clock,
    required this.portReader,
  });

  final CpuRegisters regs;
  final Memory memory;
  final PortBus ports;
  final InterruptServices services;
  @override
  final KeyboardQueue keyboard;
  @override
  final EmuClock clock;
  final PortReader portReader;

  late TraceRecorder rec;
  late DecodedInstruction ins;

  /// IP after the step; instructions overwrite it for jumps.
  int nextIp = 0;

  MemOperand? _cachedOperand;
  EffectiveAddress? _cachedAddress;
  bool _inService = false;
  int _returnFlagsSet = 0;
  int _returnFlagsClear = 0;

  void begin(DecodedInstruction instruction, TraceRecorder recorder) {
    ins = instruction;
    rec = recorder;
    nextIp = instruction.nextOffset;
    _cachedOperand = null;
    _cachedAddress = null;
  }

  // ------------------------------------------------------------- registers

  bool get is64 => regs.model.is64;

  /// The whole register in 64-bit mode (for the trace), else null.
  BigInt? _wide(Reg16 r) => is64 ? regs.get64(r) : null;

  int r16(Reg16 r, [RegRole role = RegRole.data]) {
    final v = regs.get16(r);
    rec.readReg(r.register, RegPart.full, role, v, wide: _wide(r));
    return v;
  }

  void w16(Reg16 r, int value) {
    final old = regs.get16(r);
    final oldWide = _wide(r);
    regs.set16(r, value);
    rec.writeReg(r.register, RegPart.full, old, regs.get16(r), oldWide: oldWide, newWide: _wide(r));
  }

  int r32(Reg16 r, RegRole role) {
    final value = regs.get32(r);
    rec.readReg(r.register, RegPart.doubleword, role, value, wide: _wide(r));
    return value;
  }

  /// In 64-bit mode this also clears bits 32–63 (zero extension).
  void w32(Reg16 r, int value) {
    final old = regs.get32(r);
    final oldWide = _wide(r);
    regs.set32(r, value);
    rec.writeReg(r.register, RegPart.doubleword, old, regs.get32(r), oldWide: oldWide, newWide: _wide(r));
  }

  BigInt r64(Reg16 r, [RegRole role = RegRole.data]) {
    final v = regs.get64(r);
    rec.readReg(r.register, RegPart.quadword, role, regs.get32(r), wide: v);
    return v;
  }

  void w64(Reg16 r, BigInt value) {
    final old = regs.get64(r);
    regs.set64(r, U64.wrap(value));
    rec.writeReg(r.register, RegPart.quadword, U64.low(old), regs.get32(r), oldWide: old, newWide: regs.get64(r));
  }

  int r8(Reg8 r, [RegRole role = RegRole.data]) {
    rec.readReg(r.parent.register, r.part, role, regs.get16(r.parent), wide: _wide(r.parent));
    return regs.get8(r);
  }

  void w8(Reg8 r, int value) {
    final old = regs.get16(r.parent);
    final oldWide = _wide(r.parent);
    regs.set8(r, value);
    rec.writeReg(r.parent.register, r.part, old, regs.get16(r.parent), oldWide: oldWide, newWide: _wide(r.parent));
  }

  int sreg(SegReg s, [RegRole role = RegRole.segment]) {
    final v = regs.seg(s);
    rec.readReg(s.register, RegPart.full, role, v);
    return v;
  }

  void wsreg(SegReg s, int value) {
    final old = regs.seg(s);
    regs.setSeg(s, value);
    rec.writeReg(s.register, RegPart.full, old, regs.seg(s));
  }

  int get flags => regs.flags;
  set flags(int value) => regs.flags = value;

  bool flag(int mask) => regs.flag(mask);

  void setFlag(int mask, {required bool on}) => regs.setFlag(mask, on);

  // ---------------------------------------------------------------- memory

  AccessPurpose get _defaultPurpose => _inService ? AccessPurpose.service : AccessPurpose.data;

  int rm8(int segment, int offset, {SegReg? via, AccessPurpose? purpose}) {
    final phys = physicalAddress(segment, offset);
    final v = memory.read8(phys);
    rec.memAccesses.add(
      MemAccess(
        kind: AccessKind.read,
        purpose: purpose ?? _defaultPurpose,
        segment: segment & 0xFFFF,
        segmentRegister: via,
        offset: offset & 0xFFFF,
        physical: phys,
        size: 1,
        bytes: [v],
      ),
    );
    return v;
  }

  int rm16(int segment, int offset, {SegReg? via, AccessPurpose? purpose}) {
    final lo = memory.read8(physicalAddress(segment, offset));
    final hi = memory.read8(physicalAddress(segment, offset + 1));
    rec.memAccesses.add(
      MemAccess(
        kind: AccessKind.read,
        purpose: purpose ?? _defaultPurpose,
        segment: segment & 0xFFFF,
        segmentRegister: via,
        offset: offset & 0xFFFF,
        physical: physicalAddress(segment, offset),
        size: 2,
        bytes: [lo, hi],
      ),
    );
    return lo | (hi << 8);
  }

  void _poke(int phys, int value) {
    rec.memoryUndo
      ..add(phys)
      ..add(memory.read8(phys));
    memory.write8(phys, value);
  }

  void wm8(int segment, int offset, int value, {SegReg? via, AccessPurpose? purpose}) {
    final phys = physicalAddress(segment, offset);
    final old = memory.read8(phys);
    _poke(phys, value & 0xFF);
    rec.memAccesses.add(
      MemAccess(
        kind: AccessKind.write,
        purpose: purpose ?? _defaultPurpose,
        segment: segment & 0xFFFF,
        segmentRegister: via,
        offset: offset & 0xFFFF,
        physical: phys,
        size: 1,
        bytes: [value & 0xFF],
        oldBytes: [old],
      ),
    );
  }

  void wm16(int segment, int offset, int value, {SegReg? via, AccessPurpose? purpose}) {
    final p0 = physicalAddress(segment, offset);
    final p1 = physicalAddress(segment, offset + 1);
    final old = [memory.read8(p0), memory.read8(p1)];
    _poke(p0, value & 0xFF);
    _poke(p1, (value >> 8) & 0xFF);
    rec.memAccesses.add(
      MemAccess(
        kind: AccessKind.write,
        purpose: purpose ?? _defaultPurpose,
        segment: segment & 0xFFFF,
        segmentRegister: via,
        offset: offset & 0xFFFF,
        physical: p0,
        size: 2,
        bytes: [value & 0xFF, (value >> 8) & 0xFF],
        oldBytes: old,
      ),
    );
  }

  /// Doubleword read / write at `segment:offset` (MOVSD, PUSHAD…).
  int rm32(int segment, int offset, {SegReg? via, AccessPurpose? purpose}) =>
      _mem32((segment: segment & 0xFFFF, offset: offset & 0xFFFF, via: via ?? SegReg.ds), purpose: purpose);

  void wm32(int segment, int offset, int value, {SegReg? via, AccessPurpose? purpose}) =>
      _mem32((segment: segment & 0xFFFF, offset: offset & 0xFFFF, via: via ?? SegReg.ds), write: value, purpose: purpose);

  /// Quadword read / write (64-bit mode), exact as a [BigInt].
  BigInt mem64(EffectiveAddress address, {BigInt? write, AccessPurpose? purpose}) {
    final positions = [for (var i = 0; i < 8; i++) physicalAddress(address.segment, address.offset + i)];
    final old = positions.map(memory.read8).toList();
    final w = write == null ? null : U64.wrap(write);
    final bytes = w == null ? old : [for (var i = 0; i < 8; i++) ((w >> (8 * i)) & BigInt.from(0xFF)).toInt()];
    if (w != null) {
      for (var i = 0; i < 8; i++) {
        _poke(positions[i], bytes[i]);
      }
    }
    rec.memAccesses.add(
      MemAccess(
        kind: w == null ? AccessKind.read : AccessKind.write,
        purpose: purpose ?? _defaultPurpose,
        segment: address.segment,
        segmentRegister: address.via,
        offset: address.offset,
        physical: positions.first,
        size: 8,
        bytes: bytes,
        oldBytes: w == null ? const [] : old,
      ),
    );
    return U64.of(
      bytes[4] | (bytes[5] << 8) | (bytes[6] << 16) | (bytes[7] << 24),
      bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24),
    );
  }

  // -------------------------------------------------------------- operands

  int _mem32(EffectiveAddress address, {int? write, AccessPurpose? purpose}) {
    final positions = [for (var i = 0; i < 4; i++) physicalAddress(address.segment, address.offset + i)];
    final old = positions.map(memory.read8).toList();
    final bytes = write == null ? old : [for (var i = 0; i < 4; i++) (write >>> (8 * i)) & 0xFF];
    if (write != null) {
      for (var i = 0; i < 4; i++) {
        _poke(positions[i], bytes[i]);
      }
    }
    rec.memAccesses.add(
      MemAccess(
        kind: write == null ? AccessKind.read : AccessKind.write,
        purpose: purpose ?? _defaultPurpose,
        segment: address.segment,
        segmentRegister: address.via,
        offset: address.offset,
        physical: positions.first,
        size: 4,
        bytes: bytes,
        oldBytes: write == null ? const [] : old,
      ),
    );
    return bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24);
  }

  /// Computes `segment:offset` of a memory operand once per step, recording
  /// the base/index registers as address-role reads.
  EffectiveAddress ea(MemOperand m) {
    if (identical(m, _cachedOperand)) return _cachedAddress!;
    if (is64) {
      final address = ea64(m);
      final size = m.width ~/ 8;
      if (address + BigInt.from(size) > BigInt.from(0x10000)) {
        throw SegmentLimitSignal(U64.low(address), m.segment, flat: true);
      }
      // Flat 64-bit address: the segment value only places the program
      // space in emulated memory (bases are 0 to the program).
      final result = (segment: regs.seg(m.segment), offset: address.toInt(), via: m.segment);
      _cachedOperand = m;
      _cachedAddress = result;
      return result;
    }
    final offset = effectiveOffset(m);
    if (regs.model == CpuModel.i80386 && offset + m.width ~/ 8 > 0x10000) {
      throw SegmentLimitSignal(offset, m.segment);
    }
    final segment = sreg(m.segment);
    final result = (segment: segment, offset: offset, via: m.segment);
    _cachedOperand = m;
    _cachedAddress = result;
    return result;
  }

  /// The 64-bit effective address (64-bit mode): base + index × scale +
  /// displacement, or the RIP-relative target, wrapped to the address size.
  BigInt ea64(MemOperand m) {
    BigInt part(Reg16 r) => m.addressWidth == 64 ? r64(r, RegRole.address) : BigInt.from(r32(r, RegRole.address));
    var address = BigInt.from(m.displacement);
    if (!m.ripRelative) {
      if (m.base != null) address += part(m.base!);
      if (m.index != null) address += part(m.index!) * BigInt.from(m.indexScale);
    }
    address = m.addressWidth == 64 ? U64.wrap(address) : address.toUnsigned(32);
    rec.effectiveAddress ??= U64.low(address);
    return address;
  }

  int effectiveOffset(MemOperand m) {
    if (is64) return U64.low(ea64(m)) & 0xFFFF;
    final wide = m.addressWidth == 32;
    int readAddress(Reg16 r) => wide ? r32(r, RegRole.address) : r16(r, RegRole.address);
    var offset = m.displacement;
    if (m.base != null) offset += readAddress(m.base!);
    if (m.index != null) offset += readAddress(m.index!) * m.indexScale;
    offset &= wide ? 0xFFFFFFFF : 0xFFFF;
    rec.effectiveAddress ??= offset;
    return offset;
  }

  /// A 64-bit operand, exact.
  BigInt readQ(Operand o, [RegRole role = RegRole.data]) => switch (o) {
    Reg16Operand(:final reg, width: 64) => r64(reg, role),
    ImmOperand() => o.value64,
    MemOperand(width: 64) => mem64(ea(o)),
    _ => BigInt.from(read(o, role)),
  };

  void writeQ(Operand o, BigInt value) {
    switch (o) {
      case Reg16Operand(:final reg, width: 64):
        w64(reg, value);
      case MemOperand(width: 64):
        mem64(ea(o), write: value);
      default:
        write(o, U64.low(value));
    }
  }

  int read(Operand o, [RegRole role = RegRole.data]) => switch (o) {
    Reg8Operand(:final reg) => r8(reg, role),
    Reg16Operand(:final reg, :final width) =>
      width == 64
          ? U64.low(r64(reg, role))
          : width == 32
          ? r32(reg, role)
          : r16(reg, role),
    SegOperand(:final seg) => sreg(seg, RegRole.data),
    ImmOperand(:final value) => value,
    RelOperand(:final target) => target,
    MemOperand() => _readMem(o),
    FarOperand() => throw StateError('far pointer is not a value'),
  };

  int _readMem(MemOperand m) {
    final a = ea(m);
    if (m.width == 32) return _mem32(a);
    return m.width == 8 ? rm8(a.segment, a.offset, via: a.via) : rm16(a.segment, a.offset, via: a.via);
  }

  void write(Operand o, int value) {
    switch (o) {
      case Reg8Operand(:final reg):
        w8(reg, value);
      case Reg16Operand(:final reg, :final width):
        if (width == 64) {
          w64(reg, BigInt.from(value & 0xFFFFFFFF));
        } else if (width == 32) {
          w32(reg, value);
        } else {
          w16(reg, value);
        }
      case SegOperand(:final seg):
        wsreg(seg, value);
      case MemOperand():
        final a = ea(o);
        if (o.width == 8) {
          wm8(a.segment, a.offset, value, via: a.via);
        } else if (o.width == 32) {
          _mem32(a, write: value);
        } else {
          wm16(a.segment, a.offset, value, via: a.via);
        }
      case ImmOperand() || RelOperand() || FarOperand():
        throw StateError('cannot write to $o');
    }
  }

  // ----------------------------------------------------------------- stack

  /// 64-bit mode PUSH of [size] bytes at RSP (flat, inside the program space).
  void pushQ(BigInt value, StackReason reason, {int size = 8}) {
    final rsp = r64(Reg16.sp, RegRole.stack);
    final newRsp = U64.wrap(rsp - BigInt.from(size));
    if (newRsp + BigInt.from(size) > BigInt.from(0x10000)) throw SegmentLimitSignal(U64.low(newRsp), SegReg.ss, flat: true);
    w64(Reg16.sp, newRsp);
    final at = (segment: regs.seg(SegReg.ss), offset: newRsp.toInt(), via: SegReg.ss);
    final v = U64.wrap(value);
    if (size == 8) {
      mem64(at, write: v, purpose: AccessPurpose.stack);
    } else {
      wm16(at.segment, at.offset, U64.low(v), via: SegReg.ss, purpose: AccessPurpose.stack);
    }
    rec.stackOps.add(
      StackOp(
        kind: AccessKind.write,
        spBefore: U64.low(rsp),
        spAfter: newRsp.toInt(),
        value: size == 8 ? U64.low(v) : U64.low(v) & 0xFFFF,
        size: size,
        reason: reason,
        wideValue: size == 8 ? v : null,
      ),
    );
  }

  BigInt popQ(StackReason reason, {int size = 8}) {
    final rsp = r64(Reg16.sp, RegRole.stack);
    if (rsp + BigInt.from(size) > BigInt.from(0x10000)) throw SegmentLimitSignal(U64.low(rsp), SegReg.ss, flat: true);
    final at = (segment: regs.seg(SegReg.ss), offset: rsp.toInt(), via: SegReg.ss);
    final value = size == 8
        ? mem64(at, purpose: AccessPurpose.stack)
        : BigInt.from(rm16(at.segment, at.offset, via: SegReg.ss, purpose: AccessPurpose.stack));
    final newRsp = U64.wrap(rsp + BigInt.from(size));
    w64(Reg16.sp, newRsp);
    rec.stackOps.add(
      StackOp(
        kind: AccessKind.read,
        spBefore: rsp.toInt(),
        spAfter: newRsp.toInt(),
        value: U64.low(value),
        size: size,
        reason: reason,
        wideValue: size == 8 ? value : null,
      ),
    );
    return value;
  }

  void push(int value, StackReason reason, {int size = 2}) {
    if (is64) return pushQ(BigInt.from(value), reason, size: size == 2 ? 2 : 8);
    final sp = r16(Reg16.sp, RegRole.stack);
    final ss = sreg(SegReg.ss, RegRole.stack);
    final newSp = (sp - size) & 0xFFFF;
    if (regs.model == CpuModel.i80386 && newSp + size > 0x10000) throw SegmentLimitSignal(newSp, SegReg.ss);
    w16(Reg16.sp, newSp);
    if (size == 4) {
      _mem32((segment: ss, offset: newSp, via: SegReg.ss), write: value, purpose: AccessPurpose.stack);
    } else {
      wm16(ss, newSp, value, via: SegReg.ss, purpose: AccessPurpose.stack);
    }
    rec.stackOps.add(
      StackOp(
        kind: AccessKind.write,
        spBefore: sp,
        spAfter: newSp,
        value: size == 4 ? value & 0xFFFFFFFF : value & 0xFFFF,
        size: size,
        reason: reason,
      ),
    );
  }

  int pop(StackReason reason, {int size = 2}) {
    if (is64) return U64.low(popQ(reason, size: size == 2 ? 2 : 8));
    final sp = r16(Reg16.sp, RegRole.stack);
    final ss = sreg(SegReg.ss, RegRole.stack);
    if (regs.model == CpuModel.i80386 && sp + size > 0x10000) throw SegmentLimitSignal(sp, SegReg.ss);
    final value = size == 4
        ? _mem32((segment: ss, offset: sp, via: SegReg.ss), purpose: AccessPurpose.stack)
        : rm16(ss, sp, via: SegReg.ss, purpose: AccessPurpose.stack);
    final newSp = (sp + size) & 0xFFFF;
    w16(Reg16.sp, newSp);
    rec.stackOps.add(StackOp(kind: AccessKind.read, spBefore: sp, spAfter: newSp, value: value, size: size, reason: reason));
    return value;
  }

  // ----------------------------------------------------------------- ports

  int portIn(int port, int width) {
    var value = 0;
    for (var i = 0; i < width ~/ 8; i++) {
      value |= portReader((port + i) & 0xFFFF) << (8 * i);
    }
    rec.portAccesses.add(PortAccess(AccessKind.read, port & 0xFFFF, width ~/ 8, value));
    return value;
  }

  void portOut(int port, int value, int width) {
    final p = port & 0xFFFF;
    var old = 0;
    for (var i = 0; i < width ~/ 8; i++) {
      old |= ports.latched((p + i) & 0xFFFF) << (8 * i);
    }
    for (var i = 0; i < width ~/ 8; i++) {
      final pi = (p + i) & 0xFFFF;
      rec.portUndo
        ..add(pi)
        ..add(ports.latched(pi));
      ports.writeByte(pi, (value >> (8 * i)) & 0xFF);
    }
    rec.portAccesses.add(
      PortAccess(AccessKind.write, p, width ~/ 8, value & (width == 8 ? 0xFF : (width == 32 ? 0xFFFFFFFF : 0xFFFF)), oldValue: old),
    );
  }

  // ------------------------------------------------------------ interrupts

  /// The 8086 interrupt sequence: push FLAGS, clear IF/TF, push CS and the
  /// return IP, then load CS:IP from the vector table. Vectors that still
  /// point at their BIOS stub are serviced natively and return at once.
  void interrupt(int vector, {required int returnIp}) {
    if (is64) return _interrupt64(vector, returnIp: returnIp);
    final flagsBefore = flags;
    push(flagsBefore, StackReason.flags);
    flags = flagsBefore & ~(Flag.ifl | Flag.tf);
    push(sreg(SegReg.cs, RegRole.stack), StackReason.interruptReturnSegment);
    push(returnIp, StackReason.interruptReturnAddress);
    final offset = rm16(0, vector * 4, purpose: AccessPurpose.vector);
    final segment = rm16(0, vector * 4 + 2, purpose: AccessPurpose.vector);

    final native = segment == BiosLayout.stubSegment && offset == BiosLayout.stubOffset + vector && services.handles(vector);

    rec.flow = ControlFlow(
      kind: FlowKind.interrupt,
      taken: true,
      targetSegment: segment,
      targetOffset: offset,
      fallThrough: returnIp,
      vector: vector,
      far: true,
    );

    if (!native) {
      wsreg(SegReg.cs, segment);
      nextIp = offset;
      return;
    }

    _inService = true;
    _returnFlagsSet = 0;
    _returnFlagsClear = 0;
    final ServiceOutcome outcome;
    try {
      outcome = services.service(vector, this);
    } finally {
      _inService = false;
    }
    rec.service = outcome.call;
    if (outcome is ServiceNeedsKey) throw StepBlockedSignal(outcome.call);

    // Native handler returns immediately: the IRET half of the round trip.
    final ip = pop(StackReason.interruptReturnAddress);
    final cs = pop(StackReason.interruptReturnSegment);
    final savedFlags = pop(StackReason.flags);
    flags = (savedFlags | _returnFlagsSet) & ~_returnFlagsClear;
    wsreg(SegReg.cs, cs);
    nextIp = ip;
  }

  /// 64-bit mode has no real-mode vector table: the DOS/BIOS services of
  /// the emulator answer directly (like a system call), with no stack frame.
  void _interrupt64(int vector, {required int returnIp}) {
    rec.flow = ControlFlow(
      kind: FlowKind.interrupt,
      taken: true,
      targetSegment: regs.seg(SegReg.cs),
      targetOffset: returnIp,
      fallThrough: returnIp,
      vector: vector,
    );
    if (!services.handles(vector)) {
      nextIp = ins.offset;
      fault(
        'cpu.x64_interrupt',
        vector == 0
            ? '#DE divide error: division by zero or the quotient does not fit.'
            : 'INT ${hexText(vector, pad: 2)} has no handler: in 64-bit mode only the emulator services (INT 10h, 16h, 1Ah, 20h, 21h) exist.',
      );
      return;
    }
    _inService = true;
    _returnFlagsSet = 0;
    _returnFlagsClear = 0;
    final ServiceOutcome outcome;
    try {
      outcome = services.service(vector, this);
    } finally {
      _inService = false;
    }
    rec.service = outcome.call;
    if (outcome is ServiceNeedsKey) throw StepBlockedSignal(outcome.call);
    flags = (flags | _returnFlagsSet) & ~_returnFlagsClear;
    nextIp = returnIp;
  }

  // ------------------------------------------------------- ServiceHost API

  @override
  int reg16(Reg16 register) => r16(register);

  @override
  void setReg16(Reg16 register, int value) => w16(register, value);

  @override
  int reg8(Reg8 register) => r8(register);

  @override
  void setReg8(Reg8 register, int value) => w8(register, value);

  @override
  int seg(SegReg register) => sreg(register);

  @override
  int read8(int segment, int offset) => rm8(segment, offset);

  @override
  void write8(int segment, int offset, int value) => wm8(segment, offset, value);

  @override
  void setReturnFlag(int mask, {required bool on}) {
    if (on) {
      _returnFlagsSet |= mask;
      _returnFlagsClear &= ~mask;
    } else {
      _returnFlagsClear |= mask;
      _returnFlagsSet &= ~mask;
    }
  }

  @override
  void terminate(int exitCode) => rec.statusChange = MachineStatus.terminated(exitCode & 0xFF);

  @override
  void stop() => rec.statusChange = MachineStatus.halted;

  @override
  void fault(String code, String message) {
    rec.statusChange = MachineStatus.faulted(message);
    rec.notices.add(EmuNotice(NoticeLevel.error, code, message));
  }

  @override
  void notice(EmuNotice notice) => rec.notices.add(notice);
}
