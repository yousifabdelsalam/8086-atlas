import 'package:emu_core/emu_core.dart';

import 'diagnostic.dart';
import 'encoder.dart';
import 'expression.dart';
import 'operands.dart';
import 'symbols.dart';

/// Encodes x86-64 instructions for 64-bit mode (the "x86-64 (Core i9)"
/// setting), byte for byte as NASM does in `BITS 64` without `DEFAULT REL`:
///
/// * operand size: 32 by default, 64 with REX.W, 16 with a 66h prefix;
/// * R8–R15, SPL–DIL and the upper registers through REX.R/X/B;
/// * PUSH/POP/CALL/RET work on 8 bytes; there is no 16-bit addressing;
/// * `[variable]` is an absolute 32-bit address (ModRM 04, SIB 25);
/// * near jumps and calls are rel8 / rel32 (no rel16).
final class Encoder64 {
  const Encoder64();

  static const _alu = Encoder.aluOps;
  static const _shifts = Encoder.shiftOps;
  static const _unary = Encoder.unaryOps;

  static const _simple = <String, List<int>>{
    'CLC': [0xF8],
    'STC': [0xF9],
    'CMC': [0xF5],
    'CLD': [0xFC],
    'STD': [0xFD],
    'CLI': [0xFA],
    'STI': [0xFB],
    'HLT': [0xF4],
    'NOP': [0x90],
    'LAHF': [0x9F],
    'SAHF': [0x9E],
    'WAIT': [0x9B],
    'FWAIT': [0x9B],
    'XLATB': [0xD7],
    'CBW': [0x66, 0x98],
    'CWDE': [0x98],
    'CDQE': [0x48, 0x98],
    'CWD': [0x66, 0x99],
    'CDQ': [0x99],
    'CQO': [0x48, 0x99],
    'PUSHF': [0x9C],
    'PUSHFQ': [0x9C],
    'POPF': [0x9D],
    'POPFQ': [0x9D],
    'MOVSB': [0xA4],
    'MOVSW': [0x66, 0xA5],
    'MOVSD': [0xA5],
    'MOVSQ': [0x48, 0xA5],
    'CMPSB': [0xA6],
    'CMPSW': [0x66, 0xA7],
    'CMPSD': [0xA7],
    'CMPSQ': [0x48, 0xA7],
    'STOSB': [0xAA],
    'STOSW': [0x66, 0xAB],
    'STOSD': [0xAB],
    'STOSQ': [0x48, 0xAB],
    'LODSB': [0xAC],
    'LODSW': [0x66, 0xAD],
    'LODSD': [0xAD],
    'LODSQ': [0x48, 0xAD],
    'SCASB': [0xAE],
    'SCASW': [0x66, 0xAF],
    'SCASD': [0xAF],
    'SCASQ': [0x48, 0xAF],
  };

  /// Real instructions that do not exist in 64-bit mode.
  static const _invalid = {
    'AAA',
    'AAS',
    'DAA',
    'DAS',
    'AAM',
    'AAD',
    'INTO',
    'PUSHA',
    'POPA',
    'PUSHAD',
    'POPAD',
    'PUSHFD',
    'POPFD',
    'LDS',
    'LES',
    'SALC',
    'JCXZ',
    'IRET',
    'RETF',
    'PUSHD',
  };

  static final Set<String> mnemonics = {
    ..._alu,
    ..._shifts.keys,
    ..._unary.keys,
    ...Encoder.jcc.keys,
    'LOOP',
    'LOOPE',
    'LOOPZ',
    'LOOPNE',
    'LOOPNZ',
    'JECXZ',
    'JRCXZ',
    ...Encoder.setcc.keys,
    ..._simple.keys,
    ...Encoder.prefixes.keys,
    ..._invalid,
    'MOV',
    'MOVSX',
    'MOVZX',
    'MOVSXD',
    'TEST',
    'XCHG',
    'XADD',
    'LEA',
    'PUSH',
    'POP',
    'PUSHW',
    'INC',
    'DEC',
    'IN',
    'OUT',
    'INT',
    'JMP',
    'CALL',
    'RET',
    'RETN',
    'XLAT',
    'MOVS',
    'CMPS',
    'STOS',
    'LODS',
    'SCAS',
  };

  Encoded encode(String mnemonic, List<AsmOperand> ops, EncodeContext ctx) {
    final m = mnemonic.toUpperCase();
    if (_invalid.contains(m)) {
      throw AsmError(
        'asm.invalid_x64',
        '$m does not exist in 64-bit mode.',
        hint: switch (m) {
          'PUSHA' || 'POPA' || 'PUSHAD' || 'POPAD' => 'Push or pop the registers one by one.',
          'JCXZ' => 'Use JRCXZ (or JECXZ).',
          'PUSHFD' || 'POPFD' => 'Use PUSHFQ / POPFQ.',
          'LDS' || 'LES' => 'Segments are not used in 64-bit mode: load the address with MOV or LEA.',
          _ => null,
        },
      );
    }
    for (final o in ops) {
      if (o is SegRegOperand) {
        throw AsmError(
          'asm.x64_segment',
          'Segment registers are not used in 64-bit mode (all bases are 0).',
          hint: 'Addresses are flat: use the variable or register directly.',
          column: o.column,
        );
      }
      if (o is FarImmOperand) {
        throw AsmError('asm.invalid_x64', 'Far segment:offset jumps do not exist in 64-bit mode.', column: o.column);
      }
    }
    final w = _W(ctx);
    final alu = _alu.indexOf(m);
    if (alu >= 0) {
      _aluOp(w, m, alu, ops);
    } else if (_simple[m] case final bytes?) {
      _none(m, ops);
      w.raw(bytes);
    } else if (_shifts[m] case final ext?) {
      _shift(w, m, ext, ops);
    } else if (_unary[m] case final ext?) {
      final op = _one(m, ops);
      if (op is ImmOperandSpec) throw AsmError('asm.operand_kind', '$m needs a register or memory operand.', column: op.column);
      final size = _bytes(w, m, op, null);
      w.op(size, [size == 1 ? 0xF6 : 0xF7]);
      w.modrm(ext, op);
    } else if (Encoder.jcc.containsKey(m)) {
      _jcc(w, m, _one(m, ops));
    } else if (const {'LOOP', 'LOOPE', 'LOOPZ', 'LOOPNE', 'LOOPNZ', 'JECXZ', 'JRCXZ'}.contains(m)) {
      _loop(w, m, _one(m, ops));
    } else if (Encoder.setcc[m] case final opcode?) {
      final dst = _one(m, ops);
      if (dst is ImmOperandSpec || (_size(dst) ?? 1) != 1) {
        throw AsmError('asm.operand_kind', '$m writes a byte register or memory byte.', column: dst.column);
      }
      w.raw([0x0F, opcode]);
      w.modrm(0, dst);
    } else {
      switch (m) {
        case 'MOV':
          _mov(w, ops);
        case 'MOVSX' || 'MOVZX' || 'MOVSXD':
          _extend(w, m, ops);
        case 'TEST':
          _test(w, ops);
        case 'XCHG':
          _xchg(w, ops);
        case 'XADD':
          final (dst, src) = _two(m, ops);
          if (src is! RegOperand || dst is ImmOperandSpec) {
            throw AsmError('asm.operand_kind', 'XADD needs a register or memory destination and a register source.', column: src.column);
          }
          final size = _bytes(w, m, dst, src);
          w.op(size, [0x0F, size == 1 ? 0xC0 : 0xC1]);
          w.modrm(src.code, dst, regOp: src);
        case 'LEA':
          final (dst, src) = _two(m, ops);
          if (dst is! RegOperand || dst.width == 8 || src is! MemOperandSpec) {
            throw AsmError('asm.operand_kind', 'LEA needs a register and a memory operand.', hint: 'LEA RSI, msg', column: dst.column);
          }
          w.op(dst.width ~/ 8, [0x8D]);
          w.modrm(dst.code, src, regOp: dst);
        case 'PUSH' || 'PUSHW':
          _push(w, m, _one(m, ops));
        case 'POP':
          _pop(w, _one(m, ops));
        case 'INC' || 'DEC':
          final op = _one(m, ops);
          if (op is ImmOperandSpec) throw AsmError('asm.operand_kind', '$m needs a register or memory operand.', column: op.column);
          final size = _bytes(w, m, op, null);
          // 40h–4Fh are REX prefixes in 64-bit mode: only FE/FF remain.
          w.op(size, [size == 1 ? 0xFE : 0xFF]);
          w.modrm(m == 'DEC' ? 1 : 0, op);
        case 'IN' || 'OUT':
          _port(w, m, ops);
        case 'INT':
          final op = _one(m, ops);
          if (op is! ImmOperandSpec) throw AsmError('asm.operand_kind', 'INT needs a number.', column: op.column);
          if (op.value.known && op.value.number == 3) {
            w.raw([0xCC]);
          } else {
            w.raw([0xCD]);
            w.imm(op.value, 1);
          }
        case 'RET' || 'RETN':
          if (ops.isEmpty) {
            w.raw([0xC3]);
          } else {
            final op = ops.single;
            if (op is! ImmOperandSpec) throw AsmError('asm.operand_kind', 'RET takes a number of bytes to release.', column: op.column);
            w.raw([0xC2]);
            w.imm(op.value, 2);
          }
        case 'JMP' || 'CALL':
          _jumpOrCall(w, m, _one(m, ops));
        case 'XLAT':
          w.raw([0xD7]);
        case 'MOVS' || 'CMPS' || 'STOS' || 'LODS' || 'SCAS':
          final size = ops.map(_size).whereType<int>().firstOrNull;
          if (size == null) throw AsmError('asm.size_unknown', 'Size is unknown for $m.', hint: 'Use ${m}B, ${m}W, ${m}D or ${m}Q.');
          w.raw(_simple['$m${const {1: 'B', 2: 'W', 4: 'D', 8: 'Q'}[size]}']!);
        default:
          throw AsmError('asm.unknown_mnemonic', "'$mnemonic' is not part of the supported x86-64 set.");
      }
    }
    return Encoded(w.finish(), needsLongJcc: w.needsLongJcc);
  }

  // ------------------------------------------------------------- helpers

  static (AsmOperand, AsmOperand) _two(String m, List<AsmOperand> ops) {
    if (ops.length != 2) {
      throw AsmError(
        'asm.operand_count',
        '$m needs two operands (destination, source), found ${ops.length}.',
        hint: 'Example: $m RAX, RBX',
      );
    }
    return (ops[0], ops[1]);
  }

  static AsmOperand _one(String m, List<AsmOperand> ops) {
    if (ops.length != 1) throw AsmError('asm.operand_count', '$m needs exactly one operand, found ${ops.length}.');
    return ops.single;
  }

  static void _none(String m, List<AsmOperand> ops) {
    if (ops.isNotEmpty) throw AsmError('asm.operand_count', '$m takes no operands.', column: ops.first.column);
  }

  static int? _size(AsmOperand o) => switch (o) {
    RegOperand(:final width) => width ~/ 8,
    MemOperandSpec() => o.effectiveSize,
    _ => null,
  };

  static String _sizeName(int size) => const {1: 'a byte', 2: 'a word', 4: 'a doubleword', 8: 'a quadword'}[size] ?? '$size bytes';

  /// Operand size in bytes; the two sides must agree.
  static int _bytes(_W w, String m, AsmOperand a, AsmOperand? b) {
    final sa = _size(a);
    final sb = b == null ? null : _size(b);
    if (sa != null && sb != null && sa != sb) {
      throw AsmError(
        'asm.size_mismatch',
        'Sizes do not match: ${_sizeName(sa)} and ${_sizeName(sb)}.',
        hint: 'Use registers of the same size (RAX with RBX, EAX with EBX) or QWORD / DWORD / WORD / BYTE PTR.',
        column: (b ?? a).column,
      );
    }
    final s = sa ?? sb;
    if (s == null) {
      throw AsmError(
        'asm.size_unknown',
        'Size is unknown: write BYTE, WORD, DWORD or QWORD PTR.',
        hint: '$m QWORD PTR [RBX], ...',
        column: a.column,
      );
    }
    return s;
  }

  static bool _fits8(Value v) => v.known && !v.isAddress && v.wide == null && v.number >= -128 && v.number <= 127;

  /// An immediate for a 64-bit operation is a sign-extended imm32.
  static bool _fitsS32(Value v) {
    if (!v.known) return true;
    final x = v.value64;
    return x <= BigInt.from(0x7FFFFFFF) || x >= (BigInt.one << 64) - BigInt.from(0x80000000);
  }

  static void _checkImm64(Value v, String m, AsmOperand op) {
    if (!_fitsS32(v)) {
      throw AsmError(
        'asm.value_too_large',
        '$m can only take a 32-bit number here (sign-extended to 64 bits).',
        hint: 'Load it with MOV first: MOV RAX, ${v.known ? '${v.value64.toRadixString(16).toUpperCase()}h' : 'value'}.',
        column: op.column,
      );
    }
  }

  // ----------------------------------------------------------- families

  void _aluOp(_W w, String m, int op, List<AsmOperand> ops) {
    final (dst, src) = _two(m, ops);
    if (dst is ImmOperandSpec) throw AsmError('asm.destination_number', 'The destination of $m cannot be a number.', column: dst.column);
    if (src is ImmOperandSpec) {
      final size = _bytes(w, m, dst, null);
      if (size == 8) _checkImm64(src.value, m, src);
      final short = size > 1 && w.ctx.choices.decide('imm8', () => _fits8(src.value) ? 1 : 0) == 1;
      if (short) {
        w.op(size, [0x83]);
        w.modrm(op, dst);
        w.raw([src.value.number & 0xFF]);
        return;
      }
      if (dst is RegOperand && dst.code == 0) {
        w.op(size, [op * 8 + (size == 1 ? 4 : 5)]);
      } else {
        w.op(size, [size == 1 ? 0x80 : 0x81]);
        w.modrm(op, dst);
      }
      w.imm(src.value, size == 8 ? 4 : size);
      return;
    }
    _regMem(w, m, op * 8, dst, src);
  }

  void _regMem(_W w, String m, int base, AsmOperand dst, AsmOperand src) {
    final size = _bytes(w, m, dst, src);
    final wbit = size == 1 ? 0 : 1;
    if (dst is RegOperand && (src is RegOperand || src is MemOperandSpec)) {
      w.op(size, [base + 2 + wbit]);
      w.modrm(dst.code, src, regOp: dst);
      return;
    }
    if (dst is MemOperandSpec && src is RegOperand) {
      w.op(size, [base + wbit]);
      w.modrm(src.code, dst, regOp: src);
      return;
    }
    if (dst is MemOperandSpec && src is MemOperandSpec) {
      throw AsmError(
        'asm.mem_to_mem',
        '$m cannot use two memory operands at once.',
        hint: 'Load one of them into a register first.',
        column: src.column,
      );
    }
    throw AsmError('asm.operand_kind', 'This operand cannot be used with $m.', column: src.column);
  }

  void _mov(_W w, List<AsmOperand> ops) {
    final (dst, src) = _two('MOV', ops);
    if (dst is ImmOperandSpec) throw AsmError('asm.destination_number', 'You cannot MOV into a number.', column: dst.column);
    if (src is ImmOperandSpec) {
      final size = _bytes(w, 'MOV', dst, null);
      if (dst is RegOperand && size == 8) {
        // MOV r64, imm: the 7-byte sign-extended form when it fits (as GAS
        // does), else the 10-byte form with a full 64-bit immediate.
        final long = w.ctx.choices.decide('imm64', () => _fitsS32(src.value) && src.value.known ? 0 : 1);
        if (long == 1) {
          w.op(8, [0xB8 + (dst.code & 7)], b: dst.code >> 3);
          w.imm(src.value, 8);
        } else {
          w.op(8, [0xC7]);
          w.modrm(0, dst);
          w.imm(src.value, 4);
        }
        return;
      }
      if (dst is RegOperand) {
        w.op(size, [(size == 1 ? 0xB0 : 0xB8) + (dst.code & 7)], b: dst.code >> 3, byteReg: dst);
        w.imm(src.value, size);
        return;
      }
      if (size == 8) _checkImm64(src.value, 'MOV', src);
      w.op(size, [size == 1 ? 0xC6 : 0xC7]);
      w.modrm(0, dst);
      w.imm(src.value, size == 8 ? 4 : size);
      return;
    }
    _regMem(w, 'MOV', 0x88, dst, src);
  }

  void _extend(_W w, String m, List<AsmOperand> ops) {
    final (dst, src) = _two(m, ops);
    final from = _size(src);
    if (dst is! RegOperand || dst.width == 8 || (src is! RegOperand && src is! MemOperandSpec) || from == null || from >= dst.width ~/ 8) {
      throw AsmError(
        'asm.operand_kind',
        '$m needs a wider destination register and a smaller register or memory source.',
        hint: m == 'MOVSXD' ? 'MOVSXD RAX, ECX' : '$m RAX, BYTE PTR [RSI]',
        column: src.column,
      );
    }
    if (from == 4) {
      if (m == 'MOVZX') {
        throw AsmError(
          'asm.operand_kind',
          'MOVZX has no 32-bit source: a 32-bit MOV already clears the upper half.',
          hint: 'MOV ECX, ... (RCX gets zeros on top)',
          column: src.column,
        );
      }
      w.op(8, [0x63]);
    } else {
      w.op(dst.width ~/ 8, [0x0F, (m == 'MOVZX' ? 0xB6 : 0xBE) + (from - 1)]);
    }
    w.modrm(dst.code, src, regOp: dst);
  }

  void _test(_W w, List<AsmOperand> ops) {
    var (dst, src) = _two('TEST', ops);
    if (src is ImmOperandSpec) {
      final size = _bytes(w, 'TEST', dst, null);
      if (size == 8) _checkImm64(src.value, 'TEST', src);
      if (dst is RegOperand && dst.code == 0) {
        w.op(size, [size == 1 ? 0xA8 : 0xA9]);
      } else {
        w.op(size, [size == 1 ? 0xF6 : 0xF7]);
        w.modrm(0, dst);
      }
      w.imm(src.value, size == 8 ? 4 : size);
      return;
    }
    if (dst is RegOperand && src is MemOperandSpec) (dst, src) = (src, dst);
    if (src is! RegOperand) throw AsmError('asm.operand_kind', 'TEST needs a register.', column: src.column);
    final size = _bytes(w, 'TEST', dst, src);
    w.op(size, [size == 1 ? 0x84 : 0x85]);
    w.modrm(src.code, dst, regOp: src);
  }

  void _xchg(_W w, List<AsmOperand> ops) {
    var (a, b) = _two('XCHG', ops);
    final size = _bytes(w, 'XCHG', a, b);
    if (a is RegOperand && b is RegOperand && size > 1 && (a.code == 0 || b.code == 0)) {
      // XCHG with the accumulator: the one-byte 90h+r form.
      final other = a.code == 0 ? b : a;
      w.op(size, [0x90 + (other.code & 7)], b: other.code >> 3);
      return;
    }
    if (a is! RegOperand) (a, b) = (b, a);
    if (a is! RegOperand) throw AsmError('asm.mem_to_mem', 'XCHG needs at least one register.', column: a.column);
    if (b is ImmOperandSpec) throw AsmError('asm.operand_kind', 'XCHG cannot take a number.', column: b.column);
    w.op(size, [size == 1 ? 0x86 : 0x87]);
    if (b is RegOperand) {
      w.modrm(b.code, a, regOp: b);
    } else {
      w.modrm(a.code, b, regOp: a);
    }
  }

  void _push(_W w, String m, AsmOperand op) {
    switch (op) {
      case RegOperand(:final r16?) when op.width == 64 || op.width == 16:
        w.op(op.width == 16 ? 2 : 4, [0x50 + (r16.index & 7)], b: r16.index >> 3);
      case RegOperand():
        throw AsmError(
          'asm.push_size',
          'In 64-bit mode PUSH takes a 64-bit (or 16-bit) register.',
          hint: op.r16 != null ? 'PUSH ${op.r16!.quadLabel}' : 'PUSH ${op.r8!.parent.quadLabel}',
          column: op.column,
        );
      case MemOperandSpec():
        final size = op.effectiveSize ?? 8;
        if (size != 8 && size != 2) {
          throw AsmError('asm.push_size', 'PUSH works on QWORD (or WORD) memory.', hint: 'PUSH QWORD PTR [RBX]', column: op.column);
        }
        w.op(size == 2 ? 2 : 4, [0xFF]);
        w.modrm(6, op);
      case ImmOperandSpec(:final value):
        if (m == 'PUSHW') {
          w.raw([0x66, 0x68]);
          w.imm(value, 2);
          return;
        }
        _checkImm64(value, 'PUSH', op);
        if (w.ctx.choices.decide('push-imm8', () => _fits8(value) ? 1 : 0) == 1) {
          w.raw([0x6A, value.number & 0xFF]);
        } else {
          w.raw([0x68]);
          w.imm(value, 4);
        }
      default:
        throw AsmError('asm.operand_kind', 'This operand cannot be pushed.', column: op.column);
    }
  }

  void _pop(_W w, AsmOperand op) {
    switch (op) {
      case RegOperand(:final r16?) when op.width == 64 || op.width == 16:
        w.op(op.width == 16 ? 2 : 4, [0x58 + (r16.index & 7)], b: r16.index >> 3);
      case MemOperandSpec():
        final size = op.effectiveSize ?? 8;
        if (size != 8 && size != 2) throw AsmError('asm.push_size', 'POP works on QWORD (or WORD) memory.', column: op.column);
        w.op(size == 2 ? 2 : 4, [0x8F]);
        w.modrm(0, op);
      default:
        throw AsmError(
          'asm.push_size',
          'In 64-bit mode POP needs a 64-bit (or 16-bit) register or memory.',
          hint: 'POP RAX',
          column: op.column,
        );
    }
  }

  void _shift(_W w, String m, int ext, List<AsmOperand> ops) {
    final (dst, count) = _two(m, ops);
    final size = _bytes(w, m, dst, null);
    if (count is RegOperand && count.r8 == Reg8.cl) {
      w.op(size, [size == 1 ? 0xD2 : 0xD3]);
      w.modrm(ext, dst);
    } else if (count is ImmOperandSpec && count.value.known && count.value.number == 1) {
      w.op(size, [size == 1 ? 0xD0 : 0xD1]);
      w.modrm(ext, dst);
    } else if (count is ImmOperandSpec) {
      w.op(size, [size == 1 ? 0xC0 : 0xC1]);
      w.modrm(ext, dst);
      w.imm(count.value, 1);
    } else {
      throw AsmError('asm.shift_count', 'The count must be a number or CL.', column: count.column);
    }
  }

  void _port(_W w, String m, List<AsmOperand> ops) {
    final (a, b) = _two(m, ops);
    final acc = m == 'IN' ? a : b;
    final port = m == 'IN' ? b : a;
    if (acc is! RegOperand || acc.code != 0 || acc.width == 64) {
      throw AsmError(
        'asm.operand_kind',
        '$m uses AL, AX or EAX (there is no 64-bit port access).',
        hint: m == 'IN' ? 'IN EAX, DX' : 'OUT DX, EAX',
        column: acc.column,
      );
    }
    final wbit = acc.width == 8 ? 0 : 1;
    final base = m == 'IN' ? 0xE4 : 0xE6;
    if (acc.width == 16) w.raw([0x66]);
    if (port is RegOperand && port.r16 == Reg16.dx && port.width == 16) {
      w.raw([base + 8 + wbit]);
    } else if (port is ImmOperandSpec) {
      if (port.value.known && (port.value.number < 0 || port.value.number > 0xFF)) {
        throw AsmError(
          'asm.port_range',
          'Port ${port.value.number} is above 255.',
          hint: 'MOV DX, ${port.value.number} and use DX.',
          column: port.column,
        );
      }
      w.raw([base + wbit]);
      w.imm(port.value, 1);
    } else {
      throw AsmError('asm.operand_kind', 'The port must be a number 0–255 or DX.', column: port.column);
    }
  }

  // --------------------------------------------------------------- jumps

  static Value _target(AsmOperand op, String m) => switch (op) {
    ImmOperandSpec(:final value) => value,
    MemOperandSpec(:final displacement) when op.isDirect => displacement,
    _ => throw AsmError('asm.operand_kind', '$m needs a label to jump to.', hint: '$m some_label', column: op.column),
  };

  void _jcc(_W w, String m, AsmOperand op) {
    final target = _target(op, m);
    final opcode = Encoder.jcc[m]!;
    final long = op.distance == Distance.near || (op.distance != Distance.short && w.ctx.longJcc);
    if (long) {
      w.raw([0x0F, opcode + 0x10]);
      w.rel32(target);
      return;
    }
    w.raw([opcode]);
    w.rel8(target, m, op, canGrow: op.distance != Distance.short);
  }

  void _loop(_W w, String m, AsmOperand op) {
    final target = _target(op, m);
    if (m == 'JECXZ') w.raw([0x67]);
    w.raw([
      switch (m) {
        'LOOPNE' || 'LOOPNZ' => 0xE0,
        'LOOPE' || 'LOOPZ' => 0xE1,
        'LOOP' => 0xE2,
        _ => 0xE3,
      },
    ]);
    w.rel8(target, m, op, canGrow: false);
  }

  void _jumpOrCall(_W w, String m, AsmOperand op) {
    final call = m == 'CALL';
    if (op is RegOperand) {
      if (op.width != 64) {
        throw AsmError('asm.operand_kind', '$m through a register needs a 64-bit register.', hint: '$m RAX', column: op.column);
      }
      w.raw([0xFF]);
      w.modrm(call ? 2 : 4, op);
      return;
    }
    if (op is MemOperandSpec && (!op.isDirect || op.displacement.symbol?.kind == SymbolKind.variable)) {
      w.raw([0xFF]);
      w.modrm(call ? 2 : 4, op);
      return;
    }
    final target = _target(op, m);
    if (call) {
      w.raw([0xE8]);
      w.rel32(target);
      return;
    }
    final form = w.ctx.choices.decide('jmp', () {
      if (op.distance == Distance.short) return 0;
      if (op.distance == Distance.near) return 1;
      final rel = target.number - (w.ctx.location + 2);
      return target.known && rel >= -128 && rel <= 127 ? 0 : 1;
    });
    if (form == 0) {
      w.raw([0xEB]);
      w.rel8(target, m, op, canGrow: false);
    } else {
      w.raw([0xE9]);
      w.rel32(target);
    }
  }
}

/// Collects prefixes, REX bits and the instruction body.
final class _W {
  _W(this.ctx);
  final EncodeContext ctx;
  final List<int> _prefix = [];
  final List<int> _body = [];
  int _rex = 0;
  bool _forceRex = false;
  bool _highByte = false;
  bool needsLongJcc = false;

  /// Relative targets resolved once the total length is known.
  final List<(int at, Value target, int size)> _rels = [];

  void raw(List<int> bytes) => _body.addAll(bytes);

  /// Opcode bytes for an operand of [size] bytes: 66h for 16 bits, REX.W
  /// for 64 bits; [b] is REX.B for registers coded in the opcode.
  void op(int size, List<int> opcode, {int b = 0, RegOperand? byteReg}) {
    if (size == 2) _prefix.add(0x66);
    if (size == 8) _rex |= 8;
    _rex |= b & 1;
    if (byteReg != null) _noteByte(byteReg);
    _body.addAll(opcode);
  }

  void _noteByte(RegOperand r) {
    final r8 = r.r8;
    if (r8 == null) return;
    if (r8.needsRex) _forceRex = true;
    if (r8.isHigh) _highByte = true;
  }

  /// Immediate of [size] bytes (8 = a full 64-bit value).
  void imm(Value v, int size) {
    if (v.known && size == 4 && v.wide != null) {
      // A 64-bit literal used as a sign-extended imm32 (e.g. 0FFFFFFFFFFFFFFFFh = -1).
      final q = v.value64;
      if (!Encoder64._fitsS32(v)) throw const AsmError('asm.value_too_large', 'The value does not fit in 32 bits (sign-extended).');
      final low = U64.low(q);
      for (var i = 0; i < 4; i++) {
        _body.add((low >>> (8 * i)) & 0xFF);
      }
      return;
    }
    if (v.known && size < 8) {
      final n = v.wide == null ? v.number : null;
      final ok =
          n != null &&
          switch (size) {
            1 => n >= -128 && n <= 0xFF,
            2 => n >= -32768 && n <= 0xFFFF,
            _ => n >= -0x80000000 && n <= 0xFFFFFFFF,
          };
      if (!ok) {
        throw AsmError('asm.value_too_large', 'The value does not fit in ${const {1: 'a byte', 2: 'a word', 4: '32 bits'}[size]}.');
      }
    }
    if (size == 8) {
      final q = v.known ? v.value64 : BigInt.zero;
      for (var i = 0; i < 8; i++) {
        _body.add(((q >> (8 * i)) & BigInt.from(0xFF)).toInt());
      }
      return;
    }
    final n = v.known ? v.number : 0;
    for (var i = 0; i < size; i++) {
      _body.add((n >>> (8 * i)) & 0xFF);
    }
  }

  void rel8(Value target, String m, AsmOperand op, {required bool canGrow}) {
    _rels.add((_body.length, target, 1));
    _body.add(0);
    if (!ctx.finalPass || !target.known) return;
    // Checked in finish() once the length is final.
    _rel8Check = (m, op, canGrow);
  }

  (String, AsmOperand, bool)? _rel8Check;

  void rel32(Value target) {
    _rels.add((_body.length, target, 4));
    _body.addAll([0, 0, 0, 0]);
  }

  /// ModRM (+ SIB + displacement) with [reg] in the reg field.
  void modrm(int reg, AsmOperand rm, {RegOperand? regOp}) {
    _rex |= ((reg >> 3) & 1) << 2;
    if (regOp != null) _noteByte(regOp);
    if (rm is RegOperand) {
      _noteByte(rm);
      _rex |= (rm.code >> 3) & 1;
      _body.add(0xC0 | ((reg & 7) << 3) | (rm.code & 7));
      return;
    }
    if (rm is! MemOperandSpec) {
      throw AsmError('asm.operand_kind', 'This operand must be a register or memory.', column: rm.column);
    }
    if (rm.addressWidth == 32) _prefix.add(0x67);
    final base = rm.base;
    final index = rm.index;
    final disp = rm.displacement;
    if (base == null && index == null) {
      // Absolute [disp32]: ModRM rm=100 with SIB "no base, no index".
      _body
        ..add(((reg & 7) << 3) | 4)
        ..add(0x25);
      _disp32(disp);
      return;
    }
    if (index != null) _rex |= ((index.index >> 3) & 1) << 1;
    if (base != null) _rex |= (base.index >> 3) & 1;
    final baseLow = base == null ? 5 : base.index & 7;
    final needsSib = index != null || baseLow == 4;
    final mod = base == null
        ? 0
        : ctx.choices.decide('disp64', () {
            if (!rm.hasDisplacement || (disp.known && disp.number == 0 && !disp.isAddress)) return baseLow == 5 ? 1 : 0;
            if (disp.known && !disp.isAddress && disp.number >= -128 && disp.number <= 127) return 1;
            return 2;
          });
    _body.add((mod << 6) | ((reg & 7) << 3) | (needsSib ? 4 : baseLow));
    if (needsSib) _body.add(((rm.indexScale.bitLength - 1) << 6) | (((index?.index ?? 4) & 7) << 3) | baseLow);
    if (base == null || mod == 2) {
      _disp32(disp);
    } else if (mod == 1) {
      _body.add((disp.known ? disp.number : 0) & 0xFF);
    }
  }

  void _disp32(Value v) {
    if (v.known && (v.number < -0x80000000 || v.number > 0x7FFFFFFF)) {
      throw const AsmError('asm.value_too_large', 'An address displacement must fit in 32 bits (sign-extended).');
    }
    final n = v.known ? v.number : 0;
    for (var i = 0; i < 4; i++) {
      _body.add((n >>> (8 * i)) & 0xFF);
    }
  }

  List<int> finish() {
    if (_highByte && (_rex != 0 || _forceRex)) {
      throw const AsmError(
        'asm.x64_high_byte',
        'AH, BH, CH or DH cannot be used together with a 64-bit-only register or a 64-bit operand.',
        hint: 'Use AL/BL/CL/DL or the low byte of the other register instead.',
      );
    }
    final rex = _rex != 0 || _forceRex ? [0x40 | _rex] : const <int>[];
    final bytes = [..._prefix, ...rex, ..._body];
    final shift = _prefix.length + rex.length;
    final end = ctx.location + bytes.length;
    for (final (at, target, size) in _rels) {
      final rel = target.known ? target.number - end : 0;
      if (size == 1) {
        if (target.known && (rel < -128 || rel > 127) && ctx.finalPass) {
          final (m, op, canGrow) = _rel8Check!;
          if (canGrow) {
            needsLongJcc = true;
          } else {
            throw AsmError(
              'asm.jump_out_of_range',
              '$m can only reach 128 bytes back or 127 forward; the target is $rel bytes away.',
              hint: m.startsWith('LOOP') || m.endsWith('CXZ')
                  ? 'Use DEC RCX / JNZ for longer loops.'
                  : 'Remove SHORT so a near jump is used.',
              column: op.column,
            );
          }
        }
        bytes[shift + at] = rel & 0xFF;
      } else {
        for (var i = 0; i < 4; i++) {
          bytes[shift + at + i] = (rel >>> (8 * i)) & 0xFF;
        }
      }
    }
    return bytes;
  }
}
