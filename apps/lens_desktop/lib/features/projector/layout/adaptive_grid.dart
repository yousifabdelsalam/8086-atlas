import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lens_ui/lens_ui.dart';

import 'panel_layout.dart';

/// The projector panels, arranged by [PanelLayoutSolver]: hidden panels
/// free their space and the others grow into it, with bigger text.
///
/// The gaps between panels are dividers: drag one to resize the panels on
/// both sides (their text follows), double-click it to go back to the
/// automatic layout. With a zoom above 100 % a panel that no longer fits
/// scrolls instead of squeezing its content.
final class AdaptiveGrid<T extends Object> extends StatefulWidget {
  const AdaptiveGrid({
    super.key,
    required this.specs,
    required this.defaultColumns,
    required this.builders,
    required this.gap,
    this.pinnedFirst,
    this.arrangeSize,
    this.zoom = 1.0,
    this.overrides = const {},
    this.onOverride,
  });

  /// Every panel that can appear, in reading order.
  final List<PanelSpec<T>> specs;

  /// The familiar layout of the visible panels (hidden ones left out).
  final List<List<T>> defaultColumns;
  final Map<T, WidgetBuilder> builders;
  final double gap;
  final T? pinnedFirst;

  /// Reference size for choosing the arrangement (see [PanelLayoutSolver]).
  final Size? arrangeSize;
  final double zoom;

  /// Divider positions per arrangement; null in [onOverride] resets one.
  final Map<String, LayoutOverride> overrides;
  final void Function(String signature, LayoutOverride? override)? onOverride;

  @override
  State<AdaptiveGrid<T>> createState() => _AdaptiveGridState<T>();
}

final class _AdaptiveGridState<T extends Object> extends State<AdaptiveGrid<T>> {
  Object? _key;
  PanelLayout<T>? _layout;

  PanelLayout<T> _solve(Size size) {
    final key = (
      size,
      widget.arrangeSize,
      widget.gap,
      widget.defaultColumns.map((c) => c.join(',')).join('|'),
      Object.hashAll(widget.overrides.entries.map((e) => Object.hash(e.key, e.value))),
    );
    if (key != _key || _layout == null) {
      _key = key;
      _layout = PanelLayoutSolver.solve(
        panels: widget.specs,
        defaultColumns: widget.defaultColumns,
        size: size,
        gap: widget.gap,
        arrangeSize: widget.arrangeSize,
        pinnedFirst: widget.pinnedFirst,
        overrideFor: (sig) => widget.overrides[sig],
      );
    }
    return _layout!;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final layout = _solve(size);
        final specs = {for (final s in widget.specs) s.id: s};
        return Stack(
          children: [
            for (final spec in widget.specs)
              if (layout.rects[spec.id] case final rect?)
                Positioned.fromRect(
                  key: ValueKey(spec.id),
                  rect: rect,
                  child: _ScaledPanel(
                    spec: spec,
                    scale: layout.scales[spec.id]! * widget.zoom,
                    child: Builder(builder: widget.builders[spec.id]!),
                  ),
                ),
            if (widget.onOverride != null) ..._dividers(layout, size, specs),
          ],
        );
      },
    );
  }

  List<Widget> _dividers(PanelLayout<T> layout, Size size, Map<T, PanelSpec<T>> specs) {
    final gap = layout.gap;
    final out = <Widget>[];
    void commit(LayoutOverride o) => widget.onOverride!(layout.signature, o);
    void reset() => widget.onOverride!(layout.signature, null);

    var x = 0.0;
    for (var i = 0; i < layout.columns.length; i++) {
      final w = layout.columnWidths[i];
      if (i < layout.columns.length - 1) {
        out.add(
          Positioned(
            key: ValueKey('col-divider-$i'),
            left: x + w,
            top: 0,
            width: gap,
            height: size.height,
            child: _Divider(
              vertical: true,
              onDrag: (dx) {
                final base = layout.toOverride(size);
                final cols = [...base.columns];
                final delta = dx / (size.width - gap * (layout.columns.length - 1));
                const min = 0.12;
                final a = (cols[i] + delta).clamp(min, cols[i] + cols[i + 1] - min);
                cols[i + 1] = cols[i] + cols[i + 1] - a;
                cols[i] = a;
                commit(LayoutOverride(columns: cols, rows: base.rows));
              },
              onReset: reset,
            ),
          ),
        );
      }
      var y = 0.0;
      final col = layout.columns[i];
      for (var j = 0; j < col.length - 1; j++) {
        y += layout.rowHeights[i][j];
        out.add(
          Positioned(
            key: ValueKey('row-divider-$i-$j'),
            left: x,
            top: y,
            width: w,
            height: gap,
            child: _Divider(
              vertical: false,
              onDrag: (dy) {
                final base = layout.toOverride(size);
                final rows = [
                  for (final r in base.rows) [...r],
                ];
                final r = rows[i];
                final delta = dy / math.max(1, size.height - gap * (col.length - 1));
                const min = 0.1;
                final a = (r[j] + delta).clamp(min, r[j] + r[j + 1] - min);
                r[j + 1] = r[j] + r[j + 1] - a;
                r[j] = a;
                commit(LayoutOverride(columns: base.columns, rows: rows));
              },
              onReset: reset,
            ),
          ),
        );
        y += gap;
      }
      x += w + gap;
    }
    return out;
  }
}

/// A gap between panels that can be dragged.
final class _Divider extends StatefulWidget {
  const _Divider({required this.vertical, required this.onDrag, required this.onReset});

  final bool vertical;
  final ValueChanged<double> onDrag;
  final VoidCallback onReset;

  @override
  State<_Divider> createState() => _DividerState();
}

final class _DividerState extends State<_Divider> {
  bool _hover = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final active = _hover || _dragging;
    return MouseRegion(
      cursor: widget.vertical ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Tooltip(
        message: 'Drag to resize · double-click for the automatic layout',
        waitDuration: const Duration(milliseconds: 800),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onReset,
          onHorizontalDragStart: widget.vertical ? (_) => setState(() => _dragging = true) : null,
          onHorizontalDragUpdate: widget.vertical ? (d) => widget.onDrag(d.delta.dx) : null,
          onHorizontalDragEnd: widget.vertical ? (_) => setState(() => _dragging = false) : null,
          onVerticalDragStart: widget.vertical ? null : (_) => setState(() => _dragging = true),
          onVerticalDragUpdate: widget.vertical ? null : (d) => widget.onDrag(d.delta.dy),
          onVerticalDragEnd: widget.vertical ? null : (_) => setState(() => _dragging = false),
          child: Center(
            child: AnimatedOpacity(
              opacity: active ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: Container(
                width: widget.vertical ? t.px(5) : t.px(64),
                height: widget.vertical ? t.px(64) : t.px(5),
                decoration: BoxDecoration(color: t.palette.code, borderRadius: BorderRadius.circular(t.px(3))),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws one panel's content at [scale]. A fixed-height panel keeps its
/// design height (top aligned); content bigger than the box (zoom above
/// 100 %) scrolls instead of being squeezed.
final class _ScaledPanel<T> extends StatefulWidget {
  const _ScaledPanel({required this.spec, required this.scale, required this.child});

  final PanelSpec<T> spec;
  final double scale;
  final Widget child;

  @override
  State<_ScaledPanel<T>> createState() => _ScaledPanelState<T>();
}

final class _ScaledPanelState<T> extends State<_ScaledPanel<T>> {
  final ScrollController _v = ScrollController();
  final ScrollController _h = ScrollController();

  @override
  void dispose() {
    _v.dispose();
    _h.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = LensTheme.of(context);
    final s = widget.scale;
    final themed = LensTheme(
      data: base.copyWith(scale: s),
      child: widget.child,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final needW = widget.spec.width * s;
        final needH = widget.spec.height * s;
        final w = math.max(box.maxWidth, needW);
        final h = widget.spec.flexible ? math.max(box.maxHeight, needH) : needH;
        final overflows = needW > box.maxWidth + 0.5 || needH > box.maxHeight + 0.5;
        if (!overflows) {
          return widget.spec.flexible
              ? themed
              : Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(height: needH, child: themed),
                );
        }
        return Scrollbar(
          controller: _v,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _v,
            child: Scrollbar(
              controller: _h,
              thumbVisibility: true,
              notificationPredicate: (n) => n.depth == 0,
              child: SingleChildScrollView(
                controller: _h,
                scrollDirection: Axis.horizontal,
                child: SizedBox(width: w, height: h, child: themed),
              ),
            ),
          ),
        );
      },
    );
  }
}
