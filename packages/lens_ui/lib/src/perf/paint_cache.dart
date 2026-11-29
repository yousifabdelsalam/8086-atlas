import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart';

/// Laid-out text for painters that draw the same labels every frame (flying
/// values, the ALU, the SP marker). Laying text out is one of the most
/// expensive things a frame can do on a weak PC, and these labels do not
/// change while they move, so each is laid out once and reused.
abstract final class TextCache {
  static const _capacity = 256;
  static final LinkedHashMap<(String, TextStyle), TextPainter> _cache = LinkedHashMap();

  /// A laid-out painter for [text] in [style] (do not dispose it).
  static TextPainter of(String text, TextStyle style) {
    final key = (text, style);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit; // most recently used last
      return hit;
    }
    final painter = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr)..layout();
    _cache[key] = painter;
    if (_cache.length > _capacity) _cache.remove(_cache.keys.first)?.dispose();
    return painter;
  }
}

/// A curve cut into dashes once, so a frame only draws ready-made paths.
final class DashedCurve {
  DashedCurve._(this.metric, this._dashes, this._all);

  /// Dashes of [dash] length with gaps of [gap] along [path].
  factory DashedCurve(Path path, {required double dash, required double gap}) {
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) return DashedCurve._(null, const [], Path());
    final dashes = <Path>[];
    final all = Path();
    for (var d = 0.0; d < metric.length; d += dash + gap) {
      final piece = metric.extractPath(d, math.min(d + dash, metric.length));
      dashes.add(piece);
      all.addPath(piece, Offset.zero);
    }
    return DashedCurve._(metric, dashes, all);
  }

  final PathMetric? metric;
  final List<Path> _dashes;
  final Path _all;

  double get length => metric?.length ?? 0;

  /// Draws the first [fraction] of the dashes (1 = all, in one call).
  void draw(Canvas canvas, Paint paint, {double fraction = 1}) {
    if (_dashes.isEmpty) return;
    if (fraction >= 1) {
      canvas.drawPath(_all, paint);
      return;
    }
    final count = (_dashes.length * fraction).ceil();
    for (var i = 0; i < count; i++) {
      canvas.drawPath(_dashes[i], paint);
    }
  }
}

/// A small least-recently-used map for geometry that painters rebuild with
/// the same inputs frame after frame.
final class PaintMemo<K, V> {
  PaintMemo(this.capacity);
  final int capacity;
  final LinkedHashMap<K, V> _map = LinkedHashMap();

  V get(K key, V Function() create) {
    final hit = _map.remove(key);
    if (hit != null) {
      _map[key] = hit;
      return hit;
    }
    final value = create();
    _map[key] = value;
    if (_map.length > capacity) _map.remove(_map.keys.first);
    return value;
  }
}
