import 'package:emu_asm/emu_asm.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lens_ui/lens_ui.dart';

/// Colours 8086 source as it is typed and underlines lines with errors.
final class AsmHighlightController extends TextEditingController {
  AsmHighlightController({super.text});

  Set<int> errorLines = {};
  LensThemeData theme = const LensThemeData();
  bool is386 = false;

  /// x86-64 mode: also colour RAX…R15, their parts and the 64-bit mnemonics.
  bool is64 = false;

  static final Set<String> _x64Registers = {
    for (final r in const ['AX', 'BX', 'CX', 'DX', 'SP', 'BP', 'SI', 'DI']) 'R$r',
    for (var i = 8; i < 16; i++) ...['R$i', 'R${i}D', 'R${i}W', 'R${i}B', 'R${i}L'],
    'SPL',
    'BPL',
    'SIL',
    'DIL',
  };
  static final _x64Mnemonics = RegExp(r'^(?:CDQE|CQO|MOVSXD|JRCXZ|PUSHFQ|POPFQ|(?:MOVS|CMPS|STOS|LODS|SCAS)Q)$');

  static const _extendedRegisters = {'EAX', 'EBX', 'ECX', 'EDX', 'ESP', 'EBP', 'ESI', 'EDI'};
  static final _extendedMnemonics = RegExp(
    r'^(?:MOVSX|MOVZX|JECXZ|SET(?:O|NO|B|C|NAE|AE|NB|NC|E|Z|NE|NZ|BE|NA|A|NBE|S|NS|P|PE|NP|PO|L|NGE|GE|NL|LE|NG|G|NLE))$',
  );

  static final _token = RegExp(
    r"""(;.*$)|('[^']*'?|"[^"]*"?)|(#[^#\n]*#?)|\b([0-9][0-9A-Fa-f]*[hHbBoOqQdD]?)\b|([A-Za-z_@?.$][\w@?.$]*:?)""",
    multiLine: true,
  );
  static const _registers = {
    'AX',
    'BX',
    'CX',
    'DX',
    'AL',
    'AH',
    'BL',
    'BH',
    'CL',
    'CH',
    'DL',
    'DH',
    'SI',
    'DI',
    'BP',
    'SP',
    'CS',
    'DS',
    'ES',
    'SS',
  };
  static const _directives = {
    'ORG',
    'DB',
    'DW',
    'DD',
    'EQU',
    'PROC',
    'ENDP',
    'SEGMENT',
    'ENDS',
    'END',
    'MACRO',
    'ENDM',
    'LOCAL',
    'INCLUDE',
    'ASSUME',
    'OFFSET',
    'PTR',
    'BYTE',
    'WORD',
    'DWORD',
    'DUP',
    'SHORT',
    'FAR',
    'NEAR',
    '.MODEL',
    '.DATA',
    '.CODE',
    '.STACK',
    'LABEL',
    'EVEN',
    'ALIGN',
    'SEG',
  };
  static final _mnemonics = <String>{
    'MOV',
    'ADD',
    'ADC',
    'SUB',
    'SBB',
    'CMP',
    'AND',
    'OR',
    'XOR',
    'TEST',
    'INC',
    'DEC',
    'NEG',
    'NOT',
    'MUL',
    'IMUL',
    'DIV',
    'IDIV',
    'SHL',
    'SAL',
    'SHR',
    'SAR',
    'ROL',
    'ROR',
    'RCL',
    'RCR',
    'PUSH',
    'POP',
    'PUSHF',
    'POPF',
    'CALL',
    'RET',
    'RETF',
    'JMP',
    'LOOP',
    'LOOPE',
    'LOOPZ',
    'LOOPNE',
    'LOOPNZ',
    'JCXZ',
    'INT',
    'INTO',
    'IRET',
    'IN',
    'OUT',
    'LEA',
    'LDS',
    'LES',
    'XCHG',
    'XLAT',
    'XLATB',
    'CBW',
    'CWD',
    'NOP',
    'HLT',
    'CLC',
    'STC',
    'CMC',
    'CLD',
    'STD',
    'CLI',
    'STI',
    'LAHF',
    'SAHF',
    'DAA',
    'DAS',
    'AAA',
    'AAS',
    'AAM',
    'AAD',
    'MOVSB',
    'MOVSW',
    'CMPSB',
    'CMPSW',
    'STOSB',
    'STOSW',
    'LODSB',
    'LODSW',
    'SCASB',
    'SCASW',
    'REP',
    'REPE',
    'REPZ',
    'REPNE',
    'REPNZ',
    'LOCK',
    'WAIT',
    'JO',
    'JNO',
    'JB',
    'JC',
    'JNAE',
    'JAE',
    'JNB',
    'JNC',
    'JE',
    'JZ',
    'JNE',
    'JNZ',
    'JBE',
    'JNA',
    'JA',
    'JNBE',
    'JS',
    'JNS',
    'JP',
    'JPE',
    'JNP',
    'JPO',
    'JL',
    'JNGE',
    'JGE',
    'JNL',
    'JLE',
    'JNG',
    'JG',
    'JNLE',
  };

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final p = theme.palette;
    final base = theme.mono(20, weight: FontWeight.w500, height: 1.45);
    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final error = errorLines.contains(i + 1);
      final lineStyle = error
          ? base.copyWith(
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.wavy,
              decorationColor: p.lost,
              decorationThickness: 1.5,
            )
          : base;
      var last = 0;
      for (final m in _token.allMatches(line)) {
        if (m.start > last) spans.add(TextSpan(text: line.substring(last, m.start), style: lineStyle));
        final word = m[0]!;
        final upper = word.toUpperCase();
        final Color color;
        var weight = FontWeight.w500;
        if (m[1] != null) {
          color = p.muted;
        } else if (m[2] != null) {
          color = p.changed;
        } else if (m[3] != null) {
          color = p.stack;
        } else if (m[4] != null) {
          color = p.physical;
        } else if (word.endsWith(':')) {
          color = p.ink;
          weight = FontWeight.w700;
        } else if (_mnemonics.contains(upper) ||
            ((is386 || is64) && _extendedMnemonics.hasMatch(upper)) ||
            (is64 && _x64Mnemonics.hasMatch(upper))) {
          color = p.code;
          weight = FontWeight.w700;
        } else if (_registers.contains(upper) ||
            ((is386 || is64) && _extendedRegisters.contains(upper)) ||
            (is64 && _x64Registers.contains(upper))) {
          color = p.addressText;
        } else if (_directives.contains(upper)) {
          color = p.stack;
        } else {
          color = p.ink;
        }
        spans.add(
          TextSpan(
            text: word,
            style: lineStyle.copyWith(color: color, fontWeight: theme.codeWeight ?? weight),
          ),
        );
        last = m.end;
      }
      if (last < line.length) spans.add(TextSpan(text: line.substring(last), style: lineStyle));
      if (i < lines.length - 1) spans.add(TextSpan(text: '\n', style: base));
    }
    return TextSpan(style: base, children: spans);
  }
}

/// Source editor with line numbers, syntax colours and inline errors.
final class CodeEditor extends StatefulWidget {
  const CodeEditor({
    super.key,
    required this.text,
    required this.revision,
    required this.diagnostics,
    required this.onChanged,
    this.is386 = false,
    this.is64 = false,
  });

  final String text;

  /// Changes when the text was replaced from outside (open file, example).
  final int revision;
  final List<AsmDiagnostic> diagnostics;
  final ValueChanged<String> onChanged;
  final bool is386;
  final bool is64;

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

final class _CodeEditorState extends State<CodeEditor> {
  late final AsmHighlightController _controller = AsmHighlightController(text: widget.text)
    ..is386 = widget.is386
    ..is64 = widget.is64;
  final _focus = FocusNode(debugLabel: 'code editor');
  final _scroll = ScrollController();
  int _revision = -1;

  @override
  void initState() {
    super.initState();
    _revision = widget.revision;
    _controller.addListener(() => widget.onChanged(_controller.text));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(CodeEditor old) {
    super.didUpdateWidget(old);
    _controller
      ..is386 = widget.is386
      ..is64 = widget.is64;
    if (widget.revision != _revision) {
      _revision = widget.revision;
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _goToLine(int line) {
    final lines = _controller.text.split('\n');
    var offset = 0;
    for (var i = 0; i < line - 1 && i < lines.length; i++) {
      offset += lines[i].length + 1;
    }
    _controller.selection = TextSelection.collapsed(offset: offset);
    _focus.requestFocus();
  }

  void _insertIndent() {
    final value = _controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : start;
    final lineStart = start == 0 ? 0 : value.text.lastIndexOf('\n', start - 1) + 1;
    const tabWidth = 4;
    final indent = ' ' * (tabWidth - (start - lineStart) % tabWidth);
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(start, end, indent),
      selection: TextSelection.collapsed(offset: start + indent.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    _controller
      ..theme = t
      ..errorLines = {
        for (final d in widget.diagnostics)
          if (d.isError) d.line,
      };
    final lineCount = '\n'.allMatches(_controller.text).length + 1;
    final lineHeight = t.px(20) * 1.45;
    final errorsByLine = <int, AsmDiagnostic>{for (final d in widget.diagnostics.reversed) d.line: d};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            color: p.panel,
            child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.symmetric(vertical: t.px(8)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: t.px(64),
                    child: Column(
                      children: [
                        for (var i = 1; i <= lineCount; i++)
                          SizedBox(
                            height: lineHeight,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (errorsByLine[i] != null)
                                  Container(
                                    width: t.px(10),
                                    height: t.px(10),
                                    margin: EdgeInsets.only(right: t.px(6)),
                                    decoration: BoxDecoration(color: errorsByLine[i]!.isError ? p.lost : p.address, shape: BoxShape.circle),
                                  ),
                                Text(
                                  '$i',
                                  style: t.mono(16, color: p.muted, height: 1.45 * 20 / 16),
                                ),
                                SizedBox(width: t.px(10)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {const SingleActivator(LogicalKeyboardKey.tab): _insertIndent},
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        style: t.mono(20, height: 1.45),
                        strutStyle: StrutStyle(
                          fontFamily: t.codeWeight == null ? LensFonts.mono : LensFonts.projectionMono,
                          package: LensFonts.package,
                          fontWeight: t.codeWeight,
                          fontSize: t.px(20),
                          height: 1.45,
                          forceStrutHeight: true,
                        ),
                        cursorColor: p.code,
                        decoration: const InputDecoration.collapsed(hintText: '; type your program here'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.diagnostics.isNotEmpty)
          Container(
            constraints: BoxConstraints(maxHeight: t.px(190)),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: p.border, width: t.border),
              ),
            ),
            child: ListView(
              padding: EdgeInsets.all(t.px(10)),
              children: [
                for (final d in widget.diagnostics)
                  InkWell(
                    onTap: () => _goToLine(d.line),
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: t.px(4)),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${d.isError ? 'ERROR' : 'WARNING'} line ${d.line}  ',
                              style: t.mono(15, weight: FontWeight.w700, color: d.isError ? p.lost : p.addressText),
                            ),
                            TextSpan(text: d.message, style: t.sans(16)),
                            if (d.expandedFrom != null)
                              TextSpan(
                                text: '  (${d.expandedFrom})',
                                style: t.sans(15, color: p.muted),
                              ),
                            if (d.hint != null)
                              TextSpan(
                                text: '\nFix: ${d.hint}',
                                style: t.sans(15, color: p.changed, weight: FontWeight.w600),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
