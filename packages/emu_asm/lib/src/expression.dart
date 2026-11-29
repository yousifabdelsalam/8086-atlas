import 'diagnostic.dart';
import 'lexer.dart';
import 'symbols.dart';

/// Result of evaluating an expression.
final class Value {
  const Value(
    this.number, {
    this.known = true,
    this.segment,
    this.symbol,
    this.isSegmentBase = false,
    this.offsetOperator = false,
    this.wide,
  });

  const Value.unknown({this.symbol, this.segment}) : number = 0, known = false, isSegmentBase = false, offsetOperator = false, wide = null;

  final int number;

  /// The exact value of a literal wider than 32 bits (64-bit mode), since
  /// [number] is not exact above 53 bits in JavaScript.
  final BigInt? wide;

  /// The value as an exact 64-bit two's-complement number.
  BigInt get value64 => (wide ?? BigInt.from(number)).toUnsigned(64);

  /// False when it depends on a symbol not yet defined in this pass.
  final bool known;

  /// Segment the value is an offset in (relocatable address), or null.
  final String? segment;

  /// The symbol the expression is based on (for size and kind).
  final AsmSymbol? symbol;

  /// A segment *base* (`SEG x`, `@DATA`, a segment name): needs an EXE
  /// relocation.
  final bool isSegmentBase;

  /// Written with OFFSET: always an immediate, never memory.
  final bool offsetOperator;

  bool get isAddress => segment != null && !isSegmentBase;

  /// Refers to data (or a code label) that MOV would read from memory.
  bool get looksLikeMemory =>
      !offsetOperator &&
      !isSegmentBase &&
      symbol != null &&
      (symbol!.kind == SymbolKind.variable || symbol!.kind == SymbolKind.label || symbol!.kind == SymbolKind.procedure);

  Value copyWith({
    int? number,
    bool? known,
    String? segment,
    bool clearSegment = false,
    AsmSymbol? symbol,
    bool clearSymbol = false,
    bool? isSegmentBase,
    bool? offsetOperator,
  }) => Value(
    number ?? this.number,
    known: known ?? this.known,
    segment: clearSegment ? null : (segment ?? this.segment),
    symbol: clearSymbol ? null : (symbol ?? this.symbol),
    isSegmentBase: isSegmentBase ?? this.isSegmentBase,
    offsetOperator: offsetOperator ?? this.offsetOperator,
  );
}

/// Things an expression can look up.
abstract interface class ExprContext {
  SymbolTable get symbols;

  /// `$`: the current offset.
  int get location;
  String? get currentSegment;

  /// Paragraph number of a segment inside the image (for `SEG` in EXE).
  int segmentParagraph(String segment);

  /// Whether undefined symbols are errors now (final pass).
  bool get finalPass;
}

/// Recursive-descent evaluator over a token list.
///
/// Grammar (lowest to highest precedence):
/// `OR/XOR`, `AND`, `NOT`, `+ -`, `* / MOD SHL SHR`, unary
/// (`- + OFFSET SEG LOW HIGH TYPE SIZE LENGTH`), primary.
final class ExpressionParser {
  ExpressionParser(this._tokens, this._ctx);

  static final _lectureHex = RegExp(r'^[A-F][0-9A-F]+H$');

  final List<Token> _tokens;
  final ExprContext _ctx;
  int _pos = 0;

  static Value evaluate(List<Token> tokens, ExprContext ctx) {
    if (tokens.isEmpty) {
      throw const AsmError('asm.missing_value', 'A value is missing here.');
    }
    final p = ExpressionParser(tokens, ctx);
    final v = p._or();
    if (p._pos < tokens.length) {
      final t = tokens[p._pos];
      throw AsmError('asm.syntax', "Unexpected '$t' in this expression.", column: t.column, length: t.text.length);
    }
    return v;
  }

  Token? get _peek => _pos < _tokens.length ? _tokens[_pos] : null;

  bool _word(String w) {
    if (_peek?.isWord(w) ?? false) {
      _pos++;
      return true;
    }
    return false;
  }

  bool _punct(String p) {
    if (_peek?.isPunct(p) ?? false) {
      _pos++;
      return true;
    }
    return false;
  }

  Value _number(Value a, Value b, int Function(int, int) op) => Value(op(a.number, b.number), known: a.known && b.known);

  Value _or() {
    var v = _and();
    while (true) {
      if (_word('OR')) {
        v = _number(v, _and(), (a, b) => a | b);
      } else if (_word('XOR')) {
        v = _number(v, _and(), (a, b) => a ^ b);
      } else {
        return v;
      }
    }
  }

  Value _and() {
    var v = _not();
    while (_word('AND')) {
      v = _number(v, _not(), (a, b) => a & b);
    }
    return v;
  }

  Value _not() {
    if (_word('NOT')) {
      final v = _not();
      return Value(~v.number & 0xFFFF, known: v.known);
    }
    return _additive();
  }

  Value _additive() {
    var v = _multiplicative();
    while (true) {
      if (_punct('+')) {
        final r = _multiplicative();
        v = _add(v, r);
      } else if (_punct('-')) {
        final r = _multiplicative();
        v = _subtract(v, r);
      } else {
        return v;
      }
    }
  }

  Value _add(Value a, Value b) {
    if (a.isAddress && b.isAddress) {
      throw const AsmError(
        'asm.add_addresses',
        'Two addresses cannot be added together.',
        hint: 'Subtract them to get a distance, or add a number to one address.',
      );
    }
    final base = a.isAddress || a.isSegmentBase ? a : b;
    return base.copyWith(number: a.number + b.number, known: a.known && b.known);
  }

  Value _subtract(Value a, Value b) {
    if (a.isAddress && b.isAddress) {
      // Distance between two labels: a plain number.
      return Value(a.number - b.number, known: a.known && b.known);
    }
    return a.copyWith(number: a.number - b.number, known: a.known && b.known);
  }

  Value _multiplicative() {
    var v = _unary();
    while (true) {
      if (_punct('*')) {
        v = _number(v, _unary(), (a, b) => a * b);
      } else if (_punct('/')) {
        final r = _unary();
        if (r.known && r.number == 0) {
          throw const AsmError('asm.divide_by_zero', 'Division by zero in an expression.');
        }
        v = _number(v, r, (a, b) => b == 0 ? 0 : a ~/ b);
      } else if (_word('MOD')) {
        final r = _unary();
        v = _number(v, r, (a, b) => b == 0 ? 0 : a % b);
      } else if (_word('SHL')) {
        v = _number(v, _unary(), (a, b) => a << b);
      } else if (_word('SHR')) {
        v = _number(v, _unary(), (a, b) => a >> b);
      } else {
        return v;
      }
    }
  }

  Value _unary() {
    if (_punct('-')) {
      final v = _unary();
      return Value(-v.number, known: v.known, wide: v.wide == null ? null : -v.wide!);
    }
    if (_punct('+')) return _unary();
    if (_word('OFFSET')) {
      final v = _unary();
      return v.copyWith(offsetOperator: true);
    }
    if (_word('SEG')) {
      final v = _unary();
      final seg = v.segment ?? _ctx.currentSegment;
      return Value(seg == null ? 0 : _ctx.segmentParagraph(seg), known: v.known, segment: seg, isSegmentBase: true);
    }
    if (_word('LOW')) {
      final v = _unary();
      return Value(v.number & 0xFF, known: v.known);
    }
    if (_word('HIGH')) {
      final v = _unary();
      return Value((v.number >> 8) & 0xFF, known: v.known);
    }
    if (_word('TYPE') || _word('SIZE') || _word('LENGTH')) {
      final op = _tokens[_pos - 1].upper;
      final v = _unary();
      final s = v.symbol;
      if (s == null) return Value(0, known: v.known);
      final size = s.kind == SymbolKind.variable ? s.size : (s.far ? 0xFFFE : 0xFFFF);
      return Value(switch (op) {
        'TYPE' => size,
        'LENGTH' => s.count,
        _ => size * s.count,
      }, known: v.known);
    }
    return _primary();
  }

  Value _primary() {
    final t = _peek;
    if (t == null) {
      throw const AsmError('asm.missing_value', 'A value is missing at the end.');
    }
    _pos++;
    switch (t.kind) {
      case TokenKind.number:
        final wide = Lexer.parseWide(t.text);
        return Value(t.value, wide: wide != null && wide > BigInt.from(0xFFFFFFFF) ? wide : null);
      case TokenKind.string:
        if (t.text.isEmpty || t.text.length > 2) {
          throw AsmError(
            'asm.string_as_number',
            "'${t.text}' is text, not a number.",
            hint:
                'Only 1 or 2 characters can be used as a number; '
                'put longer text in DB.',
            column: t.column,
          );
        }
        var n = 0;
        for (final c in t.text.codeUnits) {
          n = (n << 8) | (c & 0xFF);
        }
        return Value(n);
      case TokenKind.punct:
        if (t.text == r'$') {
          return Value(_ctx.location, segment: _ctx.currentSegment);
        }
        if (t.text == '(') {
          final v = _or();
          if (!_punct(')')) {
            throw AsmError('asm.syntax', "Missing ')'.", column: t.column);
          }
          return v;
        }
        throw AsmError('asm.syntax', "Unexpected '${t.text}'.", column: t.column);
      case TokenKind.identifier:
        return _symbol(t);
    }
  }

  Value _symbol(Token t) {
    final upper = t.upper;
    if (upper == '@DATA' || upper == '@CODE' || upper == '@STACK') {
      final seg = upper.substring(1);
      return Value(_ctx.segmentParagraph(seg), segment: seg, isSegmentBase: true);
    }
    final symbol = _ctx.symbols[t.text];
    // Some course examples omit the leading zero in hex literals such as D6H.
    // A declared symbol, including a forward reference, takes precedence.
    if (symbol == null && _lectureHex.hasMatch(upper)) return Value(Lexer.parseNumber(t.text, t.column));
    if (symbol == null || (!_ctx.finalPass && !_ctx.symbols.isKnownNow(t.text))) {
      if (symbol == null && _ctx.finalPass) {
        throw AsmError(
          'asm.undefined_symbol',
          "'${t.text}' is not defined.",
          hint:
              'Check the spelling, or define it as a label (name:) or a '
              'variable (name DB ...).',
          column: t.column,
          length: t.text.length,
        );
      }
      return Value.unknown(symbol: symbol, segment: symbol?.segment);
    }
    return switch (symbol.kind) {
      SymbolKind.constant => Value(symbol.value, symbol: symbol),
      SymbolKind.segment => Value(
        _ctx.segmentParagraph(symbol.name),
        segment: symbol.name.toUpperCase(),
        isSegmentBase: true,
        symbol: symbol,
      ),
      _ => Value(symbol.value, segment: symbol.segment, symbol: symbol),
    };
  }
}
