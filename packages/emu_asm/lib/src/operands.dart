import 'package:emu_core/emu_core.dart';

import 'diagnostic.dart';
import 'expression.dart';
import 'lexer.dart';
import 'symbols.dart';

enum Distance { short, near, far }

/// A parsed operand of a source instruction.
sealed class AsmOperand {
  const AsmOperand(this.column, {this.size, this.distance});

  final int column;

  /// Explicit size in bytes from `BYTE PTR` (1), `WORD PTR` (2), `DWORD PTR` (4),
  /// `QWORD PTR` (8).
  final int? size;
  final Distance? distance;
}

final class RegOperand extends AsmOperand {
  const RegOperand(super.column, {this.r8, this.r16, this.extended = false, this.quad = false});
  final Reg8? r8;
  final Reg16? r16;

  final bool extended;

  /// A 64-bit register (RAX…R15).
  final bool quad;
  int get width => r8 != null ? 8 : (quad ? 64 : (extended ? 32 : 16));

  /// The register number 0–15 used in ModRM / REX.
  int get code => r8?.code ?? r16!.index;
  String get name => r8?.label ?? r16!.labelFor(width);
  bool get isAccumulator => code == 0;
}

final class SegRegOperand extends AsmOperand {
  const SegRegOperand(super.column, this.seg);
  final SegReg seg;
}

final class MemOperandSpec extends AsmOperand {
  const MemOperandSpec(
    super.column, {
    required this.displacement,
    required this.hasDisplacement,
    this.base,
    this.index,
    this.segmentOverride,
    this.addressWidth = 16,
    this.indexScale = 1,
    super.size,
    super.distance,
  });

  final Reg16? base;
  final Reg16? index;
  final Value displacement;
  final bool hasDisplacement;
  final SegReg? segmentOverride;
  final int addressWidth;
  final int indexScale;

  bool get isDirect => base == null && index == null;

  /// Size from PTR, else from the variable it names.
  int? get effectiveSize {
    if (size != null) return size;
    final s = displacement.symbol;
    if (s != null && s.kind == SymbolKind.variable && s.size > 0) return s.size;
    return null;
  }

  /// The segment register the CPU uses without a prefix.
  SegReg get defaultSegment => base == Reg16.bp || base == Reg16.sp ? SegReg.ss : SegReg.ds;
}

final class ImmOperandSpec extends AsmOperand {
  const ImmOperandSpec(super.column, this.value, {super.size, super.distance});
  final Value value;
}

/// A far immediate target `segment:offset` (JMP/CALL only).
final class FarImmOperand extends AsmOperand {
  const FarImmOperand(super.column, this.segment, this.offset);
  final Value segment;
  final Value offset;
}

/// Turns the tokens of one operand into an [AsmOperand].
abstract final class OperandParser {
  static const reg8 = {
    'AL': Reg8.al, 'CL': Reg8.cl, 'DL': Reg8.dl, 'BL': Reg8.bl, //
    'AH': Reg8.ah, 'CH': Reg8.ch, 'DH': Reg8.dh, 'BH': Reg8.bh,
  };
  static const reg16 = {
    'AX': Reg16.ax, 'CX': Reg16.cx, 'DX': Reg16.dx, 'BX': Reg16.bx, //
    'SP': Reg16.sp, 'BP': Reg16.bp, 'SI': Reg16.si, 'DI': Reg16.di,
  };
  static const segRegs = {'ES': SegReg.es, 'CS': SegReg.cs, 'SS': SegReg.ss, 'DS': SegReg.ds};

  /// Every 64-bit-mode register name: RAX…R15, EAX…R15D, R8W…R15W,
  /// SPL…DIL and R8B…R15B (R8L… too, as in Intel's manuals).
  static final Map<String, RegOperand Function(int column)> x64Registers = {
    for (final r in Reg16.values) r.quadLabel: (c) => RegOperand(c, r16: r, quad: true),
    for (final r in Reg16.values) r.extendedLabel: (c) => RegOperand(c, r16: r, extended: true),
    for (final r in Reg16.values.where((r) => r.isNew)) r.label: (c) => RegOperand(c, r16: r),
    for (final r in Reg8.values.where((r) => r.needsRex)) r.label: (c) => RegOperand(c, r8: r),
    for (final r in Reg8.values.where((r) => r.index >= Reg8.r8b.index)) r.label.replaceFirst('B', 'L'): (c) => RegOperand(c, r8: r),
  };

  static bool isRegisterName(String upper) =>
      reg8.containsKey(upper) || reg16.containsKey(upper) || segRegs.containsKey(upper) || x64Registers.containsKey(upper);

  static AsmOperand parse(List<Token> input, ExprContext ctx, {CpuModel model = CpuModel.i8086}) {
    if (input.isEmpty) {
      throw const AsmError('asm.missing_operand', 'An operand is missing.');
    }
    final column = input.first.column;
    var tokens = input;
    int? size;
    Distance? distance;

    // Leading modifiers.
    while (tokens.isNotEmpty) {
      final t = tokens.first;
      final next = tokens.length > 1 ? tokens[1] : null;
      final sizeWord = switch (t.upper) {
        'BYTE' => 1,
        'WORD' => 2,
        'DWORD' => 4,
        'QWORD' when model.is64 => 8,
        'QWORDPTR' when model.is64 && next != null && ctx.symbols[t.text] == null => 8,
        'BYTEPTR' when next != null && ctx.symbols[t.text] == null => 1,
        'WORDPTR' when next != null && ctx.symbols[t.text] == null => 2,
        'DWORDPTR' when next != null && ctx.symbols[t.text] == null => 4,
        _ => null,
      };
      if (sizeWord != null && t.kind == TokenKind.identifier) {
        size = sizeWord;
        tokens = tokens.sublist(next?.isWord('PTR') ?? false ? 2 : 1);
        continue;
      }
      if ((t.isWord('B') || t.isWord('W')) && (next?.isPunct('.') ?? false)) {
        size = t.isWord('B') ? 1 : 2;
        tokens = tokens.sublist(2);
        continue;
      }
      if (t.isWord('SHORT')) {
        distance = Distance.short;
        tokens = tokens.sublist(1);
        continue;
      }
      if (t.isWord('NEAR') || t.isWord('FAR')) {
        distance = t.isWord('FAR') ? Distance.far : Distance.near;
        tokens = tokens.sublist(next?.isWord('PTR') ?? false ? 2 : 1);
        continue;
      }
      break;
    }
    if (tokens.isEmpty) {
      throw AsmError('asm.missing_operand', 'The operand after the size is missing.', column: column);
    }

    // Segment override `ES:`.
    SegReg? override;
    if (tokens.length >= 2 && segRegs.containsKey(tokens[0].upper) && tokens[1].isPunct(':')) {
      override = segRegs[tokens[0].upper];
      tokens = tokens.sublist(2);
      if (tokens.isEmpty) {
        throw AsmError('asm.missing_operand', 'An address is missing after ${override!.label}:.', column: column);
      }
    }

    if (tokens.length == 1 && override == null) {
      final upper = tokens.first.upper;
      if (tokens.first.kind == TokenKind.identifier) {
        if (reg8.containsKey(upper)) return RegOperand(column, r8: reg8[upper]);
        if (reg16.containsKey(upper)) return RegOperand(column, r16: reg16[upper]);
        final x64 = model.is64 ? x64Registers[upper] : null;
        if (x64 != null) return x64(column);
        if (model == CpuModel.i80386 && upper.startsWith('E')) {
          final register = reg16[upper.substring(1)];
          if (register != null) return RegOperand(column, r16: register, extended: true);
        }
        if (segRegs.containsKey(upper)) return SegRegOperand(column, segRegs[upper]!);
      }
    }

    final hasBracket = tokens.any((t) => t.isPunct('['));
    if (!hasBracket) {
      final value = ExpressionParser.evaluate(tokens, ctx);
      final memory = override != null || value.looksLikeMemory;
      if (!memory) {
        return ImmOperandSpec(column, value, size: size, distance: distance);
      }
      return MemOperandSpec(column, displacement: value, hasDisplacement: true, segmentOverride: override, size: size, distance: distance);
    }
    if (model.is64) return _memory64(tokens, ctx, column, size, distance);
    return _memory(tokens, ctx, column, override, size, distance, model);
  }

  /// `[base + index*scale + displacement]` with 64-bit (or 32-bit) registers.
  static MemOperandSpec _memory64(List<Token> tokens, ExprContext ctx, int column, int? size, Distance? distance) {
    final terms = <(int, List<Token>)>[];
    var current = <Token>[];
    var sign = 1;
    var depth = 0;
    void flush() {
      if (current.isNotEmpty) terms.add((sign, current));
      current = <Token>[];
      sign = 1;
    }

    for (final t in tokens) {
      if (t.isPunct('(')) depth++;
      if (t.isPunct(')')) depth--;
      if (depth == 0 && (t.isPunct('[') || t.isPunct(']'))) {
        flush();
        continue;
      }
      if (depth == 0 && (t.isPunct('+') || t.isPunct('-'))) {
        if (current.isNotEmpty) {
          flush();
          sign = t.isPunct('-') ? -1 : 1;
        } else if (t.isPunct('-')) {
          sign = -sign;
        }
        continue;
      }
      current.add(t);
    }
    flush();

    Reg16? base;
    Reg16? index;
    var scale = 1;
    int? width;
    final disp = <Token>[];
    for (final (s, term) in terms) {
      final first = term.first;
      final reg = first.kind == TokenKind.identifier ? x64Registers[first.upper]?.call(first.column) : null;
      final legacy = first.kind == TokenKind.identifier && (reg16.containsKey(first.upper) || reg8.containsKey(first.upper));
      if (legacy || (reg != null && reg.width < 32)) {
        throw AsmError(
          'asm.x64_address',
          '${first.upper} cannot form an address in 64-bit mode.',
          hint: 'Use 64-bit registers: [RBX], [RSI+8], [RBX+RCX*8].',
          column: first.column,
        );
      }
      if (reg == null) {
        if (disp.isNotEmpty || s < 0) disp.add(Token(TokenKind.punct, s < 0 ? '-' : '+', first.column));
        disp.addAll(term);
        continue;
      }
      if (width != null && width != reg.width) {
        throw AsmError('asm.mixed_address_width', 'Use either 64-bit or 32-bit registers in one address.', column: first.column);
      }
      width = reg.width;
      final factor = term.length == 1 ? 1 : (term.length == 3 && term[1].isPunct('*') ? int.tryParse(term[2].text) : null);
      if (s < 0 || !const {1, 2, 4, 8}.contains(factor)) {
        throw AsmError(
          'asm.bad_scaled_index',
          'An index register can be multiplied by 1, 2, 4 or 8 and cannot be subtracted.',
          hint: '[RBX+RCX*8]',
          column: first.column,
        );
      }
      if (factor == 1 && base == null) {
        base = reg.r16;
      } else if (index == null && reg.r16 != Reg16.sp) {
        index = reg.r16;
        scale = factor!;
      } else {
        throw AsmError(
          'asm.bad_address_registers',
          'An address has at most one base and one index register; RSP can only be the base.',
          column: first.column,
        );
      }
    }
    final value = disp.isEmpty ? const Value(0) : ExpressionParser.evaluate(disp, ctx);
    return MemOperandSpec(
      column,
      base: base,
      index: index,
      addressWidth: width ?? 64,
      indexScale: scale,
      displacement: value,
      hasDisplacement: disp.isNotEmpty,
      size: size,
      distance: distance,
    );
  }

  static Reg16? _extendedRegister(Token token) =>
      token.kind == TokenKind.identifier && token.upper.startsWith('E') ? reg16[token.upper.substring(1)] : null;

  static MemOperandSpec _memory(
    List<Token> tokens,
    ExprContext ctx,
    int column,
    SegReg? override,
    int? size,
    Distance? distance,
    CpuModel model,
  ) {
    // Split into signed additive terms; brackets act as '+'.
    final terms = <(int, List<Token>)>[];
    var current = <Token>[];
    var sign = 1;
    var depth = 0;
    void flush() {
      if (current.isNotEmpty) terms.add((sign, current));
      current = <Token>[];
      sign = 1;
    }

    for (final t in tokens) {
      if (t.isPunct('(')) depth++;
      if (t.isPunct(')')) depth--;
      if (depth == 0 && (t.isPunct('[') || t.isPunct(']'))) {
        flush();
        continue;
      }
      if (depth == 0 && (t.isPunct('+') || t.isPunct('-'))) {
        if (current.isNotEmpty) {
          flush();
          sign = t.isPunct('-') ? -1 : 1;
        } else if (t.isPunct('-')) {
          sign = -sign;
        }
        continue;
      }
      current.add(t);
    }
    flush();

    Reg16? base;
    Reg16? index;
    final extended = model == CpuModel.i80386 && terms.any((entry) => entry.$2.any((token) => _extendedRegister(token) != null));
    var indexScale = 1;
    final disp = <Token>[];
    for (final (s, term) in terms) {
      // `ES:[BX]` written inside brackets: `[ES:BX]`.
      if (term.length >= 3 && segRegs.containsKey(term[0].upper) && term[1].isPunct(':')) {
        override = segRegs[term[0].upper];
        term.removeRange(0, 2);
      }
      final register = extended ? _extendedRegister(term.first) : null;
      if (register != null) {
        final scale = term.length == 1 ? 1 : (term.length == 3 && term[1].isPunct('*') ? int.tryParse(term[2].text) : null);
        if (s < 0 || !const {1, 2, 4, 8}.contains(scale)) {
          throw AsmError('asm.bad_scaled_index', 'Use a 32-bit register with a scale of 1, 2, 4 or 8.', column: term.first.column);
        }
        if (term.length == 1 && base == null) {
          base = register;
        } else if (index == null && register != Reg16.sp) {
          index = register;
          indexScale = scale!;
        } else {
          throw AsmError(
            'asm.bad_address_registers',
            'A 32-bit address can have one base and one index. ESP can only be the base.',
            column: term.first.column,
          );
        }
        continue;
      }
      if (term.length == 1 && term[0].kind == TokenKind.identifier && isRegisterName(term[0].upper)) {
        if (extended) {
          throw AsmError('asm.mixed_address_width', 'Use either 16-bit or 32-bit registers in an address.', column: term[0].column);
        }
        final t = term[0];
        final r = reg16[t.upper];
        if (s < 0) {
          throw AsmError(
            'asm.bad_address_registers',
            'A register cannot be subtracted inside [ ].',
            hint: 'Only BX/BP + SI/DI + a number are allowed.',
            column: t.column,
          );
        }
        if (r == Reg16.bx || r == Reg16.bp) {
          if (base != null) {
            throw AsmError(
              'asm.bad_address_registers',
              'Only one of BX or BP can be used in an address.',
              hint: 'Use one base register (BX or BP) and one index register (SI or DI).',
              column: t.column,
            );
          }
          base = r;
          continue;
        }
        if (r == Reg16.si || r == Reg16.di) {
          if (index != null) {
            throw AsmError(
              'asm.bad_address_registers',
              'Only one of SI or DI can be used in an address.',
              hint: 'Use one base register (BX or BP) and one index register (SI or DI).',
              column: t.column,
            );
          }
          index = r;
          continue;
        }
        throw AsmError(
          'asm.bad_address_registers',
          '${t.upper} cannot be used inside [ ] on the 8086.',
          hint:
              'Only BX, BP, SI and DI can form an address. '
              'Copy ${t.upper} into BX first: MOV BX, ${t.upper}.',
          column: t.column,
          length: t.text.length,
        );
      }
      if (disp.isNotEmpty || s < 0) {
        disp.add(Token(TokenKind.punct, s < 0 ? '-' : '+', term.first.column));
      }
      disp.addAll(term);
    }
    final value = disp.isEmpty ? const Value(0) : ExpressionParser.evaluate(disp, ctx);
    return MemOperandSpec(
      column,
      base: base,
      index: index,
      addressWidth: extended ? 32 : 16,
      indexScale: indexScale,
      displacement: value,
      hasDisplacement: disp.isNotEmpty,
      segmentOverride: override,
      size: size,
      distance: distance,
    );
  }
}
