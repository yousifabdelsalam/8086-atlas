import 'dart:math' as math;

import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart' show Material, MaterialType, TextField, TextSelectionTheme, TextSelectionThemeData;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/address_resolver.dart';
import '../model/lens_snapshot.dart';
import '../perf/paint_cache.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';
import '../widgets/guide_controls.dart';

/// How memory cells are printed.
enum ByteFormat { hex, dec, bin, words }

/// Background and ring for one memory cell.
({Color background, Color? ring, Color text, bool filled}) cellStyle(
  LensThemeData t,
  LensSnapshot s,
  int phys,
  Set<int> ipBytes,
  Set<int> touched,
) {
  final p = t.palette;
  if (ipBytes.contains(phys)) {
    return (background: p.code, ring: null, text: p.panel, filled: true);
  }
  final region = s.program.regionAt(phys);
  final bg = region == null ? p.subtle : (region.isCode ? p.codeTint : p.addressTint);
  final text = region == null ? p.muted : (region.isCode ? p.code : p.addressText);
  return (background: bg, ring: touched.contains(phys) ? p.changed : null, text: text, filled: false);
}

/// Bytes of the instruction at CS:IP (blue IP marker).
Set<int> ipBytes(LensSnapshot s, int length) => {for (var i = 0; i < length; i++) (s.csIp + i) & 0xFFFFF};

/// The memory panel: Go-to box and a 16-column hex grid with region tints and
/// IP / last-access markers.
final class MemoryPanel extends StatefulWidget {
  const MemoryPanel({
    super.key,
    required this.snapshot,
    this.rows,
    this.onSpotlight,
    this.onAddressTapOutside,
    this.initialAddress,
    this.onAddressChanged,
    this.nextLength = 1,
  });

  final LensSnapshot snapshot;

  /// Rows of 16 bytes; null = as many as fit the panel's height.
  final int? rows;
  final VoidCallback? onSpotlight;
  final VoidCallback? onAddressTapOutside;
  final String? initialAddress;
  final ValueChanged<String>? onAddressChanged;

  /// Length of the instruction at CS:IP.
  final int nextLength;

  @override
  State<MemoryPanel> createState() => _MemoryPanelState();
}

final class _MemoryPanelState extends State<MemoryPanel> {
  late final TextEditingController _controller;
  ResolvedAddress? _pinned;
  String? _error;

  @override
  void initState() {
    super.initState();
    final address = widget.initialAddress;
    _controller = TextEditingController(text: address ?? (widget.snapshot.is64 ? '0100h' : 'DS:0100'));
    if (address != null && address.trim().isNotEmpty) {
      final resolver = AddressResolver(widget.snapshot.registers, widget.snapshot.program);
      _pinned = resolver.resolve(address);
      _error = resolver.error;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(String text) {
    final r = AddressResolver(widget.snapshot.registers, widget.snapshot.program);
    final a = r.resolve(text);
    setState(() {
      _error = r.error;
      if (a != null) _pinned = a;
    });
    if (a != null) {
      widget.onAddressChanged?.call(text);
      GuideControls.report(context, 'memory address');
    }
  }

  /// Follows the last data access unless the user pinned an address.
  ResolvedAddress _start() {
    final pinned = _pinned;
    if (pinned != null) {
      // Re-resolve register-relative input against the new registers.
      final again = AddressResolver(widget.snapshot.registers, widget.snapshot.program).resolve(pinned.source);
      if (again != null) return again;
    }
    final access = widget.snapshot.trace?.operandAccesses.firstOrNull;
    final ds = widget.snapshot.registers.seg(SegReg.ds);
    if (access != null) {
      return ResolvedAddress(segment: access.segment, offset: access.offset, segmentName: access.segmentRegister?.label, source: '');
    }
    return ResolvedAddress(segment: ds, offset: widget.snapshot.registers.ip, segmentName: 'DS', source: '');
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final start = _start();
    final ip = ipBytes(widget.snapshot, widget.nextLength);
    final touched = widget.snapshot.lastAccess;
    return LensPanel(
      padding: EdgeInsets.fromLTRB(t.px(20), t.px(12), t.px(20), t.px(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Memory', style: t.sans(21, weight: FontWeight.w700)),
              SizedBox(width: t.px(14)),
              Text('Go to', style: t.sans(15, color: p.muted)),
              SizedBox(width: t.px(8)),
              SizedBox(
                width: t.px(170),
                child: GuideControls.mark(
                  context,
                  'memory address',
                  AddressField(
                    controller: _controller,
                    onSubmit: _go,
                    onChanged: widget.onAddressChanged,
                    onTapOutside: widget.onAddressTapOutside,
                  ),
                ),
              ),
              SizedBox(width: t.px(10)),
              Expanded(
                child: Text(
                  _error ?? (widget.snapshot.is64 ? 'try: variable name, [RBX+RSI*8], 0120h' : 'try: variable name, [BX+SI], 07122h'),
                  style: t.sans(14, color: _error == null ? p.muted : p.lost),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (widget.onSpotlight != null) LensButton(label: 'Spotlight', shortcut: 'M', compact: true, onPressed: widget.onSpotlight),
            ],
          ),
          SizedBox(height: t.px(8)),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // A taller panel shows more rows, a shorter one fewer.
                final rows = widget.rows ?? ((box.maxHeight - t.px(24)) / t.px(38) + 0.02).floor().clamp(1, 64);
                final firstOffset = (start.offset & 0xFFF0) - (rows > 4 ? 0x10 : 0);
                return HexGrid(
                  snapshot: widget.snapshot,
                  segment: start.segment,
                  firstOffset: firstOffset & 0xFFFF,
                  rows: rows,
                  ip: ip,
                  touched: touched,
                );
              },
            ),
          ),
          SizedBox(height: t.px(6)),
          Wrap(
            spacing: t.px(16),
            runSpacing: t.px(4),
            children: [
              _legend(t, p.code, 'IP → next instruction', filled: true),
              _legend(t, p.changed, 'last memory access'),
              _legend(t, p.codeTint, 'code', filled: true),
              _legend(t, p.addressTint, 'data', filled: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(LensThemeData t, Color c, String text, {bool filled = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: t.px(14),
        height: t.px(14),
        decoration: BoxDecoration(
          color: filled ? c : null,
          border: filled ? null : Border.all(color: c, width: t.px(2.5)),
          borderRadius: BorderRadius.circular(t.px(3)),
        ),
      ),
      SizedBox(width: t.px(6)),
      Text(text, style: t.sans(14, color: t.palette.muted)),
    ],
  );
}

/// The monospace "Go to" box used by the memory panel and the spotlight.
final class AddressField extends StatefulWidget {
  const AddressField({super.key, required this.controller, required this.onSubmit, this.onChanged, this.onTapOutside, this.large = false});
  final TextEditingController controller;
  final ValueChanged<String> onSubmit;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTapOutside;
  final bool large;

  @override
  State<AddressField> createState() => _AddressFieldState();
}

final class _AddressFieldState extends State<AddressField> {
  final FocusNode _focus = FocusNode(debugLabel: 'address');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    return TextFieldTapRegion(
      groupId: _focus,
      child: GestureDetector(
        onTap: _focus.requestFocus,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(widget.large ? 10 : 6)),
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: BorderRadius.circular(t.px(8)),
            border: Border.all(color: p.ink, width: t.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: TextSelectionTheme(
              data: TextSelectionThemeData(selectionColor: p.codeTint),
              child: TextField(
                groupId: _focus,
                controller: widget.controller,
                focusNode: _focus,
                style: t
                    .mono(widget.large ? 30 : 19, weight: FontWeight.w700)
                    .copyWith(inherit: false, textBaseline: TextBaseline.alphabetic),
                cursorColor: p.code,
                autocorrect: false,
                decoration: null,
                onChanged: widget.onChanged,
                onEditingComplete: widget.controller.clearComposing,
                onSubmitted: widget.onSubmit,
                onTapOutside: widget.onTapOutside == null ? null : (_) => widget.onTapOutside!(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 16-column memory grid with region tints and markers.
///
/// Painted by one render object instead of ~10 widgets per byte: a step used
/// to rebuild and lay out several hundred widgets here, which was the
/// biggest single cost of a step on a weak PC. Each byte still registers its
/// own anchor (`mem.<address>`) so Stage Mode flights land on it.
final class HexGrid extends LeafRenderObjectWidget {
  const HexGrid({
    super.key,
    required this.snapshot,
    required this.segment,
    required this.firstOffset,
    required this.rows,
    required this.ip,
    required this.touched,
    this.format = ByteFormat.hex,
    this.ascii = false,
    this.cellSize = 18,
  });

  final LensSnapshot snapshot;
  final int segment;
  final int firstOffset;
  final int rows;
  final Set<int> ip;
  final Set<int> touched;
  final ByteFormat format;
  final bool ascii;
  final double cellSize;

  String _cell(int v) => switch (format) {
    ByteFormat.hex || ByteFormat.words => Fmt.byte(v),
    ByteFormat.dec => '$v',
    ByteFormat.bin => v.toRadixString(2).padLeft(8, '0'),
  };

  /// Everything the painter needs, computed once per build.
  _GridData _data(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final mem = snapshot.memory;
    final cells = <_CellData>[];
    final asciiRows = <String>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < 16; c++) {
        final phys = physicalAddress(segment, (firstOffset + r * 16 + c) & 0xFFFF);
        final v = mem.read8(phys);
        final s = cellStyle(t, snapshot, phys, ip, touched);
        cells.add(
          _CellData(
            phys: phys,
            text: _cell(v),
            fill: s.ring != null ? p.changedTint : s.background,
            ring: s.ring,
            style: t.mono(cellSize, weight: FontWeight.w700, color: s.ring != null ? p.changed : s.text),
          ),
        );
      }
      if (ascii) {
        asciiRows.add(
          String.fromCharCodes([
            for (var c = 0; c < 16; c++)
              () {
                final v = mem.read8(physicalAddress(segment, firstOffset + r * 16 + c));
                return v >= 0x20 && v < 0x7F ? v : 0x00B7;
              }(),
          ]),
        );
      }
    }
    return _GridData(
      label: snapshot.is64 ? 'address' : '${snapshot.registers.seg(SegReg.ds) == segment ? 'DS' : Fmt.seg(segment)}:offset',
      headerStyle: t.mono(14, color: p.muted),
      rowLabels: [for (var r = 0; r < rows; r++) Fmt.seg(firstOffset + r * 16)],
      rowLabelStyle: t.mono(cellSize, weight: FontWeight.w700),
      cells: cells,
      ascii: ascii ? asciiRows : null,
      asciiStyle: t.mono(cellSize - 2, color: p.muted),
      labelWidth: t.px(84),
      asciiWidth: t.px(220),
      headerGap: t.px(4),
      inset: t.px(2),
      radius: t.px(6),
      ringWidth: t.emphasis,
    );
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHexGrid(_data(context), AnchorScope.maybeOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderHexGrid)
      ..data = _data(context)
      ..registry = AnchorScope.maybeOf(context);
  }
}

final class _CellData {
  const _CellData({required this.phys, required this.text, required this.fill, required this.ring, required this.style});
  final int phys;
  final String text;
  final Color fill;
  final Color? ring;
  final TextStyle style;

  bool same(_CellData o) => phys == o.phys && text == o.text && fill == o.fill && ring == o.ring && style == o.style;
}

final class _GridData {
  const _GridData({
    required this.label,
    required this.headerStyle,
    required this.rowLabels,
    required this.rowLabelStyle,
    required this.cells,
    required this.ascii,
    required this.asciiStyle,
    required this.labelWidth,
    required this.asciiWidth,
    required this.headerGap,
    required this.inset,
    required this.radius,
    required this.ringWidth,
  });

  final String label;
  final TextStyle headerStyle;
  final List<String> rowLabels;
  final TextStyle rowLabelStyle;
  final List<_CellData> cells;
  final List<String>? ascii;
  final TextStyle asciiStyle;
  final double labelWidth;
  final double asciiWidth;
  final double headerGap;
  final double inset;
  final double radius;
  final double ringWidth;

  bool sameLayout(_GridData o) =>
      rowLabels.length == o.rowLabels.length &&
      (ascii == null) == (o.ascii == null) &&
      headerStyle == o.headerStyle &&
      labelWidth == o.labelWidth &&
      asciiWidth == o.asciiWidth &&
      headerGap == o.headerGap &&
      inset == o.inset;

  bool samePaint(_GridData o) {
    if (label != o.label || rowLabelStyle != o.rowLabelStyle || asciiStyle != o.asciiStyle) return false;
    if (radius != o.radius || ringWidth != o.ringWidth || cells.length != o.cells.length) return false;
    if (!listEquals(rowLabels, o.rowLabels) || !listEquals(ascii, o.ascii)) return false;
    for (var i = 0; i < cells.length; i++) {
      if (!cells[i].same(o.cells[i])) return false;
    }
    return true;
  }
}

/// Lays out, paints and anchors the memory grid (see [HexGrid]).
final class _RenderHexGrid extends RenderBox {
  _RenderHexGrid(this._data, this._registry);

  _GridData _data;
  set data(_GridData value) {
    final old = _data;
    _data = value;
    if (!value.sameLayout(old)) {
      markNeedsLayout();
    } else if (!value.samePaint(old)) {
      markNeedsPaint();
      _anchor(); // same rectangles, maybe new addresses
    }
  }

  AnchorRegistry? _registry;
  set registry(AnchorRegistry? value) {
    if (identical(value, _registry)) return;
    _release();
    _registry = value;
    _anchor();
  }

  double _headerHeight = 0;
  double _rowHeight = 0;
  double _cellWidth = 0;
  final Set<String> _ids = {};

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    final d = _data;
    _headerHeight = TextCache.of('0', d.headerStyle).height;
    final rows = d.rowLabels.length;
    _rowHeight = rows == 0 ? 0 : math.max(0, size.height - _headerHeight - d.headerGap) / rows;
    _cellWidth = math.max(0, size.width - d.labelWidth - (d.ascii != null ? d.asciiWidth : 0)) / 16;
    _anchor();
  }

  Rect _cellRect(int i) {
    final r = i ~/ 16;
    final c = i % 16;
    return Rect.fromLTWH(
      _data.labelWidth + c * _cellWidth,
      _headerHeight + _data.headerGap + r * _rowHeight,
      _cellWidth,
      _rowHeight,
    ).deflate(_data.inset);
  }

  void _anchor() {
    final registry = _registry;
    if (registry == null || !attached || !hasSize) return;
    final now = <String>{};
    for (var i = 0; i < _data.cells.length; i++) {
      final id = Anchors.mem(_data.cells[i].phys);
      now.add(id);
      registry.registerRect(id, this, this, _cellRect(i));
    }
    for (final old in _ids) {
      if (!now.contains(old)) registry.release(old, this);
    }
    _ids
      ..clear()
      ..addAll(now);
  }

  void _release() {
    for (final id in _ids) {
      _registry?.release(id, this);
    }
    _ids.clear();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _anchor();
  }

  @override
  void detach() {
    _release();
    super.detach();
  }

  @override
  bool hitTestSelf(Offset position) => false;

  /// Text painted at [left] (clipped to [width]) or centred in [box].
  void _text(Canvas canvas, String text, TextStyle style, Offset origin, {required Rect box, bool center = false, double? clip}) {
    final tp = TextCache.of(text, style);
    if (center) {
      final k = math.min(1.0, math.min(box.width / math.max(tp.width, 0.001), box.height / math.max(tp.height, 0.001)));
      if (k < 1) {
        canvas
          ..save()
          ..translate(box.center.dx, box.center.dy)
          ..scale(k);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      } else {
        tp.paint(canvas, origin + Offset(box.center.dx - tp.width / 2, box.center.dy - tp.height / 2));
      }
      return;
    }
    final at = origin + Offset(box.left, box.center.dy - tp.height / 2);
    if (clip != null && tp.width > clip) {
      canvas
        ..save()
        ..clipRect(Rect.fromLTWH(at.dx, origin.dy + box.top, clip, box.height));
      tp.paint(canvas, at);
      canvas.restore();
    } else {
      tp.paint(canvas, at);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final d = _data;
    // Header: segment label and the 16 column digits.
    final header = Rect.fromLTWH(0, 0, d.labelWidth, _headerHeight);
    _text(canvas, d.label, d.headerStyle, offset, box: header, clip: d.labelWidth);
    for (var c = 0; c < 16; c++) {
      final box = Rect.fromLTWH(offset.dx + d.labelWidth + c * _cellWidth, offset.dy, _cellWidth, _headerHeight);
      final tp = TextCache.of(c.toRadixString(16).toUpperCase(), d.headerStyle);
      tp.paint(canvas, Offset(box.center.dx - tp.width / 2, box.top));
    }
    if (d.ascii != null) {
      _text(canvas, 'ASCII', d.headerStyle, offset, box: Rect.fromLTWH(size.width - d.asciiWidth, 0, d.asciiWidth, _headerHeight));
    }
    final fill = Paint();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = d.ringWidth;
    for (var r = 0; r < d.rowLabels.length; r++) {
      final top = _headerHeight + d.headerGap + r * _rowHeight;
      _text(canvas, d.rowLabels[r], d.rowLabelStyle, offset, box: Rect.fromLTWH(0, top, d.labelWidth, _rowHeight));
      if (d.ascii != null) {
        _text(canvas, d.ascii![r], d.asciiStyle, offset, box: Rect.fromLTWH(size.width - d.asciiWidth, top, d.asciiWidth, _rowHeight));
      }
    }
    for (var i = 0; i < d.cells.length; i++) {
      final cell = d.cells[i];
      final rect = _cellRect(i).shift(offset);
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(d.radius));
      canvas.drawRRect(rrect, fill..color = cell.fill);
      var inner = rect;
      if (cell.ring != null) {
        canvas.drawRRect(rrect.deflate(d.ringWidth / 2), stroke..color = cell.ring!);
        inner = rect.deflate(d.ringWidth);
      }
      _text(canvas, cell.text, cell.style, Offset.zero, box: inner, center: true);
    }
  }
}

/// The BIOS 80×25 text screen (B800:0000), drawn with the CGA palette.
final class TextScreenPanel extends StatelessWidget {
  const TextScreenPanel({super.key, required this.snapshot, required this.zoom, required this.onZoom, this.action});
  final LensSnapshot snapshot;
  final Widget? action;
  final double zoom;
  final ValueChanged<double> onZoom;

  static const defaultZoom = 1.6;
  static const _minZoom = 1.0;
  static const _maxZoom = 3.0;
  static const _step = 0.2;

  static const _cga = [
    Color(0xFF000000),
    Color(0xFF0000AA),
    Color(0xFF00AA00),
    Color(0xFF00AAAA),
    Color(0xFFAA0000),
    Color(0xFFAA00AA),
    Color(0xFFAA5500),
    Color(0xFFAAAAAA),
    Color(0xFF555555),
    Color(0xFF5555FF),
    Color(0xFF55FF55),
    Color(0xFF55FFFF),
    Color(0xFFFF5555),
    Color(0xFFFF55FF),
    Color(0xFFFFFF55),
    Color(0xFFFFFFFF),
  ];

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final screen = TextScreen.read(snapshot.memory);
    return LensPanel(
      title: 'Screen',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (snapshot.waitingForKey) LensChip('WAITING FOR A KEY · type now', color: p.panel, background: p.address),
          if (!snapshot.waitingForKey && action == null) Text('80×25 text · B800:0000', style: t.sans(14, color: p.muted)),
          if (action != null) ...[SizedBox(width: t.px(8)), action!],
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: t.px(6),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Screen text', style: t.sans(14, color: p.muted)),
              LensButton(
                label: 'A−',
                guideId: 'screen A−',
                compact: true,
                onPressed: zoom <= _minZoom + 0.001 ? null : () => onZoom((zoom - _step).clamp(_minZoom, _maxZoom)),
              ),
              Text('${(100 * zoom).round()} %', style: t.mono(14)),
              LensButton(
                label: 'A+',
                guideId: 'screen A+',
                compact: true,
                onPressed: zoom >= _maxZoom - 0.001 ? null : () => onZoom((zoom + _step).clamp(_minZoom, _maxZoom)),
              ),
            ],
          ),
          SizedBox(height: t.px(6)),
          Expanded(
            child: LensAnchor(
              id: Anchors.screen,
              child: Container(
                color: const Color(0xFF000000),
                padding: EdgeInsets.all(t.px(8)),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final width = bounds.maxWidth * zoom;
                    return SingleChildScrollView(
                      key: const PageStorageKey('screen vertical'),
                      primary: false,
                      child: SingleChildScrollView(
                        key: const PageStorageKey('screen horizontal'),
                        primary: false,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: width,
                          height: width * 0.65,
                          child: FittedBox(fit: BoxFit.contain, alignment: Alignment.topLeft, child: _screenText(screen)),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _screenText(TextScreen screen) => RichText(
    text: TextSpan(
      children: [
        for (var r = 0; r < 25; r++) ...[
          for (var c = 0; c < 80; c++)
            TextSpan(
              text: _glyph(screen.cells[r][c].char),
              style: TextStyle(
                fontFamily: LensFonts.mono,
                package: LensFonts.package,
                fontSize: 16,
                height: 1.2,
                color: _cga[screen.cells[r][c].foreground],
                backgroundColor: r == screen.cursorRow && c == screen.cursorColumn
                    ? const Color(0xFFAAAAAA)
                    : _cga[screen.cells[r][c].background],
              ),
            ),
          if (r < 24) const TextSpan(text: '\n'),
        ],
      ],
    ),
  );

  static String _glyph(int c) => c < 0x20 || c > 0x7E ? ' ' : String.fromCharCode(c);
}
