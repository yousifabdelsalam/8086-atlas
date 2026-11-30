import 'dart:async';
import 'dart:math' as math;

import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../perf/paint_cache.dart';
import '../theme/lens_theme.dart';

/// Keep the usual oval padding, growing both axes only when a target's
/// corners would otherwise fall outside it.
Rect _spotlightOval(Rect target, double padding) {
  final padded = target.inflate(padding);
  final covered = target.inflate(padding * 0.05);
  final x = covered.width / padded.width;
  final y = covered.height / padded.height;
  final fit = math.max(1.0, math.sqrt(x * x + y * y));
  return Rect.fromCenter(center: target.center, width: padded.width * fit, height: padded.height * fit);
}

/// Stage Mode: the dimmed screen with one moving "light", flights of values
/// between anchors, and the caption card. Driven beat by beat by the caller.
///
/// Targets are resolved **live** every frame while anything moves (and
/// checked periodically afterwards), so fast stepping, scrolling panels or a
/// resized window can never leave the light or a flight behind. A missing
/// anchor (hidden panel, memory scrolled away) falls back to a related one,
/// so a flight is never silently dropped.
///
/// Only transforms, opacity and plain painting are used (no blur, no
/// shaders), so it stays smooth on weak integrated GPUs.
final class StageOverlay extends StatefulWidget {
  const StageOverlay({
    super.key,
    required this.registry,
    required this.beats,
    required this.beatIndex,
    required this.instruction,
    this.motion = MotionLevel.full,
    this.speed = 1.0,
    this.replayToken = 0,
    this.cardVisible = true,
    this.cardScale = 1.0,
    this.onCardScale,
    this.onHideCard,
    this.onLanded,
  });

  final AnchorRegistry registry;

  /// The beats being played (already filtered for Quick mode).
  final List<Beat> beats;
  final int beatIndex;
  final String instruction;
  final MotionLevel motion;

  /// 1.0 = 700 ms per flight.
  final double speed;

  /// Change to replay the current beat.
  final int replayToken;

  /// The caption card can be hidden (H) and resized (corner handle).
  final bool cardVisible;
  final double cardScale;
  final ValueChanged<double>? onCardScale;
  final VoidCallback? onHideCard;

  /// Called when the current beat's movement has finished (its values have
  /// landed), with the beat index.
  final ValueChanged<int>? onLanded;

  static const minCardScale = 0.6;
  static const maxCardScale = 1.8;

  @override
  State<StageOverlay> createState() => _StageOverlayState();
}

final class _StageOverlayState extends State<StageOverlay> with TickerProviderStateMixin {
  late final AnimationController _hole = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final AnimationController _flight = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _track();
        widget.onLanded?.call(widget.beatIndex);
      }
    });

  /// Cheap idle check (no frames scheduled unless something moved).
  Timer? _tracker;

  /// Hole rectangle when the current beat started (the light flies from here).
  Rect? _from;

  /// Hole drawn on the last frame.
  Rect? _shown;

  /// Last resolved target, for change detection while idle.
  Rect? _lastTarget;

  /// Caption position the instructor dragged to (null = automatic).
  Offset? _manual;
  final _Placement _placed = _Placement();

  Beat? get _beat => widget.beatIndex >= 0 && widget.beatIndex < widget.beats.length ? widget.beats[widget.beatIndex] : null;

  @override
  void initState() {
    super.initState();
    _tracker = Timer.periodic(const Duration(milliseconds: 250), (_) => _track());
    WidgetsBinding.instance.addPostFrameCallback((_) => _startBeat());
  }

  @override
  void didUpdateWidget(StageOverlay old) {
    super.didUpdateWidget(old);
    if (old.beatIndex != widget.beatIndex ||
        old.replayToken != widget.replayToken ||
        !identical(old.beats, widget.beats) ||
        old.motion != widget.motion) {
      _startBeat();
    }
  }

  // ----------------------------------------------------------- resolution

  Rect? _local(String id, {bool visibleOnly = false}) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final global = widget.registry.resolveGlobal(id, visibleOnly: visibleOnly);
    if (global == null) return null;
    return global.shift(-box.localToGlobal(Offset.zero));
  }

  /// Related anchors to use when [id] is not on screen.
  static List<String> _fallbacks(String id) {
    if (id == Anchors.alu) return const [Anchors.flagsStrip];
    if (id.startsWith('flags.')) return const [Anchors.flagsStrip, Anchors.alu];
    if (id.startsWith('code.')) return const [Anchors.pairCode];
    if (id.startsWith('mem.')) return const [Anchors.pairData];
    if (id.startsWith('stack.')) return const [Anchors.pairStack];
    if (id == Anchors.screen) return const ['reg.AX.lo'];
    if (id.startsWith('reg.CS') || id == Anchors.pairCode) return const [Anchors.pairCode];
    if (id.startsWith('reg.SS') || id.startsWith('reg.SP')) return const [Anchors.pairStack];
    return const [];
  }

  Rect? _virtualUnit;
  String? _virtualAnchor;
  Object? _unitKey;

  /// Places the stand-in ALU or I/O port near the values it works on, where it covers
  /// as little of them as possible. Stable for the whole instruction.
  void _placeUnit(Size size, LensThemeData t) {
    final key = (identityHashCode(widget.beats), size);
    if (_unitKey == key) return;
    // Anchors can only be measured once this overlay has been laid out.
    final self = context.findRenderObject();
    if (self is! RenderBox || !self.hasSize) return;
    _unitKey = key;
    _virtualUnit = null;
    _virtualAnchor = null;
    final anchor = widget.beats
        .expand(
          (b) => [
            b.focus,
            for (final f in b.flights) ...[f.from, f.to],
          ],
        )
        .where((id) => id == Anchors.alu || id.startsWith('port.'))
        .firstOrNull;
    if (anchor == null || _local(anchor) != null) return;
    _virtualAnchor = anchor;
    final isAlu = anchor == Anchors.alu;
    final rects = <Rect>[
      for (final b in widget.beats)
        for (final f in b.flights) ...[if (f.from != anchor) ?_resolve(f.from), if (f.to != anchor) ?_resolve(f.to)],
    ];
    final w = t.px(isAlu ? 210 : 145);
    final h = t.px(isAlu ? 130 : 72);
    final margin = t.px(24);
    var center = Offset(size.width / 2, size.height / 2);
    if (rects.isNotEmpty) {
      var sum = Offset.zero;
      for (final r in rects) {
        sum += r.center;
      }
      center = sum / rects.length.toDouble();
    }
    Rect at(Offset c) {
      final r = Rect.fromCenter(center: c, width: w, height: h);
      final dx = r.left < margin ? margin - r.left : (r.right > size.width - margin ? size.width - margin - r.right : 0.0);
      final dy = r.top < margin ? margin - r.top : (r.bottom > size.height - margin ? size.height - margin - r.bottom : 0.0);
      return r.shift(Offset(dx, dy));
    }

    // Everything showing a value (register tiles, memory cells, code lines,
    // flags) should stay visible; the instruction's own values most of all.
    final others = <Rect>[for (final id in widget.registry.ids) ?_local(id)];
    double cover(Rect r, List<Rect> list) {
      var area = 0.0;
      for (final o in list) {
        final i = r.intersect(o.inflate(t.px(12)));
        if (i.width > 0 && i.height > 0) area += i.width * i.height;
      }
      return area;
    }

    final area = w * h;
    final diagonal = size.longestSide;
    double cost(Rect r) => cover(r, others) / area + 3 * cover(r, rects) / area + 1.5 * (r.center - center).distance / diagonal;

    var best = at(center);
    var bestCost = cost(best);
    const columns = 14;
    const rows = 9;
    for (var i = 0; i <= columns; i++) {
      for (var j = 0; j <= rows; j++) {
        final r = at(Offset(size.width * i / columns, size.height * j / rows));
        final c = cost(r);
        if (c < bestCost) {
          best = r;
          bestCost = c;
        }
      }
    }
    _virtualUnit = best;
  }

  Rect? _resolve(String id, {bool visibleOnly = false}) {
    if (id == _virtualAnchor && _virtualUnit != null) return _virtualUnit;
    final direct = _local(id, visibleOnly: visibleOnly);
    if (direct != null) return direct;
    for (final f in _fallbacks(id)) {
      final r = _local(f);
      if (r != null) return r;
    }
    return null;
  }

  Rect? _target() {
    final beat = _beat;
    return beat == null ? null : _visibleTarget(beat.focus);
  }

  Rect? _visibleTarget(String id) => _resolve(id, visibleOnly: id.startsWith('code.'));

  List<(Flight, Rect, Rect)> _flights() {
    final beat = _beat;
    if (beat == null || widget.motion != MotionLevel.full) return const [];
    return [
      for (final f in beat.flights)
        if (_resolve(f.from) case final a?)
          if (_visibleTarget(f.to) case final b?)
            if (a != b) (f, a, b),
    ];
  }

  Rect? _currentHole() {
    final to = _target() ?? _lastTarget;
    final from = _from ?? to;
    if (to == null || from == null) return to ?? from;
    return Rect.lerp(from, to, Curves.easeInOutCubic.transform(_hole.value));
  }

  // ------------------------------------------------------------- animation

  void _startBeat() {
    if (!mounted) return;
    _from = _shown;
    _lastTarget = null;
    final hasFlights = widget.motion == MotionLevel.full && (_beat?.flights.isNotEmpty ?? false);
    final animate = widget.motion != MotionLevel.off;
    _hole
      ..duration = Duration(milliseconds: animate ? 450 : 1)
      ..forward(from: 0);
    _flight
      ..duration = Duration(milliseconds: !animate ? 1 : (hasFlights ? (700 / widget.speed.clamp(0.1, 4)).round() + 300 : 450))
      ..forward(from: 0);
    setState(() {});
  }

  /// While nothing animates, follow the target if the layout moves it
  /// (scrolling, resizing, a panel switching).
  void _track() {
    if (!mounted || _hole.isAnimating || _flight.isAnimating) return;
    final t = _target();
    if (t != _lastTarget) setState(() => _lastTarget = t);
  }

  @override
  void dispose() {
    _tracker?.cancel();
    _hole.dispose();
    _flight.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final beat = _beat;
    return LayoutBuilder(
      builder: (context, box) {
        _placeUnit(box.biggest, t);
        final unitAnchor = _virtualAnchor;
        final isAlu = unitAnchor == Anchors.alu;
        final target = _target() ?? _lastTarget;
        final flights = _flights();
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                // Own layer: repainting the light and the flights every frame
                // must not repaint the panels underneath.
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_hole, _flight]),
                    builder: (context, _) {
                      final hole = _currentHole();
                      _shown = hole;
                      return CustomPaint(
                        painter: _StagePainter(
                          hole: hole,
                          flights: _flights(),
                          progress: _flight.value,
                          scale: t.scale,
                          lite: t.liteMode,
                          unit: _virtualUnit,
                          unitActive:
                              beat != null &&
                              (beat.focus == unitAnchor || beat.flights.any((f) => f.from == unitAnchor || f.to == unitAnchor)),
                          isAlu: isAlu,
                          unitLabel: isAlu
                              ? widget.instruction.split(' ').first
                              : (unitAnchor == null ? '' : Fmt.w(int.parse(unitAnchor.substring('port.'.length)))),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            if (beat != null && widget.cardVisible)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _CaptionLayout(
                    avoid: [
                      if (target != null) _spotlightOval(target, t.px(40)).inflate(t.px(8)),
                      for (final (_, a, b) in flights) ...[a.inflate(t.px(12)), b.inflate(t.px(12))],
                      ?_virtualUnit?.inflate(t.px(12)),
                    ],
                    manual: _manual,
                    margin: t.px(24),
                    width: t.px(560) * widget.cardScale,
                    preferRight: target != null && target.center.dx < box.maxWidth / 2,
                    holder: _placed,
                  ),
                  child: GestureDetector(
                    onPanStart: (_) => _manual ??= _placed.offset,
                    onPanUpdate: (d) => setState(() => _manual = (_manual ?? _placed.offset) + d.delta),
                    onDoubleTap: () => setState(() => _manual = null),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.move,
                      child: LensTheme(
                        data: t.copyWith(scale: t.scale * widget.cardScale),
                        child: _CaptionCard(
                          beat: beat,
                          index: widget.beatIndex,
                          count: widget.beats.length,
                          instruction: widget.instruction,
                          pinned: _manual != null,
                          onHide: widget.onHideCard,
                          onResize: widget.onCardScale == null
                              ? null
                              : (dx) => widget.onCardScale!(
                                  (widget.cardScale + dx / (t.px(560))).clamp(StageOverlay.minCardScale, StageOverlay.maxCardScale),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Where the caption card ended up (read when a drag starts).
final class _Placement {
  Offset offset = Offset.zero;
}

/// Places the caption card where it covers neither the lit element nor the
/// flight endpoints, trying the side opposite the light first. A position the
/// instructor dragged to wins (clamped to the screen).
final class _CaptionLayout extends SingleChildLayoutDelegate {
  _CaptionLayout({
    required this.avoid,
    required this.manual,
    required this.margin,
    required this.width,
    required this.preferRight,
    required this.holder,
  });

  final List<Rect> avoid;
  final Offset? manual;
  final double margin;
  final double width;
  final bool preferRight;
  final _Placement holder;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
    minWidth: math.min(width, constraints.maxWidth),
    maxWidth: math.min(width, constraints.maxWidth),
    maxHeight: math.max(0, constraints.maxHeight - margin * 2),
  );

  @override
  Offset getPositionForChild(Size size, Size child) {
    Offset clamp(Offset o) => Offset(
      o.dx.clamp(margin, math.max(margin, size.width - child.width - margin)),
      o.dy.clamp(margin, math.max(margin, size.height - child.height - margin)),
    );
    final pinned = manual;
    if (pinned != null) return holder.offset = clamp(pinned);

    final left = margin;
    final right = size.width - child.width - margin;
    final centerX = (size.width - child.width) / 2;
    final top = margin;
    final middle = (size.height - child.height) / 2;
    final bottom = size.height - child.height - margin;
    final sides = preferRight ? [right, left] : [left, right];
    final candidates = [
      for (final x in sides) ...[Offset(x, middle), Offset(x, top), Offset(x, bottom)],
      Offset(centerX, top),
      Offset(centerX, bottom),
    ].map(clamp).toList();

    double overlap(Offset o) {
      final card = o & child;
      var area = 0.0;
      for (final r in avoid) {
        final i = card.intersect(r);
        if (i.width > 0 && i.height > 0) area += i.width * i.height;
      }
      return area;
    }

    var best = candidates.first;
    var bestArea = double.infinity;
    for (final c in candidates) {
      final a = overlap(c);
      if (a == 0) return holder.offset = c;
      if (a < bestArea) {
        bestArea = a;
        best = c;
      }
    }
    return holder.offset = best;
  }

  @override
  bool shouldRelayout(_CaptionLayout old) =>
      old.manual != manual ||
      old.margin != margin ||
      old.width != width ||
      old.preferRight != preferRight ||
      old.avoid.length != avoid.length ||
      !List.generate(avoid.length, (i) => old.avoid[i] == avoid[i]).every((x) => x);
}

final class _CaptionCard extends StatelessWidget {
  const _CaptionCard({
    required this.beat,
    required this.index,
    required this.count,
    required this.instruction,
    this.pinned = false,
    this.onHide,
    this.onResize,
  });

  final bool pinned;
  final Beat beat;
  final int index;
  final int count;
  final String instruction;
  final VoidCallback? onHide;

  /// Horizontal drag of the corner handle, in pixels.
  final ValueChanged<double>? onResize;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final parts = instruction.split(' ');
    final card = Container(
      clipBehavior: Clip.hardEdge,
      padding: EdgeInsets.all(t.px(28)),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1220),
        borderRadius: BorderRadius.circular(t.px(16)),
        border: Border.all(color: LensPalette.stageBorder, width: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(right: t.px(36)),
            child: Text(
              'BEAT ${index + 1} OF $count · ${beat.name.toUpperCase()}',
              style: t.sans(18, weight: FontWeight.w700, color: const Color(0xFFFDB022), spacing: 1.2),
            ),
          ),
          SizedBox(height: t.px(10)),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${parts.first} ',
                  style: t.mono(30, weight: FontWeight.w700, color: const Color(0xFF84ADFF)),
                ),
                TextSpan(
                  text: parts.skip(1).join(' '),
                  style: t.mono(30, weight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
                ),
              ],
            ),
          ),
          SizedBox(height: t.px(12)),
          Text(
            beat.headline,
            style: t.sans(44, weight: FontWeight.w700, color: const Color(0xFFFFFFFF), height: 1.15),
          ),
          SizedBox(height: t.px(12)),
          Text(beat.body, style: t.sans(24, color: const Color(0xFFE9EDF3), height: 1.35)),
          SizedBox(height: t.px(14)),
          Text(
            pinned
                ? 'Pinned · double-click to place it automatically · drag the corner to resize · H hides'
                : 'Drag to move · drag the corner to resize · H hides',
            style: t.sans(15, color: const Color(0xFF98A2B3)),
          ),
        ],
      ),
    );
    return Stack(
      children: [
        card,
        if (onHide != null)
          Positioned(
            top: t.px(10),
            right: t.px(10),
            child: GestureDetector(
              onTap: onHide,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Container(
                  width: t.px(34),
                  height: t.px(34),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFF1D2939), borderRadius: BorderRadius.circular(t.px(8))),
                  child: Text(
                    '×',
                    style: t.sans(22, weight: FontWeight.w700, color: const Color(0xFFE9EDF3)),
                  ),
                ),
              ),
            ),
          ),
        if (onResize != null)
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onPanUpdate: (d) => onResize!((d.delta.dx + d.delta.dy) / 2),
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeDownRight,
                child: SizedBox(
                  width: t.px(30),
                  height: t.px(30),
                  child: CustomPaint(painter: _GripPainter(t.scale)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Three diagonal lines in the bottom-right corner (resize grip).
final class _GripPainter extends CustomPainter {
  _GripPainter(this.scale);
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF98A2B3)
      ..strokeWidth = 2 * scale
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i <= 3; i++) {
      final d = size.width * i / 4;
      canvas.drawLine(Offset(size.width - d, size.height - 4 * scale), Offset(size.width - 4 * scale, size.height - d), p);
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.scale != scale;
}

/// Paints the dim layer around the focus and landing targets, then the flights.
final class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.hole,
    required this.flights,
    required this.progress,
    required this.scale,
    required this.lite,
    this.unit,
    this.unitActive = false,
    this.isAlu = false,
    this.unitLabel = '',
  });

  final Rect? hole;

  final Rect? unit;
  final bool unitActive;
  final bool isAlu;
  final String unitLabel;
  final List<(Flight, Rect, Rect)> flights;
  final double progress;
  final double scale;
  final bool lite;

  static const _green = Color(0xFF6CE9A6);
  static const _cyan = Color(0xFF22CCEE);

  /// Flight curves already cut into dashes, by their two ends and scale.
  static final PaintMemo<(Offset, Offset, double), DashedCurve> _curves = PaintMemo(64);

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final h = hole;
    final opening = h == null ? null : _spotlightOval(h, 40 * scale);
    final ellipse = opening == null ? null : RRect.fromRectXY(opening, opening.width / 2, opening.height / 2);
    final dim = Paint()..color = LensPalette.stageDim;
    canvas.save();
    canvas.clipRect(bounds);
    if (progress >= 0.85) {
      for (final (_, _, destination) in flights) {
        if (ellipse != null &&
            ellipse.contains(destination.topLeft) &&
            ellipse.contains(destination.topRight) &&
            ellipse.contains(destination.bottomLeft) &&
            ellipse.contains(destination.bottomRight)) {
          continue;
        }
        final landing = _spotlightOval(destination, 12 * scale);
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(bounds.expandToInclude(landing))
            ..addOval(landing),
        );
      }
    }
    if (opening == null || ellipse == null) {
      canvas.drawRect(bounds, dim);
    } else {
      // Paint the oval directly without a path boolean operation per frame.
      canvas.drawDRRect(RRect.fromRectXY(bounds.expandToInclude(opening), 0, 0), ellipse, dim);
      canvas.drawOval(
        opening,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * scale
          ..color = const Color(0x8CFFFFFF),
      );
    }
    canvas.restore();
    final a = unit;
    if (a != null) _paintUnit(canvas, a);
    // Once the values have landed the chips disappear, so the destination
    // shows its new value.
    if (progress >= 1) return;
    for (var i = 0; i < flights.length; i++) {
      final (flight, from, to) = flights[i];
      _paintFlight(canvas, flight, from, to, labelBelow: i.isOdd);
    }
  }

  /// The classic ALU symbol: a wide trapezoid with a notch in its top edge
  /// (two inputs) and one output at the bottom.
  void _paintUnit(Canvas canvas, Rect r) {
    const amber = Color(0xFFFDB022);
    final notch = r.width * 0.16;
    final inset = r.width * 0.18;
    final shape = Path();
    if (isAlu) {
      shape
        ..moveTo(r.left, r.top)
        ..lineTo(r.center.dx - notch, r.top)
        ..lineTo(r.center.dx, r.top + r.height * 0.22)
        ..lineTo(r.center.dx + notch, r.top)
        ..lineTo(r.right, r.top)
        ..lineTo(r.right - inset, r.bottom)
        ..lineTo(r.left + inset, r.bottom)
        ..close();
    } else {
      shape.addRRect(RRect.fromRectXY(r, 10 * scale, 10 * scale));
    }
    final pulse = unitActive && progress < 1 ? 0.5 + 0.5 * math.sin(progress * math.pi * 4).abs() : 1.0;
    if (unitActive && !lite) {
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14 * scale
          ..strokeJoin = StrokeJoin.round
          ..color = amber.withValues(alpha: 0.18 * pulse),
      );
    }
    canvas
      ..drawPath(shape, Paint()..color = const Color(0xFF101828))
      ..drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * scale
          ..strokeJoin = StrokeJoin.round
          ..color = unitActive ? amber : const Color(0xFF667085),
      );
    TextPainter label(String text, double size, Color color) => TextCache.of(
      text,
      TextStyle(fontFamily: LensFonts.mono, package: LensFonts.package, fontSize: size * scale, fontWeight: FontWeight.w700, color: color),
    );
    final title = label(isAlu ? 'ALU' : 'I/O PORT', isAlu ? 30 : 19, unitActive ? amber : const Color(0xFFD0D5DD));
    final op = label(unitLabel, 20, const Color(0xFF84ADFF));
    final y = isAlu ? r.top + r.height * 0.30 : r.center.dy - (title.height + op.height) / 2;
    title.paint(canvas, Offset(r.center.dx - title.width / 2, y));
    op.paint(canvas, Offset(r.center.dx - op.width / 2, y + title.height));
  }

  void _paintFlight(Canvas canvas, Flight flight, Rect from, Rect to, {bool labelBelow = false}) {
    final color = flight.kind == FlightKind.address ? _cyan : _green;
    final a = from.center;
    final b = to.center;
    // The curve and its dashes are built once per flight, not per frame.
    final curve = _curves.get((a, b, scale), () {
      final lift = math.max(60.0, (b - a).distance * 0.35) * scale;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(a.dx, a.dy - lift, b.dx, b.dy + (b.dy > a.dy ? -lift : lift), b.dx, b.dy);
      return DashedCurve(path, dash: 10 * scale, gap: 10 * scale);
    });
    final metric = curve.metric;
    if (metric == null) return;

    // Phase 1 (first 30%): the dashed path draws itself. Phase 2: the chip
    // travels along it.
    final drawn = (progress / 0.3).clamp(0.0, 1.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * scale
      ..color = color.withValues(alpha: 0.9)
      ..strokeCap = StrokeCap.round;
    curve.draw(canvas, paint, fraction: drawn);
    final travel = Curves.easeInOutCubic.transform(((progress - 0.3) / 0.7).clamp(0.0, 1.0));
    final tangent = metric.getTangentForOffset(metric.length * travel);
    if (tangent == null) return;
    // Landing: a ring opens around the destination as the value arrives.
    if (travel > 0.8) {
      final k = (travel - 0.8) / 0.2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(to.inflate((6 + 22 * k) * scale), Radius.circular(14 * scale)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * scale
          ..color = color.withValues(alpha: 0.8 * (1 - k)),
      );
    }
    final text = TextCache.of(
      flight.value,
      TextStyle(
        fontFamily: LensFonts.mono,
        package: LensFonts.package,
        fontSize: (flight.value.length > 2 ? 24 : 30) * scale,
        fontWeight: FontWeight.w700,
        color: const Color(0xFF054F31),
      ),
    );
    final chip = Rect.fromCenter(center: tangent.position, width: math.max(64 * scale, text.width + 24 * scale), height: 56 * scale);
    final rrect = RRect.fromRectAndRadius(chip, Radius.circular(10 * scale));
    if (!lite) {
      // Soft glow: two wider strokes at low opacity (no blur filters).
      for (final (w, alpha) in const [(14.0, 0.10), (8.0, 0.18)]) {
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * scale
            ..color = color.withValues(alpha: alpha),
        );
      }
    }
    canvas
      ..drawRRect(rrect, Paint()..color = const Color(0xFFFFFFFF))
      ..drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * scale
          ..color = color,
      );
    text.paint(canvas, chip.center - Offset(text.width / 2, text.height / 2));
    final label = flight.label;
    if (label != null) {
      final lp = TextCache.of(
        label,
        TextStyle(
          fontFamily: LensFonts.mono,
          package: LensFonts.package,
          fontSize: 18 * scale,
          fontWeight: FontWeight.w700,
          color: const Color(0xFFFFFFFF),
        ),
      );
      // Alternate above / below so crossing chips never mix their labels.
      final y = labelBelow ? chip.bottom + 4 * scale : chip.top - lp.height - 4 * scale;
      final box = Rect.fromLTWH(chip.center.dx - lp.width / 2 - 6 * scale, y - 2 * scale, lp.width + 12 * scale, lp.height + 4 * scale);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(6 * scale)), Paint()..color = const Color(0xE60B1220));
      lp.paint(canvas, Offset(chip.center.dx - lp.width / 2, y));
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.hole != hole ||
      old.progress != progress ||
      !listEquals(old.flights, flights) ||
      old.scale != scale ||
      old.lite != lite ||
      old.unit != unit ||
      old.unitActive != unitActive ||
      old.isAlu != isAlu ||
      old.unitLabel != unitLabel;
}
