import 'dart:math' as math;
import 'dart:ui';

import 'main_panel.dart';
import 'panel_layout.dart';

/// Decides where panels go on the projector canvas. All rectangles are
/// **fractions** of the canvas (0–1), so a layout survives any window size.
///
/// The rule the doctor asked for: showing or hiding a panel never moves or
/// resizes another one. A panel that comes back takes its old place if that
/// is still free, otherwise the largest empty area. The tidy automatic
/// layout is only applied on request (or when "auto-arrange" is on).
abstract final class PanelArranger {
  /// Design sizes (1920×1080 at scale 1) of the projector panels.
  static const specs = [
    PanelSpec(MainPanel.source, width: 640, height: 420, minHeight: 230),
    PanelSpec(MainPanel.registers, width: 680, height: 650, flexible: false),
    PanelSpec(MainPanel.flags, width: 520, height: 132, flexible: false),
    PanelSpec(MainPanel.insight, width: 520, height: 360, minHeight: 240),
    PanelSpec(MainPanel.memory, width: 680, height: 278, minHeight: 150),
    PanelSpec(MainPanel.stack, width: 520, height: 278, minHeight: 210),
  ];

  static PanelSpec<MainPanel> spec(MainPanel panel) => specs.firstWhere((s) => s.id == panel);

  /// The canvas of a 1920×1080 window, and the gap between panels.
  static const design = Size(1872, 940);
  static const gap = 16.0;

  /// Smallest panel (fractions of the canvas).
  static const minWidth = 0.1;
  static const minHeight = 0.08;

  /// Range of a panel's own text size (1.0 = fitted to its box).
  static const minZoom = 0.5;
  static const maxZoom = 3.0;

  static final Map<String, Map<MainPanel, Rect>> _arranged = {};

  /// The tidy automatic layout of [visible]: columns chosen so the smallest
  /// text is as large as possible.
  static Map<MainPanel, Rect> arrange(Set<MainPanel> visible) {
    final key = [
      for (final p in MainPanel.values)
        if (visible.contains(p)) p.name,
    ].join(',');
    return _arranged.putIfAbsent(key, () {
      List<MainPanel> shown(List<MainPanel> c) => [
        for (final p in c)
          if (visible.contains(p)) p,
      ];
      final layout = PanelLayoutSolver.solve(
        panels: specs,
        defaultColumns: [
          shown([MainPanel.source]),
          shown([MainPanel.registers, MainPanel.memory]),
          shown([MainPanel.flags, MainPanel.insight, MainPanel.stack]),
        ],
        size: design,
        gap: gap,
        pinnedFirst: MainPanel.source,
      );
      return Map.unmodifiable({
        for (final p in MainPanel.values)
          if (layout.rects[p] case final r?)
            p: Rect.fromLTWH(r.left / design.width, r.top / design.height, r.width / design.width, r.height / design.height),
      });
    });
  }

  /// Rectangles for exactly the [visible] panels, in drawing order (last on
  /// top): stored ones are kept as they are, missing ones are placed without
  /// touching the others. With nothing stored, the automatic layout.
  static Map<MainPanel, Rect> resolve(Set<MainPanel> visible, Map<MainPanel, Rect> stored) {
    if (!visible.any(stored.containsKey)) return arrange(visible);
    final out = <MainPanel, Rect>{
      for (final e in stored.entries)
        if (visible.contains(e.key)) e.key: e.value,
    };
    for (final p in MainPanel.values) {
      if (visible.contains(p) && !out.containsKey(p)) out[p] = place(p, out);
    }
    return out;
  }

  /// A place for [panel] that disturbs nothing: [previous] (where it was
  /// before it was hidden) or its usual spot if still free, otherwise the
  /// largest empty area; if the canvas is full it goes on top at its usual
  /// spot, ready to be moved.
  static Rect place(MainPanel panel, Map<MainPanel, Rect> others, {Rect? previous}) {
    final rest = [
      for (final e in others.entries)
        if (e.key != panel) e.value,
    ];
    final home = arrange({...others.keys, panel})[panel]!;
    for (final candidate in [?previous, home]) {
      if (_covered(candidate, rest) < 0.02) return candidate;
    }
    return _largestFree(rest) ?? previous ?? home;
  }

  /// Share of [r] covered by [others].
  static double _covered(Rect r, List<Rect> others) {
    var area = 0.0;
    for (final o in others) {
      final i = r.intersect(o);
      if (i.width > 0 && i.height > 0) area += i.width * i.height;
    }
    return area / (r.width * r.height);
  }

  /// The largest empty rectangle on a 48 × 32 grid (largest-rectangle-in-a-
  /// histogram, row by row), inset by half a gap where it touches a panel.
  static Rect? _largestFree(List<Rect> others) {
    const cols = 48;
    const rows = 32;
    final heights = List.filled(cols, 0);
    var best = Rect.zero;
    var bestArea = 0;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final cell = Rect.fromLTWH(c / cols, r / rows, 1 / cols, 1 / rows).deflate(0.001);
        heights[c] = others.any((o) => o.overlaps(cell)) ? 0 : heights[c] + 1;
      }
      for (var c = 0; c < cols; c++) {
        var h = heights[c];
        for (var k = c; k >= 0 && heights[k] > 0; k--) {
          h = math.min(h, heights[k]);
          final area = h * (c - k + 1);
          if (area > bestArea) {
            bestArea = area;
            best = Rect.fromLTRB(k / cols, (r + 1 - h) / rows, (c + 1) / cols, (r + 1) / rows);
          }
        }
      }
    }
    if (best.width < minWidth * 1.5 || best.height < minHeight * 1.5) return null;
    final gx = gap / design.width;
    final gy = gap / design.height;
    return Rect.fromLTRB(
      best.left <= 0.001 ? 0 : best.left + gx / 2,
      best.top <= 0.001 ? 0 : best.top + gy / 2,
      best.right >= 0.999 ? 1 : best.right - gx / 2,
      best.bottom >= 0.999 ? 1 : best.bottom - gy / 2,
    );
  }
}
