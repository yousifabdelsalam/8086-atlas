import 'dart:math' as math;

import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';
import 'chip_layout.dart';

const _bg = Color(0xFF070B14);
const _panel = Color(0xFF131C2E);
const _border = Color(0xFF33415C);
const _slate = Color(0xFF1D2939);
const _text = Color(0xFFE9EDF3);
const _muted = Color(0xFF98A2B3);
const _green = Color(0xFF6CE9A6);
const _cyan = Color(0xFF22CCEE);
const _amber = Color(0xFFFDB022);

Color _streamColor(StreamKind k) => switch (k) {
  StreamKind.data => _green,
  StreamKind.address => _cyan,
  StreamKind.feed => _amber,
};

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
  });

  final LensSnapshot snapshot;
  final DataPathPlan? plan;

  /// Which [PathStep] is playing.
  final int stepIndex;
  final int replayToken;
  final double speed;

  @override
  State<ChipView> createState() => _ChipViewState();
}

final class _ChipViewState extends State<ChipView>
    with TickerProviderStateMixin {
  /// Shifts the stream segments (transform-only animation, loops forever).
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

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
    if (old.stepIndex != widget.stepIndex ||
        old.replayToken != widget.replayToken ||
        !identical(old.plan, widget.plan)) {
      _restart();
    }
  }

  void _restart() {
    _travel
      ..duration = Duration(
        milliseconds: (1200 / widget.speed.clamp(0.5, 4)).round(),
      )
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
      data: LensTheme.of(
        context,
      ).copyWith(scale: 1, kind: LensThemeKind.labDark),
      child: ColoredBox(
        color: _bg,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox.fromSize(
            size: ChipLayout.size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _phase,
                    builder: (context, _) => CustomPaint(
                      painter: _BusPainter(
                        step: step,
                        phase: _phase.value,
                        lite: lite,
                        stackRowY: receivingRow,
                      ),
                    ),
                  ),
                ),
                _frame(
                  ChipLayout.processor,
                  '8086 MICROPROCESSOR',
                  legend: true,
                ),
                _frame(ChipLayout.memory, 'MEMORY'),
                _control(step),
                for (final n in const [
                  DataNode.ax,
                  DataNode.bx,
                  DataNode.cx,
                  DataNode.dx,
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
                for (final n in const [
                  DataNode.cs,
                  DataNode.ds,
                  DataNode.ss,
                  DataNode.es,
                  DataNode.ip,
                ])
                  _register(
                    n,
                    active: active.contains(n),
                    source: sources.contains(n),
                    target: targets.contains(n),
                    feed: feeds.contains(n),
                    small: true,
                  ),
                _caption(const Offset(60, 170), 'GENERAL REGISTERS'),
                _caption(const Offset(60, 604), 'SEGMENT REGISTERS & IP'),
                _caption(const Offset(760, 344), 'INTERNAL DATA BUS · 16 BIT'),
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
                    child: AnimatedBuilder(
                      animation: _travel,
                      builder: (context, _) => CustomPaint(
                        painter: _ChipPainter(
                          step: step,
                          progress: _travel.value,
                          stackRowY: receivingRow,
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
        .where(
          (x) =>
              x.to == DataNode.stack ||
              x.from == DataNode.stack ||
              (x.kind == StreamKind.address && x.to == DataNode.stack),
        )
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

  List<int> _stackOffsets() {
    final sp = widget.snapshot.registers.get16(Reg16.sp);
    final first = sp >= 2 ? sp - 2 : sp;
    return [first, (first + 2) & 0xFFFF, (first + 4) & 0xFFFF];
  }

  // ------------------------------------------------------------ building

  Widget _frame(Rect r, String title, {bool legend = false}) =>
      Positioned.fromRect(
        rect: r,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: _border, width: 1.5),
            ),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            alignment: Alignment.topLeft,
            child: Row(
              children: [
                Text(
                  title,
                  style: _t(18, weight: FontWeight.w700, spacing: 1.2),
                ),
                const Spacer(),
                if (legend) ...[
                  _legend('DATA MOVING', _green),
                  const SizedBox(width: 10),
                  _legend('ADDRESS', _cyan),
                  const SizedBox(width: 10),
                  _legend('USED FOR ADDRESS', _amber),
                ],
              ],
            ),
          ),
        ),
      );

  Widget _legend(String text, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(6),
    ),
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
      style: _t(16, weight: FontWeight.w700, color: _muted, spacing: 1),
    ),
  );

  TextStyle _t(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color color = _text,
    double? spacing,
  }) => TextStyle(
    fontFamily: LensFonts.sans,
    package: LensFonts.package,
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: spacing,
  );

  TextStyle _m(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color color = _text,
  }) => TextStyle(
    fontFamily: LensFonts.mono,
    package: LensFonts.package,
    fontSize: size,
    fontWeight: weight,
    color: color,
  );

  Widget _box(
    Rect r, {
    required Widget child,
    Color border = _border,
    double width = 1.5,
    Color fill = _panel,
  }) => Positioned.fromRect(
    rect: r,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: width),
      ),
      child: child,
    ),
  );

  Widget _control(PathStep? step) {
    final plan = widget.plan;
    final trace = widget.snapshot.trace;
    final opcode = trace == null
        ? ''
        : '${Fmt.bytes(trace.bytes.take(3).toList())} = ';
    return _box(
      ChipLayout.control,
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'CONTROL UNIT · INSTRUCTION DECODER',
                style: _t(
                  14,
                  weight: FontWeight.w700,
                  color: _muted,
                  spacing: 0.8,
                ),
              ),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: opcode,
                      style: _m(24, color: _muted),
                    ),
                    TextSpan(
                      text: plan?.instruction ?? 'press Step',
                      style: _m(26, color: const Color(0xFF84ADFF)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          if (plan != null)
            for (var i = 0; i < plan.steps.length; i++) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: i == widget.stepIndex
                      ? const Color(0xFFFFFFFF)
                      : const Color(0xFF0B1220),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Text(
                  '${i + 1} · ${plan.steps[i].label}${i < widget.stepIndex ? ' · done' : (i == widget.stepIndex ? ' · now' : '')}',
                  style: _t(
                    15,
                    weight: FontWeight.w600,
                    color: i == widget.stepIndex
                        ? const Color(0xFF0B1220)
                        : (i < widget.stepIndex ? _text : _muted),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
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
  };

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

  Widget _register(
    DataNode n, {
    required bool active,
    required bool source,
    required bool target,
    required bool feed,
    bool small = false,
  }) {
    final changed = widget.snapshot.changed;
    final reg = CpuRegister.values.firstWhere(
      (r) => r.name == n.name,
      orElse: () => CpuRegister.ip,
    );
    final was = changed[reg];
    final border = feed
        ? _amber
        : (source || target || active ? _green : _border);
    final tag = source
        ? 'SOURCE'
        : (target ? 'RECEIVING' : (feed ? 'ADDRESS' : null));
    return _box(
      ChipLayout.boxes[n]!,
      border: border,
      width: border == _border ? 1.5 : 3,
      fill: feed
          ? const Color(0xFF2A2008)
          : (source || target ? const Color(0xFF0D2A1E) : _panel),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(n.name.toUpperCase(), style: _m(small ? 22 : 24)),
              const SizedBox(width: 6),
              if (!small && tag == null)
                Flexible(
                  child: Text(
                    _roles[n] ?? '',
                    style: _t(14, color: _muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const Spacer(),
              if (tag != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: border.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    small ? tag.substring(0, 3) : tag,
                    style: _t(14, weight: FontWeight.w700, color: border),
                  ),
                ),
            ],
          ),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Fmt.seg(_value(n)),
                  style: _m(
                    small ? 30 : 38,
                    weight: FontWeight.w700,
                  ).copyWith(height: 1.1),
                ),
                if (was != null && was.changed && !small) ...[
                  const SizedBox(width: 8),
                  Text(
                    'was ${Fmt.seg(was.oldValue)}',
                    style: _t(14, weight: FontWeight.w600, color: _green),
                  ),
                ],
              ],
            ),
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
        if ((flags?.changed ?? 0) & f.mask != 0)
          '${f.name} ${flags!.isSet(f.mask) ? 1 : 0}',
    ];
    return _box(
      ChipLayout.boxes[DataNode.alu]!,
      border: active ? _green : _border,
      width: active ? 3 : 1.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ALU${alu == null ? ' · idle' : ' · ${alu.mnemonic.text}'}',
            style: _m(22),
          ),
          const Spacer(),
          Text(
            alu == null
                ? 'no arithmetic this step'
                : '${Fmt.sized(alu.a, alu.width)} · ${Fmt.sized(alu.b, alu.width)} → ${Fmt.sized(alu.result, alu.width)}',
            style: _m(16, weight: FontWeight.w500),
          ),
          Text(
            set.isEmpty ? 'flags unchanged' : 'flags: ${set.join(' · ')}',
            style: _t(14, color: _muted),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _flags(bool active) => _box(
    ChipLayout.boxes[DataNode.flags]!,
    border: active ? _green : _border,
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
    for (
      var i = widget.stepIndex.clamp(0, plan.steps.length - 1);
      i >= 0;
      i--
    ) {
      if (plan.steps[i].adderText != null) return plan.steps[i];
    }
    return null;
  }

  Widget _adder(PathStep? step, bool active) {
    final text = step?.adderText ?? _lastAddressStep?.adderText;
    final parts = text?.split(' = ');
    return _box(
      ChipLayout.boxes[DataNode.adder]!,
      border: active ? _cyan : _border,
      width: active ? 3 : 1.5,
      fill: active ? const Color(0xFF0B2A33) : _panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ADDRESS ADDER Σ · 20 BIT',
            style: _t(14, weight: FontWeight.w700, color: _cyan, spacing: 0.8),
          ),
          const Spacer(),
          if (parts == null)
            Text(
              'segment × 10h + offset',
              style: _m(20, weight: FontWeight.w500, color: _muted),
            )
          else ...[
            FittedBox(
              child: Text(
                parts.take(parts.length - 1).join(' = '),
                style: _m(20, weight: FontWeight.w500),
              ),
            ),
            Text(
              '= ${parts.last}',
              style: _m(26, color: _cyan).copyWith(height: 1.1),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bytesRow(
    String title,
    int physical,
    int highlightStart,
    int highlightLength,
    Color color,
    bool active,
  ) {
    final mem = widget.snapshot.memory;
    final start = physical - 3;
    return Positioned.fromRect(
      rect: title.startsWith('CODE')
          ? ChipLayout.boxes[DataNode.code]!
          : ChipLayout.boxes[DataNode.data]!,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? _green : _border,
            width: active ? 3 : 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: _t(
                14,
                weight: FontWeight.w700,
                color: _muted,
                spacing: 0.8,
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Text('… ', style: _m(20, color: _muted)),
                for (var i = 0; i < 9; i++) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color:
                          start + i >= highlightStart &&
                              start + i < highlightStart + highlightLength
                          ? color
                          : null,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(Fmt.byte(mem.read8(start + i)), style: _m(20)),
                  ),
                  const SizedBox(width: 6),
                ],
                Text('…', style: _m(20, color: _muted)),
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
    return _bytesRow(
      'CODE · ${Fmt.segOff(cs, ip)}',
      phys,
      phys,
      t?.bytes.length ?? 1,
      const Color(0xFF1A56DB),
      false,
    );
  }

  Widget _dataRow(PathStep? step) {
    final access = widget.snapshot.trace?.operandAccesses.firstOrNull;
    final active =
        step?.flows.any(
          (f) => f.from == DataNode.data || f.to == DataNode.data,
        ) ??
        false;
    final name = access == null
        ? null
        : widget.snapshot.program.variableAt(access.physical)?.name;
    if (access == null) {
      // No data access this step: show the program's first variable.
      final ds = widget.snapshot.registers.seg(SegReg.ds);
      final v = widget.snapshot.program.variables.firstOrNull;
      if (v != null) {
        return _bytesRow(
          'DATA · ${v.name} at ${Fmt.segOff(ds, v.offset)}',
          v.physical + 3,
          v.physical,
          v.length,
          const Color(0xFF93370D),
          false,
        );
      }
      return _bytesRow(
        'DATA · DS:0100',
        physicalAddress(ds, 0x103),
        -1,
        0,
        _green,
        false,
      );
    }
    return _bytesRow(
      'DATA · ${name == null ? '' : '$name at '}${Fmt.segOff(access.segment, access.offset)}',
      access.physical,
      access.physical,
      access.size,
      const Color(0xFF067647),
      active,
    );
  }

  Widget _stack(PathStep? step, double? receivingY) {
    final ss = widget.snapshot.registers.seg(SegReg.ss);
    final sp = widget.snapshot.registers.get16(Reg16.sp);
    final offsets = _stackOffsets();
    final flow = step?.flows
        .where((f) => f.to == DataNode.stack && f.kind == StreamKind.data)
        .firstOrNull;
    return Stack(
      children: [
        Positioned(
          left: 1310,
          top: 268,
          child: Text(
            'STACK · grows toward lower addresses',
            style: _t(15, weight: FontWeight.w700, color: _muted, spacing: 0.6),
          ),
        ),
        for (var i = 0; i < offsets.length; i++)
          Builder(
            builder: (context) {
              final r = ChipLayout.stackRow(i);
              final receiving = receivingY != null && r.center.dy == receivingY;
              final isSp = offsets[i] == sp;
              final value = widget.snapshot.memory.read16(ss, offsets[i]);
              return Positioned.fromRect(
                rect: r,
                child: _DashedBox(
                  dashed: receiving,
                  color: receiving ? _green : (isSp ? _amber : _border),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(
                          isSp ? 'SP ▸' : '',
                          style: _m(16, color: _amber),
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: Text(
                          Fmt.seg(offsets[i]),
                          style: _m(20, weight: FontWeight.w500, color: _muted),
                        ),
                      ),
                      Text(
                        '${Fmt.byte(value)} ${Fmt.byte(value >> 8)}',
                        style: _m(26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          receiving && flow != null
                              ? 'receiving ${flow.value}h'
                              : (offsets[i] == 0xFFFE && value == 0
                                    ? 'return to DOS'
                                    : ''),
                          style: _t(15, color: receiving ? _green : _muted),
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
          child: Text(
            'Low byte is stored first, high byte after it',
            style: _t(14, color: _muted),
          ),
        ),
      ],
    );
  }

  Widget _ports(bool active) {
    final p = widget.snapshot.trace?.portAccesses.firstOrNull;
    return _box(
      ChipLayout.boxes[DataNode.ports]!,
      border: active ? _green : _border,
      width: active ? 3 : 1.5,
      child: Row(
        children: [
          Text(
            'I/O PORTS',
            style: _t(15, weight: FontWeight.w700, color: _muted, spacing: 0.8),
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
      border: text == null ? _border : _cyan,
      width: text == null ? 1.5 : 3,
      fill: text == null ? _panel : const Color(0xFF0B2A33),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ADDRESS DECODER',
            style: _t(14, weight: FontWeight.w700, color: _cyan, spacing: 0.8),
          ),
          const Spacer(),
          Text(
            text ?? 'waiting for an address',
            style: _m(
              22,
              weight: FontWeight.w600,
              color: text == null ? _muted : _text,
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded box whose border can be dashed (the receiving stack cell).
final class _DashedBox extends StatelessWidget {
  const _DashedBox({
    required this.child,
    required this.color,
    this.dashed = false,
  });
  final Widget child;
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DashPainter(color, dashed),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: child,
    ),
  );
}

final class _DashPainter extends CustomPainter {
  _DashPainter(this.color, this.dashed);
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(12),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = dashed && color == _green ? const Color(0xFF0D2A1E) : _panel,
    );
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
      canvas.drawPath(
        metric.extractPath(d, math.min(d + 9, metric.length)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.dashed != dashed;
}

/// Idle buses as dark slate bars; the current step's routes as energy
/// streams (repeating 56 px segments shifted by [phase]) with a soft glow
/// made of wider low-opacity strokes.
final class _BusPainter extends CustomPainter {
  _BusPainter({
    required this.step,
    required this.phase,
    required this.lite,
    required this.stackRowY,
  });

  final PathStep? step;
  final double phase;
  final bool lite;
  final double? stackRowY;

  @override
  void paint(Canvas canvas, Size size) {
    final slate = Paint()
      ..color = _slate
      ..strokeCap = StrokeCap.round;
    // Internal data bus.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          ChipLayout.busLeft,
          ChipLayout.busY - 9,
          ChipLayout.busRight,
          ChipLayout.busY + 9,
        ),
        const Radius.circular(9),
      ),
      slate,
    );
    // Stubs from every block to the bus.
    final stub = Paint()
      ..color = _slate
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
    canvas.drawLine(
      const Offset(372, ChipLayout.busY),
      const Offset(372, 606),
      stub,
    );
    canvas.drawLine(const Offset(1270, 101), const Offset(1270, 566), stub);
    // Address bus.
    canvas.drawPath(ChipLayout.addressRoute(), stub..strokeWidth = 12);

    final s = step;
    if (s == null) return;
    for (final f in s.flows) {
      final path = _route(f);
      _stream(
        canvas,
        path,
        _streamColor(f.kind),
        width: f.kind == StreamKind.feed ? 5 : 12,
      );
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
    const segment = 56.0;
    for (final metric in path.computeMetrics()) {
      final offset = lite ? 0.0 : phase * segment;
      for (var d = -segment + offset; d < metric.length; d += segment) {
        final a = math.max(0.0, d);
        final b = math.min(metric.length, d + segment / 2);
        if (b > a) canvas.drawPath(metric.extractPath(a, b), bright);
      }
    }
  }

  @override
  bool shouldRepaint(_BusPainter old) =>
      old.phase != phase ||
      !identical(old.step, step) ||
      old.lite != lite ||
      old.stackRowY != stackRowY;
}

/// The route a flow takes on the diagram.
Path routeFor(PathFlow f, double? stackRowY) => switch (f.kind) {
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
  _ChipPainter({
    required this.step,
    required this.progress,
    required this.stackRowY,
  });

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
      final metric = routeFor(f, stackRowY).computeMetrics().firstOrNull;
      if (metric == null) continue;
      final stop = ChipLayout.chipStop(f, metric.length, stackRowY);
      final onPath = metric.getTangentForOffset(stop * t)?.position;
      if (onPath == null) continue;
      final color = _streamColor(f.kind);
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
      final text = TextPainter(
        text: TextSpan(
          text: f.value,
          style: TextStyle(
            fontFamily: LensFonts.mono,
            package: LensFonts.package,
            fontSize: 34,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF054F31),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromCenter(
        center: pos,
        width: text.width + 32,
        height: 60,
      );
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));
      canvas
        ..drawRRect(
          rrect.inflate(6),
          Paint()..color = color.withValues(alpha: 0.18),
        )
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
  bool shouldRepaint(_ChipPainter old) =>
      old.progress != progress || !identical(old.step, step);
}

/// The data journey strip: one card per data transfer. The current card is
/// green, earlier ones grey, later ones dashed. Tap a card to seek there.
final class JourneyStrip extends StatefulWidget {
  const JourneyStrip({
    super.key,
    required this.entries,
    required this.currentStep,
    required this.onSelect,
  });

  final List<JourneyEntry> entries;
  final int currentStep;
  final ValueChanged<int> onSelect;

  @override
  State<JourneyStrip> createState() => _JourneyStripState();
}

final class _JourneyStripState extends State<JourneyStrip> {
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
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _reveal(animate: false),
    );
  }

  void _reveal({bool animate = true}) {
    if (!_scroll.hasClients) return;
    final t = LensTheme.of(context);
    final index = widget.entries.lastIndexWhere(
      (e) => e.step <= widget.currentStep,
    );
    if (index < 0) return;
    final target = (index * t.px(372) - t.px(372)).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (animate) {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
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
      color: _bg,
      padding: EdgeInsets.fromLTRB(t.px(24), t.px(8), t.px(24), t.px(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Data journey in this program',
                style: t.sans(18, weight: FontWeight.w700, color: _text),
              ),
              const Spacer(),
              Text(
                'pick any step to replay its flow through the chip',
                style: t.sans(14, color: _muted),
              ),
            ],
          ),
          SizedBox(height: t.px(8)),
          Expanded(
            child: widget.entries.isEmpty
                ? Text(
                    'No data has moved yet.',
                    style: t.sans(16, color: _muted),
                  )
                : ListView.separated(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.entries.length,
                    separatorBuilder: (_, _) => SizedBox(width: t.px(12)),
                    itemBuilder: (context, i) {
                      final e = widget.entries[i];
                      final now = e.step == widget.currentStep;
                      final done = e.step < widget.currentStep;
                      final color = now
                          ? _green
                          : (done ? _muted : const Color(0xFF667085));
                      return GestureDetector(
                        onTap: () => widget.onSelect(e.step),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: SizedBox(
                            width: t.px(360),
                            child: _DashedBox(
                              dashed: !now && !done,
                              color: now ? _green : _border,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: t.px(6),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      'STEP ${e.step} · ${now ? 'NOW' : (done ? 'DONE' : 'LATER')}',
                                      style: t.sans(
                                        14,
                                        weight: FontWeight.w700,
                                        color: color,
                                        spacing: 0.6,
                                      ),
                                    ),
                                    Text(
                                      e.instruction,
                                      style: t.mono(
                                        20,
                                        color: now ? _text : _muted,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      e.summary,
                                      style: t.mono(
                                        15,
                                        weight: FontWeight.w500,
                                        color: color,
                                      ),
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
