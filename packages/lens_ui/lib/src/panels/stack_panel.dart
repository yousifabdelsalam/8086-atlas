import 'dart:math' as math;

import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../perf/paint_cache.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';

/// The stack as one scrollable column, in emu8086 order: the oldest word
/// (highest address) at the top and the stack growing **down** the screen.
///
/// * Compact rows: address, word, and what the word is (who pushed it, where
///   a return address leads).
/// * A rail on the left shows how deep the stack is; the SP marker slides
///   along it when SP changes.
/// * A pushed word flashes in when it lands; a popped word stays visible,
///   struck through, because POP does not erase memory.
/// * The slot the next PUSH / CALL will fill is outlined.
/// * Free slots below SP can be scrolled; the view follows SP by itself.
final class StackPanel extends StatefulWidget {
  const StackPanel({super.key, required this.snapshot, this.large = false, this.action, this.freeSlots = 64});

  final LensSnapshot snapshot;

  /// Extra control in the title row (the projector's Stack/Screen switch).
  final Widget? action;

  /// Bigger rows (the Memory & Stack Spotlight).
  final bool large;

  /// Free slots listed below SP (scroll to reach them).
  final int freeSlots;

  /// Deeper than this, SP is not on a real stack (it wrapped or was loaded
  /// with an odd value): only a window around SP is shown.
  static const maxDepth = 512;

  @override
  State<StackPanel> createState() => _StackPanelState();
}

final class _StackPanelState extends State<StackPanel> with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  late final AnimationController _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  double _from = 0;
  double _to = 0;
  int? _lastSp;
  int? _lastTop;
  bool _lastNextPush = false;

  LensSnapshot get _s => widget.snapshot;

  /// Bytes per row: a word, or a quadword (8 bytes) in 64-bit mode.
  int get _unit => _s.is64 ? 8 : 2;

  /// The value of one row: an int word, or an exact BigInt quadword.
  Object _read(int ss, int off) {
    if (_unit == 2) return _s.memory.read16(ss, off);
    var v = BigInt.zero;
    for (var i = 7; i >= 0; i--) {
      v = (v << 8) | BigInt.from(_s.memory.read8(physicalAddress(ss, off + i)));
    }
    return v;
  }

  @override
  void dispose() {
    _scroll.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// Offset of the first row (the oldest word, or SP itself while the stack
  /// is empty or SP is somewhere odd).
  int _top(int sp) {
    final bottom = _s.program.stackBottom;
    final unit = _unit;
    if (sp <= bottom && (bottom - sp) ~/ unit <= StackPanel.maxDepth) return bottom;
    if (sp > bottom && sp - bottom <= unit) return sp;
    return math.min(0x10000 - unit, sp + 2 * unit);
  }

  double get _markerRow => _from + (_to - _from) * Curves.easeInOutCubic.transform(_slide.value);

  void _follow(int spIndex, double rowHeight, bool nextPush) {
    if (!_scroll.hasClients) return;
    final view = _scroll.position.viewportDimension;
    final top = spIndex * rowHeight;
    final bottom = (spIndex + (nextPush ? 2 : 1)) * rowHeight;
    final current = _scroll.offset;
    double? target;
    if (top < current) {
      // Show a couple of older words above SP when there is room.
      target = top - math.min(rowHeight * 2, math.max(0.0, view - rowHeight));
    } else if (bottom > current + view) {
      // Bring the next slot in, but never push the SP row itself out.
      target = math.min(top, bottom - view + rowHeight);
    }
    if (target != null) {
      _scroll.animateTo(
        target.clamp(0.0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final regs = _s.registers;
    final ss = regs.seg(SegReg.ss);
    final unit = _unit;
    final sp = _s.is64 ? regs.get32(Reg16.sp) & 0x1FFFF : regs.get16(Reg16.sp);
    final bp = _s.is64 ? regs.get32(Reg16.bp) : regs.get16(Reg16.bp);
    final top = _top(sp);
    final spIndex = (top - sp) ~/ unit;
    final int free = math.min(widget.freeSlots, sp ~/ unit);
    final count = spIndex + 1 + free;
    final next = _s.nextInstruction ?? '';
    final nextPush = next.startsWith('PUSH') || next.startsWith('CALL') || next.startsWith('INT ');
    final rowHeight = t.px(widget.large ? 46 : 36);
    final bottom = _s.program.stackBottom;
    // Without a loaded program (an assembly error) SP is 0: that is not a
    // stack of thousands of words, so the panel shows it as empty.
    final words = sp <= bottom && (bottom - sp) ~/ unit <= StackPanel.maxDepth ? (bottom - sp) ~/ unit + 1 : 0;

    if (nextPush != _lastNextPush && sp == _lastSp && top == _lastTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(spIndex, rowHeight, nextPush));
    }
    _lastNextPush = nextPush;
    if (sp != _lastSp || top != _lastTop) {
      // Slide the SP marker to its new row (jump when the list itself moved).
      final jump = _lastSp == null || top != _lastTop || t.liteMode;
      _from = jump ? spIndex.toDouble() : _markerRow;
      _to = spIndex.toDouble();
      _lastSp = sp;
      _lastTop = top;
      if (jump) {
        _slide.value = 1;
      } else {
        _slide.forward(from: 0);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(spIndex, rowHeight, nextPush));
    }

    final trace = _s.trace;
    final pushed = <int, Object>{
      for (final op in trace?.stack?.ops ?? const <StackOp>[])
        if (op.isPush)
          if (unit == 8)
            op.spAfter & 0xFFFF: op.wideValue ?? BigInt.from(op.value)
          else
            for (var i = 0; i < op.size; i += 2) (op.spAfter + i) & 0xFFFF: (op.value >>> (i * 8)) & 0xFFFF,
    };
    final popped = {
      for (final op in trace?.stack?.ops ?? const <StackOp>[])
        if (!op.isPush)
          for (var i = 0; i < op.size; i += unit) (op.spBefore + i) & 0xFFFF,
    };
    final gutter = t.px(widget.large ? 62 : 54);

    return LensPanel(
      title: 'Stack',
      trailing:
          widget.action ??
          Text(
            'grows down, toward lower addresses',
            style: t.sans(14, color: p.muted),
            overflow: TextOverflow.ellipsis,
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  _s.is64 ? 'RSP ${Fmt.qword(sp)}h (flat)' : 'SS:SP ${Fmt.segOff(ss, sp)} → ${Fmt.phys(physicalAddress(ss, sp))}',
                  style: t.mono(15, weight: FontWeight.w700, color: p.stack),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: t.px(10)),
              LensChip(
                words == 0 ? 'empty' : '$words ${unit == 8 ? 'quadword' : 'word'}${words == 1 ? '' : 's'} · ${words * unit} bytes',
                color: p.stack,
                background: p.stackTint,
              ),
            ],
          ),
          SizedBox(height: t.px(6)),
          Row(
            children: [
              SizedBox(width: gutter),
              SizedBox(
                width: t.px(widget.large ? 78 : 64),
                child: Text(
                  'ADDR',
                  style: t.sans(14, weight: FontWeight.w700, color: p.muted, spacing: 0.8),
                ),
              ),
              SizedBox(
                width: t.px(widget.large ? 104 : 84) * (unit == 8 ? 2.3 : 1),
                child: Text(
                  'VALUE',
                  style: t.sans(14, weight: FontWeight.w700, color: p.muted, spacing: 0.8),
                ),
              ),
              Expanded(
                child: Text(
                  'WHAT IT IS',
                  style: t.sans(14, weight: FontWeight.w700, color: p.muted, spacing: 0.8),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: t.px(2)),
          Expanded(
            child: Stack(
              children: [
                RawScrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  thickness: t.px(6),
                  radius: Radius.circular(t.px(3)),
                  thumbColor: p.muted.withValues(alpha: 0.45),
                  child: ListView.builder(
                    controller: _scroll,
                    itemExtent: rowHeight,
                    itemCount: count,
                    itemBuilder: (context, i) {
                      final off = top - unit * i;
                      final value = _read(ss, off);
                      final live = i <= spIndex && words > 0;
                      return _StackRow(
                        key: ValueKey(off),
                        offset: off,
                        value: value,
                        gutter: gutter,
                        large: widget.large,
                        quad: unit == 8,
                        live: live,
                        isSp: i == spIndex,
                        nextSlot: nextPush && i == spIndex + 1,
                        isBp: bp == off && bp != 0 && bp != sp,
                        fresh: live && pushed[off] == value,
                        popped: !live && popped.contains(off),
                        note: _note(off, value, live, i == spIndex + 1 && nextPush, popped.contains(off) && !live, next),
                        token: _s.stepIndex,
                      );
                    },
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_scroll, _slide]),
                        builder: (context, _) => CustomPaint(
                          painter: _RailPainter(
                            scroll: _scroll.hasClients ? _scroll.offset : 0,
                            rowHeight: rowHeight,
                            markerRow: _markerRow,
                            liveRows: words == 0 ? 0 : spIndex + 1,
                            x: gutter * 0.5,
                            color: p.stack,
                            onColor: p.panel,
                            track: p.border,
                            scale: t.scale,
                            label: _s.is64 ? 'RSP' : 'SP',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What a stack word is, in a few words.
  String _note(int off, Object value, bool live, bool nextSlot, bool popped, String next) {
    if (nextSlot) return '${next.split(' ').first} writes here next';
    if (popped) return 'popped · the value stays in memory';
    if (!live) return '';
    final n = _s.stackNotes[off];
    if (n == null) {
      final zero = value == 0 || value == BigInt.zero;
      if (_s.is64) return off == _s.program.stackBottom && zero ? 'return address 0 (INT 20h ends the program)' : '';
      return off == 0xFFFE && zero && off == _s.program.stackBottom ? 'return to DOS (PSP:0000)' : '';
    }
    return switch (n.reason) {
      StackReason.data => n.instruction,
      StackReason.returnAddress => 'return to ${value is BigInt ? Fmt.qword(value) : Fmt.seg(value as int)} · ${n.instruction}',
      StackReason.returnSegment => 'return segment · ${n.instruction}',
      StackReason.flags => 'FLAGS saved · ${n.instruction}',
      StackReason.interruptReturnAddress => 'return IP · ${n.instruction}',
      StackReason.interruptReturnSegment => 'return CS · ${n.instruction}',
    };
  }
}

/// One stack word.
final class _StackRow extends StatelessWidget {
  const _StackRow({
    super.key,
    required this.offset,
    required this.value,
    required this.gutter,
    required this.large,
    this.quad = false,
    required this.live,
    required this.isSp,
    required this.nextSlot,
    required this.isBp,
    required this.fresh,
    required this.popped,
    required this.note,
    required this.token,
  });

  final int offset;

  /// A word (int) or, in 64-bit mode, a quadword (BigInt).
  final Object value;
  final double gutter;
  final bool large;

  /// 8-byte rows (64-bit mode).
  final bool quad;

  /// Between the stack bottom and SP (in use).
  final bool live;
  final bool isSp;
  final bool nextSlot;
  final bool isBp;

  /// Written by the step that just ran.
  final bool fresh;

  /// Released by the step that just ran.
  final bool popped;
  final String note;

  /// Restarts the arrival animation (the step index).
  final int token;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    if (!fresh || t.liteMode) return _body(t, fresh ? 0.0 : 1.0);
    return TweenAnimationBuilder<double>(
      key: ValueKey((token, value)),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOut,
      builder: (context, k, _) => _body(t, k),
    );
  }

  /// [settled] runs 0 → 1 after a push lands: green flash fading to normal,
  /// the value dropping into place.
  Widget _body(LensThemeData t, double settled) {
    final p = t.palette;
    final base = isSp ? p.stackTint : (live ? Color.lerp(p.panel, p.stackTint, 0.4)! : null);
    final bg = fresh ? Color.lerp(p.changedTint, base ?? p.panel, settled) : base;
    final dim = !live;
    final valueColor = fresh
        ? Color.lerp(p.changed, isSp ? p.stack : p.ink, settled)!
        : (isSp ? p.stack : (dim ? p.muted.withValues(alpha: nextSlot ? 0.9 : 0.6) : p.ink));
    final drop = fresh ? (1 - Curves.easeOutBack.transform(settled.clamp(0.0, 1.0))) * -t.px(10) : 0.0;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.px(1.5)),
      child: LensAnchor(
        id: Anchors.stack(offset),
        child: Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(t.px(8)),
            border: isSp
                ? Border.all(color: p.stack, width: t.border * 1.4)
                : (nextSlot ? Border.all(color: p.stack.withValues(alpha: 0.55), width: t.border) : null),
          ),
          child: Row(
            children: [
              SizedBox(width: gutter),
              SizedBox(
                width: t.px(large ? 78 : 64),
                child: Text(
                  Fmt.seg(offset),
                  style: t.mono(large ? 20 : 17, color: dim ? p.muted.withValues(alpha: 0.7) : p.muted),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
              SizedBox(
                width: t.px(large ? 104 : 84) * (quad ? 2.3 : 1),
                child: Transform.translate(
                  offset: Offset(0, drop),
                  child: Text(
                    value is BigInt ? Fmt.qword(value) : Fmt.seg(value as int),
                    maxLines: 1,
                    softWrap: false,
                    style: t
                        .mono(quad ? (large ? 19 : 16) : (large ? 26 : 22), weight: FontWeight.w700, color: valueColor)
                        .copyWith(decoration: popped ? TextDecoration.lineThrough : null, decorationColor: p.muted),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  note,
                  style: t.sans(14, color: fresh ? Color.lerp(p.changed, p.muted, settled) : (nextSlot ? p.stack : p.muted)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isBp) ...[LensChip('BP', color: p.panel, background: p.address), SizedBox(width: t.px(4))],
              SizedBox(width: t.px(10)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The depth rail and the sliding SP marker, drawn over the list so the
/// marker can move between rows.
final class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.scroll,
    required this.rowHeight,
    required this.markerRow,
    required this.liveRows,
    required this.x,
    required this.color,
    required this.onColor,
    required this.track,
    required this.scale,
    required this.label,
  });

  /// Text colour on the marker.
  final Color onColor;
  final double scroll;
  final double rowHeight;

  /// Row of the SP marker (fractional while it slides).
  final double markerRow;
  final int liveRows;
  final double x;
  final Color color;
  final Color track;
  final double scale;
  final String label;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    double center(double row) => (row + 0.5) * rowHeight - scroll;
    // The track runs the whole column; the used part is thick and coloured.
    canvas.drawLine(
      Offset(x, math.max(0, center(0))),
      Offset(x, size.height),
      Paint()
        ..color = track
        ..strokeWidth = 2 * scale,
    );
    final y = center(markerRow);
    if (liveRows > 0) {
      canvas.drawLine(
        Offset(x, center(0)),
        Offset(x, y),
        Paint()
          ..color = color
          ..strokeWidth = 5 * scale
          ..strokeCap = StrokeCap.round,
      );
      for (var i = 0; i < liveRows; i++) {
        final cy = center(i.toDouble());
        if (cy < -rowHeight || cy > size.height + rowHeight || cy > y + 1) continue;
        canvas.drawCircle(Offset(x, cy), 4.5 * scale, Paint()..color = color);
      }
    }
    // SP marker: a pill with a nose pointing at the row.
    final text = TextCache.of(
      label,
      TextStyle(fontFamily: LensFonts.mono, package: LensFonts.package, fontSize: 14 * scale, fontWeight: FontWeight.w700, color: onColor),
    );
    final w = text.width + 14 * scale;
    final h = math.min(rowHeight - 8 * scale, 24 * scale);
    final pill = Rect.fromCenter(center: Offset(x - 2 * scale, y), width: w, height: h);
    final nose = Path()
      ..moveTo(pill.right - 1, y - h * 0.28)
      ..lineTo(pill.right + 7 * scale, y)
      ..lineTo(pill.right - 1, y + h * 0.28)
      ..close();
    final fill = Paint()..color = color;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(pill, Radius.circular(h / 2)), fill)
      ..drawPath(nose, fill);
    text.paint(canvas, Offset(pill.center.dx - text.width / 2, y - text.height / 2));
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.scroll != scroll ||
      old.markerRow != markerRow ||
      old.liveRows != liveRows ||
      old.rowHeight != rowHeight ||
      old.color != color ||
      old.x != x;
}
