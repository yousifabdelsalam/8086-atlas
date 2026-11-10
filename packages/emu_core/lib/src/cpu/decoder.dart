import '../memory/memory.dart';
import 'instruction.dart';
import 'registers.dart';

/// Turns bytes at CS:IP into a [DecodedInstruction].
///
/// The decoder is pure: it only reads memory and never changes state, so the
/// same class serves the executor, the disassembler view and the assembler
/// round-trip tests.
final class Decoder {
  const Decoder();

  /// The 8086 accepts any number of prefixes; we stop at this many so a page
  /// full of prefix bytes cannot hang the UI.
  static const maxPrefixes = 15;

  DecodedInstruction decode(MemoryView memory, int cs, int ip) =>
      _Decoding(memory, cs, ip).run();
}

final class _Decoding {
  _Decoding(this._memory, this._cs, this._start) : _ip = _start;

  final MemoryView _memory;
  final int _cs;
  final int _start;
  int _ip;
  final List<int> _bytes = [];

  SegReg? _override;
  RepPrefix? _rep;
  bool _lock = false;

  int _u8() {
    final v = _memory.read8(physicalAddress(_cs, _ip));
    _ip = (_ip + 1) & 0xFFFF;
    _bytes.add(v);
    return v;
  }

  int _u16() => _u8() | (_u8() << 8);

  int _s8() {
    final v = _u8();
    return v >= 0x80 ? v - 0x100 : v;
  }

  DecodedInstruction run() {
    var opcode = _u8();
    for (var n = 0; n < Decoder.maxPrefixes; n++) {
      switch (opcode) {
        case 0x26:
          _override = SegReg.es;
        case 0x2E:
          _override = SegReg.cs;
        case 0x36:
          _override = SegReg.ss;
        case 0x3E:
          _override = SegReg.ds;
        case 0xF0 || 0xF1:
          _lock = true;
        case 0xF2:
          _rep = RepPrefix.repne;
        case 0xF3:
          _rep = RepPrefix.rep;
        default:
          return _decodeOpcode(opcode);
      }
      opcode = _u8();
    }
    return _decodeOpcode(opcode);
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
    if (rep == RepPrefix.rep &&
        (mnemonic == Mnemonic.cmps || mnemonic == Mnemonic.scas)) {
      rep = RepPrefix.repe;
    }
    return DecodedInstruction(
      segment: _cs,
      offset: _start,
      bytes: List.unmodifiable(_bytes),
      mnemonic: mnemonic,
      operands: List.unmodifiable(operands),
      opcode: opcode,
      width: width,
      modrm: modrm,
      segmentOverride: _override,
      rep: rep,
      lock: _lock,
      condition: condition,
    );
  }

  // ---------------------------------------------------------------- operands

  Operand _rm(ModRm m, int width) {
    if (m.mod == 3) {
      return width == 8 ? Reg8Operand(Reg8.values[m.rm]) : Reg16Operand(Reg16.values[m.rm]);
    }
    Reg16? base;
    Reg16? index;
    var defaultSeg = SegReg.ds;
    switch (m.rm) {
      case 0:
        base = Reg16.bx;
        index = Reg16.si;
      case 1:
        base = Reg16.bx;
        index = Reg16.di;
      case 2:
        base = Reg16.bp;
        index = Reg16.si;
        defaultSeg = SegReg.ss;
      case 3:
        base = Reg16.bp;
        index = Reg16.di;
        defaultSeg = SegReg.ss;
      case 4:
        index = Reg16.si;
      case 5:
        index = Reg16.di;
      case 6:
        if (m.mod != 0) {
          base = Reg16.bp;
          defaultSeg = SegReg.ss;
        }
      case 7:
        base = Reg16.bx;
    }
    var disp = 0;
    var hasDisp = false;
    if (m.mod == 0 && m.rm == 6) {
      disp = _u16();
      hasDisp = true;
    } else if (m.mod == 1) {
      disp = _s8();
      hasDisp = true;
    } else if (m.mod == 2) {
      disp = _u16();
      hasDisp = true;
    }
    return MemOperand(
      width: width,
      segment: _override ?? defaultSeg,
      segmentOverridden: _override != null,
      base: base,
      index: index,
      displacement: disp,
      hasDisplacement: hasDisp,
    );
  }

  Operand _reg(int reg, int width) =>
      width == 8 ? Reg8Operand(Reg8.values[reg]) : Reg16Operand(Reg16.values[reg]);

  Operand _acc(int width) =>
      width == 8 ? const Reg8Operand(Reg8.al) : const Reg16Operand(Reg16.ax);

  ImmOperand _imm(int width) =>
      width == 8 ? ImmOperand(_u8(), 8) : ImmOperand(_u16(), 16);

  RelOperand _rel8() {
    final d = _s8();
    return RelOperand((_ip + d) & 0xFFFF, short: true);
  }

  RelOperand _rel16() {
    final d = _u16();
    return RelOperand((_ip + d) & 0xFFFF, short: false);
  }

  MemOperand _direct(int width) {
    final address = _u16();
    return MemOperand(
      width: width,
      segment: _override ?? SegReg.ds,
      segmentOverridden: _override != null,
      displacement: address,
      hasDisplacement: true,
    );
  }

  // ----------------------------------------------------------------- opcodes

  static const _aluOps = [
    Mnemonic.add, Mnemonic.or, Mnemonic.adc, Mnemonic.sbb, //
    Mnemonic.and, Mnemonic.sub, Mnemonic.xor, Mnemonic.cmp,
  ];

  static const _shiftOps = [
    Mnemonic.rol, Mnemonic.ror, Mnemonic.rcl, Mnemonic.rcr, //
    Mnemonic.shl, Mnemonic.shr, Mnemonic.setmo, Mnemonic.sar,
  ];

  DecodedInstruction _decodeOpcode(int op) {
    // 00–3F: the eight ALU families plus segment push/pop, prefixes and BCD.
    if (op < 0x40 && (op & 7) < 6) {
      final mnemonic = _aluOps[op >> 3];
      final width = (op & 1) == 0 ? 8 : 16;
      switch (op & 7) {
        case 0 || 1:
          final m = ModRm(_u8());
          return _make(op, mnemonic,
              operands: [_rm(m, width), _reg(m.reg, width)],
              width: width,
              modrm: m);
        case 2 || 3:
          final m = ModRm(_u8());
          return _make(op, mnemonic,
              operands: [_reg(m.reg, width), _rm(m, width)],
              width: width,
              modrm: m);
        default:
          return _make(op, mnemonic,
              operands: [_acc(width), _imm(width)], width: width);
      }
    }

    switch (op) {
      case 0x06 || 0x0E || 0x16 || 0x1E:
        return _make(op, Mnemonic.push,
            operands: [SegOperand(SegReg.values[op >> 3])], width: 16);
      case 0x07 || 0x0F || 0x17 || 0x1F:
        // 0F is POP CS on the 8086.
        return _make(op, Mnemonic.pop,
            operands: [SegOperand(SegReg.values[op >> 3])], width: 16);
      case 0x27:
        return _make(op, Mnemonic.daa, width: 8);
      case 0x2F:
        return _make(op, Mnemonic.das, width: 8);
      case 0x37:
        return _make(op, Mnemonic.aaa, width: 8);
      case 0x3F:
        return _make(op, Mnemonic.aas, width: 8);
      case 0x26 || 0x2E || 0x36 || 0x3E:
        // Only reachable after maxPrefixes prefixes; treat as NOP.
        return _make(op, Mnemonic.nop);
    }

    if (op >= 0x40 && op <= 0x4F) {
      return _make(op, op < 0x48 ? Mnemonic.inc : Mnemonic.dec,
          operands: [Reg16Operand(Reg16.values[op & 7])], width: 16);
    }
    if (op >= 0x50 && op <= 0x5F) {
      return _make(op, op < 0x58 ? Mnemonic.push : Mnemonic.pop,
          operands: [Reg16Operand(Reg16.values[op & 7])], width: 16);
    }
    if (op >= 0x60 && op <= 0x7F) {
      // 60–6F are undocumented aliases of 70–7F on the 8086.
      return _make(op, Mnemonic.jcc,
          operands: [_rel8()], condition: op & 0x0F);
    }
    if (op >= 0x91 && op <= 0x97) {
      return _make(op, Mnemonic.xchg,
          operands: [const Reg16Operand(Reg16.ax), Reg16Operand(Reg16.values[op & 7])],
          width: 16);
    }
    if (op >= 0xB0 && op <= 0xB7) {
      return _make(op, Mnemonic.mov,
          operands: [Reg8Operand(Reg8.values[op & 7]), _imm(8)], width: 8);
    }
    if (op >= 0xB8 && op <= 0xBF) {
      return _make(op, Mnemonic.mov,
          operands: [Reg16Operand(Reg16.values[op & 7]), _imm(16)], width: 16);
    }
    if (op >= 0xD8 && op <= 0xDF) {
      final m = ModRm(_u8());
      return _make(op, Mnemonic.esc,
          operands: [ImmOperand(((op & 7) << 3) | m.reg, 8), _rm(m, 16)],
          modrm: m);
    }

    switch (op) {
      case 0x80 || 0x81 || 0x82 || 0x83:
        final width = op == 0x81 || op == 0x83 ? 16 : 8;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        final ImmOperand src;
        if (op == 0x83) {
          final v = _s8();
          src = ImmOperand(v & 0xFFFF, 16);
        } else {
          src = _imm(width);
        }
        return _make(op, _aluOps[m.reg],
            operands: [dst, src], width: width, modrm: m);
      case 0x84 || 0x85:
        final width = op == 0x84 ? 8 : 16;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.test,
            operands: [_rm(m, width), _reg(m.reg, width)], width: width, modrm: m);
      case 0x86 || 0x87:
        final width = op == 0x86 ? 8 : 16;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.xchg,
            operands: [_reg(m.reg, width), _rm(m, width)], width: width, modrm: m);
      case 0x88 || 0x89:
        final width = op == 0x88 ? 8 : 16;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov,
            operands: [_rm(m, width), _reg(m.reg, width)], width: width, modrm: m);
      case 0x8A || 0x8B:
        final width = op == 0x8A ? 8 : 16;
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov,
            operands: [_reg(m.reg, width), _rm(m, width)], width: width, modrm: m);
      case 0x8C:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov,
            operands: [_rm(m, 16), SegOperand(SegReg.values[m.reg & 3])],
            width: 16,
            modrm: m);
      case 0x8D:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.lea,
            operands: [_reg(m.reg, 16), _rm(m, 16)], width: 16, modrm: m);
      case 0x8E:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.mov,
            operands: [SegOperand(SegReg.values[m.reg & 3]), _rm(m, 16)],
            width: 16,
            modrm: m);
      case 0x8F:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.pop,
            operands: [_rm(m, 16)], width: 16, modrm: m);
      case 0x90:
        return _make(op, Mnemonic.nop);
      case 0x98:
        return _make(op, Mnemonic.cbw, width: 8);
      case 0x99:
        return _make(op, Mnemonic.cwd, width: 16);
      case 0x9A:
        final offset = _u16();
        final segment = _u16();
        return _make(op, Mnemonic.callFar,
            operands: [FarOperand(segment, offset)]);
      case 0x9B:
        return _make(op, Mnemonic.wait);
      case 0x9C:
        return _make(op, Mnemonic.pushf, width: 16);
      case 0x9D:
        return _make(op, Mnemonic.popf, width: 16);
      case 0x9E:
        return _make(op, Mnemonic.sahf, width: 8);
      case 0x9F:
        return _make(op, Mnemonic.lahf, width: 8);
      case 0xA0 || 0xA1:
        final width = op == 0xA0 ? 8 : 16;
        return _make(op, Mnemonic.mov,
            operands: [_acc(width), _direct(width)], width: width);
      case 0xA2 || 0xA3:
        final width = op == 0xA2 ? 8 : 16;
        return _make(op, Mnemonic.mov,
            operands: [_direct(width), _acc(width)], width: width);
      case 0xA4 || 0xA5:
        return _make(op, Mnemonic.movs, width: op == 0xA4 ? 8 : 16);
      case 0xA6 || 0xA7:
        return _make(op, Mnemonic.cmps, width: op == 0xA6 ? 8 : 16);
      case 0xA8 || 0xA9:
        final width = op == 0xA8 ? 8 : 16;
        return _make(op, Mnemonic.test,
            operands: [_acc(width), _imm(width)], width: width);
      case 0xAA || 0xAB:
        return _make(op, Mnemonic.stos, width: op == 0xAA ? 8 : 16);
      case 0xAC || 0xAD:
        return _make(op, Mnemonic.lods, width: op == 0xAC ? 8 : 16);
      case 0xAE || 0xAF:
        return _make(op, Mnemonic.scas, width: op == 0xAE ? 8 : 16);
      case 0xC0 || 0xC2:
        // C0 is an undocumented alias of C2 on the 8086.
        return _make(op, Mnemonic.ret, operands: [_imm(16)]);
      case 0xC1 || 0xC3:
        return _make(op, Mnemonic.ret);
      case 0xC4:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.les,
            operands: [_reg(m.reg, 16), _rm(m, 16)], width: 16, modrm: m);
      case 0xC5:
        final m = ModRm(_u8());
        return _make(op, Mnemonic.lds,
            operands: [_reg(m.reg, 16), _rm(m, 16)], width: 16, modrm: m);
      case 0xC6 || 0xC7:
        final width = op == 0xC6 ? 8 : 16;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        return _make(op, Mnemonic.mov,
            operands: [dst, _imm(width)], width: width, modrm: m);
      case 0xC8 || 0xCA:
        return _make(op, Mnemonic.retf, operands: [_imm(16)]);
      case 0xC9 || 0xCB:
        return _make(op, Mnemonic.retf);
      case 0xCC:
        return _make(op, Mnemonic.int_, operands: [const ImmOperand(3, 8)]);
      case 0xCD:
        return _make(op, Mnemonic.int_, operands: [_imm(8)]);
      case 0xCE:
        return _make(op, Mnemonic.into);
      case 0xCF:
        return _make(op, Mnemonic.iret);
      case 0xD0 || 0xD1 || 0xD2 || 0xD3:
        final width = (op & 1) == 0 ? 8 : 16;
        final m = ModRm(_u8());
        final count = op < 0xD2
            ? const ImmOperand(1, 8)
            : const Reg8Operand(Reg8.cl);
        return _make(op, _shiftOps[m.reg],
            operands: [_rm(m, width), count], width: width, modrm: m);
      case 0xD4:
        return _make(op, Mnemonic.aam, operands: [_imm(8)], width: 8);
      case 0xD5:
        return _make(op, Mnemonic.aad, operands: [_imm(8)], width: 8);
      case 0xD6:
        return _make(op, Mnemonic.salc, width: 8);
      case 0xD7:
        return _make(op, Mnemonic.xlat, width: 8);
      case 0xE0:
        return _make(op, Mnemonic.loopne, operands: [_rel8()]);
      case 0xE1:
        return _make(op, Mnemonic.loope, operands: [_rel8()]);
      case 0xE2:
        return _make(op, Mnemonic.loop, operands: [_rel8()]);
      case 0xE3:
        return _make(op, Mnemonic.jcxz, operands: [_rel8()]);
      case 0xE4 || 0xE5:
        final width = op == 0xE4 ? 8 : 16;
        return _make(op, Mnemonic.in_,
            operands: [_acc(width), ImmOperand(_u8(), 8)], width: width);
      case 0xE6 || 0xE7:
        final width = op == 0xE6 ? 8 : 16;
        return _make(op, Mnemonic.out,
            operands: [ImmOperand(_u8(), 8), _acc(width)], width: width);
      case 0xE8:
        return _make(op, Mnemonic.call, operands: [_rel16()]);
      case 0xE9:
        return _make(op, Mnemonic.jmp, operands: [_rel16()]);
      case 0xEA:
        final offset = _u16();
        final segment = _u16();
        return _make(op, Mnemonic.jmpFar,
            operands: [FarOperand(segment, offset)]);
      case 0xEB:
        return _make(op, Mnemonic.jmp, operands: [_rel8()]);
      case 0xEC || 0xED:
        final width = op == 0xEC ? 8 : 16;
        return _make(op, Mnemonic.in_,
            operands: [_acc(width), const Reg16Operand(Reg16.dx)], width: width);
      case 0xEE || 0xEF:
        final width = op == 0xEE ? 8 : 16;
        return _make(op, Mnemonic.out,
            operands: [const Reg16Operand(Reg16.dx), _acc(width)], width: width);
      case 0xF0 || 0xF1 || 0xF2 || 0xF3:
        return _make(op, Mnemonic.nop);
      case 0xF4:
        return _make(op, Mnemonic.hlt);
      case 0xF5:
        return _make(op, Mnemonic.cmc);
      case 0xF6 || 0xF7:
        final width = op == 0xF6 ? 8 : 16;
        final m = ModRm(_u8());
        final dst = _rm(m, width);
        return switch (m.reg) {
          0 || 1 => _make(op, Mnemonic.test,
              operands: [dst, _imm(width)], width: width, modrm: m),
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
        final dst = _rm(m, 8);
        return switch (m.reg) {
          0 => _make(op, Mnemonic.inc, operands: [dst], width: 8, modrm: m),
          1 => _make(op, Mnemonic.dec, operands: [dst], width: 8, modrm: m),
          _ => _make(op, Mnemonic.undefined, operands: [dst], modrm: m),
        };
      case 0xFF:
        final m = ModRm(_u8());
        final dst = _rm(m, 16);
        return switch (m.reg) {
          0 => _make(op, Mnemonic.inc, operands: [dst], width: 16, modrm: m),
          1 => _make(op, Mnemonic.dec, operands: [dst], width: 16, modrm: m),
          2 => _make(op, Mnemonic.call, operands: [dst], width: 16, modrm: m),
          3 => _make(op, Mnemonic.callFar, operands: [dst], width: 16, modrm: m),
          4 => _make(op, Mnemonic.jmp, operands: [dst], width: 16, modrm: m),
          5 => _make(op, Mnemonic.jmpFar, operands: [dst], width: 16, modrm: m),
          _ => _make(op, Mnemonic.push, operands: [dst], width: 16, modrm: m),
        };
    }
    return _make(op, Mnemonic.undefined);
  }
}
