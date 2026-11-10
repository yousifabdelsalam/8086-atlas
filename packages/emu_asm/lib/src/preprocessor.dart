import 'diagnostic.dart';
import 'includes/emu8086_inc.dart';
import 'lexer.dart';

/// Supplies the text of `INCLUDE` files. The desktop app reads the folder of
/// the open file; tests use a map. Built-in files (emu8086.inc) are checked
/// first.
abstract interface class IncludeResolver {
  /// Returns the file text, or null when it does not exist.
  String? resolve(String name);
}

/// Resolves nothing except the built-in files.
final class NoIncludes implements IncludeResolver {
  const NoIncludes();
  @override
  String? resolve(String name) => null;
}

/// Resolves from an in-memory map (case-insensitive names).
final class MapIncludes implements IncludeResolver {
  MapIncludes(Map<String, String> files)
      : _files = {for (final e in files.entries) e.key.toLowerCase(): e.value};
  final Map<String, String> _files;
  @override
  String? resolve(String name) => _files[name.toLowerCase()];
}

/// A line ready for the assembler, after INCLUDE and macro expansion.
final class SourceLine {
  const SourceLine({
    required this.text,
    required this.tokens,
    required this.line,
    required this.mainLine,
    this.file,
    this.macroName,
  });

  final String text;
  final List<Token> tokens;

  /// Line inside [file] (or the main source).
  final int line;

  /// Line of the main source responsible for this line (itself, the INCLUDE,
  /// or the outermost macro call). Used for the source map.
  final int mainLine;
  final String? file;

  /// Name of the macro this line was expanded from.
  final String? macroName;

  bool get isFromMainSource => file == null && macroName == null;
}

final class _MacroDef {
  _MacroDef(this.name, this.params, this.body, this.file, this.line);
  final String name;
  final List<String> params;
  final List<(String, int)> body; // text, line
  final String? file;
  final int line;
}

/// Expands INCLUDE files and MACRO/ENDM (with LOCAL labels and `&`
/// concatenation) into a flat list of [SourceLine]s.
final class Preprocessor {
  Preprocessor(this._resolver, this._diagnostics);

  final IncludeResolver _resolver;
  final List<AsmDiagnostic> _diagnostics;
  final Map<String, _MacroDef> _macros = {};
  final Set<String> _included = {};
  int _localCounter = 0;

  static const _maxDepth = 32;

  List<SourceLine> run(String source) {
    final out = <SourceLine>[];
    _process(_splitLines(source), out, file: null, depth: 0);
    return out;
  }

  static List<(String, int)> _splitLines(String text) {
    final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    return [for (var i = 0; i < lines.length; i++) (lines[i], i + 1)];
  }

  void _error(
    String code,
    String message, {
    required int line,
    String? file,
    String? hint,
    int column = 1,
    int length = 0,
    String? macro,
  }) {
    _diagnostics.add(AsmDiagnostic(
      severity: DiagnosticSeverity.error,
      code: code,
      message: message,
      hint: hint,
      line: line,
      column: column,
      length: length,
      file: file,
      expandedFrom: macro,
    ));
  }

  void _process(
    List<(String, int)> lines,
    List<SourceLine> out, {
    required String? file,
    required int depth,
    int? mainLine,
    String? macroName,
  }) {
    var i = 0;
    while (i < lines.length) {
      final (text, lineNo) = lines[i];
      final main = mainLine ?? lineNo;
      if (text.trimLeft().startsWith('#')) {
        // emu8086 directive such as #make_COM#: read by the assembler as text.
        out.add(SourceLine(text: text, tokens: const [], line: lineNo, mainLine: main, file: file, macroName: macroName));
        i++;
        continue;
      }
      List<Token> tokens;
      try {
        tokens = Lexer.tokenize(text);
      } on AsmError catch (e) {
        _error(e.code, e.message,
            line: lineNo, file: file, hint: e.hint, column: e.column ?? 1,
            length: e.length ?? 0, macro: macroName);
        i++;
        continue;
      }

      // name MACRO params
      if (tokens.length >= 2 && tokens[1].isWord('MACRO')) {
        final name = tokens[0].upper;
        final params = _splitArgs(tokens.sublist(2), text)
            .map((p) => p.trim().toUpperCase())
            .where((p) => p.isNotEmpty)
            .toList();
        final body = <(String, int)>[];
        var nesting = 1;
        var j = i + 1;
        for (; j < lines.length; j++) {
          final bodyTokens = _safeTokens(lines[j].$1);
          if (bodyTokens.length >= 2 && bodyTokens[1].isWord('MACRO')) nesting++;
          if (bodyTokens.isNotEmpty && bodyTokens[0].isWord('ENDM')) {
            nesting--;
            if (nesting == 0) break;
          }
          body.add(lines[j]);
        }
        if (j >= lines.length) {
          _error('asm.macro_unterminated', 'Macro $name has no ENDM.',
              line: lineNo, file: file, hint: 'Add ENDM after the last line of the macro.');
        }
        _macros[name] = _MacroDef(name, params, body, file, lineNo);
        out.add(SourceLine(text: text, tokens: const [], line: lineNo, mainLine: main, file: file, macroName: macroName));
        i = j + 1;
        continue;
      }

      if (tokens.isNotEmpty && tokens[0].isWord('ENDM')) {
        _error('asm.endm_without_macro', 'ENDM without a matching MACRO.',
            line: lineNo, file: file);
        i++;
        continue;
      }

      // INCLUDE file
      if (tokens.length >= 2 && tokens[0].isWord('INCLUDE')) {
        final name = text.substring(tokens[1].column - 1).trim()
            .replaceAll(RegExp(r'''^['"<]|['">]$'''), '')
            .split(';')
            .first
            .trim();
        out.add(SourceLine(text: text, tokens: const [], line: lineNo, mainLine: main, file: file, macroName: macroName));
        _include(name, out, line: lineNo, file: file, depth: depth, mainLine: main);
        i++;
        continue;
      }

      // [label:] MACRONAME args
      var start = 0;
      if (tokens.length >= 3 &&
          tokens[0].kind == TokenKind.identifier &&
          tokens[1].isPunct(':') &&
          tokens[2].kind == TokenKind.identifier &&
          _macros.containsKey(tokens[2].upper)) {
        out.add(SourceLine(
          text: text.substring(0, tokens[1].column),
          tokens: tokens.sublist(0, 2),
          line: lineNo,
          mainLine: main,
          file: file,
          macroName: macroName,
        ));
        start = 2;
      }
      if (tokens.length > start &&
          tokens[start].kind == TokenKind.identifier &&
          _macros.containsKey(tokens[start].upper)) {
        if (depth >= _maxDepth) {
          _error('asm.macro_recursion',
              'Macros call each other more than $_maxDepth levels deep.',
              line: lineNo, file: file, hint: 'Check for a macro that calls itself.');
          i++;
          continue;
        }
        final def = _macros[tokens[start].upper]!;
        final args = _splitArgs(tokens.sublist(start + 1), text);
        out.add(SourceLine(text: text, tokens: const [], line: lineNo, mainLine: main, file: file, macroName: macroName));
        _process(
          _expand(def, args),
          out,
          file: def.file,
          depth: depth + 1,
          mainLine: main,
          macroName: macroName ?? def.name,
        );
        i++;
        continue;
      }

      out.add(SourceLine(
        text: text,
        tokens: tokens,
        line: lineNo,
        mainLine: main,
        file: file,
        macroName: macroName,
      ));
      i++;
    }
  }

  static List<Token> _safeTokens(String text) {
    try {
      return Lexer.tokenize(text);
    } on AsmError {
      return const [];
    }
  }

  void _include(
    String name,
    List<SourceLine> out, {
    required int line,
    required String? file,
    required int depth,
    required int mainLine,
  }) {
    final key = name.toLowerCase();
    if (_included.contains(key)) return; // include once
    final text = BuiltInIncludes.lookup(name) ?? _resolver.resolve(name);
    if (text == null) {
      _error('asm.include_not_found', "Cannot find the include file '$name'.",
          line: line, file: file,
          hint: 'Put the file next to your program, or check the spelling.');
      return;
    }
    if (depth >= _maxDepth) return;
    _included.add(key);
    _process(_splitLines(text), out, file: name, depth: depth + 1, mainLine: mainLine);
  }

  /// Splits macro arguments at top-level commas, keeping the original text.
  /// `<a, b>` groups a comma-containing argument.
  static List<String> _splitArgs(List<Token> tokens, String line) {
    if (tokens.isEmpty) return const [];
    final args = <String>[];
    var depth = 0;
    var startCol = tokens.first.column;
    for (final t in tokens) {
      if (t.isPunct('(') || t.isPunct('[') || t.isPunct('<')) depth++;
      if (t.isPunct(')') || t.isPunct(']') || t.isPunct('>')) depth--;
      if (t.isPunct(',') && depth == 0) {
        args.add(line.substring(startCol - 1, t.column - 1).trim());
        startCol = t.column + 1;
      }
    }
    final last = tokens.last;
    final endCol = last.kind == TokenKind.string ? last.end : last.column + last.text.length;
    args.add(line.substring(startCol - 1, (endCol - 1).clamp(startCol - 1, line.length)).trim());
    return [
      for (final a in args)
        a.startsWith('<') && a.endsWith('>') ? a.substring(1, a.length - 1) : a,
    ];
  }

  List<(String, int)> _expand(_MacroDef def, List<String> args) {
    final replacements = <String, String>{};
    for (var p = 0; p < def.params.length; p++) {
      replacements[def.params[p]] = p < args.length ? args[p] : '';
    }
    final body = <(String, int)>[];
    for (final (text, line) in def.body) {
      final tokens = _safeTokens(text);
      if (tokens.isNotEmpty && tokens[0].isWord('LOCAL')) {
        for (final t in tokens.skip(1)) {
          if (t.kind == TokenKind.identifier) {
            replacements[t.upper] = '??${(++_localCounter).toRadixString(16).toUpperCase().padLeft(4, '0')}';
          }
        }
        continue;
      }
      body.add((text, line));
    }
    return [
      for (final (text, line) in body) (_substitute(text, replacements), line),
    ];
  }

  /// Replaces whole identifiers outside string literals, and removes `&`
  /// joining a parameter to neighbouring text. Inside quotes, `&param&` and
  /// whole-word params are substituted too (MASM behaviour).
  static String _substitute(String text, Map<String, String> map) {
    if (map.isEmpty) return text;
    final out = StringBuffer();
    var i = 0;
    bool identChar(int c) =>
        (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F ||
        c == 0x40 ||
        c == 0x3F ||
        c == 0x24;
    var inComment = false;
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (inComment) {
        out.writeCharCode(c);
        i++;
        continue;
      }
      if (c == 0x3B) {
        inComment = true;
        out.writeCharCode(c);
        i++;
        continue;
      }
      if (identChar(c)) {
        var j = i;
        while (j < text.length && identChar(text.codeUnitAt(j))) {
          j++;
        }
        final word = text.substring(i, j);
        final replacement = map[word.toUpperCase()];
        if (replacement != null) {
          out.write(replacement);
          if (j < text.length && text.codeUnitAt(j) == 0x26) j++; // trailing &
        } else {
          out.write(word);
        }
        i = j;
        continue;
      }
      if (c == 0x26) {
        // `&` before a parameter: drop it.
        var j = i + 1;
        while (j < text.length && identChar(text.codeUnitAt(j))) {
          j++;
        }
        if (map.containsKey(text.substring(i + 1, j).toUpperCase())) {
          i++;
          continue;
        }
      }
      out.writeCharCode(c);
      i++;
    }
    return out.toString();
  }
}
