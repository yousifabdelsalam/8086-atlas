import 'dart:math' as math;

import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';
import '../widgets/guide_controls.dart';

enum SourceTab { source, machineCode, symbols }

/// Splits one source line into label / mnemonic / operands / comment for
/// display. Purely cosmetic: the assembler is the authority.
final class SourceParts {
  SourceParts._(this.label, this.mnemonic, this.operands, this.comment);

  factory SourceParts.parse(String text) {
    var rest = text;
    String? comment;
    final semi = _commentIndex(rest);
    if (semi >= 0) {
      comment = rest.substring(semi);
      rest = rest.substring(0, semi);
    }
    rest = rest.trim();
    String? label;
    final colon = RegExp(r'^([A-Za-z_@?.$][\w@?.$]*):').firstMatch(rest);
    if (colon != null) {
      label = '${colon[1]}:';
      rest = rest.substring(colon.end).trim();
    } else {
      final words = rest.split(RegExp(r'\s+'));
      if (words.length >= 2 && _dataWords.contains(words[1].toUpperCase())) {
        label = words[0];
        rest = rest.substring(words[0].length).trim();
      }
    }
    final m = RegExp(r'^(\S+)\s*(.*)$').firstMatch(rest);
    return SourceParts._(label, m?[1] ?? '', m?[2] ?? '', comment);
  }

  static const _dataWords = {'DB', 'DW', 'DD', 'EQU', 'PROC', 'ENDP', 'SEGMENT', 'ENDS', 'LABEL', 'MACRO', '='};

  static int _commentIndex(String s) {
    String? quote;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (quote != null) {
        if (c == quote) quote = null;
      } else if (c == "'" || c == '"') {
        quote = c;
      } else if (c == ';') {
        return i;
      }
    }
    return -1;
  }

  final String? label;
  final String mnemonic;
  final String operands;
  final String? comment;
}

/// The program, with the line that just ran (green, RAN) and the next one
/// (blue, NEXT ▸ IP), breakpoints, and the Machine code and Symbols tabs.
final class SourcePanel extends StatefulWidget {
  const SourcePanel({
    super.key,
    required this.snapshot,
    this.onToggleBreakpoint,
    this.tab = SourceTab.source,
    this.onTab,
    this.trailing,
    this.codeZoom = 1.0,
    this.codeWeight,
    this.onCodeZoom,
  });

  final LensSnapshot snapshot;
  final ValueChanged<int>? onToggleBreakpoint;
  final SourceTab tab;
  final ValueChanged<SourceTab>? onTab;

  /// Extra controls under the legend (the app puts the Edit button here).
  final Widget? trailing;

  /// Size of the code lines only (the panel's own zoom, separate from the
  /// whole app's Ctrl + / −). [onCodeZoom] shows the − / + buttons.
  final double codeZoom;
  final FontWeight? codeWeight;
  final ValueChanged<double>? onCodeZoom;

  static const minCodeZoom = 0.6;
  static const maxCodeZoom = 2.5;

  @override
  State<SourcePanel> createState() => _SourcePanelState();
}

final class _SourcePanelState extends State<SourcePanel> {
  final ScrollController _scroll = ScrollController();
  final ScrollController _hSource = ScrollController();
  final ScrollController _hCode = ScrollController();
  int? _lastNext;

  @override
  void dispose() {
    _scroll.dispose();
    _hSource.dispose();
    _hCode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SourcePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.snapshot.nextLine ?? widget.snapshot.ranLine;
    if (next != null && next != _lastNext) {
      _lastNext = next;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(next));
    }
  }

  void _reveal(int line) {
    if (!_scroll.hasClients) return;
    final t = LensTheme.of(context);
    final rowHeight = t.px(49) * widget.codeZoom;
    final index = widget.snapshot.program.rows.indexWhere((r) => r.line == line);
    if (index < 0) return;
    final target = index * rowHeight;
    final view = _scroll.position.viewportDimension;
    final current = _scroll.offset;
    if (target < current + rowHeight || target > current + view - rowHeight * 2) {
      _scroll.animateTo(
        (target - view / 3).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final program = widget.snapshot.program;
    return LensPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(t.px(16), t.px(12), t.px(16), t.px(8)),
            child: Row(
              children: [
                LensSegmented<SourceTab>(
                  values: SourceTab.values,
                  selected: widget.tab,
                  label: (v) => switch (v) {
                    SourceTab.source => 'Source',
                    SourceTab.machineCode => 'Machine code',
                    SourceTab.symbols => 'Symbols',
                  },
                  onChanged: (v) => widget.onTab?.call(v),
                ),
                const Spacer(),
                if (widget.trailing != null) widget.trailing!,
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: t.px(16)),
            child: Wrap(
              spacing: t.px(14),
              children: [
                _legend(t, p.changed, 'just ran'),
                _legend(t, p.code, 'next'),
                _legend(t, p.breakpoint, 'breakpoint', round: true),
              ],
            ),
          ),
          SizedBox(height: t.px(6)),
          Expanded(
            child: Builder(
              builder: (context) {
                final code = t.copyWith(scale: t.scale * widget.codeZoom, codeWeight: widget.codeWeight);
                return LensTheme(
                  data: code,
                  child: switch (widget.tab) {
                    SourceTab.source => _source(code),
                    SourceTab.machineCode => _machineCode(code),
                    SourceTab.symbols => _symbols(code),
                  },
                );
              },
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: t.px(16), vertical: t.px(10)),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: p.border, width: t.border),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${program.formatLabel}  |  ${program.errorCount} error${program.errorCount == 1 ? '' : 's'}  |  ${program.byteCount} bytes',
                    style: t.sans(16, color: program.errorCount > 0 ? p.lost : p.ink),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.onCodeZoom != null) _zoomControl(t) else LensChip('Ctrl + / − zoom', mono: true, bold: false),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// − 100 % + for the code lines; click the percentage to reset.
  Widget _zoomControl(LensThemeData t) {
    final z = widget.codeZoom;
    void set(double v) => widget.onCodeZoom!(((v * 10).round() / 10).clamp(SourcePanel.minCodeZoom, SourcePanel.maxCodeZoom));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Code', style: t.sans(15, color: t.palette.muted)),
        SizedBox(width: t.px(8)),
        LensButton(label: 'A−', compact: true, onPressed: z <= SourcePanel.minCodeZoom + 0.001 ? null : () => set(z - 0.1)),
        GestureDetector(
          onTap: () => set(1.0),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: SizedBox(
              width: t.px(64),
              child: Text(
                '${(z * 100).round()} %',
                textAlign: TextAlign.center,
                style: t.mono(16, weight: FontWeight.w700),
              ),
            ),
          ),
        ),
        LensButton(label: 'A+', compact: true, onPressed: z >= SourcePanel.maxCodeZoom - 0.001 ? null : () => set(z + 0.1)),
      ],
    );
  }

  Widget _legend(LensThemeData t, Color c, String text, {bool round = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: t.px(12),
        height: t.px(12),
        decoration: BoxDecoration(
          color: c,
          shape: round ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: round ? null : BorderRadius.circular(t.px(2)),
        ),
      ),
      SizedBox(width: t.px(6)),
      Text(text, style: t.sans(15, color: t.palette.muted)),
    ],
  );

  /// Lets wide content scroll sideways (with a visible bar) when it does not
  /// fit, e.g. long lines at 150–200 % zoom. Shift + wheel scrolls too.
  Widget _horizontal(LensThemeData t, ScrollController controller, double contentWidth, Widget child) => LayoutBuilder(
    builder: (context, box) {
      final width = math.max(box.maxWidth, contentWidth);
      final scrolls = width > box.maxWidth + 1;
      return RawScrollbar(
        controller: controller,
        thumbVisibility: scrolls,
        trackVisibility: scrolls,
        thickness: t.px(12),
        radius: Radius.circular(t.px(6)),
        thumbColor: t.palette.muted.withValues(alpha: 0.7),
        trackColor: t.palette.subtle,
        notificationPredicate: (n) => n.depth == 0 && n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: width, height: box.maxHeight, child: child),
        ),
      );
    },
  );

  /// Approximate width of mono text (JetBrains Mono advance ≈ 0.6 em).
  static double _monoWidth(LensThemeData t, int chars, double size) => chars * t.px(size) * 0.6;

  Widget _source(LensThemeData t) {
    final p = t.palette;
    final rows = widget.snapshot.program.rows;
    if (rows.isEmpty) {
      return Center(
        child: Text('No program loaded', style: t.sans(18, color: p.muted)),
      );
    }
    var labelWidth = t.px(100);
    var mnemonicWidth = t.px(96);
    var operandsWidth = 0.0;
    var commentWidth = 0.0;
    for (final row in rows) {
      final parts = SourceParts.parse(row.text);
      final comment = (parts.mnemonic.isEmpty && parts.label == null) || row.text.trimLeft().startsWith('#');
      if (comment) {
        commentWidth = math.max(commentWidth, _monoWidth(t, row.text.trim().length, 22));
      } else {
        labelWidth = math.max(labelWidth, _monoWidth(t, parts.label?.length ?? 0, 22) + t.px(12));
        mnemonicWidth = math.max(mnemonicWidth, _monoWidth(t, parts.mnemonic.length, 23) + t.px(12));
        operandsWidth = math.max(operandsWidth, _monoWidth(t, parts.operands.trim().length, 23));
      }
    }
    final fixed = t.px(6 + 30 + 38 + 14 + 62 + 12 + 120);
    final widest = math.max(commentWidth, labelWidth + mnemonicWidth + operandsWidth);
    return _horizontal(t, _hSource, fixed + widest, _sourceList(t, rows, labelWidth, mnemonicWidth));
  }

  Widget _sourceList(LensThemeData t, List<SourceRow> rows, double labelWidth, double mnemonicWidth) {
    final p = t.palette;
    return ListView.builder(
      controller: _scroll,
      itemCount: rows.length,
      itemExtent: t.px(49),
      itemBuilder: (context, i) {
        final row = rows[i];
        final ran = row.line == widget.snapshot.ranLine;
        final next = row.line == widget.snapshot.nextLine;
        final bp = widget.snapshot.breakpoints.contains(row.line);
        final parts = SourceParts.parse(row.text);
        final isComment = (parts.mnemonic.isEmpty && parts.label == null) || row.text.trimLeft().startsWith('#');
        final Color? bg = next ? p.codeTint : (ran ? p.changedTint : null);
        final Color? bar = next ? p.code : (ran ? p.changed : null);
        return LensAnchor(
          id: Anchors.codeLine(row.line),
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              border: Border(
                left: BorderSide(color: bar ?? const Color(0x00000000), width: t.px(6)),
              ),
            ),
            padding: EdgeInsets.only(right: t.px(12)),
            child: Row(
              children: [
                GuideControls.mark(
                  context,
                  'breakpoint:${parts.mnemonic.toUpperCase()}',
                  GestureDetector(
                    onTap: row.offset == null || widget.onToggleBreakpoint == null
                        ? null
                        : () => GuideControls.activate(context, 'breakpoint:${parts.mnemonic.toUpperCase()}', () {
                            widget.onToggleBreakpoint!(row.line);
                          }),
                    child: MouseRegion(
                      cursor: row.offset == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
                      child: SizedBox(
                        width: t.px(30),
                        child: Center(
                          child: Container(
                            width: t.px(14),
                            height: t.px(14),
                            decoration: BoxDecoration(
                              color: bp ? p.breakpoint : null,
                              shape: BoxShape.circle,
                              border: bp || row.offset == null ? null : Border.all(color: p.border, width: t.px(1)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: t.px(38),
                  child: Text(
                    '${row.line}',
                    textAlign: TextAlign.right,
                    style: t.mono(18, color: p.muted),
                  ),
                ),
                SizedBox(width: t.px(14)),
                SizedBox(
                  width: t.px(62),
                  child: Text(row.offset == null ? '' : Fmt.seg(row.offset!), style: t.mono(18, color: p.muted)),
                ),
                Expanded(
                  child: isComment
                      ? Text(
                          row.text.trim(),
                          style: t.mono(22, color: p.muted),
                          overflow: TextOverflow.clip,
                          softWrap: false,
                        )
                      : Row(
                          children: [
                            SizedBox(
                              width: labelWidth,
                              child: Text(
                                parts.label ?? '',
                                style: t.mono(22, weight: FontWeight.w600),
                                overflow: TextOverflow.clip,
                                softWrap: false,
                              ),
                            ),
                            SizedBox(
                              width: mnemonicWidth,
                              child: Text(
                                parts.mnemonic,
                                style: t.mono(23, weight: FontWeight.w700, color: p.code),
                                softWrap: false,
                                overflow: TextOverflow.clip,
                              ),
                            ),
                            Expanded(
                              child: Text(parts.operands.trim(), style: t.mono(23), softWrap: false, overflow: TextOverflow.fade),
                            ),
                          ],
                        ),
                ),
                if (next)
                  Text(
                    'NEXT ▸ IP',
                    style: t.mono(14, weight: FontWeight.w700, color: p.code),
                  ),
                if (ran && !next)
                  Text(
                    'RAN',
                    style: t.sans(14, weight: FontWeight.w700, color: p.changed),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _machineCode(LensThemeData t) {
    final p = t.palette;
    final rows = widget.snapshot.program.listing;
    final widest = rows.fold(0, (m, r) => math.max(m, r.source.length));
    final content = t.px(32 + 40 + 80 + 190) + _monoWidth(t, widest, 16);
    return _horizontal(
      t,
      _hCode,
      content,
      ListView.builder(
        itemCount: rows.length,
        padding: EdgeInsets.symmetric(horizontal: t.px(16)),
        itemBuilder: (context, i) {
          final r = rows[i];
          final next = r.line == widget.snapshot.nextLine;
          return Container(
            color: next ? p.codeTint : null,
            padding: EdgeInsets.symmetric(vertical: t.px(3)),
            child: Row(
              children: [
                SizedBox(
                  width: t.px(40),
                  child: Text('${r.line}', style: t.mono(16, color: p.muted)),
                ),
                SizedBox(
                  width: t.px(80),
                  child: Text(r.address, style: t.mono(16, color: p.muted)),
                ),
                SizedBox(
                  width: t.px(190),
                  child: Text(
                    r.bytes,
                    style: t.mono(16, weight: FontWeight.w700, color: p.code),
                  ),
                ),
                Expanded(
                  child: Text(r.source, style: t.mono(16), softWrap: false, overflow: TextOverflow.fade),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _symbols(LensThemeData t) {
    final p = t.palette;
    final rows = widget.snapshot.program.symbols;
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: t.px(16)),
      children: [
        Row(
          children: [
            for (final h in const ['NAME', 'TYPE', 'ADDRESS', 'VALUE'])
              Expanded(
                child: Text(
                  h,
                  style: t.sans(14, weight: FontWeight.w700, color: p.muted),
                ),
              ),
          ],
        ),
        for (final s in rows)
          Padding(
            padding: EdgeInsets.symmetric(vertical: t.px(5)),
            child: Row(
              children: [
                Expanded(
                  child: Text(s.name, style: t.mono(18, weight: FontWeight.w700)),
                ),
                Expanded(
                  child: Text(s.type, style: t.sans(16, color: p.muted)),
                ),
                Expanded(
                  child: Text(s.location, style: t.mono(17, color: p.addressText)),
                ),
                Expanded(child: Text(s.value ?? '', style: t.mono(17))),
              ],
            ),
          ),
      ],
    );
  }
}
