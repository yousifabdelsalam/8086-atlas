import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../model/lens_snapshot.dart';
import '../perf/paint_cache.dart';
import '../theme/lens_theme.dart';
import 'chip_layout.dart';

/// Colours of Chip View. Dark by default (a "stage" for the data path); the
/// light variant is for bright rooms and washed-out projectors.
final class ChipPalette {
  const ChipPalette({
    required this.bg,
    required this.panel,
    required this.border,
    required this.slate,
    required this.text,
    required this.muted,
    required this.faint,
    required this.green,
    required this.cyan,
    required this.amber,
    required this.instruction,
    required this.activeFill,
    required this.feedFill,
    required this.addressFill,
    required this.stepNowBg,
    required this.stepNowText,
    required this.stepIdleBg,
    required this.dark,
  });

  static const darkPalette = ChipPalette(
    bg: Color(0xFF070B14),
    panel: Color(0xFF131C2E),
    border: Color(0xFF33415C),
    slate: Color(0xFF1D2939),
    text: Color(0xFFE9EDF3),
    muted: Color(0xFF98A2B3),
    faint: Color(0xFF667085),
    green: Color(0xFF6CE9A6),
    cyan: Color(0xFF22CCEE),
    amber: Color(0xFFFDB022),
    instruction: Color(0xFF84ADFF),
    activeFill: Color(0xFF0D2A1E),
    feedFill: Color(0xFF2A2008),
    addressFill: Color(0xFF0B2A33),
    stepNowBg: Color(0xFFFFFFFF),
    stepNowText: Color(0xFF0B1220),
    stepIdleBg: Color(0xFF0B1220),
    dark: true,
  );

  static const lightPalette = ChipPalette(
    bg: Color(0xFFEEF1F6),
    panel: Color(0xFFFFFFFF),
    border: Color(0xFFC4CBD6),
    slate: Color(0xFFD0D5DD),
    text: Color(0xFF101828),
    muted: Color(0xFF475467),
    faint: Color(0xFF98A2B3),
    green: Color(0xFF079455),
    cyan: Color(0xFF0086C9),
    amber: Color(0xFFDC6803),
    instruction: Color(0xFF1A56DB),
    activeFill: Color(0xFFD1FADF),
    feedFill: Color(0xFFFEF0C7),
    addressFill: Color(0xFFE0F2FE),
    stepNowBg: Color(0xFF101828),
    stepNowText: Color(0xFFFFFFFF),
    stepIdleBg: Color(0xFFF2F4F7),
    dark: false,
  );

  final Color bg;
  final Color panel;
  final Color border;
  final Color slate;
  final Color text;
  final Color muted;
  final Color faint;
  final Color green;
  final Color cyan;
  final Color amber;
  final Color instruction;
  final Color activeFill;
  final Color feedFill;
  final Color addressFill;
  final Color stepNowBg;
  final Color stepNowText;
  final Color stepIdleBg;
  final bool dark;

  Color stream(StreamKind k) => switch (k) {
    StreamKind.data => green,
    StreamKind.address => cyan,
    StreamKind.feed => amber,
  };
}

/// Chip View (key C): a simplified, labelled 8086 data path on a dark stage.
/// Values travel as chips along "energy streams" built from the step trace.
final class ChipView extends StatefulWidget {
  const ChipView({
    super.key,
    required this.snapshot,
    required this.plan,
    required this.stepIndex,
    this.replayToken = 0,
    this.speed = 1.0,
    this.light = false,
  });

  final LensSnapshot snapshot;
  final DataPathPlan? plan;

  /// Which [PathStep] is playing.
  final int stepIndex;
  final int replayToken;
  final double speed;

  /// Light colours instead of the default dark stage.
  final bool light;

  @override
  State<ChipView> createState() => _ChipViewState();
}

final class _ChipViewState extends State<ChipView> with TickerProviderStateMixin {
  ChipPalette get _c => widget.light ? ChipPalette.lightPalette : ChipPalette.darkPalette;

  /// Shifts the stream segments (transform-only animation, loops forever).
  late final AnimationController _phase = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  /// Moves the value chips along the active streams.
  late final AnimationController _travel = AnimationController(vsync: this);

  PathStep? get _step {
    final plan = widget.plan;
    if (plan == null || plan.steps.isEmpty) return null;
    return plan.steps[widget.stepIndex.clamp(0, plan.steps.length - 1)];
  }

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(ChipView old) {
    super.didUpdateWidget(old);
    if (old.stepIndex != widget.stepIndex || old.replayToken != widget.replayToken || !identical(old.plan, widget.plan)) {
      _restart();
    }
  }

  void _restart() {
    _travel
      ..duration = Duration(milliseconds: (1200 / widget.speed.clamp(0.1, 4)).round())
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _phase.dispose();
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lite = LensTheme.of(context).liteMode;
    if (lite && _phase.isAnimating) _phase.stop();
    if (!lite && !_phase.isAnimating) _phase.repeat();
    final step = _step;
    final active = <DataNode>{
      for (final f in step?.flows ?? const <PathFlow>[]) ...[f.from, f.to],
      ...?step?.highlight,
    };
    final sources = {for (final f in step?.flows ?? const <PathFlow>[]) f.from};
    final targets = {
      for (final f in step?.flows ?? const <PathFlow>[])
        if (f.kind == StreamKind.data) f.to,
    };
    final feeds = {
      for (final f in step?.flows ?? const <PathFlow>[])
        if (f.kind == StreamKind.feed) f.from,
    };
    final receivingRow = _receivingStackRow(step);

    return LensTheme(
      data: LensTheme.of(context).copyWith(scale: 1, kind: widget.light ? LensThemeKind.projectorLight : LensThemeKind.labDark),
      child: ColoredBox(
        color: _c.bg,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox.fromSize(
            size: ChipLayout.size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _phase,
                      builder: (context, _) => CustomPaint(
                        painter: _BusPainter(step: step, phase: _phase.value, lite: lite, stackRowY: receivingRow, palette: _c),
                      ),
                    ),
                  ),
                ),
                _frame(
                  ChipLayout.processor,
                  widget.snapshot.is64 ? 'x86-64 · 64-BIT MODE' : (widget.snapshot.is386 ? '80386 REAL MODE' : '8086 MICROPROCESSOR'),
                  legend: true,
                ),
                _frame(ChipLayout.memory, 'MEMORY'),
                _control(step),
                for (final n in [
                  DataNode.ax,
                  DataNode.bx,
                  DataNode.cx,
                  DataNode.dx,
                  if (widget.snapshot.is64) DataNode.upper,
                  DataNode.sp,
                  DataNode.bp,
                  DataNode.si,
                  DataNode.di,
                ])
                  _register(
                    n,
                    active: active.contains(n),
                    source: sources.contains(n),
                    target: targets.contains(n),
                    feed: feeds.contains(n),
                  ),
                // 64-bit mode uses no segments: only RIP is shown.
                for (final n
                    in widget.snapshot.is64 ? const [DataNode.ip] : const [DataNode.cs, DataNode.ds, DataNode.ss, DataNode.es, DataNode.ip])
                  _register(
                    n,
                    active: active.contains(n),
                    source: sources.contains(n),
                    target: targets.contains(n),
                    feed: feeds.contains(n),
                    small: true,
                  ),
                _caption(const Offset(60, 170), 'GENERAL REGISTERS'),
                _caption(const Offset(60, 604), widget.snapshot.is64 ? 'RIP · NO SEGMENTS IN 64-BIT MODE' : 'SEGMENT REGISTERS & IP'),
                _caption(
                  const Offset(760, 344),
                  widget.snapshot.is64
                      ? 'INTERNAL DATA BUS · 64 BIT'
                      : (widget.snapshot.is386 ? 'INTERNAL DATA BUS · 32 BIT' : 'INTERNAL DATA BUS · 16 BIT'),
                ),
                _alu(active.contains(DataNode.alu)),
                _flags(active.contains(DataNode.flags)),
                _adder(step, active.contains(DataNode.adder)),
                _codeRow(),
                _dataRow(step),
                _stack(step, receivingRow),
                _ports(active.contains(DataNode.ports)),
                _decoder(step),
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _travel,
                        builder: (context, _) => CustomPaint(
                          painter: _ChipPainter(step: step, progress: _travel.value, stackRowY: receivingRow, palette: _c),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Y of the stack row that receives or gives the value this step.
  double? _receivingStackRow(PathStep? step) {
    final f = step?.flows
        .where((x) => x.to == DataNode.stack || x.from == DataNode.stack || (x.kind == StreamKind.address && x.to == DataNode.stack))
        .firstOrNull;
    final phys = f?.physical;
    if (phys == null) return null;
    final rows = _stackOffsets();
    final ss = widget.snapshot.registers.seg(SegReg.ss);
    for (var i = 0; i < rows.length; i++) {
      if (physicalAddress(ss, rows[i]) == phys) {
        return ChipLayout.stackRow(i).center.dy;
      }
    }
    return null;
  }

  /// True once this instruction's write to the stack has arrived: the step
  /// that carries the value has played to its end, or a later step is on.
  bool get _writeLanded => _landedAt(DataNode.stack);

  /// True once the step that carries a value into [n] has played to its end
  /// (or a later step is on). Until then the block keeps its old value, so a
  /// result never shows before the ALU (or memory) has delivered it.
  bool _landedAt(DataNode n) {
    final steps = widget.plan?.steps ?? const <PathStep>[];
    final write = steps.indexWhere((st) => st.flows.any((f) => f.to == n && f.kind == StreamKind.data));
    if (write < 0) return true;
    final now = widget.stepIndex.clamp(0, steps.length - 1);
    return now > write || (now == write && _travel.value >= 0.97);
  }

  /// What a register block showed before this instruction wrote it.
  String _oldValue(CpuRegister reg, RegWrite w) {
    final s = widget.snapshot;
    if (s.is64 && w.oldWide != null) return Fmt.qword(w.oldWide!);
    if (s.hasExtendedValue(reg)) {
      return Fmt.dword(w.part == RegPart.doubleword ? w.oldValue : (s.registerValue(reg) & 0xFFFF0000) | (w.oldValue & 0xFFFF));
    }
    return Fmt.seg(w.oldValue);
  }

  /// Bytes per stack row: a word, or a quadword in 64-bit mode.
  int get _unit => widget.snapshot.is64 ? 8 : 2;

  int get _sp => widget.snapshot.is64 ? widget.snapshot.registers.get32(Reg16.sp) & 0x1FFFF : widget.snapshot.registers.get16(Reg16.sp);

  List<int> _stackOffsets() {
    final unit = _unit;
    final sp = _sp;
    // emu8086 order: the highest address first, the stack growing down. The
    // top row never wraps past the end of the 64 KB space.
    final top = (sp >= unit ? sp + unit : sp + 2 * unit).clamp(2 * unit, 0x10000 - unit);
    return [top, top - unit, top - 2 * unit];
  }

  /// The bytes of one stack row, low byte first.
  static List<int> _rowBytes(MemoryView m, int ss, int off, int unit) => [
    for (var i = 0; i < unit; i++) m.read8(physicalAddress(ss, off + i)),
  ];

  // ------------------------------------------------------------ building

  Widget _frame(Rect r, String title, {bool legend = false}) => Positioned.fromRect(
    rect: r,
    child: IgnorePointer(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _c.border, width: 1.5),
        ),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
        alignment: Alignment.topLeft,
        child: Row(
          children: [
            Text(title, style: _t(18, weight: FontWeight.w700, spacing: 1.2)),
            const Spacer(),
            if (legend) ...[
              _legend('DATA MOVING', _c.green),
              const SizedBox(width: 10),
              _legend('ADDRESS', _c.cyan),
              const SizedBox(width: 10),
              _legend('USED FOR ADDRESS', _c.amber),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _legend(String text, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(6)),
    child: Text(
      text,
      style: _t(14, weight: FontWeight.w700, color: c),
    ),
  );

  Widget _caption(Offset at, String text) => Positioned(
    left: at.dx,
    top: at.dy,
    child: Text(
      text,
      style: _t(16, weight: FontWeight.w700, color: _c.muted, spacing: 1),
    ),
  );

  TextStyle _t(double size, {FontWeight weight = FontWeight.w500, Color? color, double? spacing}) => TextStyle(
    fontFamily: LensFonts.sans,
    package: LensFonts.package,
    fontSize: size,
    fontWeight: weight,
    color: color ?? _c.text,
    letterSpacing: spacing,
  );

  TextStyle _m(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
      TextStyle(fontFamily: LensFonts.mono, package: LensFonts.package, fontSize: size, fontWeight: weight, color: color ?? _c.text);

  Widget _box(Rect r, {required Widget child, Color? border, double width = 1.5, Color? fill}) => Positioned.fromRect(
    rect: r,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: fill ?? _c.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border ?? _c.border, width: width),
      ),
      child: child,
    ),
  );

  Widget _control(PathStep? step) {
    final plan = widget.plan;
    final trace = widget.snapshot.trace;
    final opcode = trace == null ? '' : '${Fmt.bytes(trace.bytes.take(3).toList())} = ';
    return _box(
      ChipLayout.control,
      child: Row(
        children: [
          // Long (64-bit) instructions and step labels shrink instead of
          // pushing each other out of the box.
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'CONTROL UNIT · INSTRUCTION DECODER',
                  style: _t(14, weight: FontWeight.w700, color: _c.muted, spacing: 0.8),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: opcode,
                          style: _m(24, color: _c.muted),
                        ),
                        TextSpan(
                          text: plan?.instruction ?? 'press Step',
                          style: _m(26, color: _c.instruction),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (plan != null)
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < plan.steps.length; i++) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: i == widget.stepIndex ? _c.stepNowBg : _c.stepIdleBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _c.border),
                        ),
                        child: Text(
                          '${i + 1} · ${plan.steps[i].label}${i < widget.stepIndex ? ' · done' : (i == widget.stepIndex ? ' · now' : '')}',
                          style: _t(
                            15,
                            weight: FontWeight.w600,
                            color: i == widget.stepIndex ? _c.stepNowText : (i < widget.stepIndex ? _c.text : _c.muted),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  static const _roles = {
    DataNode.ax: 'accumulator',
    DataNode.bx: 'base',
    DataNode.cx: 'count',
    DataNode.dx: 'data',
    DataNode.sp: 'stack',
    DataNode.bp: 'base',
    DataNode.si: 'source',
    DataNode.di: 'dest',
    DataNode.upper: 'R8–R15',
  };

  /// The register the R8–R15 block stands for in this step (R8 when idle).
  CpuRegister _upperRegister() {
    final t = widget.snapshot.trace;
    for (final r in [...?t?.regWrites.map((w) => w.register), ...?t?.regReads.map((r) => r.register)]) {
      if (r.isNew) return r;
    }
    return CpuRegister.r8;
  }

  int _value(DataNode n) {
    final r = widget.snapshot.registers;
    return switch (n) {
      DataNode.ax => r.get16(Reg16.ax),
      DataNode.bx => r.get16(Reg16.bx),
      DataNode.cx => r.get16(Reg16.cx),
      DataNode.dx => r.get16(Reg16.dx),
      DataNode.sp => r.get16(Reg16.sp),
      DataNode.bp => r.get16(Reg16.bp),
      DataNode.si => r.get16(Reg16.si),
      DataNode.di => r.get16(Reg16.di),
      DataNode.cs => r.seg(SegReg.cs),
      DataNode.ds => r.seg(SegReg.ds),
      DataNode.ss => r.seg(SegReg.ss),
      DataNode.es => r.seg(SegReg.es),
      DataNode.ip => r.ip,
      DataNode.flags => r.flags,
      _ => 0,
    };
  }

  Widget _register(DataNode n, {required bool active, required bool source, required bool target, required bool feed, bool small = false}) {
    final changed = widget.snapshot.changed;
    final reg = n == DataNode.upper
        ? _upperRegister()
        : CpuRegister.values.firstWhere((r) => r.name == n.name, orElse: () => CpuRegister.ip);
    final x64 = widget.snapshot.is64;
    final write = changed[reg];
    final was = x64 ? null : write;
    final wide = widget.snapshot.hasExtendedValue(reg);
    final value = x64 && (reg.isGpr || reg == CpuRegister.ip)
        ? Fmt.qword(reg == CpuRegister.ip ? BigInt.from(widget.snapshot.registers.ip) : widget.snapshot.value64(reg))
        : (wide ? Fmt.dword(widget.snapshot.registerValue(reg)) : Fmt.seg(_value(n)));
    final border = feed ? _c.amber : (source || target || active ? _c.green : _c.border);
    final tag = source ? 'SOURCE' : (target ? 'RECEIVING' : (feed ? 'ADDRESS' : null));
    return _box(
      ChipLayout.boxes[n]!,
      border: border,
      width: border == _c.border ? 1.5 : 3,
      fill: feed ? _c.feedFill : (source || target ? _c.activeFill : _c.panel),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(widget.snapshot.registerLabel(reg), style: _m(small ? 22 : 24)),
              const SizedBox(width: 6),
              if (!small && tag == null)
                Flexible(
                  child: Text(
                    _roles[n] ?? '',
                    style: _t(14, color: _c.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const Spacer(),
              if (tag != null)
                // RSP / R10 names are longer: the tag shrinks instead of overflowing.
                Flexible(
                  flex: 4,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: border.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(5)),
                      child: Text(
                        small ? tag.substring(0, 3) : tag,
                        style: _t(14, weight: FontWeight.w700, color: border),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const Spacer(),
          AnimatedBuilder(
            animation: _travel,
            builder: (context, _) {
              final landed = write == null || !write.changed || _landedAt(n);
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.bottomLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(landed ? value : _oldValue(reg, write), style: _m(small ? 30 : 38, weight: FontWeight.w700).copyWith(height: 1.1)),
                    if (landed && was != null && was.changed && !small) ...[
                      const SizedBox(width: 8),
                      Text(
                        'was ${was.part == RegPart.doubleword ? Fmt.dword(was.oldValue) : Fmt.seg(was.oldValue)}',
                        style: _t(14, weight: FontWeight.w600, color: _c.green),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _alu(bool active) {
    final alu = widget.snapshot.trace?.alu;
    final flags = widget.snapshot.trace?.flags;
    final set = [
      for (final f in Flag.displayOrder)
        if ((flags?.changed ?? 0) & f.mask != 0) '${f.name} ${flags!.isSet(f.mask) ? 1 : 0}',
    ];
    return _box(
      ChipLayout.boxes[DataNode.alu]!,
      border: active ? _c.green : _c.border,
      width: active ? 3 : 1.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ALU${alu == null ? ' · idle' : ' · ${alu.mnemonic.text}'}', style: _m(22)),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_aluSummary(alu), style: _m(16, weight: FontWeight.w500)),
          ),
          Text(
            set.isEmpty ? 'flags unchanged' : 'flags: ${set.join(' · ')}',
            style: _t(14, color: _c.muted),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  String _aluSummary(AluOp? alu) {
    if (alu == null) return 'no arithmetic this step';
    final width = alu.width;
    final low = Fmt.sized(alu.result, width);
    final upper = alu.upper ?? 0;
    return switch (alu.mnemonic) {
      Mnemonic.mul || Mnemonic.imul => 'Product ${Fmt.pair(upper, alu.result, width)}',
      Mnemonic.div || Mnemonic.idiv => 'Q $low · R ${Fmt.sized(upper, width)}',
      _ => '${Fmt.sized(alu.a, width)} · ${Fmt.sized(alu.b, width)} → $low',
    };
  }

  Widget _flags(bool active) => _box(
    ChipLayout.boxes[DataNode.flags]!,
    border: active ? _c.green : _c.border,
    width: active ? 3 : 1.5,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('FLAGS', style: _m(18)),
        const Spacer(),
        FittedBox(child: Text(Fmt.seg(_value(DataNode.flags)), style: _m(26))),
      ],
    ),
  );

  /// The latest address computed so far in this instruction (stays on the
  /// adder and decoder while later path steps play).
  PathStep? get _lastAddressStep {
    final plan = widget.plan;
    if (plan == null) return null;
    for (var i = widget.stepIndex.clamp(0, plan.steps.length - 1); i >= 0; i--) {
      if (plan.steps[i].adderText != null) return plan.steps[i];
    }
    return null;
  }

  Widget _adder(PathStep? step, bool active) {
    final text = step?.adderText ?? _lastAddressStep?.adderText;
    final parts = text?.split(' = ');
    return _box(
      ChipLayout.boxes[DataNode.adder]!,
      border: active ? _c.cyan : _c.border,
      width: active ? 3 : 1.5,
      fill: active ? _c.addressFill : _c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.snapshot.is64 ? 'ADDRESS · 64-BIT FLAT (NO SEGMENT ADDED)' : 'ADDRESS ADDER Σ · 20 BIT',
            style: _t(14, weight: FontWeight.w700, color: _c.cyan, spacing: 0.8),
          ),
          const Spacer(),
          if (parts == null)
            Text(
              widget.snapshot.is64 ? 'base + index × scale + displacement' : 'segment × 10h + offset',
              style: _m(20, weight: FontWeight.w500, color: _c.muted),
            )
          else ...[
            FittedBox(
              child: Text(parts.take(parts.length - 1).join(' = '), style: _m(20, weight: FontWeight.w500)),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('= ${parts.last}', style: _m(26, color: _c.cyan).copyWith(height: 1.1)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bytesRow(String title, int physical, int highlightStart, int highlightLength, Color color, bool active) {
    final mem = widget.snapshot.memory;
    final start = physical - 3;
    return Positioned.fromRect(
      rect: title.startsWith('CODE') ? ChipLayout.boxes[DataNode.code]! : ChipLayout.boxes[DataNode.data]!,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: _c.panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? _c.green : _c.border, width: active ? 3 : 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: _t(14, weight: FontWeight.w700, color: _c.muted, spacing: 0.8),
            ),
            const Spacer(),
            Row(
              children: [
                Text('… ', style: _m(20, color: _c.muted)),
                for (var i = 0; i < 9; i++) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: start + i >= highlightStart && start + i < highlightStart + highlightLength ? color : null,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      Fmt.byte(mem.read8(start + i)),
                      style: _m(
                        20,
                        color: start + i >= highlightStart && start + i < highlightStart + highlightLength ? const Color(0xFFFFFFFF) : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text('…', style: _m(20, color: _c.muted)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _codeRow() {
    final t = widget.snapshot.trace;
    final cs = t?.csBefore ?? widget.snapshot.registers.seg(SegReg.cs);
    final ip = t?.ipBefore ?? widget.snapshot.registers.ip;
    final phys = physicalAddress(cs, ip);
    final where = widget.snapshot.is64 ? 'RIP ${Fmt.seg(ip)}h' : Fmt.segOff(cs, ip);
    return _bytesRow('CODE · $where', phys, phys, t?.bytes.length ?? 1, const Color(0xFF1A56DB), false);
  }

  Widget _dataRow(PathStep? step) {
    final access = widget.snapshot.trace?.operandAccesses.firstOrNull;
    final active = step?.flows.any((f) => f.from == DataNode.data || f.to == DataNode.data) ?? false;
    final name = access == null ? null : widget.snapshot.program.variableAt(access.physical)?.name;
    if (access == null) {
      // No data access this step: show the program's first variable.
      final ds = widget.snapshot.registers.seg(SegReg.ds);
      final v = widget.snapshot.program.variables.firstOrNull;
      if (v != null) {
        return _bytesRow(
          'DATA · ${v.name} at ${widget.snapshot.is64 ? '${Fmt.seg(v.offset)}h' : Fmt.segOff(ds, v.offset)}',
          v.physical + 3,
          v.physical,
          v.length,
          const Color(0xFF93370D),
          false,
        );
      }
      return _bytesRow('DATA · DS:0100', physicalAddress(ds, 0x103), -1, 0, _c.green, false);
    }
    return _bytesRow(
      'DATA · ${name == null ? '' : '$name at '}${widget.snapshot.is64 ? '${Fmt.seg(access.offset)}h' : Fmt.segOff(access.segment, access.offset)}',
      access.physical,
      access.physical,
      access.size,
      const Color(0xFF067647),
      active,
    );
  }

  Widget _stack(PathStep? step, double? receivingY) {
    final ss = widget.snapshot.registers.seg(SegReg.ss);
    final sp = _sp;
    final unit = _unit;
    final offsets = _stackOffsets();
    final flow = step?.flows.where((f) => f.to == DataNode.stack && f.kind == StreamKind.data).firstOrNull;
    final stackOp = widget.snapshot.trace?.stack?.ops.firstOrNull;
    final before = widget.snapshot.staged(registers: true, memory: false, flags: true).memory;
    return Stack(
      children: [
        Positioned(
          left: 1310,
          top: 268,
          child: Text(
            'STACK · grows toward lower addresses',
            style: _t(15, weight: FontWeight.w700, color: _c.muted, spacing: 0.6),
          ),
        ),
        for (var i = 0; i < offsets.length; i++)
          Builder(
            builder: (context) {
              final r = ChipLayout.stackRow(i);
              final secondWord = unit == 2 && stackOp?.size == 4 && offsets[i] == ((stackOp!.spAfter + 2) & 0xFFFF);
              final receiving = receivingY != null && (r.center.dy == receivingY || secondWord);
              final isSp = offsets[i] == sp;
              final value = widget.snapshot.memory.read16(ss, offsets[i]);
              return Positioned.fromRect(
                rect: r,
                child: _DashedBox(
                  palette: _c,
                  dashed: receiving,
                  color: receiving ? _c.green : (isSp ? _c.amber : _c.border),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(isSp ? (unit == 8 ? 'RSP▸' : 'SP ▸') : '', style: _m(16, color: _c.amber)),
                      ),
                      SizedBox(
                        width: 90,
                        child: Text(
                          Fmt.seg(offsets[i]),
                          style: _m(20, weight: FontWeight.w500, color: _c.muted),
                        ),
                      ),
                      // Bytes in memory order (low first), then the word they
                      // make. The receiving cell keeps its old bytes until the
                      // value chip arrives.
                      AnimatedBuilder(
                        animation: _travel,
                        builder: (context, _) {
                          final landed = !receiving || _writeLanded;
                          if (unit == 8) {
                            // 64-bit mode: eight bytes per row, low byte first.
                            final bytes = _rowBytes(landed ? widget.snapshot.memory : before, ss, offsets[i], 8);
                            return SizedBox(
                              width: 300,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(Fmt.bytes(bytes), style: _m(20)),
                              ),
                            );
                          }
                          final shown = landed ? value : before.read16(ss, offsets[i]);
                          return Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: '${Fmt.byte(shown)} ${Fmt.byte(shown >> 8)}', style: _m(26)),
                                TextSpan(
                                  text: '  = ${Fmt.seg(shown)}h',
                                  style: _m(17, weight: FontWeight.w500, color: _c.muted),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          receiving && flow != null
                              ? 'receiving ${flow.value}h'
                              : (unit == 8
                                    ? (offsets[i] == widget.snapshot.program.stackBottom &&
                                              _rowBytes(widget.snapshot.memory, ss, offsets[i], 8).every((b) => b == 0)
                                          ? 'return to 0'
                                          : '')
                                    : (offsets[i] == 0xFFFE && value == 0 ? 'return to DOS' : '')),
                          style: _t(15, color: receiving ? _c.green : _c.muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        Positioned(
          left: 1310,
          top: 500,
          child: Text('Low byte is stored first, high byte after it', style: _t(14, color: _c.muted)),
        ),
      ],
    );
  }

  Widget _ports(bool active) {
    final p = widget.snapshot.trace?.portAccesses.firstOrNull;
    return _box(
      ChipLayout.boxes[DataNode.ports]!,
      border: active ? _c.green : _c.border,
      width: active ? 3 : 1.5,
      child: Row(
        children: [
          Text(
            'I/O PORTS',
            style: _t(15, weight: FontWeight.w700, color: _c.muted, spacing: 0.8),
          ),
          const SizedBox(width: 16),
          Text(
            p == null
                ? 'separate address space'
                : 'port ${p.port} ${p.kind == AccessKind.read ? '→' : '←'} ${Fmt.sized(p.value, p.size * 8)}',
            style: _m(18, weight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _decoder(PathStep? step) {
    final text = step?.decoderText ?? _lastAddressStep?.decoderText;
    return _box(
      ChipLayout.decoder,
      border: text == null ? _c.border : _c.cyan,
      width: text == null ? 1.5 : 3,
      fill: text == null ? _c.panel : _c.addressFill,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ADDRESS DECODER',
            style: _t(14, weight: FontWeight.w700, color: _c.cyan, spacing: 0.8),
          ),
          const Spacer(),
          Text(
            text ?? 'waiting for an address',
            style: _m(22, weight: FontWeight.w600, color: text == null ? _c.muted : _c.text),
          ),
        ],
      ),
    );
  }
}

/// A rounded box whose border can be dashed (the receiving stack cell).
final class _DashedBox extends StatelessWidget {
  const _DashedBox({required this.child, required this.color, required this.palette, this.dashed = false});
  final ChipPalette palette;
  final Widget child;
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashPainter(color, dashed, palette),
    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: child),
  );
}

final class _DashPainter extends CustomPainter {
  _DashPainter(this.color, this.dashed, this._c);
  final ChipPalette _c;
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas.drawRRect(rrect, Paint()..color = dashed && color == _c.green ? _c.activeFill : _c.panel);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = dashed ? 3 : 1.5
      ..color = color;
    if (!dashed) {
      canvas.drawRRect(rrect, paint);
      return;
    }
    final metric = (Path()..addRRect(rrect)).computeMetrics().first;
    for (var d = 0.0; d < metric.length; d += 16) {
      canvas.drawPath(metric.extractPath(d, math.min(d + 9, metric.length)), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color || old.dashed != dashed || old._c != _c;
}

/// Idle buses as dark slate bars; the current step's routes as energy
/// streams (repeating 56 px segments shifted by [phase]) with a soft glow
/// made of wider low-opacity strokes.
final class _BusPainter extends CustomPainter {
  _BusPainter({required this.step, required this.phase, required this.lite, required this.stackRowY, required this.palette});

  final ChipPalette palette;
  ChipPalette get _c => palette;

  final PathStep? step;
  final double phase;
  final bool lite;
  final double? stackRowY;

  @override
  void paint(Canvas canvas, Size size) {
    final slate = Paint()
      ..color = _c.slate
      ..strokeCap = StrokeCap.round;
    // Internal data bus.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(ChipLayout.busLeft, ChipLayout.busY - 9, ChipLayout.busRight, ChipLayout.busY + 9),
        const Radius.circular(9),
      ),
      slate,
    );
    // Stubs from every block to the bus.
    final stub = Paint()
      ..color = _c.slate
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke;
    for (final n in const [
      DataNode.ax,
      DataNode.bx,
      DataNode.cx,
      DataNode.dx,
      DataNode.alu,
      DataNode.sp, //
      DataNode.bp,
      DataNode.si,
      DataNode.di,
      DataNode.flags,
      DataNode.instruction,
    ]) {
      final e = ChipLayout.entry(n);
      canvas.drawLine(e.first, e.last, stub);
    }
    canvas.drawLine(const Offset(372, ChipLayout.busY), const Offset(372, 606), stub);
    canvas.drawLine(const Offset(1270, 101), const Offset(1270, 566), stub);
    // Address bus.
    canvas.drawPath(ChipLayout.addressRoute(), stub..strokeWidth = 12);

    final s = step;
    if (s == null) return;
    for (final f in s.flows) {
      final path = _route(f);
      _stream(canvas, path, _c.stream(f.kind), width: f.kind == StreamKind.feed ? 5 : 12);
    }
  }

  Path _route(PathFlow f) => routeFor(f, stackRowY);

  void _stream(Canvas canvas, Path path, Color color, {required double width}) {
    if (!lite) {
      for (final (w, a) in const [(2.4, 0.07), (1.7, 0.13)]) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width * w
            ..strokeJoin = StrokeJoin.round
            ..color = color.withValues(alpha: a),
        );
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: 0.32),
    );
    final bright = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    canvas.drawPath(_segments(path, lite ? 0 : (phase * _segment).floor() % _segment.toInt()), bright);
  }

  static const _segment = 56.0;

  /// The bright segments of a stream at a 1-pixel phase step, cut once and
  /// reused on every later cycle (56 phases per route): a frame then draws
  /// one ready path instead of measuring and cutting the route again.
  static final PaintMemo<(Path, int), Path> _segmentCache = PaintMemo(56 * 24);

  static Path _segments(Path route, int phase) => _segmentCache.get((route, phase), () {
    final out = Path();
    for (final metric in route.computeMetrics()) {
      for (var d = -_segment + phase; d < metric.length; d += _segment) {
        final a = math.max(0.0, d);
        final b = math.min(metric.length, d + _segment / 2);
        if (b > a) out.addPath(metric.extractPath(a, b), Offset.zero);
      }
    }
    return out;
  });

  @override
  bool shouldRepaint(_BusPainter old) =>
      old.phase != phase || !identical(old.step, step) || old.lite != lite || old.stackRowY != stackRowY || old.palette != palette;
}

/// The route a flow takes on the diagram. Routes are built once per
/// (from, to, kind, stack row) and shared, so caches keyed by the route
/// (stream segments, chip positions) keep working from frame to frame.
Path routeFor(PathFlow f, double? stackRowY) => _routes.get((f.from, f.to, f.kind, stackRowY), () => _buildRoute(f, stackRowY));

final PaintMemo<(DataNode, DataNode, StreamKind, double?), Path> _routes = PaintMemo(64);
final PaintMemo<Path, PathMetric?> _routeMetrics = PaintMemo(64);

PathMetric? _metricOf(Path route) => _routeMetrics.get(route, () => route.computeMetrics().firstOrNull);

Path _buildRoute(PathFlow f, double? stackRowY) => switch (f.kind) {
  StreamKind.feed => ChipLayout.feedRoute(f.from),
  StreamKind.address => ChipLayout.addressRoute(),
  StreamKind.data => ChipLayout.dataRoute(
    f.from,
    f.to,
    fromRowY: f.from == DataNode.stack ? stackRowY : null,
    toRowY: f.to == DataNode.stack ? stackRowY : null,
  ),
};

/// White value chips travelling along the active streams.
final class _ChipPainter extends CustomPainter {
  _ChipPainter({required this.step, required this.progress, required this.stackRowY, required this.palette});

  final ChipPalette palette;
  ChipPalette get _c => palette;

  final PathStep? step;
  final double progress;
  final double? stackRowY;

  @override
  void paint(Canvas canvas, Size size) {
    final s = step;
    if (s == null) return;
    final t = Curves.easeInOutCubic.transform(progress);
    for (final f in s.flows) {
      if (f.kind == StreamKind.feed) continue;
      final metric = _metricOf(routeFor(f, stackRowY));
      if (metric == null) continue;
      final stop = ChipLayout.chipStop(f, metric.length, stackRowY);
      final onPath = metric.getTangentForOffset(stop * t)?.position;
      if (onPath == null) continue;
      final color = _c.stream(f.kind);
      // The chip rides just below the stream, tied to it by a short line,
      // so it never hides labels or box contents.
      const drop = Offset(0, 44);
      final pos = onPath + drop;
      canvas
        ..drawLine(
          onPath,
          pos - const Offset(0, 30),
          Paint()
            ..color = color
            ..strokeWidth = 3,
        )
        ..drawCircle(onPath, 7, Paint()..color = color);
      final text = TextCache.of(
        f.value,
        const TextStyle(
          fontFamily: LensFonts.mono,
          package: LensFonts.package,
          fontSize: 34,
          fontWeight: FontWeight.w700,
          color: Color(0xFF054F31),
        ),
      );
      final rect = Rect.fromCenter(center: pos, width: text.width + 32, height: 60);
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));
      canvas
        ..drawRRect(rrect.inflate(6), Paint()..color = color.withValues(alpha: 0.18))
        ..drawRRect(rrect, Paint()..color = const Color(0xFFFFFFFF))
        ..drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = color,
        );
      text.paint(canvas, rect.center - Offset(text.width / 2, text.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ChipPainter old) => old.progress != progress || !identical(old.step, step) || old.palette != palette;
}

/// The data journey strip: one card per data transfer. The current card is
/// green, earlier ones grey, later ones dashed. Tap a card to seek there.
final class JourneyStrip extends StatefulWidget {
  const JourneyStrip({super.key, required this.entries, required this.currentStep, required this.onSelect, this.light = false});

  final bool light;

  final List<JourneyEntry> entries;
  final int currentStep;
  final ValueChanged<int> onSelect;

  @override
  State<JourneyStrip> createState() => _JourneyStripState();
}

final class _JourneyStripState extends State<JourneyStrip> {
  ChipPalette get _c => widget.light ? ChipPalette.lightPalette : ChipPalette.darkPalette;

  final _scroll = ScrollController();

  @override
  void didUpdateWidget(JourneyStrip old) {
    super.didUpdateWidget(old);
    if (old.currentStep != widget.currentStep) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(animate: false));
  }

  void _reveal({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final t = LensTheme.of(context);
    final index = widget.entries.lastIndexWhere((e) => e.step <= widget.currentStep);
    if (index < 0) return;
    final target = (index * t.px(372) - t.px(372)).clamp(0.0, _scroll.position.maxScrollExtent);
    if (animate) {
      _scroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _scroll.jumpTo(target);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    return Container(
      color: _c.bg,
      padding: EdgeInsets.fromLTRB(t.px(24), t.px(8), t.px(24), t.px(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Data journey in this program',
                style: t.sans(18, weight: FontWeight.w700, color: _c.text),
              ),
              const Spacer(),
              Text('pick any step to replay its flow through the chip', style: t.sans(14, color: _c.muted)),
            ],
          ),
          SizedBox(height: t.px(8)),
          Expanded(
            child: widget.entries.isEmpty
                ? Text('No data has moved yet.', style: t.sans(16, color: _c.muted))
                : ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.entries.length,
                    separatorBuilder: (_, _) => SizedBox(width: t.px(12)),
                    itemBuilder: (context, i) {
                      final e = widget.entries[i];
                      final now = e.step == widget.currentStep;
                      final done = e.step < widget.currentStep;
                      final color = now ? _c.green : (done ? _c.muted : _c.faint);
                      return GestureDetector(
                        onTap: () => widget.onSelect(e.step),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: SizedBox(
                            width: t.px(360),
                            child: _DashedBox(
                              palette: _c,
                              dashed: !now && !done,
                              color: now ? _c.green : _c.border,
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: t.px(6)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      'STEP ${e.step} · ${now ? 'NOW' : (done ? 'DONE' : 'LATER')}',
                                      style: t.sans(14, weight: FontWeight.w700, color: color, spacing: 0.6),
                                    ),
                                    Text(
                                      e.instruction,
                                      style: t.mono(20, color: now ? _c.text : _c.muted),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      e.summary,
                                      style: t.mono(15, weight: FontWeight.w500, color: color),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
