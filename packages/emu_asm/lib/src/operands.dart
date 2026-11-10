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

  /// Explicit size in bytes from `BYTE PTR` (1), `WORD PTR` (2), `DWORD PTR` (4).
  final int? size;
  final Distance? distance;
}

final class RegOperand extends AsmOperand {
  const RegOperand(super.column, {this.r8, this.r16});
  final Reg8? r8;
  final Reg16? r16;

  int get width => r8 != null ? 8 : 16;
  int get code => r8?.index ?? r16!.index;
  String get name => r8?.label ?? r16!.label;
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
    super.size,
    super.distance,
  });

  final Reg16? base;
  final Reg16? index;
  final Value displacement;
  final bool hasDisplacement;
  final SegReg? segmentOverride;

  bool get isDirect => base == null && index == null;

  /// Size from PTR, else from the variable it names.
  int? get effectiveSize {
    if (size != null) return size;
    final s = displacement.symbol;
    if (s != null && s.kind == SymbolKind.variable && s.size > 0) return s.size;
    return null;
  }

  /// The segment register the CPU uses without a prefix.
  SegReg get defaultSegment => base == Reg16.bp ? SegReg.ss : SegReg.ds;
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
  static const segRegs = {
    'ES': SegReg.es, 'CS': SegReg.cs, 'SS': SegReg.ss, 'DS': SegReg.ds,
  };

  static bool isRegisterName(String upper) =>
      reg8.containsKey(upper) || reg16.containsKey(upper) || segRegs.containsKey(upper);

  static AsmOperand parse(List<Token> input, ExprContext ctx) {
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
      throw AsmError('asm.missing_operand', 'The operand after the size is missing.',
          column: column);
    }

    // Segment override `ES:`.
    SegReg? override;
    if (tokens.length >= 2 &&
        segRegs.containsKey(tokens[0].upper) &&
        tokens[1].isPunct(':')) {
      override = segRegs[tokens[0].upper];
      tokens = tokens.sublist(2);
      if (tokens.isEmpty) {
        throw AsmError('asm.missing_operand',
            'An address is missing after ${override!.label}:.', column: column);
      }
    }

    if (tokens.length == 1 && override == null) {
      final upper = tokens.first.upper;
      if (tokens.first.kind == TokenKind.identifier) {
        if (reg8.containsKey(upper)) return RegOperand(column, r8: reg8[upper]);
        if (reg16.containsKey(upper)) return RegOperand(column, r16: reg16[upper]);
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
      return MemOperandSpec(
        column,
        displacement: value,
        hasDisplacement: true,
        segmentOverride: override,
        size: size,
        distance: distance,
      );
    }
    return _memory(tokens, ctx, column, override, size, distance);
  }

  static MemOperandSpec _memory(
    List<Token> tokens,
    ExprContext ctx,
    int column,
    SegReg? override,
    int? size,
    Distance? distance,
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
    final disp = <Token>[];
    for (final (s, term) in terms) {
      // `ES:[BX]` written inside brackets: `[ES:BX]`.
      if (term.length >= 3 && segRegs.containsKey(term[0].upper) && term[1].isPunct(':')) {
        override = segRegs[term[0].upper];
        term.removeRange(0, 2);
      }
      if (term.length == 1 && term[0].kind == TokenKind.identifier && isRegisterName(term[0].upper)) {
        final t = term[0];
        final r = reg16[t.upper];
        if (s < 0) {
          throw AsmError('asm.bad_address_registers',
              'A register cannot be subtracted inside [ ].',
              hint: 'Only BX/BP + SI/DI + a number are allowed.', column: t.column);
        }
        if (r == Reg16.bx || r == Reg16.bp) {
          if (base != null) {
            throw AsmError('asm.bad_address_registers',
                'Only one of BX or BP can be used in an address.',
                hint: 'Use one base register (BX or BP) and one index register (SI or DI).',
                column: t.column);
          }
          base = r;
          continue;
        }
        if (r == Reg16.si || r == Reg16.di) {
          if (index != null) {
            throw AsmError('asm.bad_address_registers',
                'Only one of SI or DI can be used in an address.',
                hint: 'Use one base register (BX or BP) and one index register (SI or DI).',
                column: t.column);
          }
          index = r;
          continue;
        }
        throw AsmError('asm.bad_address_registers',
            '${t.upper} cannot be used inside [ ] on the 8086.',
            hint: 'Only BX, BP, SI and DI can form an address. '
                'Copy ${t.upper} into BX first: MOV BX, ${t.upper}.',
            column: t.column,
            length: t.text.length);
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
      displacement: value,
      hasDisplacement: disp.isNotEmpty,
      segmentOverride: override,
      size: size,
      distance: distance,
    );
  }
}
