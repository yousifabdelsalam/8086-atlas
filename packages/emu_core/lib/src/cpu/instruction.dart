import 'registers.dart';

/// Every operation the 8086 can perform. Opcode aliases map onto these.
enum Mnemonic {
  aaa,
  aad,
  aam,
  aas,
  adc,
  add,
  and,
  call,
  callFar,
  cbw,
  clc,
  cld,
  cli,
  cmc,
  cmp,
  cmps,
  cwd,
  daa,
  das,
  dec,
  div,
  esc,
  hlt,
  idiv,
  imul,
  in_,
  inc,
  int_,
  into,
  iret,
  jcc,
  jcxz,
  jmp,
  jmpFar,
  lahf,
  lds,
  lea,
  les,
  lods,
  loop,
  loope,
  loopne,
  mov,
  movsx,
  movzx,
  movs,
  mul,
  neg,
  nop,
  not,
  or,
  out,
  pop,
  popa,
  popf,
  push,
  pusha,
  pushf,
  rcl,
  rcr,
  ret,
  retf,
  rol,
  ror,
  sahf,
  salc,
  sar,
  sbb,
  scas,
  setmo,
  shl,
  shr,
  stc,
  std,
  sti,
  stos,
  sub,
  test,
  wait,
  xadd,
  xchg,
  xlat,
  xor,
  setcc,

  /// Opcode with no defined 8086 behaviour that we treat as a no-op.
  undefined;

  /// Assembly spelling (without the condition for Jcc).
  String get text => switch (this) {
    in_ => 'IN',
    int_ => 'INT',
    callFar => 'CALL',
    jmpFar => 'JMP',
    _ => name.toUpperCase(),
  };
}

/// Condition-code names for Jcc, indexed by the low nibble of the opcode.
const jccNames = [
  'JO', 'JNO', 'JB', 'JAE', 'JE', 'JNE', 'JBE', 'JA', //
  'JS', 'JNS', 'JP', 'JNP', 'JL', 'JGE', 'JLE', 'JG',
];

/// REP-family prefix.
enum RepPrefix {
  rep('REP'),
  repe('REPE'),
  repne('REPNE');

  const RepPrefix(this.text);
  final String text;
}

/// Name of the addressing mode, for teaching.
enum AddressingMode {
  register('register'),
  immediate('immediate'),
  direct('direct'),
  registerIndirect('register indirect'),
  based('based'),
  indexed('indexed'),
  basedIndexed('based-indexed'),
  basedIndexedDisplacement('based-indexed + displacement'),
  relative('relative'),
  ripRelative('RIP-relative'),
  implied('implied'),
  string('string'),
  port('port');

  const AddressingMode(this.text);
  final String text;
}

/// The three fields of a ModRM byte.
final class ModRm {
  const ModRm(this.byte);
  final int byte;
  int get mod => byte >> 6;
  int get reg => (byte >> 3) & 7;
  int get rm => byte & 7;

  String get binary =>
      '${mod.toRadixString(2).padLeft(2, '0')}·'
      '${reg.toRadixString(2).padLeft(3, '0')}·'
      '${rm.toRadixString(2).padLeft(3, '0')}';
}

/// An instruction operand as decoded from bytes.
sealed class Operand {
  const Operand();

  /// Width in bits (8 or 16), or 0 when it has none (relative targets).
  int get width;
}

final class Reg8Operand extends Operand {
  const Reg8Operand(this.reg);
  final Reg8 reg;
  @override
  int get width => 8;
  @override
  String toString() => reg.label;
}

final class Reg16Operand extends Operand {
  const Reg16Operand(this.reg, {this.width = 16});
  final Reg16 reg;
  @override
  final int width;
  @override
  String toString() => reg.labelFor(width);
}

final class SegOperand extends Operand {
  const SegOperand(this.seg);
  final SegReg seg;
  @override
  int get width => 16;
  @override
  String toString() => seg.label;
}

/// A memory operand `seg:[base + index + disp]`.
final class MemOperand extends Operand {
  const MemOperand({
    required this.width,
    required this.segment,
    required this.segmentOverridden,
    this.base,
    this.index,
    this.displacement = 0,
    this.hasDisplacement = false,
    this.addressWidth = 16,
    this.indexScale = 1,
    this.sib,
    this.ripRelative = false,
  });

  @override
  final int width;
  final SegReg segment;
  final bool segmentOverridden;
  final int addressWidth;
  final int indexScale;
  final int? sib;

  /// 64-bit mode `[RIP+disp32]`; [displacement] then holds the resolved
  /// target address.
  final bool ripRelative;

  /// BX or BP, if used.
  final Reg16? base;

  /// SI or DI, if used.
  final Reg16? index;

  /// Signed for 8-bit forms, unsigned 16-bit for direct addresses.
  final int displacement;
  final bool hasDisplacement;

  bool get isDirect => base == null && index == null;

  AddressingMode get mode {
    if (ripRelative) return AddressingMode.ripRelative;
    if (isDirect) return AddressingMode.direct;
    if (base != null && index != null) {
      return hasDisplacement && displacement != 0 ? AddressingMode.basedIndexedDisplacement : AddressingMode.basedIndexed;
    }
    if (!hasDisplacement || displacement == 0) {
      return AddressingMode.registerIndirect;
    }
    return base != null ? AddressingMode.based : AddressingMode.indexed;
  }

  /// `[BX+SI+04h]` without size or segment.
  String get addressText {
    if (ripRelative) return '[${_hex(displacement & 0xFFFFFFFF, pad: 8)}]';
    final parts = <String>[
      if (base != null) base!.labelFor(addressWidth),
      if (index != null) '${index!.labelFor(addressWidth)}${indexScale == 1 ? '' : '*$indexScale'}',
    ];
    var text = parts.join('+');
    if (isDirect) {
      text = addressWidth >= 32 ? _hex(displacement & 0xFFFFFFFF, pad: 8) : _hex(displacement & 0xFFFF, pad: 4);
    } else if (hasDisplacement && displacement != 0) {
      text += displacement < 0 ? '-${_hex(-displacement)}' : '+${_hex(displacement)}';
    }
    return '[$text]';
  }

  @override
  String toString() {
    final prefix = segmentOverridden ? '${segment.label}:' : '';
    return '$prefix$addressText';
  }
}

final class ImmOperand extends Operand {
  const ImmOperand(this.value, this.width, {this.wide});
  final int value;
  @override
  final int width;

  /// The exact value of a 64-bit immediate ([value] holds its low 32 bits).
  final BigInt? wide;

  /// The value as 64 bits (sign-extended imm32 for most 64-bit forms).
  BigInt get value64 => wide ?? BigInt.from(value);

  @override
  String toString() {
    final w = wide;
    if (w == null) return _hex(value);
    final digits = w.toRadixString(16).toUpperCase();
    return RegExp('^[A-F]').hasMatch(digits) ? '0${digits}h' : (w < BigInt.from(10) ? digits : '${digits}h');
  }
}

/// A near jump/call target (already resolved to an absolute offset).
final class RelOperand extends Operand {
  const RelOperand(this.target, {required this.short});
  final int target;
  final bool short;
  @override
  int get width => 0;
  @override
  String toString() => _hex(target, pad: 4);
}

/// A `segment:offset` immediate far pointer.
final class FarOperand extends Operand {
  const FarOperand(this.segment, this.offset);
  final int segment;
  final int offset;
  @override
  int get width => 32;
  @override
  String toString() => '${_hex(segment, pad: 4, suffix: false)}:${_hex(offset, pad: 4, suffix: false)}';
}

/// One decoded instruction, including its prefixes.
final class DecodedInstruction {
  const DecodedInstruction({
    required this.segment,
    required this.offset,
    required this.bytes,
    required this.mnemonic,
    required this.operands,
    required this.opcode,
    this.width = 0,
    this.modrm,
    this.segmentOverride,
    this.rep,
    this.lock = false,
    this.condition,
    this.rex = 0,
    this.mode64 = false,
  });

  /// CS and IP of the first byte (including prefixes).
  final int segment;
  final int offset;
  final List<int> bytes;
  final Mnemonic mnemonic;
  final List<Operand> operands;

  /// The opcode byte after all prefixes.
  final int opcode;

  /// Operation width in bits: 8 or 16 (0 when not meaningful).
  final int width;
  final ModRm? modrm;
  final SegReg? segmentOverride;
  final RepPrefix? rep;
  final bool lock;

  /// Condition code 0–15 for Jcc.
  final int? condition;

  /// The REX prefix byte (40h–4Fh) in 64-bit mode, or 0.
  final int rex;

  /// Decoded in x86-64 64-bit mode (flat addresses, RIP, 8-byte stack).
  final bool mode64;

  int get length => bytes.length;
  int get nextOffset => (offset + bytes.length) & 0xFFFF;

  MemOperand? get memoryOperand {
    for (final op in operands) {
      if (op is MemOperand) return op;
    }
    return null;
  }

  bool get isString => switch (mnemonic) {
    Mnemonic.movs || Mnemonic.cmps || Mnemonic.scas || Mnemonic.lods || Mnemonic.stos => true,
    _ => false,
  };

  AddressingMode get addressingMode {
    final mem = memoryOperand;
    if (mem != null) return mem.mode;
    if (isString) return AddressingMode.string;
    if (mnemonic == Mnemonic.in_ || mnemonic == Mnemonic.out) {
      return AddressingMode.port;
    }
    if (operands.any((o) => o is RelOperand)) return AddressingMode.relative;
    if (operands.any((o) => o is ImmOperand)) return AddressingMode.immediate;
    if (operands.isNotEmpty) return AddressingMode.register;
    return AddressingMode.implied;
  }

  /// Mnemonic text as an assembler would print it (`MOVSB`, `JNE`, `REP`…).
  String get mnemonicText {
    final base = switch (mnemonic) {
      Mnemonic.jcc => jccNames[condition!],
      Mnemonic.jcxz when width == 32 => 'JECXZ',
      Mnemonic.jcxz when width == 64 => 'JRCXZ',
      Mnemonic.setcc => 'SET${jccNames[condition!].substring(1)}',
      Mnemonic.movs || Mnemonic.cmps || Mnemonic.scas || Mnemonic.lods || Mnemonic.stos =>
        '${mnemonic.text}${switch (width) {
          8 => 'B',
          32 => 'D',
          64 => 'Q',
          _ => 'W',
        }}',
      Mnemonic.retf => 'RETF',
      Mnemonic.cbw when width == 16 => 'CWDE',
      Mnemonic.cbw when width == 32 => 'CDQE',
      Mnemonic.cwd when width == 32 => 'CDQ',
      Mnemonic.cwd when width == 64 => 'CQO',
      Mnemonic.movsx when operands.length == 2 && operands[1].width == 32 => 'MOVSXD',
      Mnemonic.pushf || Mnemonic.popf || Mnemonic.pusha || Mnemonic.popa when width == 32 => '${mnemonic.text}D',
      Mnemonic.pushf || Mnemonic.popf when width == 64 => '${mnemonic.text}Q',
      _ => mnemonic.text,
    };
    return rep == null ? base : '${rep!.text} $base';
  }

  /// Intel-syntax text, e.g. `MOV CX, [BX+SI]`.
  String get text {
    if (operands.isEmpty) return mnemonicText;
    final needsSize = _needsSizeHint;
    final ops = operands
        .map((o) {
          if (o is MemOperand && needsSize) {
            final size = switch (o.width) {
              8 => 'BYTE',
              32 => 'DWORD',
              64 => 'QWORD',
              _ => 'WORD',
            };
            return '$size PTR $o';
          }
          if (o is MemOperand && (mnemonic == Mnemonic.callFar || mnemonic == Mnemonic.jmpFar)) {
            return 'FAR $o';
          }
          return o.toString();
        })
        .join(', ');
    final far = (mnemonic == Mnemonic.callFar || mnemonic == Mnemonic.jmpFar) && operands.single is FarOperand ? 'FAR ' : '';
    return '$mnemonicText $far$ops';
  }

  bool get _needsSizeHint {
    if (memoryOperand == null) return false;
    if (mnemonic == Mnemonic.callFar || mnemonic == Mnemonic.jmpFar) {
      return false;
    }
    return !operands.any((o) => o is Reg8Operand || o is Reg16Operand || o is SegOperand);
  }

  @override
  String toString() => text;
}

String _hex(int value, {int pad = 0, bool suffix = true}) {
  var digits = value.toRadixString(16).toUpperCase();
  if (pad > 0) digits = digits.padLeft(pad, '0');
  if (!suffix) return digits;
  if (value < 10 && pad == 0) return digits;
  return RegExp('^[A-F]').hasMatch(digits) ? '0${digits}h' : '${digits}h';
}

/// Formats [value] as hex with an `h` suffix (assembler style).
String hexText(int value, {int pad = 0}) => _hex(value, pad: pad);
