import 'diagnostic.dart';

enum TokenKind {
  identifier,
  number,
  string,

  /// One of `, : [ ] ( ) + - * / ? $ & < > .`
  punct,
}

/// One lexical token of a source line.
final class Token {
  const Token(this.kind, this.text, this.column, {this.value = 0});

  final TokenKind kind;

  /// Original spelling (strings without quotes).
  final String text;

  /// 1-based column.
  final int column;

  /// Numeric value for [TokenKind.number].
  final int value;

  String get upper => text.toUpperCase();

  bool isPunct(String p) => kind == TokenKind.punct && text == p;
  bool isWord(String w) => kind == TokenKind.identifier && upper == w;

  int get end => column + (kind == TokenKind.string ? text.length + 2 : text.length);

  Token withText(String newText) => Token(kind, newText, column, value: value);

  @override
  String toString() => kind == TokenKind.string ? "'$text'" : text;
}

/// Splits one line into tokens. Comments (`;`) are dropped.
abstract final class Lexer {
  static bool _isIdentStart(int c) =>
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F || // _
      c == 0x40 || // @
      c == 0x3F || // ?
      c == 0x2E; //  . (directives like .MODEL)

  static bool _isIdentPart(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x24; // $

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  static List<Token> tokenize(String line) {
    final tokens = <Token>[];
    var i = 0;
    final n = line.length;
    while (i < n) {
      final c = line.codeUnitAt(i);
      if (c == 0x3B) break; // ;
      if (c == 0x20 || c == 0x09 || c == 0x0D) {
        i++;
        continue;
      }
      final col = i + 1;
      if (c == 0x27 || c == 0x22) {
        final quote = c;
        final buffer = StringBuffer();
        var j = i + 1;
        var closed = false;
        while (j < n) {
          final d = line.codeUnitAt(j);
          if (d == quote) {
            if (j + 1 < n && line.codeUnitAt(j + 1) == quote) {
              buffer.writeCharCode(quote);
              j += 2;
              continue;
            }
            closed = true;
            break;
          }
          buffer.writeCharCode(d);
          j++;
        }
        if (!closed) {
          throw AsmError(
            'asm.unterminated_string',
            'This text has no closing quote.',
            hint: 'Add a matching ${String.fromCharCode(quote)} at the end.',
            column: col,
            length: n - i,
          );
        }
        tokens.add(Token(TokenKind.string, buffer.toString(), col));
        i = j + 1;
        continue;
      }
      if (_isDigit(c)) {
        var j = i;
        while (j < n && _isIdentPart(line.codeUnitAt(j)) && line.codeUnitAt(j) != 0x2E) {
          j++;
        }
        final text = line.substring(i, j);
        tokens.add(Token(TokenKind.number, text, col, value: parseNumber(text, col)));
        i = j;
        continue;
      }
      if (c == 0x2E && tokens.isNotEmpty && tokens.last.end == col && (tokens.last.isWord('B') || tokens.last.isWord('W'))) {
        // `b.` / `w.` size prefixes (emu8086): the dot is punctuation.
        tokens.add(Token(TokenKind.punct, '.', col));
        i++;
        continue;
      }
      if (_isIdentStart(c)) {
        var j = i + 1;
        while (j < n && _isIdentPart(line.codeUnitAt(j))) {
          if (line.codeUnitAt(j) == 0x2E && j > i) break;
          j++;
        }
        final text = line.substring(i, j);
        if (text == '.') {
          tokens.add(Token(TokenKind.punct, '.', col));
        } else if (text == '?') {
          tokens.add(Token(TokenKind.punct, '?', col));
        } else {
          tokens.add(Token(TokenKind.identifier, text, col));
        }
        i = j;
        continue;
      }
      const puncts = ',:[]()+-*/\$&<>=!';
      final ch = String.fromCharCode(c);
      if (puncts.contains(ch)) {
        tokens.add(Token(TokenKind.punct, ch, col));
        i++;
        continue;
      }
      throw AsmError('asm.bad_character', "The character '$ch' is not allowed here.", column: col, length: 1);
    }
    return tokens;
  }

  /// The exact value of a numeric literal up to 64 bits, or null. JavaScript
  /// ints are only exact to 53 bits, so 64-bit constants keep this too.
  static BigInt? parseWide(String text) {
    final t = text.toUpperCase();
    BigInt? value;
    if (t.startsWith('0X') && t.length > 2) {
      value = BigInt.tryParse(t.substring(2), radix: 16);
    } else if (t.isNotEmpty) {
      final last = t[t.length - 1];
      final body = t.substring(0, t.length - 1);
      value = switch (last) {
        'H' => BigInt.tryParse(body, radix: 16),
        'B' when RegExp(r'^[01]+$').hasMatch(body) => BigInt.tryParse(body, radix: 2),
        'O' || 'Q' => BigInt.tryParse(body, radix: 8),
        'D' when RegExp(r'^[0-9]+$').hasMatch(body) => BigInt.tryParse(body),
        _ => BigInt.tryParse(t),
      };
    }
    if (value == null || value.isNegative || value.bitLength > 64) return null;
    return value;
  }

  /// Parses `0Ah`, `1010b`, `17o`, `17q`, `42d`, `42`, `0x2A`.
  static int parseNumber(String text, [int column = 1]) {
    final t = text.toUpperCase();
    int? value;
    if (t.startsWith('0X') && t.length > 2) {
      value = int.tryParse(t.substring(2), radix: 16);
    } else {
      final last = t[t.length - 1];
      final body = t.substring(0, t.length - 1);
      value = switch (last) {
        'H' => int.tryParse(body, radix: 16),
        'B' when RegExp(r'^[01]+$').hasMatch(body) => int.tryParse(body, radix: 2),
        'O' || 'Q' => int.tryParse(body, radix: 8),
        'D' when RegExp(r'^[0-9]+$').hasMatch(body) => int.tryParse(body),
        _ => int.tryParse(t),
      };
    }
    if (value == null) {
      // Above 63 bits (64-bit mode constants): wrap like the CPU register.
      final wide = parseWide(text);
      if (wide != null) return wide.toSigned(64).toInt();
    }
    if (value == null) {
      final hint = RegExp(r'^[0-9][0-9A-F]*$').hasMatch(t)
          ? "Hex numbers need an 'h' at the end, e.g. ${text}h."
          : 'Write hex as 0Ah, binary as 1010b, decimal as 10.';
      throw AsmError('asm.bad_number', "'$text' is not a valid number.", hint: hint, column: column, length: text.length);
    }
    return value;
  }
}
