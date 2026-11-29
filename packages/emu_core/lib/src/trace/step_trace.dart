import '../cpu/instruction.dart';
import '../cpu/registers.dart';

/// Why a register was read.
enum RegRole {
  /// The value takes part in the operation.
  data,

  /// The value builds an effective address (BX, BP, SI, DI in `[ ]`).
  address,

  /// The value is a counter (CX for LOOP, REP, shifts by CL).
  count,

  /// The value is a segment base for a memory access.
  segment,

  /// The value is a stack pointer (SP, SS for PUSH/POP/CALL/RET/INT).
  stack,
}

/// One register read during a step.
final class RegRead {
  const RegRead(this.register, this.part, this.role, this.value, {this.wide});
  final CpuRegister register;
  final RegPart part;
  final RegRole role;

  /// Full 16-bit register value at the time of the read.
  final int value;

  /// In 64-bit mode: the whole 64-bit register (exact on every platform).
  final BigInt? wide;

  @override
  String toString() => '${register.label}(${part.name},${role.name})';
}

/// One register write during a step (FLAGS and IP are reported elsewhere).
final class RegWrite {
  const RegWrite(this.register, this.part, this.oldValue, this.newValue, {this.oldWide, this.newWide});
  final CpuRegister register;
  final RegPart part;

  /// Full 16-bit values before and after.
  final int oldValue;
  final int newValue;

  /// In 64-bit mode: the whole 64-bit register before and after.
  final BigInt? oldWide;
  final BigInt? newWide;

  bool get changed => oldWide != null ? oldWide != newWide : oldValue != newValue;

  @override
  String toString() => '${register.label}: ${hexText(oldValue, pad: 4)} -> ${hexText(newValue, pad: 4)}';
}

enum AccessKind { read, write }

/// Why memory was touched.
enum AccessPurpose {
  /// An operand in `[ ]` or a direct address.
  data,

  /// PUSH/POP/CALL/RET/INT/IRET.
  stack,

  /// Source or destination of a string instruction.
  string,

  /// Reading an interrupt vector from the IVT.
  vector,

  /// XLAT table lookup.
  table,

  /// Written by a BIOS/DOS service (screen, BDA, buffers).
  service,
}

/// One memory access (byte or word) during a step.
final class MemAccess {
  const MemAccess({
    required this.kind,
    required this.purpose,
    required this.segment,
    required this.offset,
    required this.physical,
    required this.size,
    required this.bytes,
    this.oldBytes = const [],
    this.segmentRegister,
  });

  final AccessKind kind;
  final AccessPurpose purpose;

  /// Segment value used.
  final int segment;

  /// Which segment register supplied [segment], if any.
  final SegReg? segmentRegister;

  /// Effective address (offset inside the segment).
  final int offset;
  final int physical;

  /// 1 or 2 bytes.
  final int size;

  /// Bytes read, or bytes written (low byte first).
  final List<int> bytes;

  /// Previous bytes, for writes.
  final List<int> oldBytes;

  /// The little-endian value of [bytes].
  int get value => _littleEndian(bytes);
  int? get oldValue => oldBytes.isEmpty ? null : _littleEndian(oldBytes);

  static int _littleEndian(List<int> data) {
    var value = 0;
    for (var i = 0; i < data.length; i++) {
      value |= data[i] << (8 * i);
    }
    return value;
  }

  @override
  String toString() =>
      '${kind.name} ${hexText(segment, pad: 4)}:${hexText(offset, pad: 4)} '
      '= ${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}';
}

/// One I/O port access.
final class PortAccess {
  const PortAccess(this.kind, this.port, this.size, this.value, {this.oldValue});
  final AccessKind kind;
  final int port;
  final int size;
  final int value;

  /// Previously latched value for writes.
  final int? oldValue;
}

/// The ALU operation, for the ALU / adder views.
final class AluOp {
  const AluOp({
    required this.mnemonic,
    required this.width,
    required this.a,
    required this.b,
    required this.result,
    this.carryIn = 0,
    this.carryBits = 0,
    this.upper,
    this.dividendHigh,
    this.wideA,
    this.wideB,
    this.wideResult,
    this.wideUpper,
    this.wideDividendHigh,
  });

  /// Exact operands and results of a 64-bit operation ([a], [b], [result]
  /// and [upper] then hold their low 32 bits). For DIV/IDIV [wideA] is RAX
  /// and [wideDividendHigh] is RDX.
  final BigInt? wideA;
  final BigInt? wideB;
  final BigInt? wideResult;
  final BigInt? wideUpper;
  final BigInt? wideDividendHigh;

  final Mnemonic mnemonic;
  final int width;
  final int a;
  final int b;
  final int carryIn;
  final int result;

  /// Bit i is the carry (or borrow) into bit i. Bit [width] is the carry out.
  final int carryBits;

  /// High half for MUL/IMUL (DX or AH), remainder for DIV/IDIV.
  final int? upper;

  /// EDX for doubleword DIV/IDIV. [a] then contains EAX, the low half.
  final int? dividendHigh;
}

/// FLAGS before and after one step.
final class FlagsDelta {
  const FlagsDelta({required this.before, required this.after, this.defined = 0, this.undefined = 0});

  final int before;
  final int after;

  /// Flags the instruction defines (whether or not their value changed).
  final int defined;

  /// Flags the instruction leaves architecturally undefined.
  final int undefined;

  int get changed => (before ^ after) & Flag.writable;
  bool isSet(int mask) => (after & mask) != 0;
}

/// Why something was pushed or popped.
enum StackReason { data, returnAddress, returnSegment, flags, interruptReturnAddress, interruptReturnSegment }

final class StackOp {
  const StackOp({
    required this.kind,
    required this.spBefore,
    required this.spAfter,
    this.size = 2,
    required this.value,
    required this.reason,
    this.wideValue,
  });

  /// The exact value of an 8-byte push or pop ([value] holds the low 32 bits).
  final BigInt? wideValue;

  /// [AccessKind.write] for push, [AccessKind.read] for pop.
  final AccessKind kind;
  final int spBefore;
  final int spAfter;
  final int size;
  final int value;
  final StackReason reason;

  bool get isPush => kind == AccessKind.write;
}

/// All pushes/pops of one step, in order.
final class StackEffect {
  const StackEffect(this.ops, {this.extraRelease = 0});
  final List<StackOp> ops;

  /// Bytes released by `RET n` after popping.
  final int extraRelease;
}

enum FlowKind { jump, branch, call, ret, interrupt, iret, loop, halt }

/// Control transfer of one step.
final class ControlFlow {
  const ControlFlow({
    required this.kind,
    required this.taken,
    required this.targetSegment,
    required this.targetOffset,
    required this.fallThrough,
    this.conditionText,
    this.vector,
    this.far = false,
  });

  final FlowKind kind;
  final bool taken;
  final int targetSegment;
  final int targetOffset;

  /// Offset of the next sequential instruction.
  final int fallThrough;

  /// e.g. `ZF = 1` or `CX = 0003h ≠ 0`.
  final String? conditionText;
  final int? vector;
  final bool far;
}

/// One text cell that changed.
final class ScreenCellChange {
  const ScreenCellChange({
    required this.row,
    required this.column,
    required this.oldChar,
    required this.oldAttribute,
    required this.newChar,
    required this.newAttribute,
  });

  final int row;
  final int column;
  final int oldChar;
  final int oldAttribute;
  final int newChar;
  final int newAttribute;
}

final class ScreenDelta {
  const ScreenDelta({required this.cells, required this.cursorBefore, required this.cursorAfter});

  final List<ScreenCellChange> cells;

  /// (row, column)
  final (int, int) cursorBefore;
  final (int, int) cursorAfter;
}

/// A BIOS/DOS service handled natively by the machine.
final class ServiceCall {
  const ServiceCall({required this.vector, required this.function, required this.name, required this.supported, this.details = const {}});

  /// Interrupt number (10h, 21h…).
  final int vector;

  /// Value of AH at the call (or null when the vector has no functions).
  final int? function;

  /// Stable key, e.g. `int10.teletype`. emu_explain maps it to words.
  final String name;
  final bool supported;

  /// Inputs/outputs worth explaining (`char`, `row`, `exitCode`…).
  final Map<String, Object> details;
}

/// REP progress of a string instruction step.
final class RepeatInfo {
  const RepeatInfo({required this.prefix, required this.cxBefore, required this.cxAfter, required this.finished});

  final RepPrefix prefix;
  final int cxBefore;
  final int cxAfter;

  /// True when the instruction completed (IP moved on).
  final bool finished;
}

enum NoticeLevel { info, warning, error }

/// Something the emulator wants the user (or the diagnostics terminal) to know.
final class EmuNotice {
  const EmuNotice(this.level, this.code, this.message);
  final NoticeLevel level;

  /// Stable code, e.g. `bios.unsupported_service`.
  final String code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

/// Everything one executed instruction did. Immutable.
final class StepTrace {
  const StepTrace({
    required this.stepIndex,
    required this.csBefore,
    required this.ipBefore,
    required this.csAfter,
    required this.ipAfter,
    required this.bytes,
    required this.decoded,
    required this.regReads,
    required this.regWrites,
    required this.memAccesses,
    required this.portAccesses,
    required this.flags,
    this.effectiveAddress,
    this.alu,
    this.stack,
    this.flow,
    this.testedCondition,
    this.screen,
    this.service,
    this.repeat,
    this.notices = const [],
  });

  /// 1-based number of this step.
  final int stepIndex;
  final int csBefore;
  final int ipBefore;
  final int csAfter;
  final int ipAfter;
  final List<int> bytes;
  final DecodedInstruction decoded;
  final List<RegRead> regReads;
  final List<RegWrite> regWrites;
  final List<MemAccess> memAccesses;
  final List<PortAccess> portAccesses;
  final int? effectiveAddress;
  final AluOp? alu;
  final FlagsDelta flags;
  final StackEffect? stack;
  final ControlFlow? flow;
  final String? testedCondition;
  final ScreenDelta? screen;
  final ServiceCall? service;
  final RepeatInfo? repeat;
  final List<EmuNotice> notices;

  /// Registers read in the given role.
  Iterable<RegRead> readsWithRole(RegRole role) => regReads.where((r) => r.role == role);

  /// The write to [register], if any.
  RegWrite? writeOf(CpuRegister register) {
    for (final w in regWrites) {
      if (w.register == register) return w;
    }
    return null;
  }

  /// Data/string memory accesses (not stack, vector or service traffic).
  Iterable<MemAccess> get operandAccesses =>
      memAccesses.where((a) => a.purpose == AccessPurpose.data || a.purpose == AccessPurpose.string || a.purpose == AccessPurpose.table);

  @override
  String toString() => 'step $stepIndex: ${decoded.text}';
}
