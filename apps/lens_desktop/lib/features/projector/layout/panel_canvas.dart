import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lens_ui/lens_ui.dart';

import 'main_panel.dart';
import 'panel_arranger.dart';
import 'panel_layout.dart';

/// The projector panels on a free canvas. Every panel has its own place and
/// size; nothing moves unless the doctor moves it.
///
/// * Point at the top edge of a panel for its handle: drag it to **move** the
///   panel, use A− / A+ for the panel's own text size, × to hide it.
/// * Drag any edge or corner to **resize**. The text follows the width; a
///   list panel made shorter shows fewer rows.
/// * Edges snap to the canvas and to the other panels (with the usual gap),
///   so tidy layouts are easy.
/// * Content that no longer fits its box scrolls; it is never squeezed.
final class PanelCanvas extends StatefulWidget {
  const PanelCanvas({
    super.key,
    required this.rects,
    required this.builders,
    this.zoom = 1.0,
    this.zooms = const {},
    this.locked = false,
    this.onRect,
    this.onZoom,
    this.onHide,
  });

  /// Visible panels as fractions of the canvas, in drawing order.
  final Map<MainPanel, Rect> rects;
  final Map<MainPanel, WidgetBuilder> builders;

  /// Text size for all panels, and each panel's own factor on top.
  final double zoom;
  final Map<MainPanel, double> zooms;

  /// No handles: the layout cannot be changed by accident in a lecture.
  final bool locked;
  final void Function(MainPanel panel, Rect fractions)? onRect;
  final void Function(MainPanel panel, double zoom)? onZoom;
  final ValueChanged<MainPanel>? onHide;

  @override
  State<PanelCanvas> createState() => _PanelCanvasState();
}

/// Which edges a drag moves (all four = move the panel).
typedef _Edges = ({bool left, bool top, bool right, bool bottom});

const _Edges _move = (left: true, top: true, right: true, bottom: true);

final class _PanelCanvasState extends State<PanelCanvas> {
  MainPanel? _dragging;
  _Edges _edges = _move;

  /// The dragged rectangle before snapping, and as shown.
  Rect _raw = Rect.zero;
  Rect _live = Rect.zero;
  Size _size = Size.zero;

  Rect _px(Rect f) => Rect.fromLTWH(f.left * _size.width, f.top * _size.height, f.width * _size.width, f.height * _size.height);

  void _start(MainPanel panel, _Edges edges) {
    setState(() {
      _dragging = panel;
      _edges = edges;
      _raw = _live = _px(widget.rects[panel]!);
    });
  }

  void _update(Offset delta, double gap) {
    final panel = _dragging;
    if (panel == null) return;
    final moving = _edges == _move;
    _raw = moving
        ? _raw.shift(delta)
        : Rect.fromLTRB(
            _raw.left + (_edges.left ? delta.dx : 0),
            _raw.top + (_edges.top ? delta.dy : 0),
            _raw.right + (_edges.right ? delta.dx : 0),
            _raw.bottom + (_edges.bottom ? delta.dy : 0),
          );
    final others = [
      for (final e in widget.rects.entries)
        if (e.key != panel) _px(e.value),
    ];
    setState(() => _live = moving ? _snapMove(_raw, others, gap) : _snapResize(_raw, others, gap));
  }

  void _end() {
    final panel = _dragging;
    if (panel == null) return;
    final r = _live;
    setState(() => _dragging = null);
    if (_size.isEmpty) return;
    widget.onRect?.call(panel, Rect.fromLTWH(r.left / _size.width, r.top / _size.height, r.width / _size.width, r.height / _size.height));
  }

  // ------------------------------------------------------------- snapping

  static const _tolerance = 10.0;

  /// Offset to the nearest target within the tolerance, or null.
  static double? _toward(double v, Iterable<double> targets) {
    double? best;
    for (final t in targets) {
      final d = t - v;
      if (d.abs() <= _tolerance && (best == null || d.abs() < best.abs())) best = d;
    }
    return best;
  }

  static double _smaller(double? a, double? b) => a == null ? (b ?? 0) : (b == null || a.abs() <= b.abs() ? a : b);

  Rect _snapMove(Rect r, List<Rect> others, double gap) {
    final dx = _smaller(
      _toward(r.left, [
        0,
        for (final o in others) ...[o.left, o.right + gap],
      ]),
      _toward(r.right, [
        _size.width,
        for (final o in others) ...[o.right, o.left - gap],
      ]),
    );
    final dy = _smaller(
      _toward(r.top, [
        0,
        for (final o in others) ...[o.top, o.bottom + gap],
      ]),
      _toward(r.bottom, [
        _size.height,
        for (final o in others) ...[o.bottom, o.top - gap],
      ]),
    );
    var out = r.shift(Offset(dx, dy));
    // Keep the panel on the canvas.
    out = out.shift(
      Offset(
        out.left < 0 ? -out.left : (out.right > _size.width ? _size.width - out.right : 0),
        out.top < 0 ? -out.top : (out.bottom > _size.height ? _size.height - out.bottom : 0),
      ),
    );
    return out;
  }

  Rect _snapResize(Rect r, List<Rect> others, double gap) {
    final minW = PanelArranger.minWidth * _size.width;
    final minH = PanelArranger.minHeight * _size.height;
    var left = r.left;
    var top = r.top;
    var right = r.right;
    var bottom = r.bottom;
    final xs = [
      for (final o in others) ...[o.left, o.right],
    ];
    final ys = [
      for (final o in others) ...[o.top, o.bottom],
    ];
    if (_edges.left) {
      left += _toward(left, [0, ...xs, for (final o in others) o.right + gap]) ?? 0;
    }
    if (_edges.right) {
      right += _toward(right, [_size.width, ...xs, for (final o in others) o.left - gap]) ?? 0;
    }
    if (_edges.top) {
      top += _toward(top, [0, ...ys, for (final o in others) o.bottom + gap]) ?? 0;
    }
    if (_edges.bottom) {
      bottom += _toward(bottom, [_size.height, ...ys, for (final o in others) o.top - gap]) ?? 0;
    }
    left = math.max(0, left);
    top = math.max(0, top);
    right = math.min(_size.width, right);
    bottom = math.min(_size.height, bottom);
    if (right - left < minW) {
      if (_edges.left) {
        left = right - minW;
      } else {
        right = left + minW;
      }
    }
    if (bottom - top < minH) {
      if (_edges.top) {
        top = bottom - minH;
      } else {
        bottom = top + minH;
      }
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        final gap = PanelArranger.gap * _size.width / PanelArranger.design.width;
        // The dragged panel is drawn last, above the others.
        final order = [
          for (final p in widget.rects.keys)
            if (p != _dragging) p,
          ?_dragging,
        ];
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final panel in order)
              if (widget.rects[panel] case final fractions?)
                Positioned.fromRect(
                  key: ValueKey(panel),
                  rect: panel == _dragging ? _live : _px(fractions),
                  child: _Frame(
                    panel: panel,
                    spec: PanelArranger.spec(panel),
                    zoom: widget.zoom,
                    panelZoom: widget.zooms[panel] ?? 1.0,
                    locked: widget.locked,
                    active: panel == _dragging,
                    theme: t,
                    onStart: (edges) => _start(panel, edges),
                    onUpdate: (d) => _update(d, gap),
                    onEnd: _end,
                    onZoom: widget.onZoom == null ? null : (z) => widget.onZoom!(panel, z),
                    onHide: widget.onHide == null ? null : () => widget.onHide!(panel),
                    child: Builder(builder: widget.builders[panel]!),
                  ),
                ),
          ],
        );
      },
    );
  }
}

/// One panel on the canvas: its content, the resize edges and the handle.
final class _Frame extends StatefulWidget {
  const _Frame({
    required this.panel,
    required this.spec,
    required this.zoom,
    required this.panelZoom,
    required this.locked,
    required this.active,
    required this.theme,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onZoom,
    required this.onHide,
    required this.child,
  });

  final MainPanel panel;
  final PanelSpec<MainPanel> spec;
  final double zoom;
  final double panelZoom;
  final bool locked;

  /// Being moved or resized right now.
  final bool active;

  /// The canvas theme (the handle keeps one size on every panel).
  final LensThemeData theme;
  final ValueChanged<_Edges> onStart;
  final ValueChanged<Offset> onUpdate;
  final VoidCallback onEnd;
  final ValueChanged<double>? onZoom;
  final VoidCallback? onHide;
  final Widget child;

  @override
  State<_Frame> createState() => _FrameState();
}

final class _FrameState extends State<_Frame> {
  /// The pointer is near the top edge (or on the handle).
  bool _showHandle = false;

  Widget _edge(
    _Edges edges,
    MouseCursor cursor, {
    double? left,
    double? top,
    double? right,
    double? bottom,
    double? width,
    double? height,
  }) => Positioned(
    left: left,
    top: top,
    right: right,
    bottom: bottom,
    width: width,
    height: height,
    child: MouseRegion(
      cursor: cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => widget.onStart(edges),
        onPanUpdate: (d) => widget.onUpdate(d.delta),
        onPanEnd: (_) => widget.onEnd(),
        onPanCancel: widget.onEnd,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final e = t.px(8); // edge thickness
    final c = t.px(16); // corner size
    return LayoutBuilder(
      builder: (context, box) {
        final scale = widget.spec.scaleFor(box.biggest) * widget.zoom * widget.panelZoom;
        final content = _ScaledPanel(spec: widget.spec, scale: scale, child: widget.child);
        if (widget.locked) return content;
        final handle = _showHandle || widget.active;
        return MouseRegion(
          onHover: (event) {
            final near = event.localPosition.dy < t.px(46);
            if (near != _showHandle) setState(() => _showHandle = near);
          },
          onExit: (_) {
            if (_showHandle) setState(() => _showHandle = false);
          },
          child: Stack(
            children: [
              Positioned.fill(child: content),
              if (widget.active)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(t.px(14)),
                        border: Border.all(color: t.palette.code, width: t.px(3)),
                      ),
                    ),
                  ),
                ),
              _edge(
                (left: true, top: false, right: false, bottom: false),
                SystemMouseCursors.resizeLeftRight,
                left: 0,
                top: c,
                bottom: c,
                width: e,
              ),
              _edge(
                (left: false, top: false, right: true, bottom: false),
                SystemMouseCursors.resizeLeftRight,
                right: 0,
                top: c,
                bottom: c,
                width: e,
              ),
              _edge(
                (left: false, top: true, right: false, bottom: false),
                SystemMouseCursors.resizeUpDown,
                top: 0,
                left: c,
                right: c,
                height: e,
              ),
              _edge(
                (left: false, top: false, right: false, bottom: true),
                SystemMouseCursors.resizeUpDown,
                bottom: 0,
                left: c,
                right: c,
                height: e,
              ),
              _edge(
                (left: true, top: true, right: false, bottom: false),
                SystemMouseCursors.resizeUpLeftDownRight,
                left: 0,
                top: 0,
                width: c,
                height: c,
              ),
              _edge(
                (left: false, top: false, right: true, bottom: true),
                SystemMouseCursors.resizeUpLeftDownRight,
                right: 0,
                bottom: 0,
                width: c,
                height: c,
              ),
              _edge(
                (left: false, top: true, right: true, bottom: false),
                SystemMouseCursors.resizeUpRightDownLeft,
                right: 0,
                top: 0,
                width: c,
                height: c,
              ),
              _edge(
                (left: true, top: false, right: false, bottom: true),
                SystemMouseCursors.resizeUpRightDownLeft,
                left: 0,
                bottom: 0,
                width: c,
                height: c,
              ),
              if (handle)
                Positioned(
                  top: e,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _Handle(
                      label: widget.panel.label,
                      zoom: widget.panelZoom,
                      theme: t,
                      onMoveStart: () => widget.onStart(_move),
                      onMoveUpdate: widget.onUpdate,
                      onMoveEnd: widget.onEnd,
                      onZoom: widget.onZoom,
                      onHide: widget.onHide,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The small dark bar at a panel's top edge: drag to move, A− / A+, hide.
final class _Handle extends StatelessWidget {
  const _Handle({
    required this.label,
    required this.zoom,
    required this.theme,
    required this.onMoveStart,
    required this.onMoveUpdate,
    required this.onMoveEnd,
    required this.onZoom,
    required this.onHide,
  });

  final String label;
  final double zoom;
  final LensThemeData theme;
  final VoidCallback onMoveStart;
  final ValueChanged<Offset> onMoveUpdate;
  final VoidCallback onMoveEnd;
  final ValueChanged<double>? onZoom;
  final VoidCallback? onHide;

  static const _bg = Color(0xF20B1220);
  static const _fg = Color(0xFFFFFFFF);
  static const _dim = Color(0xFF98A2B3);

  Widget _button(String text, VoidCallback? onTap, {String? tip}) {
    final t = theme;
    final button = GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(8), vertical: t.px(3)),
          decoration: BoxDecoration(color: const Color(0xFF1D2939), borderRadius: BorderRadius.circular(t.px(6))),
          child: Text(
            text,
            style: t.sans(14, weight: FontWeight.w700, color: onTap == null ? _dim : _fg),
          ),
        ),
      ),
    );
    return tip == null ? button : Tooltip(message: tip, waitDuration: const Duration(milliseconds: 500), child: button);
  }

  @override
  Widget build(BuildContext context) {
    final t = theme;
    void step(double d) => onZoom?.call((((zoom + d) * 10).round() / 10).clamp(PanelArranger.minZoom, PanelArranger.maxZoom));
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.px(6), vertical: t.px(4)),
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(t.px(10))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onPanStart: (_) => onMoveStart(),
            onPanUpdate: (d) => onMoveUpdate(d.delta),
            onPanEnd: (_) => onMoveEnd(),
            onPanCancel: onMoveEnd,
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: t.px(6), vertical: t.px(2)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Grip: two columns of dots.
                    for (var i = 0; i < 2; i++)
                      Padding(
                        padding: EdgeInsets.only(right: t.px(3)),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var j = 0; j < 3; j++)
                              Container(
                                width: t.px(4),
                                height: t.px(4),
                                margin: EdgeInsets.symmetric(vertical: t.px(1.5)),
                                decoration: const BoxDecoration(color: _dim, shape: BoxShape.circle),
                              ),
                          ],
                        ),
                      ),
                    SizedBox(width: t.px(4)),
                    Text(
                      'Move · $label',
                      style: t.sans(14, weight: FontWeight.w600, color: _fg),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onZoom != null) ...[
            SizedBox(width: t.px(6)),
            _button('A−', zoom <= PanelArranger.minZoom + 0.001 ? null : () => step(-0.1), tip: 'Smaller text in this panel'),
            GestureDetector(
              onTap: () => onZoom!(1.0),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: SizedBox(
                  width: t.px(56),
                  child: Text(
                    '${(zoom * 100).round()} %',
                    textAlign: TextAlign.center,
                    style: t.mono(14, weight: FontWeight.w700, color: _fg),
                  ),
                ),
              ),
            ),
            _button('A+', zoom >= PanelArranger.maxZoom - 0.001 ? null : () => step(0.1), tip: 'Bigger text in this panel'),
          ],
          if (onHide != null) ...[
            SizedBox(width: t.px(6)),
            _button('Hide', onHide, tip: 'Hide this panel (Settings → Panels brings it back)'),
          ],
        ],
      ),
    );
  }
}

/// Draws one panel's content at [scale]. A fixed-height panel keeps its
/// design height (top aligned); content bigger than the box scrolls instead
/// of being squeezed.
final class _ScaledPanel extends StatefulWidget {
  const _ScaledPanel({required this.spec, required this.scale, required this.child});

  final PanelSpec<MainPanel> spec;
  final double scale;
  final Widget child;

  @override
  State<_ScaledPanel> createState() => _ScaledPanelState();
}

final class _ScaledPanelState extends State<_ScaledPanel> {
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
        final needH = widget.spec.neededHeight * s;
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
