import 'dart:math' as math;
import 'dart:ui';

/// Size of a panel in the 1920×1080 design (scale 1). [flexible] panels
/// (lists, explanations) can take any extra height; fixed ones (registers,
/// flags) only need their design height.
final class PanelSpec<T> {
  const PanelSpec(this.id, {required this.width, required this.height, this.flexible = true});

  final T id;
  final double width;
  final double height;
  final bool flexible;
}

/// Column and row sizes the doctor dragged, as fractions of the free space.
final class LayoutOverride {
  const LayoutOverride({required this.columns, required this.rows});

  factory LayoutOverride.fromJson(Map<String, Object?> json) {
    List<double> numbers(Object? v) => v is List
        ? [
            for (final x in v)
              if (x is num) x.toDouble(),
          ]
        : const [];
    final rows = json['rows'];
    return LayoutOverride(columns: numbers(json['columns']), rows: rows is List ? [for (final r in rows) numbers(r)] : const []);
  }

  final List<double> columns;
  final List<List<double>> rows;

  Map<String, Object?> toJson() => {'columns': columns, 'rows': rows};

  @override
  bool operator ==(Object other) =>
      other is LayoutOverride &&
      _same(other.columns, columns) &&
      other.rows.length == rows.length &&
      [for (var i = 0; i < rows.length; i++) _same(other.rows[i], rows[i])].every((x) => x);

  @override
  int get hashCode => Object.hash(Object.hashAll(columns), Object.hashAll(rows.map(Object.hashAll)));

  static bool _same(List<double> a, List<double> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  bool fits(List<List<Object?>> arrangement) =>
      columns.length == arrangement.length &&
      rows.length == arrangement.length &&
      [for (var i = 0; i < rows.length; i++) rows[i].length == arrangement[i].length].every((x) => x);
}

/// Where every visible panel goes and at which scale its content is drawn.
final class PanelLayout<T> {
  const PanelLayout({
    required this.columns,
    required this.columnWidths,
    required this.rowHeights,
    required this.rects,
    required this.scales,
    required this.gap,
  });

  /// Panels per column, top to bottom.
  final List<List<T>> columns;
  final List<double> columnWidths;
  final List<List<double>> rowHeights;
  final Map<T, Rect> rects;

  /// Theme scale for each panel's content: as big as its box allows.
  final Map<T, double> scales;
  final double gap;

  /// Identifies the arrangement (the key for the doctor's divider sizes).
  String get signature => [for (final c in columns) c.map(_name).join('+')].join('|');

  static String _name(Object? id) => id is Enum ? id.name : '$id';

  LayoutOverride toOverride(Size size) {
    final free = size.width - gap * (columns.length - 1);
    return LayoutOverride(
      columns: [for (final w in columnWidths) w / free],
      rows: [
        for (var i = 0; i < columns.length; i++) [for (final h in rowHeights[i]) h / (size.height - gap * (columns[i].length - 1))],
      ],
    );
  }
}

/// Arranges the visible panels into columns so that their text can be as
/// large as possible.
///
/// Every arrangement that keeps the pinned panel (source code) on the left is
/// scored: each column is scaled as far as its height allows and the widths
/// are shared out so the **smallest** text on screen is as big as it can be.
/// The familiar default layout wins unless another one is clearly better, so
/// the screen does not jump around for small gains.
abstract final class PanelLayoutSolver {
  static const maxPerColumn = 3;
  static const maxColumns = 4;

  /// How much better (5 %) an arrangement must be to replace the default.
  static const preferDefault = 1.05;

  static PanelLayout<T> solve<T>({
    required List<PanelSpec<T>> panels,
    required List<List<T>> defaultColumns,
    required Size size,
    required double gap,
    Size? arrangeSize,
    T? pinnedFirst,
    LayoutOverride? Function(String signature)? overrideFor,
  }) {
    final specs = {for (final p in panels) p.id: p};
    final visible = defaultColumns.where((c) => c.isNotEmpty).toList();
    if (visible.isEmpty || size.isEmpty) {
      return PanelLayout(columns: const [], columnWidths: const [], rowHeights: const [], rects: const {}, scales: const {}, gap: gap);
    }
    // The arrangement is chosen for a stable reference size (the window), so
    // a taller top bar or a status line resizes panels but never reshuffles
    // them.
    final ref = arrangeSize ?? size;
    final order = [for (final c in visible) ...c];
    var best = visible;
    final base = _score(visible, specs, ref, gap, order);
    var bestScore = base * preferDefault;
    for (final candidate in _arrangements(order, pinnedFirst)) {
      final score = _score(candidate, specs, ref, gap, order);
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    final sig = [for (final c in best) c.map(PanelLayout._name).join('+')].join('|');
    final manual = overrideFor?.call(sig);
    return _build(best, specs, size, gap, manual != null && manual.fits(best) ? manual : null);
  }

  // ------------------------------------------------------------ candidates

  static Iterable<List<List<T>>> _arrangements<T>(List<T> order, T? pinned) sync* {
    final T? first = pinned != null && order.contains(pinned) ? pinned : null;
    final rest = [
      for (final x in order)
        if (x != first) x,
    ];
    for (final perm in _permutations(rest)) {
      final seq = <T>[if (first != null) first as T, ...perm];
      final n = seq.length;
      for (var cuts = 0; cuts < 1 << (n - 1); cuts++) {
        final columns = <List<T>>[
          [seq.first],
        ];
        for (var i = 1; i < n; i++) {
          if (cuts & (1 << (i - 1)) != 0) {
            columns.add([seq[i]]);
          } else {
            columns.last.add(seq[i]);
          }
        }
        if (columns.length > maxColumns || columns.any((c) => c.length > maxPerColumn)) continue;
        yield columns;
      }
    }
  }

  static Iterable<List<T>> _permutations<T>(List<T> items) sync* {
    if (items.length <= 1) {
      yield items;
      return;
    }
    for (var i = 0; i < items.length; i++) {
      final rest = [...items]..removeAt(i);
      for (final p in _permutations(rest)) {
        yield [items[i], ...p];
      }
    }
  }

  // --------------------------------------------------------------- scoring

  /// Per-column scale: as big as the height allows, then widths shared out.
  static ({List<double> scales, List<double> widths}) _columnScales<T>(
    List<List<T>> columns,
    Map<T, PanelSpec<T>> specs,
    Size size,
    double gap,
  ) {
    final k = columns.length;
    final free = size.width - gap * (k - 1);
    final dw = [for (final c in columns) c.map((id) => specs[id]!.width).reduce(math.max)];
    final caps = [
      for (final c in columns) math.max(0.0, size.height - gap * (c.length - 1)) / c.map((id) => specs[id]!.height).reduce((a, b) => a + b),
    ];
    double widthAt(double s) {
      var w = 0.0;
      for (var i = 0; i < k; i++) {
        w += dw[i] * math.min(s, caps[i]);
      }
      return w;
    }

    final maxCap = caps.reduce(math.max);
    double s;
    if (widthAt(maxCap) <= free) {
      s = maxCap;
    } else {
      var lo = 0.0;
      var hi = maxCap;
      for (var i = 0; i < 40; i++) {
        final mid = (lo + hi) / 2;
        if (widthAt(mid) > free) {
          hi = mid;
        } else {
          lo = mid;
        }
      }
      s = lo;
    }
    final scales = [for (final c in caps) math.min(s, c)];
    final used = [for (var i = 0; i < k; i++) dw[i] * scales[i]];
    final total = used.fold(0.0, (a, b) => a + b);
    final spare = math.max(0.0, free - total);
    final widths = [for (final u in used) total == 0 ? free / k : u + spare * u / total];
    return (scales: scales, widths: widths);
  }

  static double _score<T>(List<List<T>> columns, Map<T, PanelSpec<T>> specs, Size size, double gap, List<T> order) {
    final (:scales, widths: _) = _columnScales(columns, specs, size, gap);
    var min = double.infinity;
    var sum = 0.0;
    var n = 0;
    for (var i = 0; i < columns.length; i++) {
      for (final _ in columns[i]) {
        min = math.min(min, scales[i]);
        sum += scales[i];
        n++;
      }
    }
    // Keep the reading order familiar: a small cost per swapped pair.
    final flat = [for (final c in columns) ...c];
    var inversions = 0;
    for (var i = 0; i < flat.length; i++) {
      for (var j = i + 1; j < flat.length; j++) {
        if (order.indexOf(flat[i]) > order.indexOf(flat[j])) inversions++;
      }
    }
    return min + 0.15 * (sum / n) - 0.004 * inversions;
  }

  // ---------------------------------------------------------------- layout

  static PanelLayout<T> _build<T>(List<List<T>> columns, Map<T, PanelSpec<T>> specs, Size size, double gap, LayoutOverride? manual) {
    final k = columns.length;
    final free = size.width - gap * (k - 1);
    final widths = manual == null ? _columnScales(columns, specs, size, gap).widths : [for (final f in manual.columns) f * free];
    final rowHeights = <List<double>>[];
    final rects = <T, Rect>{};
    final scales = <T, double>{};
    var x = 0.0;
    for (var i = 0; i < k; i++) {
      final col = columns[i];
      final hFree = math.max(0.0, size.height - gap * (col.length - 1));
      final heights = manual == null ? _rows(col, specs, widths[i], hFree) : [for (final f in manual.rows[i]) f * hFree];
      rowHeights.add(heights);
      var y = 0.0;
      for (var j = 0; j < col.length; j++) {
        final spec = specs[col[j]]!;
        final rect = Rect.fromLTWH(x, y, widths[i], heights[j]);
        rects[col[j]] = rect;
        scales[col[j]] = math.max(0.05, math.min(rect.width / spec.width, rect.height / spec.height));
        y += heights[j] + gap;
      }
      x += widths[i] + gap;
    }
    return PanelLayout(columns: columns, columnWidths: widths, rowHeights: rowHeights, rects: rects, scales: scales, gap: gap);
  }

  /// Fixed panels get exactly what they need; flexible ones share the rest.
  static List<double> _rows<T>(List<T> col, Map<T, PanelSpec<T>> specs, double width, double hFree) {
    final dh = col.map((id) => specs[id]!.height).reduce((a, b) => a + b);
    final dw = col.map((id) => specs[id]!.width).reduce(math.max);
    final s = math.min(width / dw, hFree / dh);
    final heights = [for (final id in col) specs[id]!.height * s];
    final spare = hFree - heights.fold(0.0, (a, b) => a + b);
    if (spare <= 0) return heights;
    final takers = [
      for (var j = 0; j < col.length; j++)
        if (specs[col[j]]!.flexible) j,
    ];
    final share = takers.isEmpty ? List.generate(col.length, (j) => j) : takers;
    final weight = share.fold(0.0, (a, j) => a + heights[j]);
    for (final j in share) {
      heights[j] += weight == 0 ? spare / share.length : spare * heights[j] / weight;
    }
    return heights;
  }
}
