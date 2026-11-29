import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../model/address_resolver.dart';
import '../model/lens_snapshot.dart';
import '../panels/memory_panels.dart';
import '../panels/stack_panel.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';

/// Memory & Stack Spotlight (key M): a full-screen memory explorer with the
/// address resolution spelled out, a little-endian explainer, a 1 MB map, a
/// large stack tower and the variables watch.
final class MemorySpotlight extends StatefulWidget {
  const MemorySpotlight({
    super.key,
    required this.snapshot,
    required this.onExit,
    this.onStep,
    this.onBack,
    this.onAddressTapOutside,
    this.initialAddress,
    this.nextLength = 1,
    this.liveLabel,
  });

  final LensSnapshot snapshot;
  final VoidCallback onExit;

  /// Step forward / back without leaving the spotlight (→ / ← work too).
  final VoidCallback? onStep;
  final VoidCallback? onBack;
  final VoidCallback? onAddressTapOutside;
  final String? initialAddress;
  final int nextLength;

  /// e.g. "LIVE · students see this spotlight too" (null when offline).
  final String? liveLabel;

  @override
  State<MemorySpotlight> createState() => _MemorySpotlightState();
}

final class _MemorySpotlightState extends State<MemorySpotlight> {
  final _controller = TextEditingController();
  ResolvedAddress? _address;
  String? _error;
  ByteFormat _format = ByteFormat.hex;

  @override
  void initState() {
    super.initState();
    final access = widget.snapshot.trace?.operandAccesses.firstOrNull;
    final mem = widget.snapshot.trace?.decoded.memoryOperand;
    final fallback = mem != null && access != null ? '${access.segmentRegister?.label ?? 'DS'}:${mem.addressText}' : 'CS:IP';
    final initial = widget.initialAddress?.trim();
    _controller.text = initial == null || initial.isEmpty ? fallback : initial;
    _resolve(fallback);
    if (_controller.text != fallback) _resolve(_controller.text);
  }

  /// After a step, register-relative input such as [BX+SI] or SS:SP is
  /// resolved again against the new registers.
  @override
  void didUpdateWidget(MemorySpotlight old) {
    super.didUpdateWidget(old);
    if (old.snapshot.revision != widget.snapshot.revision) _resolve(_controller.text);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(String text) => setState(() => _resolve(text));

  void _resolve(String text) {
    final regs = widget.snapshot.registers;
    final upper = text.trim().toUpperCase();
    final input = upper == 'CS:IP'
        ? 'CS:${Fmt.seg(regs.ip)}'
        : upper == 'SS:SP'
        ? 'SS:${Fmt.seg(regs.get16(Reg16.sp))}'
        : text;
    final r = AddressResolver(regs, widget.snapshot.program);
    final a = r.resolve(input);
    _error = r.error;
    if (a != null) _address = a;
  }

  void _jump(String text) {
    _controller.text = text;
    _go(text);
  }

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final s = widget.snapshot;
    final a = _address;
    final gap = t.px(16);
    return Container(
      color: p.canvas,
      padding: EdgeInsets.all(t.px(24)),
      child: Column(
        children: [
          _topBar(t),
          SizedBox(height: gap),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 1300,
                  child: LensPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text('Go to', style: t.sans(22, weight: FontWeight.w700)),
                            SizedBox(width: t.px(14)),
                            SizedBox(
                              width: t.px(310),
                              child: AddressField(controller: _controller, onSubmit: _go, onTapOutside: widget.onAddressTapOutside, large: true),
                            ),
                            if (a != null) ...[
                              SizedBox(width: t.px(12)),
                              Text('=', style: t.mono(26, color: p.muted)),
                              SizedBox(width: t.px(12)),
                              LensChip(a.segOff, mono: true, size: 28, color: p.addressText, background: p.addressTint),
                              SizedBox(width: t.px(12)),
                              Text('=', style: t.mono(26, color: p.muted)),
                              SizedBox(width: t.px(12)),
                              LensChip(
                                '${Fmt.phys(a.physical)} physical',
                                mono: true,
                                size: 28,
                                color: p.physical,
                                background: p.physicalTint,
                              ),
                            ],
                          ],
                        ),
                        if (_error != null) Text(_error!, style: t.sans(16, color: p.lost)),
                        SizedBox(height: t.px(14)),
                        Row(
                          children: [
                            Text('Jump to', style: t.sans(16, color: p.muted)),
                            SizedBox(width: t.px(10)),
                            Expanded(
                              child: Wrap(
                                spacing: t.px(8),
                                runSpacing: t.px(6),
                                children: [
                                  LensButton(label: 'CS:IP', compact: true, onPressed: () => _jump('CS:IP')),
                                  for (final v in s.program.variables.take(6))
                                    LensButton(label: v.name, compact: true, onPressed: () => _jump(v.name)),
                                  LensButton(label: 'SS:SP', compact: true, onPressed: () => _jump('SS:SP')),
                                  LensButton(label: 'B800:0000 video', compact: true, onPressed: () => _jump('B800:0000')),
                                  LensButton(label: '0000:0000 IVT', compact: true, onPressed: () => _jump('0000:0000')),
                                ],
                              ),
                            ),
                            LensSegmented<ByteFormat>(
                              values: ByteFormat.values,
                              selected: _format,
                              label: (f) => switch (f) {
                                ByteFormat.hex => 'Hex',
                                ByteFormat.dec => 'Dec',
                                ByteFormat.bin => 'Bin',
                                ByteFormat.words => 'Words',
                              },
                              onChanged: (f) => setState(() => _format = f),
                            ),
                          ],
                        ),
                        SizedBox(height: t.px(14)),
                        Expanded(
                          flex: 3,
                          child: a == null
                              ? const SizedBox.shrink()
                              : HexGrid(
                                  snapshot: s,
                                  segment: a.segment,
                                  firstOffset: ((a.offset & 0xFFF0) - 0x10) & 0xFFFF,
                                  rows: 6,
                                  ip: ipBytes(s, widget.nextLength),
                                  touched: s.lastAccess,
                                  format: _format,
                                  ascii: true,
                                  cellSize: 24,
                                ),
                        ),
                        SizedBox(height: t.px(14)),
                        SizedBox(
                          height: t.px(170),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _endianExplainer(t)),
                              SizedBox(width: gap),
                              Expanded(child: _megabyteMap(t, a?.physical ?? s.csIp)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  flex: 620,
                  child: Column(
                    children: [
                      Expanded(flex: 6, child: StackPanel(snapshot: s, large: true)),
                      SizedBox(height: gap),
                      Expanded(flex: 5, child: _variables(t)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar(LensThemeData t) {
    final p = t.palette;
    final s = widget.snapshot;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.px(20), vertical: t.px(12)),
      decoration: BoxDecoration(color: p.topBar, borderRadius: BorderRadius.circular(t.px(16))),
      child: Row(
        children: [
          LensButton(label: '‹ Full view', shortcut: 'Esc', dark: true, onPressed: widget.onExit),
          if (widget.onBack != null || widget.onStep != null) ...[
            SizedBox(width: t.px(10)),
            LensButton(label: 'Back', shortcut: '← F6', dark: true, onPressed: s.stepIndex > 0 ? widget.onBack : null),
            SizedBox(width: t.px(8)),
            LensButton(label: 'Step', shortcut: '→ F8', primary: true, onPressed: s.status.isFinal ? null : widget.onStep),
          ],
          SizedBox(width: t.px(14)),
          LensChip('SPOTLIGHT', color: p.topBar, background: const Color(0xFFFFFFFF)),
          SizedBox(width: t.px(14)),
          Text(
            'Memory & Stack',
            style: t.sans(24, weight: FontWeight.w700, color: p.onTopBar),
          ),
          SizedBox(width: t.px(40)),
          Expanded(
            child: Text(
              'step ${s.stepIndex}${s.totalSteps == null ? '' : ' / ${s.totalSteps}'}'
              '${s.insight == null ? '' : ' · just ran ${s.insight!.instruction}'}',
              style: t.mono(18, color: const Color(0xFFE9EDF3)),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (widget.liveLabel != null) LensChip(widget.liveLabel!, color: p.changedBright, background: const Color(0xFF0D3B27)),
        ],
      ),
    );
  }

  /// Why the word read last became the register value: two memory bytes,
  /// an arrow, then the high and low register halves.
  Widget _endianExplainer(LensThemeData t) {
    final p = t.palette;
    final s = widget.snapshot;
    final access = s.trace?.operandAccesses.where((x) => x.size == 2).firstOrNull;
    final write = s.trace?.regWrites.firstOrNull;
    return Container(
      padding: EdgeInsets.all(t.px(14)),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.px(12)),
        border: Border.all(color: access == null ? p.border : p.changed, width: t.border),
      ),
      child: access == null
          ? Text(
              'Little-endian: the low byte is stored first. Step a word read or write to see it here.',
              style: t.sans(17, color: p.muted),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'WHY ${write == null ? 'THE WORD' : write.register.label} = ${Fmt.w(access.value)}, NOT ${Fmt.w(((access.bytes[0] << 8) | access.bytes[1]))} — LITTLE-ENDIAN',
                  style: t.sans(15, weight: FontWeight.w700, color: p.changed, spacing: 0.6),
                  overflow: TextOverflow.ellipsis,
                ),
                const Spacer(),
                Row(
                  children: [
                    _byteBox(t, access.bytes[0], Fmt.phys(access.physical), 'low byte first', light: true),
                    SizedBox(width: t.px(8)),
                    _byteBox(t, access.bytes[1], Fmt.phys(access.physical + 1), 'high byte', light: true),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: t.px(12)),
                      child: Text('⟶', style: t.mono(30, color: p.changed)),
                    ),
                    _byteBox(t, access.bytes[1], write == null ? '' : '${write.register.label[0]}H', ''),
                    SizedBox(width: t.px(6)),
                    _byteBox(t, access.bytes[0], write == null ? '' : '${write.register.label[0]}L', ''),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _byteBox(LensThemeData t, int v, String top, String bottom, {bool light = false}) {
    final p = t.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(top, style: t.mono(14, color: p.muted)),
        Container(
          width: t.px(62),
          height: t.px(52),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: light ? p.changedTint : p.ink,
            borderRadius: BorderRadius.circular(t.px(8)),
            border: light ? Border.all(color: p.changed, width: t.emphasis) : null,
          ),
          child: Text(
            Fmt.byte(v),
            style: t.mono(28, weight: FontWeight.w700, color: light ? p.changed : p.panel),
          ),
        ),
        if (bottom.isNotEmpty) Text(bottom, style: t.sans(14, color: p.muted)),
      ],
    );
  }

  /// Schematic (not to scale) map of the 1 MB address space.
  Widget _megabyteMap(LensThemeData t, int marker) {
    final p = t.palette;
    final program = widget.snapshot.program.regions.firstOrNull;
    final programStart = program?.start ?? 0x7000;
    const parts = <(String, int, int)>[('IVT', 0x00000, 0x00400), ('BIOS data', 0x00400, 0x00500)];
    String where(int phys) {
      if (phys < 0x400) return 'interrupt vector table';
      if (phys < 0x500) return 'BIOS data area';
      if (phys >= programStart && phys < programStart + 0x10000) return 'our 64 KB segment';
      if (phys >= 0xA0000 && phys < 0xC0000) return 'video memory';
      if (phys >= 0xF0000) return 'BIOS ROM';
      if (phys >= 0xC0000) return 'ROM / adapters';
      return 'free RAM';
    }

    return Container(
      padding: EdgeInsets.all(t.px(14)),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(t.px(12)),
        border: Border.all(color: p.border, width: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'WHERE ARE WE IN THE 1 MB ADDRESS SPACE?',
                  style: t.sans(15, weight: FontWeight.w700, color: p.muted, spacing: 0.6),
                ),
              ),
              Text(
                '${Fmt.phys(marker)} · ${where(marker)}',
                style: t.mono(15, weight: FontWeight.w700, color: p.physical),
              ),
            ],
          ),
          const Spacer(),
          SizedBox(
            height: t.px(48),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _mapBlock(t, 'IVT', 4, const Color(0xFF344054), marker < 0x500, parts.isNotEmpty),
                _mapBlock(t, 'our 64 KB\n${Fmt.phys(programStart)}', 7, p.physical, where(marker) == 'our 64 KB segment', true),
                _mapBlock(t, 'free RAM', 24, p.subtle, where(marker) == 'free RAM', true, dark: false),
                _mapBlock(t, 'video', 6, const Color(0xFFB54708), where(marker) == 'video memory', true),
                _mapBlock(t, 'ROM / adapters', 8, p.subtle, where(marker) == 'ROM / adapters', true, dark: false),
                _mapBlock(t, 'BIOS', 4, const Color(0xFF344054), where(marker) == 'BIOS ROM', true),
              ],
            ),
          ),
          SizedBox(height: t.px(6)),
          Row(
            children: [
              Text('00000h', style: t.mono(14, color: p.muted)),
              const Spacer(),
              Text('schematic, not to scale', style: t.sans(14, color: p.muted)),
              const Spacer(),
              Text('FFFFFh', style: t.mono(14, color: p.muted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mapBlock(LensThemeData t, String label, int flex, Color color, bool here, bool _, {bool dark = true}) => Expanded(
    flex: flex,
    child: Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        border: here ? Border.all(color: t.palette.changed, width: t.emphasis) : null,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(t.px(4)),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: t.sans(14, weight: FontWeight.w700, color: dark ? const Color(0xFFFFFFFF) : t.palette.ink),
          ),
        ),
      ),
    ),
  );

  Widget _variables(LensThemeData t) {
    final p = t.palette;
    final s = widget.snapshot;
    final touched = s.lastAccess;
    final rows = <(String, int, int, int)>[];
    for (final v in s.program.variables) {
      for (var i = 0; i < v.count && rows.length < 12; i++) {
        final phys = v.physical + i * v.size;
        final value = v.size == 1 ? s.memory.read8(phys) : s.memory.read8(phys) | (s.memory.read8(phys + 1) << 8);
        rows.add((v.count > 1 ? '${v.name}[$i]' : v.name, v.offset + i * v.size, value, v.size == 1 ? 8 : 16));
      }
    }
    final touchedName = s.program.variableAt(touched.isEmpty ? -1 : touched.first);
    return LensPanel(
      title: 'Variables watch',
      trailing: Text('from the symbol table', style: t.sans(14, color: p.muted)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final h in const ['NAME', 'ADDRESS', 'HEX', 'DEC'])
                Expanded(
                  child: Text(
                    h,
                    style: t.sans(14, weight: FontWeight.w700, color: p.muted),
                  ),
                ),
            ],
          ),
          Expanded(
            child: ListView(
              children: [
                for (final (name, offset, value, width) in rows)
                  Builder(
                    builder: (context) {
                      final hot =
                          touched.any((x) => s.program.variableAt(x)?.name == name.split('[').first) &&
                          touched.contains(_physOf(name, offset));
                      return Container(
                        margin: EdgeInsets.only(top: t.px(6)),
                        padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(8)),
                        decoration: BoxDecoration(
                          color: hot ? p.changedTint : p.panel,
                          borderRadius: BorderRadius.circular(t.px(10)),
                          border: Border.all(color: hot ? p.changed : p.border, width: hot ? t.emphasis : t.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(name, style: t.mono(20, weight: FontWeight.w700)),
                            ),
                            Expanded(
                              child: Text(Fmt.seg(offset), style: t.mono(18, color: p.muted)),
                            ),
                            Expanded(
                              child: Text(
                                Fmt.sized(value, width),
                                style: t.mono(20, weight: FontWeight.w700, color: p.addressText),
                              ),
                            ),
                            Expanded(child: Text('$value', style: t.mono(18))),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          if (touchedName != null && s.insight?.line != null)
            Text(
              '${touchedName.name} was used by line ${s.insight!.line}',
              style: t.sans(16, weight: FontWeight.w600, color: p.changed),
            ),
        ],
      ),
    );
  }

  int _physOf(String name, int offset) {
    final v = widget.snapshot.program.variables.where((v) => v.name == name.split('[').first).firstOrNull;
    if (v == null) return -1;
    return v.physical + (offset - v.offset);
  }
}
