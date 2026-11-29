import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart';

/// One line of the source as shown in the Source tab.
@immutable
final class SourceRow {
  const SourceRow({required this.line, required this.text, this.offset});
  final int line;
  final String text;

  /// CS offset of the first byte this line produced (instructions only).
  final int? offset;
}

/// A variable for the watch list and memory tints.
@immutable
final class VariableInfo {
  const VariableInfo({required this.name, required this.physical, required this.size, required this.count, required this.offset});

  final String name;
  final int physical;
  final int offset;

  /// Element size (1, 2 or 4) and number of elements.
  final int size;
  final int count;

  int get length => size * count;
  bool contains(int p) => p >= physical && p < physical + length;
}

/// Code or data bytes of the loaded program (physical addresses).
@immutable
final class MemoryRegion {
  const MemoryRegion(this.start, this.length, {required this.isCode, this.symbol});
  final int start;
  final int length;
  final bool isCode;
  final String? symbol;
  bool contains(int p) => p >= start && p < start + length;
}

@immutable
final class SymbolRow {
  const SymbolRow({required this.name, required this.type, required this.location, this.value});
  final String name;
  final String type;
  final String location;
  final String? value;
}

@immutable
final class ListingRow {
  const ListingRow({required this.line, required this.address, required this.bytes, required this.source});
  final int line;
  final String address;
  final String bytes;
  final String source;
}

/// What the UI knows about the assembled program.
@immutable
final class ProgramInfo {
  const ProgramInfo({
    required this.fileName,
    required this.formatLabel,
    required this.byteCount,
    required this.errorCount,
    required this.rows,
    this.variables = const [],
    this.regions = const [],
    this.symbols = const [],
    this.listing = const [],
    this.lineOf,
    this.labels = const {},
    this.stackBottom = 0xFFFE,
  });

  static const empty = ProgramInfo(fileName: 'untitled.asm', formatLabel: 'COM · ORG 100h', byteCount: 0, errorCount: 0, rows: []);

  final String fileName;

  /// "COM · ORG 100h"
  final String formatLabel;
  final int byteCount;
  final int errorCount;
  final List<SourceRow> rows;
  final List<VariableInfo> variables;
  final List<MemoryRegion> regions;
  final List<SymbolRow> symbols;
  final List<ListingRow> listing;

  /// Source line of `cs:ip`.
  final int? Function(int cs, int ip)? lineOf;

  /// Labels by CS offset.
  final Map<int, String> labels;

  /// Offset of the oldest stack word (SS-relative): FFFE for a COM program
  /// (the 0000 return word), the word below the initial SP for an EXE.
  final int stackBottom;

  VariableInfo? variableAt(int physical) {
    for (final v in variables) {
      if (v.contains(physical)) return v;
    }
    return null;
  }

  MemoryRegion? regionAt(int physical) {
    for (final r in regions) {
      if (r.contains(physical)) return r;
    }
    return null;
  }
}

/// Where a word on the stack came from: the instruction that pushed it.
@immutable
final class StackNote {
  const StackNote({required this.instruction, required this.reason, required this.step});

  /// e.g. `PUSH AX`, `CALL show`.
  final String instruction;
  final StackReason reason;

  /// Step that pushed it (1-based).
  final int step;
}

/// Stage Mode motion levels.
enum MotionLevel { full, quick, off }

/// Everything the projector view renders for one moment. Immutable except
/// [memory], which is the live machine memory read during build.
@immutable
final class LensSnapshot {
  const LensSnapshot({
    required this.program,
    required this.registers,
    required this.memory,
    required this.status,
    required this.stepIndex,
    this.totalSteps,
    this.trace,
    this.insight,
    this.plan,
    this.nextInstruction,
    this.ranLine,
    this.nextLine,
    this.breakpoints = const {},
    this.memoryStart,
    this.revision = 0,
    this.pendingRegisters = false,
    this.pendingStackPointer = false,
    this.pendingFlags = false,
    this.stackNotes = const {},
  });

  final ProgramInfo program;
  final RegisterSnapshot registers;
  bool get is386 => registers.model == CpuModel.i80386;

  /// x86-64 64-bit mode: 16 registers of 64 bits, flat memory.
  bool get is64 => registers.model.is64;

  bool hasExtendedValue(CpuRegister r) => (is386 || is64) && r.isGpr;
  String registerLabel(CpuRegister r) {
    if (is64) {
      if (r.isGpr) return r.labelFor(64);
      if (r == CpuRegister.ip) return 'RIP';
      if (r == CpuRegister.flags) return 'RFLAGS';
      return r.label;
    }
    return hasExtendedValue(r) ? 'E${r.label}' : r.label;
  }

  int registerValue(CpuRegister r) => hasExtendedValue(r) ? registers.get32(r.gpr!) : registers[r];

  /// The whole 64-bit register (64-bit mode; the 32-bit value otherwise).
  BigInt value64(CpuRegister r) => registers.get64(r);
  final MemoryView memory;
  final MachineStatus status;
  final int stepIndex;
  final int? totalSteps;

  /// The step that just ran.
  final StepTrace? trace;
  final Insight? insight;
  final BeatPlan? plan;

  /// Text of the instruction at CS:IP.
  final String? nextInstruction;
  final int? ranLine;
  final int? nextLine;
  final Set<int> breakpoints;

  /// First physical address shown in the memory panel (null = follow data).
  final int? memoryStart;

  /// Bumps on every change so widgets can rebuild cheaply.
  final int revision;

  /// Stage Mode: the step's register writes have not "landed" yet, so the
  /// registers show their old values and no CHANGED chips.
  final bool pendingRegisters;
  final bool pendingStackPointer;

  /// Stage Mode: the flags have not been updated yet.
  final bool pendingFlags;

  /// What each word in use on the stack is, by SS offset.
  final Map<int, StackNote> stackNotes;

  /// The snapshot as it looks part-way through a step in Stage Mode: values
  /// that have not landed are shown as they were *before* the step, so a
  /// value never appears in its destination before its flight arrives.
  LensSnapshot staged({required bool registers, required bool memory, required bool flags, bool? stackPointer}) {
    final showSp = stackPointer ?? registers;
    final t = trace;
    if (t == null || (registers && showSp && memory && flags)) return this;
    var regs = this.registers;
    if ((!registers || !showSp || !flags) && is64) {
      // 64-bit mode: put back whole 64-bit registers (exact in JavaScript too).
      final r = CpuRegisters(model: CpuModel.x64)..restore(this.registers);
      for (final w in t.regWrites) {
        if (w.register == CpuRegister.sp ? showSp : registers) continue;
        final g = w.register.gpr;
        if (g != null && w.oldWide != null) {
          r.set64(g, w.oldWide!);
        } else {
          r[w.register] = w.oldValue;
        }
      }
      if (!flags) r.flags = t.flags.before;
      regs = r.snapshot();
    } else if (!registers || !showSp || !flags) {
      final values = {for (final r in CpuRegister.values) r: registerValue(r)};
      for (final w in t.regWrites) {
        if (w.register == CpuRegister.sp ? showSp : registers) continue;
        final high = hasExtendedValue(w.register) && w.part != RegPart.doubleword ? values[w.register]! & 0xFFFF0000 : 0;
        values[w.register] = high | w.oldValue;
      }
      if (!flags) values[CpuRegister.flags] = t.flags.before;
      regs = RegisterSnapshot.fromMap(values, model: this.registers.model);
    }
    final writes = memory ? const <MemAccess>[] : t.memAccesses.where((a) => a.kind == AccessKind.write).toList();
    return LensSnapshot(
      program: program,
      registers: regs,
      memory: writes.isEmpty ? this.memory : _BeforeWrites(this.memory, writes),
      status: status,
      stepIndex: stepIndex,
      totalSteps: totalSteps,
      trace: trace,
      insight: insight,
      plan: plan,
      nextInstruction: nextInstruction,
      ranLine: ranLine,
      nextLine: nextLine,
      breakpoints: breakpoints,
      memoryStart: memoryStart,
      revision: revision,
      pendingRegisters: !registers,
      pendingStackPointer: !showSp,
      pendingFlags: !flags,
      stackNotes: stackNotes,
    );
  }

  bool get waitingForKey => status.state == MachineState.waitingForKey;

  int get csIp => physicalAddress(registers.seg(SegReg.cs), registers.ip);
  int get ssSp => physicalAddress(registers.seg(SegReg.ss), registers.get16(Reg16.sp));

  /// Registers changed by the last step.
  Map<CpuRegister, RegWrite> get changed => {
    for (final w in trace?.regWrites ?? const <RegWrite>[])
      if (!(w.register == CpuRegister.sp ? pendingStackPointer : pendingRegisters)) w.register: w,
  };

  /// Registers used to build an address in the last step.
  Set<CpuRegister> get addressRole => {for (final r in trace?.readsWithRole(RegRole.address) ?? const <RegRead>[]) r.register};

  /// Physical addresses touched by the last data access.
  Set<int> get lastAccess {
    final out = <int>{};
    for (final a in trace?.operandAccesses ?? const <MemAccess>[]) {
      for (var i = 0; i < a.size; i++) {
        out.add(a.physical + i);
      }
    }
    return out;
  }
}

/// Memory with a step's writes undone (their old bytes), for [LensSnapshot.staged].
final class _BeforeWrites implements MemoryView {
  _BeforeWrites(this._live, List<MemAccess> writes) {
    // Apply in reverse so the oldest value of a byte written twice wins.
    for (final w in writes.reversed) {
      for (var i = 0; i < w.oldBytes.length; i++) {
        _old[(w.physical + i) & 0xFFFFF] = w.oldBytes[i];
      }
    }
  }

  final MemoryView _live;
  final Map<int, int> _old = {};

  @override
  int read8(int physical) => _old[physical & 0xFFFFF] ?? _live.read8(physical);

  @override
  int read16(int segment, int offset) => read8(physicalAddress(segment, offset)) | (read8(physicalAddress(segment, offset + 1)) << 8);

  @override
  Uint8List readRange(int physical, int length) => Uint8List.fromList([for (var i = 0; i < length; i++) read8(physical + i)]);
}
