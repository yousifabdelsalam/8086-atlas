import 'dart:math' as math;

import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';

/// Stage Mode: the dimmed screen with one moving "light", flights of values
/// between anchors, and the caption card. Driven beat by beat by the caller.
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

  @override
  State<StageOverlay> createState() => _StageOverlayState();
}

final class _StageOverlayState extends State<StageOverlay> with TickerProviderStateMixin {
  late final AnimationController _hole = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final AnimationController _flight = AnimationController(vsync: this);
  Rect? _from;
  Rect? _to;
  List<(Flight, Rect, Rect)> _flights = const [];

  /// Caption position the doctor dragged to (null = automatic).
  Offset? _manual;
  final _Placement _placed = _Placement();

  Beat? get _beat =>
      widget.beatIndex >= 0 && widget.beatIndex < widget.beats.length ? widget.beats[widget.beatIndex] : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startBeat());
  }

  @override
  void didUpdateWidget(StageOverlay old) {
    super.didUpdateWidget(old);
    if (old.beatIndex != widget.beatIndex ||
        old.replayToken != widget.replayToken ||
        !identical(old.beats, widget.beats)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startBeat());
    }
  }

  Rect? _local(String id) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final global = widget.registry.resolveGlobal(id);
    if (global == null) return null;
    return global.shift(-box.localToGlobal(Offset.zero));
  }

  void _startBeat() {
    if (!mounted) return;
    final beat = _beat;
    if (beat == null) return;
    final target = _local(beat.focus);
    final current = _currentHole();
    setState(() {
      _from = current ?? target;
      _to = target ?? current;
      _flights = widget.motion == MotionLevel.full
          ? [
              for (final f in beat.flights)
                if (_local(f.from) case final a?)
                  if (_local(f.to) case final b?) (f, a, b),
            ]
          : const [];
    });
    final animate = widget.motion != MotionLevel.off;
    _hole
      ..duration = Duration(milliseconds: animate ? 450 : 1)
      ..forward(from: 0);
    _flight
      ..duration = Duration(milliseconds: (700 / widget.speed.clamp(0.25, 4)).round() + 300)
      ..forward(from: 0);
  }

  Rect? _currentHole() {
    final from = _from;
    final to = _to;
    if (from == null || to == null) return to ?? from;
    return Rect.lerp(from, to, Curves.easeInOutCubic.transform(_hole.value));
  }

  @override
  void dispose() {
    _hole.dispose();
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final beat = _beat;
    return LayoutBuilder(builder: (context, box) {
      return Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: Listenable.merge([_hole, _flight]),
              builder: (context, _) => CustomPaint(
                painter: _StagePainter(
                  hole: _currentHole(),
                  flights: _flights,
                  progress: _flight.value,
                  scale: t.scale,
                  lite: t.liteMode,
                ),
              ),
            ),
          ),
        ),
        if (beat != null)
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _CaptionLayout(
                avoid: [
                  if (_to case final hole?) hole.inflate(t.px(48)),
                  for (final (_, a, b) in _flights) ...[a.inflate(t.px(12)), b.inflate(t.px(12))],
                ],
                manual: _manual,
                margin: t.px(24),
                width: t.px(560),
                preferRight: _to != null && _to!.center.dx < box.maxWidth / 2,
                holder: _placed,
              ),
              child: GestureDetector(
                onPanStart: (_) => _manual ??= _placed.offset,
                onPanUpdate: (d) => setState(() => _manual = (_manual ?? _placed.offset) + d.delta),
                onDoubleTap: () => setState(() => _manual = null),
                child: MouseRegion(
                  cursor: SystemMouseCursors.move,
                  child: _CaptionCard(
                    beat: beat,
                    index: widget.beatIndex,
                    count: widget.beats.length,
                    instruction: widget.instruction,
                    pinned: _manual != null,
                  ),
                ),
              ),
            ),
          ),
      ]);
    });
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
  const _CaptionCard({required this.beat, required this.index, required this.count, required this.instruction, this.pinned = false});
  final bool pinned;
  final Beat beat;
  final int index;
  final int count;
  final String instruction;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final parts = instruction.split(' ');
    return Container(
      clipBehavior: Clip.hardEdge,
      padding: EdgeInsets.all(t.px(28)),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1220),
        borderRadius: BorderRadius.circular(t.px(16)),
        border: Border.all(color: LensPalette.stageBorder, width: t.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('BEAT ${index + 1} OF $count · ${beat.name.toUpperCase()}',
            style: t.sans(18, weight: FontWeight.w700, color: const Color(0xFFFDB022), spacing: 1.2)),
        SizedBox(height: t.px(10)),
        Text.rich(TextSpan(children: [
          TextSpan(text: '${parts.first} ', style: t.mono(30, weight: FontWeight.w700, color: const Color(0xFF84ADFF))),
          TextSpan(text: parts.skip(1).join(' '), style: t.mono(30, weight: FontWeight.w700, color: const Color(0xFFFFFFFF))),
        ])),
        SizedBox(height: t.px(12)),
        Text(beat.headline, style: t.sans(44, weight: FontWeight.w700, color: const Color(0xFFFFFFFF), height: 1.15)),
        SizedBox(height: t.px(12)),
        Text(beat.body, style: t.sans(24, color: const Color(0xFFE9EDF3), height: 1.35)),
        SizedBox(height: t.px(14)),
        Text(
          pinned
              ? 'Pinned here · double-click to place it automatically'
              : 'Drag this card anywhere · it moves itself off the lit part',
          style: t.sans(16, color: const Color(0xFF98A2B3)),
        ),
      ]),
    );
  }
}

/// Paints the dim layer with its elliptical hole, then the flights.
final class _StagePainter extends CustomPainter {
  _StagePainter({required this.hole, required this.flights, required this.progress, required this.scale, required this.lite});

  final Rect? hole;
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
    for (final (flight, from, to) in flights) {
      _paintFlight(canvas, flight, from, to);
    }
  }

  void _paintFlight(Canvas canvas, Flight flight, Rect from, Rect to) {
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
    final chip = Rect.fromCenter(center: tangent.position, width: 64 * scale, height: 56 * scale);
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
    final text = TextPainter(
      text: TextSpan(
        text: flight.value,
        style: TextStyle(
          fontFamily: LensFonts.mono,
          package: LensFonts.package,
          fontSize: (flight.value.length > 2 ? 22 : 30) * scale,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF054F31),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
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
      lp.paint(canvas, Offset(chip.right + 8 * scale, chip.center.dy - lp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      old.hole != hole || old.progress != progress || !identical(old.flights, flights) || old.lite != lite;
}

