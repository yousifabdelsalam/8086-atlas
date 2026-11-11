import 'dart:async';
import 'dart:math' as math;

import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';

/// Stage Mode: the dimmed screen with one moving "light", flights of values
/// between anchors, and the caption card. Driven beat by beat by the caller.
///
/// Targets are resolved **live** every frame while anything moves (and
/// checked every frame afterwards), so fast stepping, scrolling panels or a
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

  /// Caption position the doctor dragged to (null = automatic).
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

  Rect? _local(String id) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final global = widget.registry.resolveGlobal(id);
    if (global == null) return null;
    return global.shift(-box.localToGlobal(Offset.zero));
  }

  /// Related anchors to use when [id] is not on screen.
  static List<String> _fallbacks(String id) {
    if (id == Anchors.alu) return const [Anchors.insight, Anchors.flagsStrip];
    if (id.startsWith('flags.')) return const [Anchors.flagsStrip, Anchors.alu, Anchors.insight];
    if (id.startsWith('code.')) return const [Anchors.pairCode, Anchors.insight];
    if (id.startsWith('mem.')) return const [Anchors.pairData, Anchors.insight];
    if (id.startsWith('stack.')) return const [Anchors.pairStack, Anchors.insight];
    if (id == Anchors.screen) return const ['reg.AX.lo', Anchors.insight];
    if (id.startsWith('reg.CS') || id == Anchors.pairCode) return const [Anchors.pairCode, Anchors.insight];
    if (id.startsWith('reg.SS') || id.startsWith('reg.SP')) return const [Anchors.pairStack, Anchors.insight];
    return const [Anchors.insight];
  }

  /// Stand-in ALU drawn by the overlay when no panel shows one (the insight
  /// card is hidden), so operands fly into an ALU, not into the flags.
  Rect? _virtualAlu;
  Object? _aluKey;

  bool get _needsAlu =>
      widget.beats.any((b) => b.focus == Anchors.alu || b.flights.any((f) => f.from == Anchors.alu || f.to == Anchors.alu));

  /// Places the stand-in ALU near the values it works on, where it covers
  /// as little of them as possible. Stable for the whole instruction.
  void _placeAlu(Size size, LensThemeData t) {
    final key = (identityHashCode(widget.beats), size);
    if (_aluKey == key) return;
    // Anchors can only be measured once this overlay has been laid out.
    final self = context.findRenderObject();
    if (self is! RenderBox || !self.hasSize) return;
    _aluKey = key;
    _virtualAlu = null;
    if (!_needsAlu || _local(Anchors.alu) != null) return;
    final rects = <Rect>[
      for (final b in widget.beats)
        for (final f in b.flights) ...[if (f.from != Anchors.alu) ?_resolve(f.from), if (f.to != Anchors.alu) ?_resolve(f.to)],
    ];
    final w = t.px(210);
    final h = t.px(130);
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
    final others = <Rect>[
      for (final id in widget.registry.ids)
        if (id != Anchors.insight) ?_local(id),
    ];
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
    _virtualAlu = best;
  }

  Rect? _resolve(String id) {
    if (id == Anchors.alu && _virtualAlu != null) return _virtualAlu;
    final direct = _local(id);
    if (direct != null) return direct;
    for (final f in _fallbacks(id)) {
      final r = _local(f);
      if (r != null) return r;
    }
    return null;
  }

  Rect? _target() {
    final beat = _beat;
    return beat == null ? null : _resolve(beat.focus);
  }

  List<(Flight, Rect, Rect)> _flights() {
    final beat = _beat;
    if (beat == null || widget.motion != MotionLevel.full) return const [];
    return [
      for (final f in beat.flights)
        if (_resolve(f.from) case final a?)
          if (_resolve(f.to) case final b?)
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
      ..duration = Duration(milliseconds: !animate ? 1 : (hasFlights ? (700 / widget.speed.clamp(0.25, 4)).round() + 300 : 450))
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
        _placeAlu(box.biggest, t);
        final target = _target() ?? _lastTarget;
        final flights = _flights();
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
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
                        alu: _virtualAlu,
                        aluActive:
                            beat != null &&
                            (beat.focus == Anchors.alu || beat.flights.any((f) => f.from == Anchors.alu || f.to == Anchors.alu)),
                        aluOp: widget.instruction.split(' ').first,
                      ),
                    );
                  },
                ),
              ),
            ),
            if (beat != null && widget.cardVisible)
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _CaptionLayout(
                    avoid: [
                      if (target != null) target.inflate(t.px(48)),
                      for (final (_, a, b) in flights) ...[a.inflate(t.px(12)), b.inflate(t.px(12))],
                      ?_virtualAlu?.inflate(t.px(12)),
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
/// doctor dragged to wins (clamped to the screen).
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

/// Paints the dim layer with its elliptical hole, then the flights.
final class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.hole,
    required this.flights,
    required this.progress,
    required this.scale,
    required this.lite,
    this.alu,
    this.aluActive = false,
    this.aluOp = '',
  });

  final Rect? hole;

  /// Stand-in ALU (null when a panel shows the real one).
  final Rect? alu;
  final bool aluActive;
  final String aluOp;
  final List<(Flight, Rect, Rect)> flights;
  final double progress;
  final double scale;
  final bool lite;

  static const _green = Color(0xFF6CE9A6);
  static const _cyan = Color(0xFF22CCEE);

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, Paint()..color = LensPalette.stageDim);
    } else {
      final oval = Path()..addOval(h.inflate(40 * scale));
      canvas.drawPath(Path.combine(PathOperation.difference, full, oval), Paint()..color = LensPalette.stageDim);
      canvas.drawPath(
        oval,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * scale
          ..color = const Color(0x8CFFFFFF),
      );
    }
    final a = alu;
    if (a != null) _paintAlu(canvas, a);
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
  void _paintAlu(Canvas canvas, Rect r) {
    const amber = Color(0xFFFDB022);
    final notch = r.width * 0.16;
    final inset = r.width * 0.18;
    final shape = Path()
      ..moveTo(r.left, r.top)
      ..lineTo(r.center.dx - notch, r.top)
      ..lineTo(r.center.dx, r.top + r.height * 0.22)
      ..lineTo(r.center.dx + notch, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right - inset, r.bottom)
      ..lineTo(r.left + inset, r.bottom)
      ..close();
    final pulse = aluActive && progress < 1 ? 0.5 + 0.5 * math.sin(progress * math.pi * 4).abs() : 1.0;
    if (aluActive && !lite) {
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
          ..color = aluActive ? amber : const Color(0xFF667085),
      );
    TextPainter label(String text, double size, Color color) => TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: LensFonts.mono,
          package: LensFonts.package,
          fontSize: size * scale,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final title = label('ALU', 30, aluActive ? amber : const Color(0xFFD0D5DD));
    final op = label(aluOp, 20, const Color(0xFF84ADFF));
    final y = r.top + r.height * 0.30;
    title.paint(canvas, Offset(r.center.dx - title.width / 2, y));
    op.paint(canvas, Offset(r.center.dx - op.width / 2, y + title.height));
  }

  void _paintFlight(Canvas canvas, Flight flight, Rect from, Rect to, {bool labelBelow = false}) {
    final color = flight.kind == FlightKind.address ? _cyan : _green;
    final a = from.center;
    final b = to.center;
    final lift = math.max(60.0, (b - a).distance * 0.35) * scale;
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx, a.dy - lift, b.dx, b.dy + (b.dy > a.dy ? -lift : lift), b.dx, b.dy);
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) return;

    // Phase 1 (first 30%): the dashed path draws itself. Phase 2: the chip
    // travels along it.
    final drawn = (progress / 0.3).clamp(0.0, 1.0);
    final dash = 10 * scale;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * scale
      ..color = color.withValues(alpha: 0.9)
      ..strokeCap = StrokeCap.round;
    for (var d = 0.0; d < metric.length * drawn; d += dash * 2) {
      canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length * drawn)), paint);
    }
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
    final text = TextPainter(
      text: TextSpan(
        text: flight.value,
        style: TextStyle(
          fontFamily: LensFonts.mono,
          package: LensFonts.package,
          fontSize: (flight.value.length > 2 ? 24 : 30) * scale,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF054F31),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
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
      final lp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: LensFonts.mono,
            package: LensFonts.package,
            fontSize: 18 * scale,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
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
      old.flights.length != flights.length ||
      old.lite != lite ||
      old.alu != alu ||
      old.aluActive != aluActive ||
      old.aluOp != aluOp;
}
