import 'package:emu_core/emu_core.dart';

import 'diagnostic.dart';
import 'expression.dart';
import 'operands.dart';
import 'symbols.dart';

/// Size decisions made in the sizing pass and replayed in the final pass, so
/// both passes produce instructions of identical length.
final class Choices {
  final Map<String, int> _values = {};
  bool replay = false;

  int decide(String key, int Function() compute) {
    if (replay) {
      final v = _values[key];
      if (v != null) return v;
    }
    return _values[key] = compute();
  }
}

/// Inputs for encoding one instruction.
final class EncodeContext {
  EncodeContext({
    required this.location,
    required this.segment,
    required this.finalPass,
    required this.choices,
    required this.segmentParagraph,
    this.inFarProc = false,
    this.longJcc = false,
    this.operandTexts = const [],
    this.model = CpuModel.i8086,
  });

  /// The operands as the student wrote them, for hints that quote them.
  final List<String> operandTexts;
  final CpuModel model;
  bool get is386 => model == CpuModel.i80386;

  /// Paragraph of a segment inside the image (for far jumps/calls).
  final int Function(String segment) segmentParagraph;

  /// Offset of the first byte of this instruction (after prefixes written by
  /// the caller have been accounted for).
  final int location;
  final String? segment;
  final bool finalPass;
  final Choices choices;
  final bool inFarProc;

  /// Encode a conditional jump as `J!cc +3 / JMP NEAR target`.
  final bool longJcc;
}

/// The bytes of one instruction.
final class Encoded {
  const Encoded(this.bytes, {this.relocations = const [], this.needsLongJcc = false});

  final List<int> bytes;

  /// Offsets inside [bytes] of 16-bit segment values needing EXE relocation.
  final List<int> relocations;

  /// A conditional jump did not reach its target; re-run with [EncodeContext.longJcc].
  final bool needsLongJcc;
}

/// Encodes 8086 instructions from parsed operands.
final class Encoder {
  const Encoder();

  static const aluOps = ['ADD', 'OR', 'ADC', 'SBB', 'AND', 'SUB', 'XOR', 'CMP'];
  static const shiftOps = {'ROL': 0, 'ROR': 1, 'RCL': 2, 'RCR': 3, 'SHL': 4, 'SAL': 4, 'SHR': 5, 'SAR': 7};
  static const unaryOps = {'NOT': 2, 'NEG': 3, 'MUL': 4, 'IMUL': 5, 'DIV': 6, 'IDIV': 7};
  static const jcc = {
    'JO': 0x70,
    'JNO': 0x71,
    'JB': 0x72,
    'JC': 0x72,
    'JNAE': 0x72,
    'JAE': 0x73,
    'JNB': 0x73,
    'JNC': 0x73,
    'JE': 0x74,
    'JZ': 0x74,
    'JNE': 0x75,
    'JNZ': 0x75,
    'JBE': 0x76,
    'JNA': 0x76,
    'JA': 0x77,
    'JNBE': 0x77,
    'JS': 0x78,
    'JNS': 0x79,
    'JP': 0x7A,
    'JPE': 0x7A,
    'JNP': 0x7B,
    'JPO': 0x7B,
    'JL': 0x7C,
    'JNGE': 0x7C,
    'JGE': 0x7D,
    'JNL': 0x7D,
    'JLE': 0x7E,
    'JNG': 0x7E,
    'JG': 0x7F,
    'JNLE': 0x7F,
  };
  static const loops = {'LOOPNE': 0xE0, 'LOOPNZ': 0xE0, 'LOOPE': 0xE1, 'LOOPZ': 0xE1, 'LOOP': 0xE2, 'JCXZ': 0xE3, 'JECXZ': 0xE3};
  static final setcc = {for (final entry in jcc.entries) 'SET${entry.key.substring(1)}': entry.value + 0x20};
  static const simple = {
    'AAA': [0x37], 'AAS': [0x3F], 'DAA': [0x27], 'DAS': [0x2F], 'CBW': [0x98],
    'CWD': [0x99], 'CLC': [0xF8], 'STC': [0xF9], 'CMC': [0xF5], 'CLD': [0xFC],
    'STD': [0xFD], 'CLI': [0xFA], 'STI': [0xFB], 'HLT': [0xF4], 'NOP': [0x90],
    'LAHF': [0x9F], 'SAHF': [0x9E], 'PUSHF': [0x9C], 'POPF': [0x9D],
    'WAIT': [0x9B], 'FWAIT': [0x9B], 'INTO': [0xCE], 'IRET': [0xCF],
    'MOVSB': [0xA4], 'MOVSW': [0xA5], 'CMPSB': [0xA6], 'CMPSW': [0xA7],
    'STOSB': [0xAA], 'STOSW': [0xAB], 'LODSB': [0xAC], 'LODSW': [0xAD],
    'SCASB': [0xAE], 'SCASW': [0xAF], 'XLATB': [0xD7], 'SALC': [0xD6],
    // 80186 additions that emu8086 accepts in its 8086 mode.
    'PUSHA': [0x60], 'POPA': [0x61],
  };

  /// No-operand 80386 forms: the 0x66 operand-size prefix makes the
  /// 16-bit instruction work on doublewords.
  static const simple386 = {
    'PUSHAD': [0x66, 0x60],
    'POPAD': [0x66, 0x61],
    'PUSHFD': [0x66, 0x9C],
    'POPFD': [0x66, 0x9D],
    'CWDE': [0x66, 0x98],
    'CDQ': [0x66, 0x99],
    'MOVSD': [0x66, 0xA5],
    'CMPSD': [0x66, 0xA7],
    'STOSD': [0x66, 0xAB],
    'LODSD': [0x66, 0xAD],
    'SCASD': [0x66, 0xAF],
  };

  static const prefixes = {'REP': 0xF3, 'REPE': 0xF3, 'REPZ': 0xF3, 'REPNE': 0xF2, 'REPNZ': 0xF2, 'LOCK': 0xF0};

  /// Every mnemonic the encoder accepts (for "did you mean" suggestions).
  static final Set<String> mnemonics = {
    ...aluOps,
    ...shiftOps.keys,
    ...unaryOps.keys,
    ...jcc.keys,
    ...loops.keys,
    ...setcc.keys,
    ...simple.keys,
    ...simple386.keys,
    ...prefixes.keys,
    'XADD',
    'PUSHW',
    'PUSHD',
    'MOV',
    'TEST',
    'XCHG',
    'LEA',
    'LDS',
    'LES',
    'PUSH',
    'POP',
    'INC',
    'DEC',
    'IN',
    'OUT',
    'INT',
    'JMP',
    'CALL',
    'RET',
    'RETN',
    'RETF',
    'AAM',
    'AAD',
    'XLAT',
    'MOVS',
    'CMPS',
    'STOS',
    'LODS',
    'SCAS',
    'MOVSX',
    'MOVZX',
  };

  Encoded encode(String mnemonic, List<AsmOperand> ops, EncodeContext ctx) {
    final w = _Writer(ctx);
    final m = mnemonic.toUpperCase();
    final aluIndex = aluOps.indexOf(m);
    final usesDoubleword = m == 'LEA'
        ? ops.firstOrNull is RegOperand && _size(ops.first) == 4
        : ops.any((o) => _size(o) == 4 || (m == 'PUSH' && o is ImmOperandSpec && o.size == 4));
    if (usesDoubleword && ctx.is386) {
      if (aluIndex < 0 &&
          !shiftOps.containsKey(m) &&
          !unaryOps.containsKey(m) &&
          !const {'MOV', 'MOVSX', 'MOVZX', 'TEST', 'XCHG', 'INC', 'DEC', 'LEA', 'PUSH', 'POP', 'XADD'}.contains(m)) {
        throw AsmError('asm.unsupported_386_form', '$m with a doubleword operand is outside the supported 80386 real-mode subset.');
      }
      w.bytes.add(0x66);
    }
    if (aluIndex >= 0) {
      _alu(w, aluIndex, _two(m, ops));
    } else if (simple.containsKey(m)) {
      _none(m, ops);
      w.bytes.addAll(simple[m]!);
    } else if (simple386[m] case final bytes?) {
      _none(m, ops);
      _requires386(w, m);
      w.bytes.addAll(bytes);
    } else if (shiftOps.containsKey(m)) {
      _shift(w, m, shiftOps[m]!, _two(m, ops));
    } else if (unaryOps.containsKey(m)) {
      if (ops.length != 1) {
        throw AsmError(
          'asm.operand_count',
          '$m takes one operand on the 8086.',
          hint: m == 'IMUL' || m == 'MUL' ? '$m multiplies AL or AX by the operand: $m BL.' : null,
        );
      }
      _group3(w, m, unaryOps[m]!, ops.single);
    } else if (jcc.containsKey(m) || loops.containsKey(m)) {
      _conditional(w, m, _one(m, ops));
    } else if (setcc[m] case final opcode?) {
      _requires386(w, m);
      final dst = _one(m, ops);
      final size = _size(dst);
      if ((dst is! RegOperand && dst is! MemOperandSpec) || (size != null && size != 1)) {
        throw AsmError('asm.operand_kind', '$m writes to a byte register or memory byte.', column: dst.column);
      }
      w.bytes.addAll([0x0F, opcode]);
      w.modrm(0, dst);
    } else {
      switch (m) {
        case 'MOV':
          _mov(w, _two(m, ops));
        case 'MOVSX' || 'MOVZX':
          _extend(w, m, _two(m, ops));
        case 'TEST':
          _test(w, _two(m, ops));
        case 'XCHG':
          _xchg(w, _two(m, ops));
        case 'LEA' || 'LDS' || 'LES':
          _lea(w, m, _two(m, ops));
        case 'PUSH':
          _push(w, _one(m, ops), dword: usesDoubleword);
        case 'PUSHW' || 'PUSHD':
          // MASM's explicit-size pushes of a number.
          final op = _one(m, ops);
          if (op is! ImmOperandSpec) throw AsmError('asm.operand_kind', '$m pushes a number.', column: op.column);
          if (m == 'PUSHD') {
            _requires386(w, m);
            w.bytes.add(0x66);
          }
          _push(w, op, dword: m == 'PUSHD');
        case 'XADD':
          _requires386(w, m);
          final (dst, src) = _two(m, ops);
          if (src is! RegOperand || dst is ImmOperandSpec || dst is SegRegOperand) {
            throw AsmError(
              'asm.operand_kind',
              'XADD needs a register or memory destination and a register source.',
              hint: 'XADD AX, BX',
              column: src.column,
            );
          }
          w.bytes.addAll([0x0F, src.width == 8 ? 0xC0 : 0xC1]);
          w.modrm(src.code, dst);
        case 'POP':
          _pop(w, _one(m, ops));
        case 'INC' || 'DEC':
          _incDec(w, m == 'DEC', _one(m, ops));
        case 'IN':
          _in(w, _two(m, ops));
        case 'OUT':
          _out(w, _two(m, ops));
        case 'INT':
          final v = _immValue(_one(m, ops), m);
          if (v.known && v.number == 3) {
            w.bytes.add(0xCC);
          } else {
            w.bytes.add(0xCD);
            w.imm(v, 8);
          }
        case 'AAM' || 'AAD':
          w.bytes.add(m == 'AAM' ? 0xD4 : 0xD5);
          w.imm(ops.isEmpty ? const Value(10) : _immValue(ops.single, m), 8);
        case 'RET' || 'RETN' || 'RETF':
          final far = m == 'RETF' || (m == 'RET' && ctx.inFarProc);
          if (ops.isEmpty) {
            w.bytes.add(far ? 0xCB : 0xC3);
          } else {
            w.bytes.add(far ? 0xCA : 0xC2);
            w.imm(_immValue(ops.single, m), 16);
          }
        case 'JMP' || 'CALL':
          _jumpOrCall(w, m, _one(m, ops));
        case 'XLAT':
          if (ops.isNotEmpty && ops.single is MemOperandSpec) {
            w.segmentPrefix(ops.single as MemOperandSpec);
          }
          w.bytes.add(0xD7);
        case 'MOVS' || 'CMPS' || 'STOS' || 'LODS' || 'SCAS':
          _stringWithOperands(w, m, ops);
        default:
          throw AsmError('asm.unknown_mnemonic', "'$mnemonic' is not an 8086 instruction.");
      }
    }
    return Encoded(w.bytes, relocations: w.relocations, needsLongJcc: w.needsLongJcc);
  }

  // ----------------------------------------------------------- operand helpers

  static (AsmOperand, AsmOperand) _two(String m, List<AsmOperand> ops) {
    if (ops.length != 2) {
      throw AsmError('asm.operand_count', '$m needs two operands (destination, source), found ${ops.length}.', hint: 'Example: $m AX, BX');
    }
    return (ops[0], ops[1]);
  }

  static AsmOperand _one(String m, List<AsmOperand> ops) {
    if (ops.length != 1) {
      throw AsmError('asm.operand_count', '$m needs exactly one operand, found ${ops.length}.');
    }
    return ops.single;
  }

  static void _none(String m, List<AsmOperand> ops) {
    if (ops.isNotEmpty) {
      throw AsmError('asm.operand_count', '$m takes no operands.', column: ops.first.column);
    }
  }

  static Value _immValue(AsmOperand op, String m) {
    if (op is ImmOperandSpec) return op.value;
    throw AsmError('asm.operand_kind', '$m needs a number here.', column: op.column);
  }

  static int? _size(AsmOperand o) => switch (o) {
    RegOperand(:final width) => width ~/ 8,
    SegRegOperand() => 2,
    MemOperandSpec() => o.effectiveSize,
    ImmOperandSpec() => null,
    FarImmOperand() => 4,
  };

  static String _describe(AsmOperand o) => switch (o) {
    RegOperand(:final name, :final width) => '$name is ${width == 8 ? 'a byte' : 'a word'}',
    MemOperandSpec(:final displacement) => "'${displacement.symbol?.name ?? 'memory'}' is ${_sizeName(o.effectiveSize)}",
    _ => 'the operand is ${_sizeName(_size(o))}',
  };

  static String _sizeName(int? size) => switch (size) {
    1 => 'a byte',
    2 => 'a word',
    4 => 'a double word',
    _ => 'of unknown size',
  };

  /// Width in bits of a two-operand instruction, checking both sides agree.
  static int _width(_Writer w, String m, AsmOperand a, AsmOperand b) {
    final texts = w.ctx.operandTexts;
    final sa = _size(a);
    final sb = _size(b);
    if (sa != null && sb != null && sa != sb) {
      throw AsmError(
        'asm.size_mismatch',
        'Sizes do not match: ${_describe(a)} but ${_describe(b)}.',
        hint: a is MemOperandSpec || b is MemOperandSpec
            ? 'Write BYTE PTR or WORD PTR on the memory operand to choose the size.'
            : 'Use registers of the same size (AL with BL, AX with BX).',
        column: b.column,
      );
    }
    final s = sa ?? sb;
    if (s == null) {
      final mem = a is MemOperandSpec ? a : b;
      final example = mem is MemOperandSpec ? _memText(mem) : '[BX]';
      final hint = texts.length == 2
          ? 'Write $m BYTE PTR ${texts[0]}, ${texts[1]} or WORD PTR.'
          : 'Write BYTE PTR or WORD PTR before $example.';
      throw AsmError(
        'asm.size_unknown',
        'Size is unknown: the CPU cannot tell if $example is a byte or a word.',
        hint: hint,
        column: a.column,
      );
    }
    if (s == 4 && !w.ctx.is386) {
      throw AsmError('asm.size_dword', '$m cannot work on a double word at once.', hint: 'Use WORD PTR on each half.', column: a.column);
    }
    return s * 8;
  }

  static String _memText(MemOperandSpec m) {
    final parts = [if (m.base != null) m.base!.label, if (m.index != null) m.index!.label];
    if (parts.isEmpty) return m.displacement.symbol?.name ?? '[address]';
    return '[${parts.join('+')}]';
  }

  // ----------------------------------------------------------------- families

  void _alu(_Writer w, int op, (AsmOperand, AsmOperand) ops) {
    final (dst, src) = ops;
    _rejectSegment(dst, aluOps[op]);
    _rejectSegment(src, aluOps[op]);
    if (dst is ImmOperandSpec) {
      throw AsmError(
        'asm.destination_number',
        'The destination of ${aluOps[op]} cannot be a number.',
        hint: 'Put the result in a register or memory: ${aluOps[op]} AX, ...',
        column: dst.column,
      );
    }
    if (src is ImmOperandSpec) {
      final width = _width(w, aluOps[op], dst, src);
      if (dst is RegOperand && dst.isAccumulator) {
        w.bytes.add(op * 8 + (width == 8 ? 4 : 5));
        w.imm(src.value, width);
        return;
      }
      if (width != 8) {
        final short = w.ctx.choices.decide('imm8', () {
          final v = src.value;
          return v.known && !v.isSegmentBase && _fitsSigned8(v.number) ? 1 : 0;
        });
        if (short == 1) {
          w.bytes.add(0x83);
          w.modrm(op, dst);
          w.bytes.add(src.value.number & 0xFF);
          return;
        }
      }
      w.bytes.add(width == 8 ? 0x80 : 0x81);
      w.modrm(op, dst);
      w.imm(src.value, width);
      return;
    }
    _regMem(w, aluOps[op], op * 8, dst, src);
  }

  /// reg, r/m or r/m, reg with the direction bit; reg, reg uses d = 1.
  void _regMem(_Writer w, String m, int base, AsmOperand dst, AsmOperand src) {
    final width = _width(w, m, dst, src);
    final wbit = width == 8 ? 0 : 1;
    if (dst is RegOperand) {
      if (src is! RegOperand && src is! MemOperandSpec) _badOperand(m, src);
      w.bytes.add(base + 2 + wbit);
      w.modrm(dst.code, src);
      return;
    }
    if (dst is MemOperandSpec) {
      if (src is MemOperandSpec) _memToMem(m, src);
      if (src is! RegOperand) _badOperand(m, src);
      w.bytes.add(base + wbit);
      w.modrm(src.code, dst);
      return;
    }
    _badOperand(m, dst);
  }

  void _mov(_Writer w, (AsmOperand, AsmOperand) ops) {
    final (dst, src) = ops;
    if (dst is SegRegOperand) {
      if (dst.seg == SegReg.cs) {
        throw AsmError(
          'asm.cs_destination',
          'CS cannot be loaded with MOV.',
          hint: 'Use a far JMP or far CALL to change CS.',
          column: dst.column,
        );
      }
      if (src is ImmOperandSpec) {
        throw AsmError(
          'asm.segment_immediate',
          "Segment registers can't take a number directly. Load it into a "
              'general register first.',
          hint:
              'MOV AX, ${w.ctx.operandTexts.length == 2 ? w.ctx.operandTexts[1] : _immText(src)} '
              'then MOV ${dst.seg.label}, AX',
          column: src.column,
        );
      }
      if (src is SegRegOperand) {
        throw AsmError(
          'asm.segment_to_segment',
          "One segment register can't be copied straight into another.",
          hint: 'MOV AX, ${src.seg.label} then MOV ${dst.seg.label}, AX',
          column: src.column,
        );
      }
      _width(w, 'MOV', dst, src);
      w.bytes.add(0x8E);
      w.modrm(dst.seg.index, src);
      return;
    }
    if (src is SegRegOperand) {
      _width(w, 'MOV', dst, src);
      if (dst is ImmOperandSpec) _badOperand('MOV', dst);
      w.bytes.add(0x8C);
      w.modrm(src.seg.index, dst);
      return;
    }
    if (dst is ImmOperandSpec) {
      throw AsmError(
        'asm.destination_number',
        'You cannot MOV into a number.',
        hint: 'The destination comes first: MOV AX, 5',
        column: dst.column,
      );
    }
    if (src is ImmOperandSpec) {
      final width = _width(w, 'MOV', dst, src);
      if (dst is RegOperand) {
        w.bytes.add((width == 8 ? 0xB0 : 0xB8) + dst.code);
        w.imm(src.value, width);
        return;
      }
      w.bytes.add(width == 8 ? 0xC6 : 0xC7);
      w.modrm(0, dst);
      w.imm(src.value, width);
      return;
    }
    if (dst is MemOperandSpec && src is MemOperandSpec) _memToMem('MOV', src);
    // Accumulator <-> direct address short forms.
    if (dst is RegOperand && dst.isAccumulator && src is MemOperandSpec && src.isDirect) {
      final width = _width(w, 'MOV', dst, src);
      w.segmentPrefix(src);
      w.bytes.add(width == 8 ? 0xA0 : 0xA1);
      w.word(src.displacement);
      return;
    }
    if (src is RegOperand && src.isAccumulator && dst is MemOperandSpec && dst.isDirect) {
      final width = _width(w, 'MOV', dst, src);
      w.segmentPrefix(dst);
      w.bytes.add(width == 8 ? 0xA2 : 0xA3);
      w.word(dst.displacement);
      return;
    }
    _regMem(w, 'MOV', 0x88, dst, src);
  }

  void _test(_Writer w, (AsmOperand, AsmOperand) ops) {
    var (dst, src) = ops;
    _rejectSegment(dst, 'TEST');
    _rejectSegment(src, 'TEST');
    if (src is ImmOperandSpec) {
      final width = _width(w, 'TEST', dst, src);
      if (dst is RegOperand && dst.isAccumulator) {
        w.bytes.add(width == 8 ? 0xA8 : 0xA9);
      } else {
        w.bytes.add(width == 8 ? 0xF6 : 0xF7);
        w.modrm(0, dst);
      }
      w.imm(src.value, width);
      return;
    }
    if (dst is RegOperand && src is MemOperandSpec) (dst, src) = (src, dst);
    final width = _width(w, 'TEST', dst, src);
    if (src is! RegOperand) _badOperand('TEST', src);
    if (dst is MemOperandSpec && src is MemOperandSpec) _memToMem('TEST', src);
    w.bytes.add(width == 8 ? 0x84 : 0x85);
    w.modrm(src.code, dst);
  }

  void _xchg(_Writer w, (AsmOperand, AsmOperand) ops) {
    var (a, b) = ops;
    _rejectSegment(a, 'XCHG');
    _rejectSegment(b, 'XCHG');
    final width = _width(w, 'XCHG', a, b);
    if (a is RegOperand && b is RegOperand && width == 16 && (a.isAccumulator || b.isAccumulator)) {
      w.bytes.add(0x90 + (a.isAccumulator ? b.code : a.code));
      return;
    }
    if (a is! RegOperand) (a, b) = (b, a);
    if (a is! RegOperand) {
      throw AsmError(
        'asm.mem_to_mem',
        'XCHG needs at least one register.',
        hint: 'Load one value into a register first.',
        column: a.column,
      );
    }
    if (b is ImmOperandSpec) _badOperand('XCHG', b);
    w.bytes.add(width == 8 ? 0x86 : 0x87);
    if (b is RegOperand) {
      w.modrm(b.code, a); // MASM: reg field = second register
    } else {
      w.modrm(a.code, b);
    }
  }

  void _extend(_Writer w, String m, (AsmOperand, AsmOperand) ops) {
    final (dst, src) = ops;
    if (!w.ctx.is386) throw AsmError('asm.requires_386', '$m requires the 80386 setting.');
    final sourceSize = _size(src);
    if (dst is! RegOperand ||
        dst.width == 8 ||
        (src is! RegOperand && src is! MemOperandSpec) ||
        sourceSize == null ||
        sourceSize >= dst.width ~/ 8) {
      throw AsmError(
        'asm.operand_kind',
        '$m needs a wider destination register and a BYTE or WORD register or memory source.',
        column: src.column,
      );
    }
    w.bytes.addAll([0x0F, (m == 'MOVSX' ? 0xBE : 0xB6) + (sourceSize - 1)]);
    w.modrm(dst.code, src);
  }

  void _lea(_Writer w, String m, (AsmOperand, AsmOperand) ops) {
    final (dst, src) = ops;
    if (dst is! RegOperand || (dst.width != 16 && !(m == 'LEA' && dst.width == 32))) {
      throw AsmError(
        'asm.operand_kind',
        '$m needs a 16-bit register first.',
        hint: '$m SI, ${m == 'LEA' ? 'msg' : 'pointer'}',
        column: dst.column,
      );
    }
    if (src is! MemOperandSpec) {
      throw AsmError(
        'asm.operand_kind',
        '$m needs a memory operand second.',
        hint: m == 'LEA' ? 'LEA takes the address of a variable: LEA SI, msg (or MOV SI, OFFSET msg).' : null,
        column: src.column,
      );
    }
    w.bytes.add(switch (m) {
      'LEA' => 0x8D,
      'LDS' => 0xC5,
      _ => 0xC4,
    });
    w.modrm(dst.code, src);
  }

  void _push(_Writer w, AsmOperand op, {bool dword = false}) {
    switch (op) {
      case RegOperand(:final r16?):
        w.bytes.add(0x50 + r16.index);
      case RegOperand():
        throw AsmError(
          'asm.push_byte',
          'PUSH works on words; ${op.name} is a byte.',
          hint: 'Push the whole register: PUSH ${op.r8!.parent.label}',
          column: op.column,
        );
      case SegRegOperand(:final seg):
        w.bytes.add(0x06 + seg.index * 8);
      case MemOperandSpec():
        final size = op.effectiveSize ?? 2;
        if (size != 2 && !(size == 4 && w.ctx.is386)) {
          throw AsmError('asm.push_byte', 'PUSH works on words only.', hint: 'Use WORD PTR.', column: op.column);
        }
        w.bytes.add(0xFF);
        w.modrm(6, op);
      case ImmOperandSpec(:final value):
        // PUSH immediate (80186+, accepted by emu8086): the short form
        // pushes a sign-extended byte.
        final short = w.ctx.choices.decide('push-imm8', () {
          return value.known && !value.isSegmentBase && _fitsSigned8(value.number) ? 1 : 0;
        });
        if (short == 1) {
          w.bytes.addAll([0x6A, value.number & 0xFF]);
        } else {
          w.bytes.add(0x68);
          w.imm(value, dword ? 32 : 16);
        }
      case FarImmOperand():
        throw AsmError(
          'asm.push_immediate',
          'PUSH cannot take a segment:offset pair.',
          hint: 'Push the segment and the offset separately.',
          column: op.column,
        );
    }
  }

  void _pop(_Writer w, AsmOperand op) {
    switch (op) {
      case RegOperand(:final r16?):
        w.bytes.add(0x58 + r16.index);
      case SegRegOperand(:final seg):
        if (seg == SegReg.cs) {
          throw AsmError('asm.cs_destination', 'POP CS is not allowed.', hint: 'Use RETF or a far JMP to change CS.', column: op.column);
        }
        w.bytes.add(0x07 + seg.index * 8);
      case MemOperandSpec():
        w.bytes.add(0x8F);
        w.modrm(0, op);
      default:
        throw AsmError('asm.operand_kind', 'POP needs a 16-bit register or memory word.', column: op.column);
    }
  }

  void _incDec(_Writer w, bool dec, AsmOperand op) {
    final m = dec ? 'DEC' : 'INC';
    if (op is RegOperand && op.width != 8) {
      w.bytes.add((dec ? 0x48 : 0x40) + op.code);
      return;
    }
    if (op is ImmOperandSpec || op is SegRegOperand) _badOperand(m, op);
    final size = _size(op);
    if (size == null) {
      throw AsmError(
        'asm.size_unknown',
        'Size is unknown: is ${_memText(op as MemOperandSpec)} a byte or a word?',
        hint: '$m BYTE PTR ${_memText(op)} or $m WORD PTR ${_memText(op)}',
        column: op.column,
      );
    }
    w.bytes.add(size == 1 ? 0xFE : 0xFF);
    w.modrm(dec ? 1 : 0, op);
  }

  void _group3(_Writer w, String m, int ext, AsmOperand op) {
    if (op is ImmOperandSpec) {
      throw AsmError(
        'asm.operand_kind',
        '$m cannot take a number on the 8086.',
        hint: 'MOV BL, ${_immText(op)} then $m BL',
        column: op.column,
      );
    }
    _rejectSegment(op, m);
    final size = _size(op);
    if (size == null) {
      throw AsmError('asm.size_unknown', 'Size is unknown for $m.', hint: '$m BYTE PTR ... or $m WORD PTR ...', column: op.column);
    }
    w.bytes.add(size == 1 ? 0xF6 : 0xF7);
    w.modrm(ext, op);
  }

  void _shift(_Writer w, String m, int ext, (AsmOperand, AsmOperand) ops) {
    final (dst, count) = ops;
    _rejectSegment(dst, m);
    final size = _size(dst);
    if (size == null) {
      throw AsmError('asm.size_unknown', 'Size is unknown for $m.', hint: '$m BYTE PTR ..., 1 or $m WORD PTR ..., 1', column: dst.column);
    }
    final bool byCl;
    if (count is RegOperand && count.r8 == Reg8.cl) {
      byCl = true;
    } else if (count is ImmOperandSpec && count.value.known && count.value.number == 1) {
      byCl = false;
    } else if (count is ImmOperandSpec) {
      // Count as a number (80186+; emu8086 accepts it in 8086 mode too).
      w.bytes.add(size == 1 ? 0xC0 : 0xC1);
      w.modrm(ext, dst);
      w.imm(count.value, 8);
      return;
    } else {
      throw AsmError(
        'asm.shift_count',
        'The 8086 can only shift by 1 or by CL.',
        hint: count is ImmOperandSpec ? 'MOV CL, ${_immText(count)} then $m ..., CL' : 'Put the count in CL.',
        column: count.column,
      );
    }
    w.bytes.add((size == 1 ? 0xD0 : 0xD1) + (byCl ? 2 : 0));
    w.modrm(ext, dst);
  }

  void _in(_Writer w, (AsmOperand, AsmOperand) ops) {
    final (dst, port) = ops;
    if (dst is! RegOperand || !dst.isAccumulator) {
      throw AsmError('asm.operand_kind', 'IN reads into AL or AX only.', hint: 'IN AL, DX', column: dst.column);
    }
    _port(w, dst.width, port, 0xE4, 0xEC);
  }

  void _out(_Writer w, (AsmOperand, AsmOperand) ops) {
    final (port, src) = ops;
    if (src is! RegOperand || !src.isAccumulator) {
      throw AsmError('asm.operand_kind', 'OUT writes from AL or AX only.', hint: 'OUT DX, AL', column: src.column);
    }
    _port(w, src.width, port, 0xE6, 0xEE);
  }

  void _port(_Writer w, int width, AsmOperand port, int immOp, int dxOp) {
    final wbit = width == 16 ? 1 : 0;
    if (port is RegOperand && port.r16 == Reg16.dx) {
      w.bytes.add(dxOp + wbit);
      return;
    }
    if (port is ImmOperandSpec) {
      final v = port.value;
      if (v.known && (v.number < 0 || v.number > 0xFF)) {
        throw AsmError(
          'asm.port_range',
          'Port ${v.number} is above 255.',
          hint: 'MOV DX, ${v.number} and use DX as the port.',
          column: port.column,
        );
      }
      w.bytes.add(immOp + wbit);
      w.imm(v, 8);
      return;
    }
    throw AsmError('asm.operand_kind', 'The port must be a number 0–255 or DX.', column: port.column);
  }

  /// `MOVS dest, src` style: the operands only give the size and the source
  /// segment override; the addresses are always DS:SI and ES:DI.
  void _stringWithOperands(_Writer w, String m, List<AsmOperand> ops) {
    final size = ops.map(_size).whereType<int>().firstOrNull;
    if (size == null || size > 2) {
      throw AsmError('asm.size_unknown', 'Size is unknown for $m.', hint: 'Use ${m}B or ${m}W.');
    }
    final sourceIndex = switch (m) {
      'MOVS' || 'CMPS' => 1,
      'LODS' => 0,
      _ => -1,
    };
    w.bytes.add(simple['$m${size == 1 ? 'B' : 'W'}']!.single);
    if (sourceIndex >= 0 && sourceIndex < ops.length) {
      final source = ops[sourceIndex];
      if (source is MemOperandSpec) w.segmentPrefix(source);
    }
  }

  // ---------------------------------------------------------------- jumps

  void _requires386(_Writer w, String mnemonic) {
    if (!w.ctx.is386) {
      throw AsmError('asm.requires_386', '$mnemonic requires the 80386 setting.');
    }
  }

  void _conditional(_Writer w, String m, AsmOperand op) {
    final target = _target(op, m);
    final isLoop = loops.containsKey(m);
    final opcode = isLoop ? loops[m]! : jcc[m]!;
    _sameSegment(w, target, m, op);
    if (!isLoop && op.distance != Distance.short && (w.ctx.longJcc || op.distance == Distance.near)) {
      if (w.ctx.is386) {
        w.bytes.addAll([0x0F, opcode + 0x10]);
        w.rel16(target, 4);
      } else {
        // Inverted condition over a near JMP on the 8086.
        w.bytes.addAll([opcode ^ 1, 3, 0xE9]);
        w.rel16(target, 5);
      }
      return;
    }
    final wideCount = m == 'JECXZ';
    if (wideCount) {
      _requires386(w, m);
      w.bytes.add(0x67);
    }
    w.bytes.add(opcode);
    final rel = target.number - (w.ctx.location + (wideCount ? 3 : 2));
    if (target.known && (rel < -128 || rel > 127)) {
      if (!w.ctx.finalPass) {
        w.bytes.add(0);
        return;
      }
      if (!isLoop && op.distance != Distance.short) {
        w.needsLongJcc = true;
        w.bytes.add(0);
        return;
      }
      throw AsmError(
        'asm.jump_out_of_range',
        '$m can only reach 128 bytes back or 127 forward; the target is $rel bytes away.',
        hint: op.distance == Distance.short
            ? 'Remove SHORT to allow a longer jump.'
            : 'Jump over a JMP: $m near_label / JMP skip / near_label: JMP target',
        column: op.column,
      );
    }
    w.bytes.add(target.known ? rel & 0xFF : 0);
  }

  void _jumpOrCall(_Writer w, String m, AsmOperand op) {
    final call = m == 'CALL';
    if (op is FarImmOperand) {
      w.bytes.add(call ? 0x9A : 0xEA);
      w.word(op.offset);
      // A typed-in segment is absolute; only SEG / segment names relocate.
      w.word(op.segment);
      return;
    }
    if (op is RegOperand) {
      if (op.width != 16) {
        throw AsmError('asm.operand_kind', '$m through a register needs a 16-bit register.', column: op.column);
      }
      w.bytes.add(0xFF);
      w.modrm(call ? 2 : 4, op);
      return;
    }
    if (op is MemOperandSpec && _isIndirect(op)) {
      final far = op.distance == Distance.far || op.effectiveSize == 4;
      w.bytes.add(0xFF);
      w.modrm(call ? (far ? 3 : 2) : (far ? 5 : 4), op);
      return;
    }
    final target = _target(op, m);
    final symbol = target.symbol;
    final otherSegment = target.segment != null && w.ctx.segment != null && target.segment != w.ctx.segment;
    final far = op.distance == Distance.far || otherSegment || (call && symbol != null && symbol.far);
    if (far) {
      final segment = target.segment ?? w.ctx.segment;
      w.bytes.add(call ? 0x9A : 0xEA);
      w.word(target);
      w.segmentWord(Value(segment == null ? 0 : w.ctx.segmentParagraph(segment), known: target.known));
      return;
    }
    if (call) {
      w.bytes.add(0xE8);
      w.rel16(target, 3);
      return;
    }
    final form = w.ctx.choices.decide('jmp', () {
      if (op.distance == Distance.short) return 0;
      if (op.distance == Distance.near) return 1;
      final rel = target.number - (w.ctx.location + 2);
      return target.known && rel >= -128 && rel <= 127 ? 0 : 1;
    });
    if (form == 0) {
      final rel = target.number - (w.ctx.location + 2);
      if (w.ctx.finalPass && (rel < -128 || rel > 127)) {
        throw AsmError(
          'asm.jump_out_of_range',
          'JMP SHORT can only reach 128 bytes back or 127 forward; the target is $rel bytes away.',
          hint: 'Remove SHORT so a near jump is used.',
          column: op.column,
        );
      }
      w.bytes
        ..add(0xEB)
        ..add(target.known ? rel & 0xFF : 0);
      return;
    }
    w.bytes.add(0xE9);
    w.rel16(target, 3);
  }

  /// A memory operand that means "jump to the address stored here".
  static bool _isIndirect(MemOperandSpec op) {
    if (!op.isDirect) return true;
    if (op.segmentOverride != null) return true;
    final s = op.displacement.symbol;
    return s != null && s.kind == SymbolKind.variable;
  }

  static Value _target(AsmOperand op, String m) => switch (op) {
    ImmOperandSpec(:final value) => value,
    MemOperandSpec(:final displacement) when op.isDirect => displacement,
    _ => throw AsmError('asm.operand_kind', '$m needs a label to jump to.', hint: '$m some_label', column: op.column),
  };

  static void _sameSegment(_Writer w, Value target, String m, AsmOperand op) {
    if (target.segment != null && w.ctx.segment != null && target.segment != w.ctx.segment) {
      throw AsmError('asm.jump_other_segment', '$m cannot jump to another segment.', hint: 'Use a far JMP.', column: op.column);
    }
  }

  // ---------------------------------------------------------------- errors

  static void _rejectSegment(AsmOperand op, String m) {
    if (op is SegRegOperand) {
      throw AsmError(
        'asm.segment_operand',
        '$m cannot use the segment register ${op.seg.label}.',
        hint: 'Copy it to a general register: MOV AX, ${op.seg.label}',
        column: op.column,
      );
    }
  }

  static Never _memToMem(String m, AsmOperand src) => throw AsmError(
    'asm.mem_to_mem',
    '$m cannot use two memory operands at once.',
    hint: 'Load one of them into a register first: MOV AX, source / $m destination, AX',
    column: src.column,
  );

  static Never _badOperand(String m, AsmOperand op) =>
      throw AsmError('asm.operand_kind', 'This operand cannot be used with $m.', column: op.column);

  static String _immText(ImmOperandSpec op) => op.value.known ? hexText(op.value.number & 0xFFFF) : 'value';

  static bool _fitsSigned8(int v) {
    final x = v & 0xFFFF;
    return x <= 0x7F || x >= 0xFF80;
  }
}

/// Byte sink with helpers for ModRM, immediates and relocations.
final class _Writer {
  _Writer(this.ctx);
  final EncodeContext ctx;
  final List<int> bytes = [];
  final List<int> relocations = [];
  bool needsLongJcc = false;

  void imm(Value v, int width) {
    if (v.known && !v.isSegmentBase) {
      final n = v.number;
      final ok = switch (width) {
        8 => n >= -128 && n <= 0xFF,
        32 => n >= -0x80000000 && n <= 0xFFFFFFFF,
        _ => n >= -32768 && n <= 0xFFFF,
      };
      if (!ok) {
        throw AsmError(
          'asm.value_too_large',
          '${v.number} does not fit in ${width == 8 ? 'a byte (0–255)' : 'a word (0–65535)'}.',
          hint: width == 8 ? 'Use a 16-bit register such as AX.' : null,
        );
      }
    }
    if (v.isSegmentBase) relocations.add(bytes.length);
    final n = v.known ? v.number : 0;
    for (var byte = 0; byte < width ~/ 8; byte++) {
      bytes.add((n >>> (byte * 8)) & 0xFF);
    }
  }

  void word(Value v) {
    if (v.isSegmentBase) relocations.add(bytes.length);
    final n = v.known ? v.number : 0;
    bytes
      ..add(n & 0xFF)
      ..add((n >> 8) & 0xFF);
  }

  void segmentWord(Value v) {
    relocations.add(bytes.length);
    final n = v.known ? v.number : 0;
    bytes
      ..add(n & 0xFF)
      ..add((n >> 8) & 0xFF);
  }

  void rel16(Value target, int length) {
    final rel = target.known ? target.number - (ctx.location + length) : 0;
    bytes
      ..add(rel & 0xFF)
      ..add((rel >> 8) & 0xFF);
  }

  /// Emits a segment-override prefix when it differs from the default.
  void segmentPrefix(MemOperandSpec m) {
    final o = m.segmentOverride;
    if (o != null && o != m.defaultSegment) bytes.insert(0, 0x26 + o.index * 8);
  }

  void _modrm32(int reg, MemOperandSpec m) {
    bytes.insert(0, 0x67);
    final base = m.base;
    final index = m.index;
    final needsSib = index != null || base == Reg16.sp;
    final disp = m.displacement;
    final mod = ctx.choices.decide('disp32', () {
      if (base == null) return 0;
      if (!m.hasDisplacement || (disp.known && disp.number == 0 && !disp.isAddress)) return base == Reg16.bp ? 1 : 0;
      if (disp.known && !disp.isAddress && disp.number >= -128 && disp.number <= 127) return 1;
      return 2;
    });
    final rm = needsSib ? 4 : (base?.index ?? 5);
    bytes.add((mod << 6) | (reg << 3) | rm);
    if (needsSib) bytes.add(((m.indexScale.bitLength - 1) << 6) | ((index?.index ?? 4) << 3) | (base?.index ?? 5));
    if (base == null || mod == 2) {
      imm(disp, 32);
    } else if (mod == 1) {
      bytes.add(disp.number & 0xFF);
    }
  }

  static const _rmTable = {'BX+SI': 0, 'BX+DI': 1, 'BP+SI': 2, 'BP+DI': 3, 'SI': 4, 'DI': 5, 'BP': 6, 'BX': 7};

  void modrm(int reg, AsmOperand rm) {
    if (rm is RegOperand) {
      bytes.add(0xC0 | (reg << 3) | rm.code);
      return;
    }
    if (rm is SegRegOperand || rm is ImmOperandSpec || rm is FarImmOperand) {
      throw AsmError('asm.operand_kind', 'This operand must be a register or memory.', column: rm.column);
    }
    final m = rm as MemOperandSpec;
    segmentPrefix(m);
    if (m.addressWidth == 32) {
      _modrm32(reg, m);
      return;
    }
    if (m.isDirect) {
      bytes.add((reg << 3) | 6);
      word(m.displacement);
      return;
    }
    final key = [if (m.base != null) m.base!.label, if (m.index != null) m.index!.label].join('+');
    final code = _rmTable[key]!;
    final d = m.displacement;
    final mode = ctx.choices.decide('disp', () {
      if (!m.hasDisplacement || (d.known && d.number == 0 && !d.isAddress)) {
        return code == 6 ? 1 : 0; // [BP] needs an explicit 0 displacement
      }
      if (d.known && !d.isAddress && d.number >= -128 && d.number <= 127) return 1;
      return 2;
    });
    bytes.add((mode << 6) | (reg << 3) | code);
    final n = d.known ? d.number : 0;
    if (mode == 1) {
      bytes.add(n & 0xFF);
    } else if (mode == 2) {
      bytes
        ..add(n & 0xFF)
        ..add((n >> 8) & 0xFF);
    }
  }
}
