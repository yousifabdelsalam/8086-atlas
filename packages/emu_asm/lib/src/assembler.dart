import 'dart:typed_data';

import 'package:emu_core/emu_core.dart';

import 'assembly.dart';
import 'diagnostic.dart';
import 'encoder.dart';
import 'encoder64.dart';
import 'expression.dart';
import 'lexer.dart';
import 'mz_writer.dart';
import 'operands.dart';
import 'preprocessor.dart';
import 'symbols.dart';

/// Assembles 8086 source (MASM/TASM syntax as emu8086 accepts it).
///
/// Never throws: every problem, including internal bugs, comes back as an
/// [AsmDiagnostic] inside the [AsmOutput].
final class Assembler {
  const Assembler({this.includes = const NoIncludes(), this.model = CpuModel.i8086});

  final CpuModel model;

  final IncludeResolver includes;

  static const _maxIterations = 8;

  AsmOutput assemble(String source) {
    final diagnostics = <AsmDiagnostic>[];
    try {
      final lines = Preprocessor(includes, diagnostics).run(source);
      final settings = _Settings.scan(lines, diagnostics);
      final longJcc = <int>{};
      Map<String, int> layout = const {};
      for (var iteration = 0; iteration < _maxIterations; iteration++) {
        final run = _Run(lines, settings, longJcc, layout, model);
        run.execute();
        if (run.needLong.isNotEmpty) {
          longJcc.addAll(run.needLong);
          layout = run.layout;
          continue;
        }
        diagnostics.addAll(run.diagnostics);
        if (diagnostics.any((d) => d.isError)) {
          return AsmOutput(diagnostics: diagnostics, listing: run.listing);
        }
        final assembly = run.build(diagnostics);
        if (diagnostics.any((d) => d.isError) || assembly == null) {
          return AsmOutput(diagnostics: diagnostics, listing: run.listing);
        }
        return AsmOutput(diagnostics: diagnostics, assembly: assembly, listing: run.listing);
      }
      diagnostics.add(
        const AsmDiagnostic(
          severity: DiagnosticSeverity.error,
          code: 'asm.no_convergence',
          message: 'Jump sizes did not settle after several passes.',
          line: 1,
        ),
      );
      return AsmOutput(diagnostics: diagnostics);
    } catch (error, stackTrace) {
      diagnostics.add(
        AsmDiagnostic(
          severity: DiagnosticSeverity.error,
          code: 'asm.internal',
          message: 'The assembler hit an internal error: $error',
          hint: 'Please report this with your program. ${stackTrace.toString().split('\n').take(3).join(' | ')}',
          line: 1,
        ),
      );
      return AsmOutput(diagnostics: diagnostics);
    }
  }
}

// ----------------------------------------------------------------- settings

final class _Settings {
  _Settings(this.format, this.options);

  final ProgramFormat format;
  final BuildOptions options;

  static _Settings scan(List<SourceLine> lines, List<AsmDiagnostic> diagnostics) {
    ProgramFormat? format;
    var segmented = false;
    int? loadSegment;
    int? loadOffset;
    final registers = <CpuRegister, int>{};
    final devices = <String>[];
    for (final line in lines) {
      final text = line.text.trim();
      if (text.startsWith('#')) {
        final inner = text.replaceAll('#', '').trim().toLowerCase();
        switch (inner) {
          case 'make_com':
            format = ProgramFormat.com;
          case 'make_exe':
            format = ProgramFormat.exe;
          case 'make_bin':
            format = ProgramFormat.bin;
          case 'make_boot':
            format = ProgramFormat.boot;
          default:
            final eq = inner.indexOf('=');
            if (eq > 0) {
              final key = inner.substring(0, eq).trim();
              final value = inner.substring(eq + 1).trim();
              if (key == 'start') {
                devices.add(value);
                continue;
              }
              final n = int.tryParse(value.replaceAll(RegExp('h\$'), ''), radix: 16);
              if (n == null) continue;
              if (key == 'load_segment') {
                loadSegment = n;
              } else if (key == 'load_offset') {
                loadOffset = n;
              } else {
                final reg = CpuRegister.values.where((r) => r.label.toLowerCase() == key).firstOrNull;
                if (reg != null) registers[reg] = n;
              }
            }
        }
        continue;
      }
      final t = line.tokens;
      if (t.length >= 2 && t[1].isWord('SEGMENT')) segmented = true;
      if (t.isNotEmpty && (t[0].isWord('.DATA') || t[0].isWord('.STACK'))) segmented = true;
    }
    return _Settings(
      format ?? (segmented ? ProgramFormat.exe : ProgramFormat.com),
      BuildOptions(loadSegment: loadSegment, loadOffset: loadOffset, registers: registers, devices: devices),
    );
  }

  bool get flat => format != ProgramFormat.exe;
}

// ---------------------------------------------------------------------- run

enum _Mode { size, resolve, emit }

final class _Run implements ExprContext {
  _Run(this._lines, this._settings, this._longJcc, this._previousLayout, this.model)
    : _choices = List.generate(_lines.length, (_) => Choices()),
      _sizes = List.filled(_lines.length, 0);

  static const flatSegment = 'CS';

  final List<SourceLine> _lines;
  final _Settings _settings;
  final Set<int> _longJcc;
  final Map<String, int> _previousLayout;
  final List<Choices> _choices;
  final List<int> _sizes;
  final CpuModel model;
  final Encoder _encoder = const Encoder();
  final Encoder64 _encoder64 = const Encoder64();

  @override
  final SymbolTable symbols = SymbolTable();

  final Set<int> needLong = {};
  final List<AsmDiagnostic> diagnostics = [];
  final List<ListingLine> listing = [];

  late _Mode _mode;

  // Per-pass state.
  String _segment = flatSegment;
  final List<String> _segmentStack = [];
  final Map<String, int> _loc = {};
  final Map<String, int> _high = {};
  final Map<String, int> _low = {};
  final List<String> _segmentOrder = [];
  final List<AsmSymbol> _procs = [];
  String? _stackSegment;
  int? _stackSize;
  Value? _entry;
  bool _ended = false;

  /// Last instruction emitted (emit pass), to warn about programs that
  /// never end.
  (String, SourceLine)? _lastInstruction;

  static const _endings = {'RET', 'RETN', 'RETF', 'IRET', 'HLT', 'JMP', 'INT'};

  // Emit-pass output.
  final Map<String, Uint8List> _bytes = {};
  final List<(String, int)> _relocations = [];
  final List<(String, int, int, int)> _codeMap = []; // seg, off, len, line
  final List<(String, int, int, RegionKind, String?)> _regions = [];
  List<int> _lineBytes = [];

  Map<String, int> layout = {};

  // ------------------------------------------------------------ ExprContext

  @override
  int get location => _loc[_segment] ?? 0;

  @override
  String? get currentSegment => _segment;

  @override
  bool get finalPass => _mode != _Mode.size;

  @override
  int segmentParagraph(String segment) {
    if (_settings.flat) return 0;
    final key = segment.toUpperCase();
    return (layout[key] ?? _previousLayout[key] ?? 0) >> 4;
  }

  // ---------------------------------------------------------------- passes

  void execute() {
    _predeclare();
    for (final mode in _Mode.values) {
      _mode = mode;
      symbols.pass = mode.index;
      _resetPassState();
      for (var i = 0; i < _lines.length && !_ended; i++) {
        _statement(i);
      }
      _computeLayout();
    }
    _checkProgramEnd();
  }

  /// Remind students when the source has no explicit CPU or DOS exit.
  void _checkProgramEnd() {
    final last = _lastInstruction;
    if (last == null || _endings.contains(last.$1)) return;
    _warn(
      last.$2,
      'asm.no_program_end',
      'The assembled code ends here without an explicit exit instruction.',
      hint: _settings.format == ProgramFormat.exe
          ? 'End it with MOV AH, 4Ch then INT 21h.'
          : 'End it with RET (or MOV AH, 4Ch then INT 21h).',
    );
  }

  /// Records what every name *is* (variable of size n, label, constant…)
  /// before the first pass, so a forward reference such as `LEA SI, msg`
  /// with `msg DB` further down is sized as a memory operand from the start.
  void _predeclare() {
    void declare(Token name, SymbolKind kind, SourceLine sl, {int size = 0, bool far = false}) {
      if (name.kind != TokenKind.identifier ||
          OperandParser.isRegisterName(name.upper) ||
          Encoder.mnemonics.contains(name.upper) ||
          symbols.contains(name.text)) {
        return;
      }
      symbols.put(AsmSymbol(name: name.text, kind: kind, value: 0, line: sl.line, size: size, far: far, file: sl.file));
    }

    for (final sl in _lines) {
      var t = sl.tokens;
      if (t.length >= 2 && t[0].kind == TokenKind.identifier && t[1].isPunct(':')) {
        declare(t[0], SymbolKind.label, sl);
        t = t.sublist(2);
      }
      if (t.length < 2 || t[0].kind != TokenKind.identifier) continue;
      switch (t[1].upper) {
        case 'DB':
          declare(t[0], SymbolKind.variable, sl, size: 1);
        case 'DW':
          declare(t[0], SymbolKind.variable, sl, size: 2);
        case 'DD':
          declare(t[0], SymbolKind.variable, sl, size: 4);
        case 'DQ':
          declare(t[0], SymbolKind.variable, sl, size: 8);
        case 'EQU' || '=':
          declare(t[0], SymbolKind.constant, sl);
        case 'PROC':
          declare(t[0], SymbolKind.procedure, sl, far: t.skip(2).any((x) => x.isWord('FAR')));
        case 'LABEL':
          final type = t.length > 2 ? t[2].upper : 'NEAR';
          final size = {'BYTE': 1, 'WORD': 2, 'DWORD': 4, 'QWORD': 8}[type];
          declare(t[0], size == null ? SymbolKind.label : SymbolKind.variable, sl, size: size ?? 0, far: type == 'FAR');
        case 'SEGMENT':
          declare(t[0], SymbolKind.segment, sl);
      }
      if (t[1].isPunct('=')) declare(t[0], SymbolKind.constant, sl);
    }
  }

  void _resetPassState() {
    _segment = _settings.flat ? flatSegment : 'CODE';
    _segmentStack.clear();
    _loc.clear();
    _high.clear();
    _low.clear();
    _segmentOrder.clear();
    _procs.clear();
    _stackSegment = null;
    _stackSize = null;
    _entry = null;
    _ended = false;
    if (_settings.flat) {
      final origin = switch (_settings.format) {
        ProgramFormat.com => 0x100,
        ProgramFormat.boot => 0x7C00,
        _ => _settings.options.loadOffset ?? 0,
      };
      _enterSegment(flatSegment, origin: origin);
    }
    for (final c in _choices) {
      c.replay = _mode != _Mode.size;
    }
  }

  void _enterSegment(String name, {int origin = 0}) {
    final key = name.toUpperCase();
    _segment = key;
    if (!_loc.containsKey(key)) {
      _loc[key] = origin;
      _segmentOrder.add(key);
    }
  }

  void _computeLayout() {
    if (_settings.flat) return;
    final next = <String, int>{};
    var base = 0;
    for (final seg in _segmentOrder) {
      next[seg] = base;
      final size = _high[seg] ?? 0;
      base = (base + size + 15) & ~15;
    }
    layout = next;
  }

  // -------------------------------------------------------------- statement

  void _statement(int index) {
    final sl = _lines[index];
    final startLoc = location;
    final startSeg = _segment;
    _lineBytes = [];
    try {
      _dispatch(sl, index);
    } on AsmError catch (e) {
      _report(sl, e);
      // Keep later addresses stable after an error.
      if (_mode != _Mode.size) _loc[_segment] = startLoc + _sizes[index];
    }
    if (_mode == _Mode.size) _sizes[index] = location - startLoc;
    if (_mode == _Mode.emit && (sl.tokens.isNotEmpty || sl.isFromMainSource)) {
      listing.add(
        ListingLine(
          line: sl.line,
          file: sl.file,
          macroName: sl.macroName,
          source: sl.text,
          segment: startSeg,
          offset: _lineBytes.isEmpty && sl.tokens.isEmpty ? null : startLoc,
          bytes: List.unmodifiable(_lineBytes),
        ),
      );
    }
  }

  void _report(SourceLine sl, AsmError e, {DiagnosticSeverity severity = DiagnosticSeverity.error}) {
    if (_mode != _Mode.emit) return;
    diagnostics.add(
      AsmDiagnostic(
        severity: severity,
        code: e.code,
        message: e.message,
        hint: e.hint,
        line: sl.isFromMainSource ? sl.line : sl.mainLine,
        column: sl.file == null && sl.macroName == null ? (e.column ?? 1) : 1,
        length: sl.file == null && sl.macroName == null ? (e.length ?? 0) : 0,
        expandedFrom: sl.macroName != null ? 'macro ${sl.macroName}' : (sl.file != null ? '${sl.file} line ${sl.line}' : null),
      ),
    );
  }

  void _warn(SourceLine sl, String code, String message, {String? hint}) =>
      _report(sl, AsmError(code, message, hint: hint), severity: DiagnosticSeverity.warning);

  void _dispatch(SourceLine sl, int index) {
    var t = sl.tokens;
    if (t.isEmpty || sl.text.trimLeft().startsWith('#')) return;

    // `label:`
    if (t.length >= 2 && t[0].kind == TokenKind.identifier && t[1].isPunct(':') && !OperandParser.isRegisterName(t[0].upper)) {
      _define(t[0], SymbolKind.label, sl);
      t = t.sublist(2);
      if (t.isEmpty) return;
    }

    final first = t[0];
    final second = t.length > 1 ? t[1] : null;
    if (second != null && first.kind == TokenKind.identifier) {
      switch (second.upper) {
        case 'DB' || 'DW' || 'DD' || 'DQ':
          return _data(first, second.upper, t.sublist(2), sl);
        case 'EQU':
          return _equ(first, t.sublist(2), sl, redefinable: false);
        case 'PROC':
          return _proc(first, t.sublist(2), sl);
        case 'ENDP':
          return _endp(first);
        case 'SEGMENT':
          return _segmentDirective(first, t.sublist(2), sl);
        case 'ENDS':
          return _ends(first);
        case 'LABEL':
          return _labelDirective(first, t.sublist(2), sl);
      }
      if (second.isPunct('=')) return _equ(first, t.sublist(2), sl, redefinable: true);
    }

    switch (first.upper) {
      case 'DB' || 'DW' || 'DD' || 'DQ':
        return _data(null, first.upper, t.sublist(1), sl);
      case 'ORG':
        final v = _eval(t.sublist(1));
        if (!v.known) {
          throw AsmError('asm.org_unknown', 'ORG needs a number known at this point.', column: first.column);
        }
        _loc[_segment] = v.number & 0xFFFF;
        if (_settings.format == ProgramFormat.com && v.number != 0x100 && _mode == _Mode.emit) {
          _warn(
            sl,
            'asm.com_origin',
            'COM programs are loaded at 100h; ORG ${hexText(v.number)} will make addresses wrong.',
            hint: 'Use ORG 100h.',
          );
        }
        return;
      case 'EVEN':
        return _align(2);
      case 'ALIGN':
        final v = _eval(t.sublist(1));
        return _align(v.known && v.number > 0 ? v.number : 1);
      case '.MODEL' ||
          '.8086' ||
          '.186' ||
          '.286' ||
          'ASSUME' ||
          'NAME' ||
          'TITLE' ||
          'PAGE' ||
          'SUBTTL' ||
          '.LIST' ||
          '.XLIST' ||
          'PUBLIC' ||
          '.RADIX':
        return;
      case '.CODE':
        if (!_settings.flat) _switchSegment('CODE');
        return;
      case '.DATA':
        if (!_settings.flat) _switchSegment('DATA');
        return;
      case '.STACK':
        if (_settings.flat) return;
        final size = t.length > 1 ? _eval(t.sublist(1)).number : 0x400;
        final saved = _segment;
        _switchSegment('STACK');
        _stackSegment = 'STACK';
        _stackSize = size;
        _emit(List.filled(size, 0), kind: RegionKind.data, sl: sl);
        _segment = saved;
        return;
      case 'END':
        if (t.length > 1) _entry = _eval(t.sublist(1));
        _ended = true;
        return;
      case 'ENDS':
        return _ends(null);
      case 'ENDP':
        if (_procs.isNotEmpty) _procs.removeLast();
        return;
      case 'LOCAL':
        throw const AsmError('asm.local_outside_macro', 'LOCAL can only be used inside a MACRO.');
    }
    _instruction(t, sl, index);
  }

  // ----------------------------------------------------------- definitions

  AsmSymbol _define(Token name, SymbolKind kind, SourceLine sl, {int size = 0, bool far = false}) {
    if (OperandParser.isRegisterName(name.upper) || Encoder.mnemonics.contains(name.upper)) {
      throw AsmError(
        'asm.reserved_name',
        "'${name.text}' is a reserved word and cannot be a name.",
        hint: 'Pick another name, e.g. ${name.text.toLowerCase()}_1.',
        column: name.column,
        length: name.text.length,
      );
    }
    final existing = symbols[name.text];
    if (existing != null && existing.definedInPass == symbols.pass) {
      throw AsmError(
        'asm.duplicate_symbol',
        "'${name.text}' is already defined on line ${existing.line}.",
        hint: 'Each label or variable name can be used once.',
        column: name.column,
        length: name.text.length,
      );
    }
    final symbol = existing ?? AsmSymbol(name: name.text, kind: kind, value: 0, line: sl.line, file: sl.file);
    symbol
      ..kind = kind
      ..value = location
      ..segment = _segment
      ..size = size
      ..far = far
      ..line = sl.line
      ..definedInPass = symbols.pass;
    symbols.put(symbol);
    return symbol;
  }

  void _equ(Token name, List<Token> rest, SourceLine sl, {required bool redefinable}) {
    final existing = symbols[name.text];
    if (!redefinable && existing != null && existing.definedInPass == symbols.pass) {
      throw AsmError('asm.duplicate_symbol', "'${name.text}' is already defined on line ${existing.line}.", column: name.column);
    }
    if (rest.length == 1 && rest.single.kind == TokenKind.string && rest.single.text.length > 2) {
      throw AsmError(
        'asm.text_equate',
        'EQU with text is not supported.',
        hint: "Define the text with DB instead: ${name.text} DB '${rest.single.text}'",
        column: rest.single.column,
      );
    }
    final v = _eval(rest);
    final symbol = existing ?? AsmSymbol(name: name.text, kind: SymbolKind.constant, value: 0, line: sl.line);
    final alias = v.symbol;
    if (v.isAddress && alias != null) {
      symbol
        ..kind = alias.kind
        ..size = alias.size
        ..segment = v.segment
        ..far = alias.far;
    } else {
      symbol
        ..kind = SymbolKind.constant
        ..segment = null;
    }
    symbol
      ..value = v.number
      ..line = sl.line
      ..definedInPass = v.known ? symbols.pass : -1;
    symbols.put(symbol);
  }

  void _proc(Token name, List<Token> rest, SourceLine sl) {
    final far = rest.any((t) => t.isWord('FAR'));
    final s = _define(name, SymbolKind.procedure, sl, far: far);
    _procs.add(s);
  }

  void _endp(Token name) {
    if (_procs.isEmpty || _procs.last.key != name.upper) {
      throw AsmError(
        'asm.endp_mismatch',
        _procs.isEmpty
            ? "ENDP for '${name.text}' without a matching PROC."
            : "ENDP '${name.text}' does not match PROC '${_procs.last.name}'.",
        column: name.column,
      );
    }
    _procs.removeLast();
  }

  void _segmentDirective(Token name, List<Token> rest, SourceLine sl) {
    if (_settings.flat) return;
    _segmentStack.add(_segment);
    _switchSegment(name.upper);
    final s = symbols[name.text] ?? AsmSymbol(name: name.text, kind: SymbolKind.segment, value: 0, line: sl.line);
    s
      ..kind = SymbolKind.segment
      ..definedInPass = symbols.pass;
    symbols.put(s);
    if (rest.any((t) => t.isWord('STACK')) || name.isWord('STACK')) _stackSegment = name.upper;
  }

  void _switchSegment(String name) => _enterSegment(name);

  void _ends(Token? name) {
    if (_settings.flat) return;
    _segment = _segmentStack.isEmpty ? 'CODE' : _segmentStack.removeLast();
  }

  void _labelDirective(Token name, List<Token> rest, SourceLine sl) {
    final type = rest.isEmpty ? 'NEAR' : rest.first.upper;
    switch (type) {
      case 'BYTE' || 'WORD' || 'DWORD':
        _define(name, SymbolKind.variable, sl, size: {'BYTE': 1, 'WORD': 2, 'DWORD': 4}[type]!);
      case 'FAR':
        _define(name, SymbolKind.label, sl, far: true);
      default:
        _define(name, SymbolKind.label, sl);
    }
  }

  void _align(int n) {
    final pad = (n - location % n) % n;
    if (pad > 0) _emit(List.filled(pad, 0x90), kind: RegionKind.code);
  }

  // --------------------------------------------------------------------- data

  void _data(Token? name, String directive, List<Token> rest, SourceLine sl) {
    final size = {'DB': 1, 'DW': 2, 'DD': 4, 'DQ': 8}[directive]!;
    final symbol = name == null ? null : _define(name, SymbolKind.variable, sl, size: size);
    if (rest.isEmpty) {
      throw AsmError('asm.missing_value', '$directive needs at least one value.', hint: 'Use ? for an uninitialised value: $directive ?');
    }
    final out = <int>[];
    final relocs = <int>[];
    var count = 0;
    for (final item in _splitTopLevel(rest)) {
      count += _dataItem(item, size, out, relocs);
    }
    if (symbol != null) symbol.count = count;
    _emit(out, kind: RegionKind.data, relocations: relocs, symbol: name?.text, sl: sl);
  }

  int _dataItem(List<Token> item, int size, List<int> out, List<int> relocs) {
    if (item.isEmpty) {
      throw const AsmError('asm.missing_value', 'An empty value in the list (two commas in a row?).');
    }
    final dup = item.indexWhere((t) => t.isWord('DUP'));
    if (dup > 0) {
      final countValue = _eval(item.sublist(0, dup));
      if (!countValue.known) {
        if (_mode == _Mode.size) return 0;
        throw AsmError('asm.dup_count', 'The DUP count must be a number defined earlier.', column: item.first.column);
      }
      final open = dup + 1;
      if (open >= item.length || !item[open].isPunct('(') || !item.last.isPunct(')')) {
        throw AsmError('asm.syntax', 'DUP needs its value in parentheses: 10 DUP(0).', column: item[dup].column);
      }
      final n = countValue.number;
      if (n < 0 || n > 0xFFFF) {
        throw AsmError('asm.dup_count', 'DUP count $n is out of range.', column: item.first.column);
      }
      final inner = _splitTopLevel(item.sublist(open + 1, item.length - 1));
      var count = 0;
      for (var i = 0; i < n; i++) {
        for (final part in inner) {
          count += _dataItem(part, size, out, relocs);
        }
      }
      return count;
    }
    if (item.length == 1 && item.single.isPunct('?')) {
      out.addAll(List.filled(size, 0));
      return 1;
    }
    if (item.length == 1 && item.single.kind == TokenKind.string) {
      final text = item.single.text;
      if (size == 1) {
        out.addAll(text.codeUnits.map((c) => c & 0xFF));
        return text.length;
      }
      if (text.length > 2) {
        throw AsmError('asm.string_size', 'Text longer than 2 characters needs DB.', hint: "msg DB '$text'", column: item.single.column);
      }
    }
    final v = _eval(item);
    switch (size) {
      case 1:
        if (v.known && (v.number < -128 || v.number > 0xFF)) {
          throw AsmError(
            'asm.value_too_large',
            '${v.number} does not fit in a byte (DB).',
            hint: 'Use DW for values above 255.',
            column: item.first.column,
          );
        }
        out.add(v.number & 0xFF);
      case 2:
        if (v.known && (v.number < -32768 || v.number > 0xFFFF)) {
          throw AsmError(
            'asm.value_too_large',
            '${v.number} does not fit in a word (DW).',
            hint: 'Use DD for bigger values.',
            column: item.first.column,
          );
        }
        if (v.isSegmentBase) relocs.add(out.length);
        out
          ..add(v.number & 0xFF)
          ..add((v.number >> 8) & 0xFF);
      case 8:
        // DQ: 8 bytes, exact (a 64-bit literal keeps its BigInt value).
        final q = v.value64;
        for (var i = 0; i < 8; i++) {
          out.add(((q >> (8 * i)) & BigInt.from(0xFF)).toInt());
        }
      default:
        if (v.isAddress) {
          out
            ..add(v.number & 0xFF)
            ..add((v.number >> 8) & 0xFF);
          relocs.add(out.length);
          final seg = segmentParagraph(v.segment!);
          out
            ..add(seg & 0xFF)
            ..add((seg >> 8) & 0xFF);
        } else {
          for (var i = 0; i < 4; i++) {
            out.add((v.number >> (8 * i)) & 0xFF);
          }
        }
    }
    return 1;
  }

  /// Splits at top-level commas (not inside parentheses or brackets).
  static List<List<Token>> _splitTopLevel(List<Token> tokens) {
    final parts = <List<Token>>[];
    var current = <Token>[];
    var depth = 0;
    for (final t in tokens) {
      if (t.isPunct('(') || t.isPunct('[')) depth++;
      if (t.isPunct(')') || t.isPunct(']')) depth--;
      if (depth == 0 && t.isPunct(',')) {
        parts.add(current);
        current = <Token>[];
        continue;
      }
      current.add(t);
    }
    parts.add(current);
    return parts;
  }

  // ------------------------------------------------------------- instructions

  void _instruction(List<Token> tokens, SourceLine sl, int index) {
    var t = tokens;
    final prefixBytes = <int>[];
    while (t.isNotEmpty && Encoder.prefixes.containsKey(t.first.upper)) {
      prefixBytes.add(Encoder.prefixes[t.first.upper]!);
      t = t.sublist(1);
    }
    if (t.isEmpty) {
      _emit(prefixBytes, kind: RegionKind.code, sl: sl);
      return;
    }
    final mnemonic = t.first;
    if (mnemonic.kind != TokenKind.identifier || !(model.is64 ? Encoder64.mnemonics : Encoder.mnemonics).contains(mnemonic.upper)) {
      throw _unknownMnemonic(mnemonic, t);
    }
    final operandTokens = _splitTopLevel(t.sublist(1)).where((p) => p.isNotEmpty).toList();
    if (t.length > 1 && operandTokens.length != _splitTopLevel(t.sublist(1)).length) {
      throw AsmError('asm.missing_operand', 'An operand is missing (extra comma?).', column: mnemonic.column);
    }
    final upper = mnemonic.upper;
    final operands = [for (final o in operandTokens) _parseOperand(upper, o)];
    final texts = [
      for (final o in operandTokens)
        sl.text.substring(o.first.column - 1, (o.last.end - 1).clamp(o.first.column - 1, sl.text.length)).trim(),
    ];
    final ctx = EncodeContext(
      location: location + prefixBytes.length,
      segment: _segment,
      finalPass: _mode == _Mode.emit,
      choices: _choices[index],
      segmentParagraph: segmentParagraph,
      inFarProc: _procs.isNotEmpty && _procs.last.far,
      longJcc: _longJcc.contains(index),
      operandTexts: texts,
      model: model,
    );
    final encoded = model.is64 ? _encoder64.encode(upper, operands, ctx) : _encoder.encode(upper, operands, ctx);
    if (_mode == _Mode.emit) _lastInstruction = (upper, sl);
    if (encoded.needsLongJcc) needLong.add(index);
    _emit(
      [...prefixBytes, ...encoded.bytes],
      kind: RegionKind.code,
      relocations: [for (final r in encoded.relocations) r + prefixBytes.length],
      sl: sl,
    );
  }

  AsmOperand _parseOperand(String mnemonic, List<Token> tokens) {
    if ((mnemonic == 'JMP' || mnemonic == 'CALL')) {
      final colon = tokens.indexWhere((t) => t.isPunct(':'));
      if (colon > 0 && !OperandParser.isRegisterName(tokens[colon - 1].upper)) {
        var start = 0;
        while (start < colon && (tokens[start].isWord('FAR') || tokens[start].isWord('PTR'))) {
          start++;
        }
        return FarImmOperand(tokens.first.column, _eval(tokens.sublist(start, colon)), _eval(tokens.sublist(colon + 1)));
      }
    }
    return OperandParser.parse(tokens, this, model: model);
  }

  AsmError _unknownMnemonic(Token m, List<Token> t) {
    final word = m.upper;
    final suggestion = _closest(word);
    final looksLikeLabel = t.length == 1 && m.kind == TokenKind.identifier;
    return AsmError(
      'asm.unknown_mnemonic',
      "'${m.text}' is not an 8086 instruction or directive.",
      hint: looksLikeLabel ? 'If this is a label, add a colon: ${m.text}:' : (suggestion != null ? 'Did you mean $suggestion?' : null),
      column: m.column,
      length: m.text.length,
    );
  }

  static String? _closest(String word) {
    String? best;
    var bestDistance = 3;
    for (final candidate in Encoder.mnemonics) {
      final d = _distance(word, candidate);
      if (d < bestDistance) {
        bestDistance = d;
        best = candidate;
      }
    }
    return best;
  }

  static int _distance(String a, String b) {
    final row = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      var previous = row[0];
      row[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final current = row[j];
        row[j] = [row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce((x, y) => x < y ? x : y);
        previous = current;
      }
    }
    return row[b.length];
  }

  Value _eval(List<Token> tokens) => ExpressionParser.evaluate(tokens, this);

  // -------------------------------------------------------------------- emit

  void _emit(List<int> bytes, {required RegionKind kind, List<int> relocations = const [], String? symbol, SourceLine? sl}) {
    final seg = _segment;
    if (!_loc.containsKey(seg)) _enterSegment(seg);
    final offset = location;
    final end = offset + bytes.length;
    if (end > 0x10000) {
      throw const AsmError(
        'asm.segment_overflow',
        'This segment is larger than 64 KB.',
        hint: 'Split the program into several segments (#make_EXE#).',
      );
    }
    _loc[seg] = end;
    if (end > (_high[seg] ?? 0)) _high[seg] = end;
    if (bytes.isNotEmpty && offset < (_low[seg] ?? 0x10000)) _low[seg] = offset;
    if (_mode != _Mode.emit || bytes.isEmpty) return;

    final buffer = _bytes.putIfAbsent(seg, () => Uint8List(0x10000));
    buffer.setRange(offset, end, bytes);
    _lineBytes = [..._lineBytes, ...bytes];
    for (final r in relocations) {
      _relocations.add((seg, offset + r));
    }
    if (sl != null && kind == RegionKind.code) {
      _codeMap.add((seg, offset, bytes.length, sl.mainLine));
    }
    _regions.add((seg, offset, bytes.length, kind, symbol));
  }

  // ------------------------------------------------------------------- build

  Assembly? build(List<AsmDiagnostic> diagnostics) {
    final format = _settings.format;
    final symbolInfos = _symbolInfos();
    if (_settings.flat) {
      final seg = flatSegment;
      final origin = switch (format) {
        ProgramFormat.com => 0x100,
        ProgramFormat.boot => 0x7C00,
        _ => _low[seg] ?? (_settings.options.loadOffset ?? 0),
      };
      final low = _low[seg] ?? origin;
      if (low < origin) {
        diagnostics.add(
          AsmDiagnostic(
            severity: DiagnosticSeverity.error,
            code: 'asm.below_origin',
            message: 'Code was placed at ${hexText(low)}, before the program start ${hexText(origin)}.',
            hint: format == ProgramFormat.com ? 'Put ORG 100h at the top.' : null,
            line: 1,
          ),
        );
        return null;
      }
      final high = _high[seg] ?? origin;
      var image = Uint8List.sublistView(_bytes[seg] ?? Uint8List(0x10000), origin, high > origin ? high : origin);
      if (format == ProgramFormat.boot) {
        if (image.length > BootImage.size) {
          diagnostics.add(
            AsmDiagnostic(
              severity: DiagnosticSeverity.error,
              code: 'asm.boot_too_large',
              message: 'A boot sector holds 512 bytes; this program has ${image.length}.',
              line: 1,
            ),
          );
          return null;
        }
        image = Uint8List(BootImage.size)..setRange(0, image.length, image);
      }
      if (format == ProgramFormat.com && _relocations.isNotEmpty) {
        // A COM file has no relocation table. Like emu8086, the program is
        // always loaded at 0700h:0100h, so a far JMP / CALL to one of its
        // own labels (or SEG label) gets that segment.
        image = Uint8List.fromList(image);
        final segment = _settings.options.loadSegment ?? ComImage.defaultSegment;
        for (final (_, off) in _relocations) {
          final at = off - origin;
          if (at < 0 || at + 1 >= image.length) continue;
          final value = (image[at] | (image[at + 1] << 8)) + segment;
          image[at] = value & 0xFF;
          image[at + 1] = (value >> 8) & 0xFF;
        }
      }
      return Assembly(
        format: format,
        image: Uint8List.fromList(image),
        origin: origin,
        listing: List.unmodifiable(listing),
        symbols: symbolInfos,
        sourceMap: SourceMap([for (final (_, off, len, line) in _codeMap) SourceMapEntry(off - origin, len, line)]),
        regions: [for (final (_, off, len, kind, sym) in _regions) ImageRegion(off - origin, len, kind, symbol: sym)],
        codeSize: image.length,
        options: _settings.options,
        model: model,
        warnings: diagnostics.where((d) => !d.isError).toList(),
      );
    }
    if (model.is64) {
      diagnostics.add(
        const AsmDiagnostic(
          severity: DiagnosticSeverity.error,
          code: 'asm.x64_flat',
          message: '64-bit mode has one flat address space: write a flat program (ORG 100h) without #make_EXE#, .MODEL or SEGMENT.',
          line: 1,
        ),
      );
      return null;
    }
    return _buildExe(diagnostics, symbolInfos);
  }

  Assembly? _buildExe(List<AsmDiagnostic> diagnostics, List<SymbolInfo> symbolInfos) {
    final bases = layout;
    var total = 0;
    for (final seg in _segmentOrder) {
      total = (bases[seg]! + (_high[seg] ?? 0) + 15) & ~15;
    }
    var stackSegment = _stackSegment;
    var sp = stackSegment == null ? 0 : (_high[stackSegment] ?? _stackSize ?? 0);
    var moduleSize = total;
    var ss = stackSegment == null ? 0 : bases[stackSegment]! >> 4;
    if (stackSegment == null || sp == 0) {
      diagnostics.add(
        const AsmDiagnostic(
          severity: DiagnosticSeverity.warning,
          code: 'asm.no_stack',
          message: 'No stack segment: 256 bytes were added after the program.',
          hint: 'Add: stack SEGMENT STACK / DW 128 DUP(0) / stack ENDS',
          line: 1,
        ),
      );
      stackSegment = null;
      ss = total >> 4;
      sp = 0x100;
      moduleSize = total + 0x100;
    }
    final module = Uint8List(moduleSize);
    for (final seg in _segmentOrder) {
      final data = _bytes[seg];
      final size = _high[seg] ?? 0;
      if (data != null) module.setRange(bases[seg]!, bases[seg]! + size, data);
    }
    final entry = _entry;
    var cs = 0;
    var ip = 0;
    if (entry == null || entry.segment == null) {
      diagnostics.add(
        const AsmDiagnostic(
          severity: DiagnosticSeverity.warning,
          code: 'asm.no_entry',
          message: 'END has no start label; execution starts at the beginning of CODE.',
          hint: 'Write END start (where start: is your first instruction).',
          line: 1,
        ),
      );
      cs = (bases['CODE'] ?? 0) >> 4;
    } else {
      cs = (bases[entry.segment!] ?? 0) >> 4;
      ip = entry.number;
    }
    final relocations = [for (final (seg, off) in _relocations) bases[seg]! + off];
    final file = MzWriter.build(module: module, relocations: relocations, cs: cs, ip: ip, ss: ss, sp: sp);
    return Assembly(
      format: ProgramFormat.exe,
      image: file,
      origin: 0,
      listing: List.unmodifiable(listing),
      symbols: symbolInfos,
      sourceMap: SourceMap([for (final (seg, off, len, line) in _codeMap) SourceMapEntry(bases[seg]! + off, len, line)]),
      regions: [for (final (seg, off, len, kind, sym) in _regions) ImageRegion(bases[seg]! + off, len, kind, symbol: sym)],
      codeSize: total,
      options: _settings.options,
      model: model,
      warnings: diagnostics.where((d) => !d.isError).toList(),
    );
  }

  List<SymbolInfo> _symbolInfos() {
    final list = [
      for (final s in symbols.all)
        if (!s.name.startsWith('??'))
          SymbolInfo(
            name: s.name,
            type: s.typeName,
            line: s.line,
            segment: s.kind == SymbolKind.constant ? null : s.segment,
            offset: s.kind == SymbolKind.constant || s.kind == SymbolKind.segment ? null : s.value,
            value: s.kind == SymbolKind.constant ? s.value : null,
            size: s.size,
            count: s.count,
            isVariable: s.kind == SymbolKind.variable,
            isLabel: s.kind == SymbolKind.label || s.kind == SymbolKind.procedure,
          ),
    ]..sort((a, b) => a.line.compareTo(b.line));
    return List.unmodifiable(list);
  }
}
