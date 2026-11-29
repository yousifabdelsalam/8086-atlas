import '../memory/memory.dart';
import 'instruction.dart';
import 'registers.dart';

/// x86-64 decoding in 64-bit mode (Intel SDM vol. 2, chapter 2.2):
///
/// * the default operand size is 32 bits; REX.W makes it 64, 66h makes it 16;
/// * the default address size is 64 bits; 67h makes it 32;
/// * 40h–4Fh are REX prefixes (they must come right before the opcode), so
///   INC/DEC use only FE/FF;
/// * PUSH/POP/CALL/RET move 8 bytes; segment, BCD, PUSHA/POPA, LDS/LES,
///   INTO, BOUND and far immediate jumps are invalid;
/// * ModRM `mod 00 r/m 101` is RIP-relative.
final class Decoding64 {
  Decoding64(this._memory, this._cs, this._start) : _ip = _start;

  final MemoryView _memory;
  final int _cs;
  final int _start;
  int _ip;
  final List<int> _bytes = [];

  RepPrefix? _rep;
  bool _lock = false;
  int _rex = 0;
  bool _operand16 = false;
  bool _address32 = false;

  bool get _w => (_rex & 8) != 0;
  int get _r => (_rex >> 2) & 1;
  int get _x => (_rex >> 1) & 1;
  int get _b => _rex & 1;

  /// Operand size of most instructions.
  int get _word => _w ? 64 : (_operand16 ? 16 : 32);

  /// PUSH, POP, PUSHF, POPF default to 64 bits (16 with 66h).
  int get _stack => _operand16 ? 16 : 64;

  int get _addressWidth => _address32 ? 32 : 64;

  int _u8() {
    final v = _memory.read8(physicalAddress(_cs, _ip));
    _ip = (_ip + 1) & 0xFFFF;
    _bytes.add(v);
    return v;
  }

  int _u16() => _u8() | (_u8() << 8);
  int _u32() => _u16() | (_u16() << 16);
  int _s8() => _u8().toSigned(8);
  int _s32() => _u32().toSigned(32);

  DecodedInstruction run() {
    var op = _u8();
    for (var n = 0; n < 15; n++) {
      if (op >= 0x40 && op <= 0x4F) {
        _rex = op;
      } else {
        switch (op) {
          // Segment overrides have no effect in 64-bit mode (bases are 0).
          case 0x26 || 0x2E || 0x36 || 0x3E || 0x64 || 0x65:
            _rex = 0;
          case 0x66:
            _operand16 = true;
            _rex = 0;
          case 0x67:
            _address32 = true;
            _rex = 0;
          case 0xF0:
            _lock = true;
            _rex = 0;
          case 0xF2:
            _rep = RepPrefix.repne;
            _rex = 0;
          case 0xF3:
            _rep = RepPrefix.rep;
            _rex = 0;
          default:
            return _opcode(op);
        }
      }
      op = _u8();
    }
    return _opcode(op);
  }

  DecodedInstruction _make(
    int opcode,
    Mnemonic mnemonic, {
    List<Operand> operands = const [],
    int width = 0,
    ModRm? modrm,
    int? condition,
  }) {
    var rep = _rep;
    if (rep == RepPrefix.rep && (mnemonic == Mnemonic.cmps || mnemonic == Mnemonic.scas)) rep = RepPrefix.repe;
    // RIP-relative targets count from the end of the whole instruction.
    final resolved = [
      for (final o in operands)
        if (o is MemOperand && o.ripRelative)
          MemOperand(
            width: o.width,
            segment: o.segment,
            segmentOverridden: false,
            displacement: (_ip + o.displacement) & 0xFFFFFFFF,
            hasDisplacement: true,
            addressWidth: o.addressWidth,
            ripRelative: true,
          )
        else
          o,
    ];
    return DecodedInstruction(
      segment: _cs,
      offset: _start,
      bytes: List.unmodifiable(_bytes),
      mnemonic: mnemonic,
      operands: List.unmodifiable(resolved),
      opcode: opcode,
      width: width,
      modrm: modrm,
      rep: rep,
      lock: _lock,
      condition: condition,
      rex: _rex,
      mode64: true,
    );
  }

  DecodedInstruction _invalid(int op) => _make(op, Mnemonic.undefined);

  // ------------------------------------------------------------- operands

  Operand _gpr(int code, int width) =>
      width == 8 ? Reg8Operand(_rex != 0 ? Reg8.withRex(code) : Reg8.values[code]) : Reg16Operand(Reg16.values[code], width: width);

  Operand _reg(ModRm m, int width) => _gpr(m.reg | (_r << 3), width);

  Operand _rm(ModRm m, int width) {
    if (m.mod == 3) return _gpr(m.rm | (_b << 3), width);
    Reg16? base;
    Reg16? index;
    var scale = 1;
    int? sib;
    var rip = false;
    var disp = 0;
    var hasDisp = m.mod != 0;
    if (m.rm == 4) {
      sib = _u8();
      scale = 1 << (sib >> 6);
      final idx = ((sib >> 3) & 7) | (_x << 3);
      if (idx != 4) index = Reg16.values[idx];
      final low = sib & 7;
      if (low == 5 && m.mod == 0) {
        disp = _s32();
        hasDisp = true;
      } else {
        base = Reg16.values[low | (_b << 3)];
      }
    } else if (m.rm == 5 && m.mod == 0) {
      rip = true;
      disp = _s32();
      hasDisp = true;
    } else {
      base = Reg16.values[m.rm | (_b << 3)];
    }
    if (m.mod == 1) disp = _s8();
    if (m.mod == 2) disp = _s32();
    return MemOperand(
      width: width,
      segment: base == Reg16.sp || base == Reg16.bp ? SegReg.ss : SegReg.ds,
      segmentOverridden: false,
      base: base,
      index: index,
      displacement: disp,
      hasDisplacement: hasDisp,
      addressWidth: _addressWidth,
      indexScale: scale,
      sib: sib,
      ripRelative: rip,
    );
  }

  /// An immediate of [width]; 64-bit forms carry a sign-extended imm32.
  ImmOperand _imm(int width) => switch (width) {
    8 => ImmOperand(_u8(), 8),
    16 => ImmOperand(_u16(), 16),
    32 => ImmOperand(_u32(), 32),
    _ => _extended(_s32(), 64),
  };

  /// A sign-extended imm8 at [width].
  ImmOperand _imm8As(int width) => width == 64 ? _extended(_s8(), 64) : ImmOperand(_s8() & (width == 32 ? 0xFFFFFFFF : 0xFFFF), width);

  static ImmOperand _extended(int value, int width) {
    final wide = U64.extend(value, 32);
    return ImmOperand(U64.low(wide), width, wide: wide);
  }

  RelOperand _rel8() {
    final d = _s8();
    return RelOperand((_ip + d) & 0xFFFF, short: true);
  }

  RelOperand _rel32() {
    final d = _s32();
    return RelOperand((_ip + d) & 0xFFFF, short: false);
  }

  /// A0–A3: an 8-byte absolute address (4 bytes with 67h).
  MemOperand _moffs(int width) {
    final low = _u32();
    if (!_address32) _u32(); // upper half: always 0 inside the 64 KB program space
    return MemOperand(
      width: width,
      segment: SegReg.ds,
      segmentOverridden: false,
      displacement: low,
      hasDisplacement: true,
      addressWidth: _addressWidth,
    );
  }

  // -------------------------------------------------------------- opcodes

  static const _aluOps = [
    Mnemonic.add, Mnemonic.or, Mnemonic.adc, Mnemonic.sbb, //
    Mnemonic.and, Mnemonic.sub, Mnemonic.xor, Mnemonic.cmp,
  ];

  static const _shiftOps = [
    Mnemonic.rol, Mnemonic.ror, Mnemonic.rcl, Mnemonic.rcr, //
    Mnemonic.shl, Mnemonic.shr, Mnemonic.setmo, Mnemonic.sar,
  ];

  DecodedInstruction _extended0F() {
    final op = _u8();
    if (op >= 0x80 && op <= 0x8F) return _make(0x0F, Mnemonic.jcc, operands: [_rel32()], condition: op & 15);
    if (op >= 0x90 && op <= 0x9F) {
      final m = ModRm(_u8());
      return _make(0x0F, Mnemonic.setcc, operands: [_rm(m, 8)], width: 8, modrm: m, condition: op & 15);
    }
    if (op == 0xC0 || op == 0xC1) {
      final width = op == 0xC0 ? 8 : _word;
      final m = ModRm(_u8());
      return _make(0x0F, Mnemonic.xadd, operands: [_rm(m, width), _reg(m, width)], width: width, modrm: m);
    }
    if (op == 0xB6 || op == 0xB7 || op == 0xBE || op == 0xBF) {
      final source = (op & 1) == 0 ? 8 : 16;
      if (source >= _word) return _invalid(0x0F);
      final m = ModRm(_u8());
      return _make(0x0F, op >= 0xBE ? Mnemonic.movsx : Mnemonic.movzx, operands: [_reg(m, _word), _rm(m, source)], width: _word, modrm: m);
    }
    return _invalid(0x0F);
  }

  DecodedInstruction _opcode(int op) {
    if (op == 0x0F) return _extended0F();
    if (op < 0x40 && (op & 7) < 6) {
      final mnemonic = _aluOps[op >> 3];
      final width = (op & 1) == 0 ? 8 : _word;
      switch (op & 7) {
        case 0 || 1:
          final m = ModRm(_u8());
          return _make(op, mnemonic, operands: [_rm(m, width), _reg(m, width)], width: width, modrm: m);
        case 2 || 3:
          final m = ModRm(_u8());
          return _make(op, mnemonic, operands: [_reg(m, width), _rm(m, width)], width: width, modrm: m);
        default:
          return _make(op, mnemonic, operands: [_gpr(0, width), width == 8 ? _imm(8) : _imm(width)], width: width);
      }
    }
    if (op >= 0x50 && op <= 0x5F) {
      return _make(op, op < 0x58 ? Mnemonic.push : Mnemonic.pop, operands: [_gpr((op & 7) | (_b << 3), _stack)], width: _stack);
    }
    if (op >= 0x70 && op <= 0x7F) return _make(op, Mnemonic.jcc, operands: [_rel8()], condition: op & 15);
    if (op >= 0x91 && op <= 0x97 || op == 0x90 && _b == 1) {
      return _make(op, Mnemonic.xchg, operands: [_gpr(0, _word), _gpr((op & 7) | (_b << 3), _word)], width: _word);
    }
    if (op >= 0xB0 && op <= 0xB7) {
      return _make(op, Mnemonic.mov, operands: [_gpr((op & 7) | (_b << 3), 8), _imm(8)], width: 8);
    }
    if (op >= 0xB8 && op <= 0xBF) {
      final dst = _gpr((op & 7) | (_b << 3), _word);
      if (_word == 64) {
        final low = _u32();
        final high = _u32();
        return _make(
          op,
          Mnemonic.mov,
          operands: [
            dst,
            ImmOperand(low, 64, wide: U64.of(high, low)),
          ],
          width: 64,
        );
      }
      return _make(op, Mnemonic.mov, operands: [dst, _imm(_word)], width: _word);
    }

    switch (op) {
      case 0x63:
        // MOVSXD r64, r/m32 (without REX.W it is a plain 32-bit move).
        final m = ModRm(_u8());
        if (_word != 64) return _make(op, Mnemonic.mov, operands: [_reg(m, _word), _rm(m, _word)], width: _word, modrm: m);
        return _make(op, Mnemonic.movsx, operands: [_reg(m, 64), _rm(m, 32)], width: 64, modrm: m);
      case 0x68:
        return _make(op, Mnemonic.push, operands: [_stack == 64 ? _imm(64) : _imm(16)], width: _stack);
      case 0x6A:
        return _make(op, Mnemonic.push, operands: [_imm8As(_stack)], width: _stack);
      case 0x80 || 0x81 || 0x83:
        final width = op == 0x80 ? 8 : _word;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        final src = op == 0x83 ? _imm8As(width) : _imm(width);
        return _make(op, _aluOps[m.reg], operands: [dst, src], width: width, modrm: m);
      case 0x84 || 0x85:
        final width = op == 0x84 ? 8 : _word;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.test, operands: [_rm(m, width), _reg(m, width)], width: width, modrm: m);
      case 0x86 || 0x87:
        final width = op == 0x86 ? 8 : _word;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.xchg, operands: [_reg(m, width), _rm(m, width)], width: width, modrm: m);
      case 0x88 || 0x89:
        final width = op == 0x88 ? 8 : _word;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov, operands: [_rm(m, width), _reg(m, width)], width: width, modrm: m);
      case 0x8A || 0x8B:
        final width = op == 0x8A ? 8 : _word;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov, operands: [_reg(m, width), _rm(m, width)], width: width, modrm: m);
      case 0x8D:
        final m = ModRm(_u8());
        if (m.mod == 3) return _invalid(op);
        return _make(op, Mnemonic.lea, operands: [_reg(m, _word), _rm(m, _word)], width: _word, modrm: m);
      case 0x8F:
        final m = ModRm(_u8());
        if (m.reg != 0) return _invalid(op);
        return _make(op, Mnemonic.pop, operands: [_rm(m, _stack)], width: _stack, modrm: m);
      case 0x90:
        return _make(op, Mnemonic.nop);
      case 0x98:
        // CBW / CWDE / CDQE: the width is that of the source half.
        return _make(op, Mnemonic.cbw, width: _word ~/ 2);
      case 0x99:
        return _make(op, Mnemonic.cwd, width: _word);
      case 0x9B:
        return _make(op, Mnemonic.wait);
      case 0x9C:
        return _make(op, Mnemonic.pushf, width: _stack);
      case 0x9D:
        return _make(op, Mnemonic.popf, width: _stack);
      case 0x9E:
        return _make(op, Mnemonic.sahf, width: 8);
      case 0x9F:
        return _make(op, Mnemonic.lahf, width: 8);
      case 0xA0 || 0xA1:
        final width = op == 0xA0 ? 8 : _word;
        return _make(op, Mnemonic.mov, operands: [_gpr(0, width), _moffs(width)], width: width);
      case 0xA2 || 0xA3:
        final width = op == 0xA2 ? 8 : _word;
        return _make(op, Mnemonic.mov, operands: [_moffs(width), _gpr(0, width)], width: width);
      case 0xA4 || 0xA5:
        return _make(op, Mnemonic.movs, width: op == 0xA4 ? 8 : _word);
      case 0xA6 || 0xA7:
        return _make(op, Mnemonic.cmps, width: op == 0xA6 ? 8 : _word);
      case 0xA8 || 0xA9:
        final width = op == 0xA8 ? 8 : _word;
        return _make(op, Mnemonic.test, operands: [_gpr(0, width), _imm(width)], width: width);
      case 0xAA || 0xAB:
        return _make(op, Mnemonic.stos, width: op == 0xAA ? 8 : _word);
      case 0xAC || 0xAD:
        return _make(op, Mnemonic.lods, width: op == 0xAC ? 8 : _word);
      case 0xAE || 0xAF:
        return _make(op, Mnemonic.scas, width: op == 0xAE ? 8 : _word);
      case 0xC0 || 0xC1 || 0xD0 || 0xD1 || 0xD2 || 0xD3:
        final width = (op & 1) == 0 ? 8 : _word;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        final Operand count = switch (op) {
          0xC0 || 0xC1 => _imm(8),
          0xD0 || 0xD1 => const ImmOperand(1, 8),
          _ => const Reg8Operand(Reg8.cl),
        };
        return _make(op, m.reg == 6 ? Mnemonic.undefined : _shiftOps[m.reg], operands: [dst, count], width: width, modrm: m);
      case 0xC2:
        return _make(op, Mnemonic.ret, operands: [ImmOperand(_u16(), 16)], width: 64);
      case 0xC3:
        return _make(op, Mnemonic.ret, width: 64);
      case 0xC6 || 0xC7:
        final width = op == 0xC6 ? 8 : _word;
        final m = ModRm(_u8());
        if (m.reg != 0) return _invalid(op);
        final dst = _rm(m, width);
        return _make(op, Mnemonic.mov, operands: [dst, _imm(width)], width: width, modrm: m);
      case 0xCC:
        return _make(op, Mnemonic.int_, operands: [const ImmOperand(3, 8)]);
      case 0xCD:
        return _make(op, Mnemonic.int_, operands: [_imm(8)]);
      case 0xD7:
        return _make(op, Mnemonic.xlat, width: 8);
      case 0xE0:
        return _make(op, Mnemonic.loopne, operands: [_rel8()], width: _addressWidth);
      case 0xE1:
        return _make(op, Mnemonic.loope, operands: [_rel8()], width: _addressWidth);
      case 0xE2:
        return _make(op, Mnemonic.loop, operands: [_rel8()], width: _addressWidth);
      case 0xE3:
        return _make(op, Mnemonic.jcxz, operands: [_rel8()], width: _addressWidth);
      // IN / OUT: AL, AX or EAX only (there is no 64-bit port access).
      case 0xE4 || 0xE5:
        final width = op == 0xE4 ? 8 : (_operand16 ? 16 : 32);
        return _make(op, Mnemonic.in_, operands: [_gpr(0, width), ImmOperand(_u8(), 8)], width: width);
      case 0xE6 || 0xE7:
        final width = op == 0xE6 ? 8 : (_operand16 ? 16 : 32);
        return _make(op, Mnemonic.out, operands: [ImmOperand(_u8(), 8), _gpr(0, width)], width: width);
      case 0xE8:
        return _make(op, Mnemonic.call, operands: [_rel32()], width: 64);
      case 0xE9:
        return _make(op, Mnemonic.jmp, operands: [_rel32()]);
      case 0xEB:
        return _make(op, Mnemonic.jmp, operands: [_rel8()]);
      case 0xEC || 0xED:
        final width = op == 0xEC ? 8 : (_operand16 ? 16 : 32);
        return _make(op, Mnemonic.in_, operands: [_gpr(0, width), const Reg16Operand(Reg16.dx)], width: width);
      case 0xEE || 0xEF:
        final width = op == 0xEE ? 8 : (_operand16 ? 16 : 32);
        return _make(op, Mnemonic.out, operands: [const Reg16Operand(Reg16.dx), _gpr(0, width)], width: width);
      case 0xF4:
        return _make(op, Mnemonic.hlt);
      case 0xF5:
        return _make(op, Mnemonic.cmc);
      case 0xF6 || 0xF7:
        final width = op == 0xF6 ? 8 : _word;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        return switch (m.reg) {
          0 || 1 => _make(op, Mnemonic.test, operands: [dst, _imm(width)], width: width, modrm: m),
          2 => _make(op, Mnemonic.not, operands: [dst], width: width, modrm: m),
          3 => _make(op, Mnemonic.neg, operands: [dst], width: width, modrm: m),
          4 => _make(op, Mnemonic.mul, operands: [dst], width: width, modrm: m),
          5 => _make(op, Mnemonic.imul, operands: [dst], width: width, modrm: m),
          6 => _make(op, Mnemonic.div, operands: [dst], width: width, modrm: m),
          _ => _make(op, Mnemonic.idiv, operands: [dst], width: width, modrm: m),
        };
      case 0xF8:
        return _make(op, Mnemonic.clc);
      case 0xF9:
        return _make(op, Mnemonic.stc);
      case 0xFA:
        return _make(op, Mnemonic.cli);
      case 0xFB:
        return _make(op, Mnemonic.sti);
      case 0xFC:
        return _make(op, Mnemonic.cld);
      case 0xFD:
        return _make(op, Mnemonic.std);
      case 0xFE:
        final m = ModRm(_u8());
        if (m.reg > 1) return _invalid(op);
        return _make(op, m.reg == 0 ? Mnemonic.inc : Mnemonic.dec, operands: [_rm(m, 8)], width: 8, modrm: m);
      case 0xFF:
        final m = ModRm(_u8());
        return switch (m.reg) {
          0 => _make(op, Mnemonic.inc, operands: [_rm(m, _word)], width: _word, modrm: m),
          1 => _make(op, Mnemonic.dec, operands: [_rm(m, _word)], width: _word, modrm: m),
          2 => _make(op, Mnemonic.call, operands: [_rm(m, 64)], width: 64, modrm: m),
          4 => _make(op, Mnemonic.jmp, operands: [_rm(m, 64)], width: 64, modrm: m),
          6 => _make(op, Mnemonic.push, operands: [_rm(m, _stack)], width: _stack, modrm: m),
          _ => _invalid(op),
        };
    }
    // Everything else is invalid in 64-bit mode (segment push/pop, BCD,
    // PUSHA/POPA, BOUND, LDS/LES, INTO, AAM/AAD, SALC, far jumps, x87) or not
    // part of this teaching subset.
    return _invalid(op);
  }
}
