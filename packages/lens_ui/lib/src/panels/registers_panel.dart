import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';

/// CPU registers: general purpose (with H/L bytes), pointer & index, and the
/// three segment:offset pairs with their physical addresses.
final class RegistersPanel extends StatelessWidget {
  const RegistersPanel({super.key, required this.snapshot, this.compact = false});

  final LensSnapshot snapshot;
  final bool compact;

  static const _roles = {
    CpuRegister.ax: 'Accumulator',
    CpuRegister.bx: 'Base',
    CpuRegister.cx: 'Count',
    CpuRegister.dx: 'Data',
    CpuRegister.sp: 'stack ptr',
    CpuRegister.bp: 'base ptr',
    CpuRegister.si: 'source idx',
    CpuRegister.di: 'dest idx',
  };

  @override
  Widget build(BuildContext context) {
    if (snapshot.is64) return _build64(context);
    final t = LensTheme.of(context);
    final p = t.palette;
    final gap = t.px(12);
    return LensPanel(
      title: 'CPU registers',
      trailing: Wrap(
        spacing: t.px(8),
        runSpacing: t.px(4),
        alignment: WrapAlignment.end,
        children: [
          LensChip('CHANGED', color: p.changed, background: p.changedTint),
          LensChip('USED FOR ADDRESS', color: p.addressText, background: p.addressTint),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _caption(
                  t,
                  snapshot.is386
                      ? 'GENERAL PURPOSE — 32-bit with byte and word aliases'
                      : 'GENERAL PURPOSE — 16-bit, split into High / Low bytes',
                ),
                Row(
                  children: [
                    Expanded(child: _general(context, CpuRegister.ax)),
                    SizedBox(width: gap),
                    Expanded(child: _general(context, CpuRegister.bx)),
                  ],
                ),
                SizedBox(height: gap),
                Row(
                  children: [
                    Expanded(child: _general(context, CpuRegister.cx)),
                    SizedBox(width: gap),
                    Expanded(child: _general(context, CpuRegister.dx)),
                  ],
                ),
                SizedBox(height: gap),
                _caption(t, 'POINTER & INDEX'),
                Row(
                  children: [
                    for (final r in const [CpuRegister.sp, CpuRegister.bp, CpuRegister.si, CpuRegister.di]) ...[
                      Expanded(child: _pointer(context, r)),
                      if (r != CpuRegister.di) SizedBox(width: gap),
                    ],
                  ],
                ),
                SizedBox(height: gap),
                Row(
                  children: [
                    Expanded(child: _caption(t, 'SEGMENT : OFFSET → PHYSICAL (seg × 10h + offset)')),
                    Padding(
                      padding: EdgeInsets.only(bottom: t.px(6)),
                      child: Row(
                        children: [
                          Text('ES ', style: t.mono(15, color: t.palette.muted)),
                          LensAnchor(
                            id: Anchors.reg(CpuRegister.es),
                            child: Text(Fmt.seg(snapshot.registers.seg(SegReg.es)), style: t.mono(16, weight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                _pairs(context),
              ],
            ),
          );
        },
      ),
    );
  }

  // ------------------------------------------------------- x86-64 (64-bit)

  /// Display order: the classic eight, then R8–R15.
  static final List<CpuRegister> _order64 = [
    CpuRegister.ax, CpuRegister.bx, CpuRegister.cx, CpuRegister.dx, //
    CpuRegister.si, CpuRegister.di, CpuRegister.bp, CpuRegister.sp,
    for (final r in Reg16.values.where((r) => r.isNew)) r.register,
  ];

  Widget _build64(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final gap = t.px(8);
    final ea = snapshot.trace?.effectiveAddress;
    return LensPanel(
      title: 'CPU registers',
      trailing: Wrap(
        spacing: t.px(8),
        runSpacing: t.px(4),
        alignment: WrapAlignment.end,
        children: [
          LensChip('CHANGED', color: p.changed, background: p.changedTint),
          LensChip('USED FOR ADDRESS', color: p.addressText, background: p.addressTint),
        ],
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _caption(t, 'GENERAL PURPOSE — 64-bit; EAX / AX / AL are its low 32 / 16 / 8 bits'),
            for (var i = 0; i < _order64.length; i += 2) ...[
              Row(
                children: [
                  Expanded(child: _reg64(context, _order64[i])),
                  SizedBox(width: gap),
                  Expanded(child: _reg64(context, _order64[i + 1])),
                ],
              ),
              SizedBox(height: t.px(5)),
            ],
            SizedBox(height: t.px(4)),
            _caption(t, 'RIP · ADDRESS · RSP — flat memory (no segments in 64-bit mode)'),
            Row(
              children: [
                _tile64(context, Anchors.pairCode, 'RIP', 'next instr.', p.code, p.codeTint, BigInt.from(snapshot.registers.ip)),
                SizedBox(width: t.px(10)),
                _tile64(context, Anchors.pairData, 'ADDRESS', 'data access', p.address, p.addressTint, ea == null ? null : BigInt.from(ea)),
                SizedBox(width: t.px(10)),
                _tile64(context, Anchors.pairStack, 'RSP', 'stack top', p.stack, p.stackTint, snapshot.value64(CpuRegister.sp)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static const _roles64 = {
    CpuRegister.ax: 'accumulator',
    CpuRegister.bx: 'base',
    CpuRegister.cx: 'count',
    CpuRegister.dx: 'data',
    CpuRegister.sp: 'stack ptr',
    CpuRegister.bp: 'base ptr',
    CpuRegister.si: 'source idx',
    CpuRegister.di: 'dest idx',
  };

  /// One 64-bit register on a single line, so all sixteen fit: the name,
  /// then the upper half muted and the lower 32 bits (EAX…) bold. The border
  /// says CHANGED (green) or USED FOR ADDRESS (amber), as in the legend.
  Widget _reg64(BuildContext context, CpuRegister r) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final s = _state(t, r);
    final hex = Fmt.qword(snapshot.value64(r));
    final isSp = r == CpuRegister.sp;
    return Semantics(
      label: '${snapshot.registerLabel(r)} ${_roles64[r] ?? 'general'} $hex',
      child: LensAnchor(
        id: Anchors.reg(r),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(4)),
          decoration: BoxDecoration(
            color: s.background,
            borderRadius: BorderRadius.circular(t.px(10)),
            border: Border.all(color: isSp && s.chip == null ? p.stack.withValues(alpha: 0.5) : s.border, width: s.width),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                SizedBox(
                  width: t.px(52),
                  child: Text(snapshot.registerLabel(r), style: t.mono(19, weight: FontWeight.w700)),
                ),
                Text(hex.substring(0, 8), style: t.mono(19, color: p.muted)),
                SizedBox(width: t.px(4)),
                LensAnchor(
                  id: Anchors.regPart(r, RegPart.low),
                  child: Text(hex.substring(8), style: t.mono(19, weight: FontWeight.w700, color: isSp ? p.stack : null)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile64(BuildContext context, String id, String label, String note, Color color, Color tint, BigInt? value) {
    final t = LensTheme.of(context);
    final p = t.palette;
    return Expanded(
      child: LensAnchor(
        id: id,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(6)),
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(t.px(12)),
            border: Border.all(color: color.withValues(alpha: 0.6), width: t.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    label,
                    style: t.mono(18, weight: FontWeight.w700, color: color),
                  ),
                  SizedBox(width: t.px(6)),
                  Expanded(
                    child: Text(
                      note,
                      style: t.sans(13, color: p.muted),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value == null ? '----------------' : Fmt.qword(value),
                  style: t.mono(20, weight: FontWeight.w700, color: p.physical),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _caption(LensThemeData t, String text) => Padding(
    padding: EdgeInsets.only(bottom: t.px(6)),
    child: Text(
      text,
      style: t.sans(14, weight: FontWeight.w700, color: t.palette.muted, spacing: 0.8),
    ),
  );

  ({Color border, double width, Color background, Widget? chip}) _state(LensThemeData t, CpuRegister r) {
    final p = t.palette;
    final changed = snapshot.changed[r];
    if (changed != null && changed.changed) {
      return (
        border: p.changed,
        width: t.emphasis,
        background: p.changedTint,
        chip: LensChip(
          'CHANGED · was ${changed.part == RegPart.doubleword ? Fmt.dword(changed.oldValue) : Fmt.seg(changed.oldValue)}',
          color: p.changed,
          background: p.panel.withValues(alpha: 0.7),
          maxLines: 2,
        ),
      );
    }
    if (snapshot.addressRole.contains(r)) {
      return (
        border: p.address,
        width: t.emphasis,
        background: p.addressTint,
        chip: LensChip('USED FOR ADDRESS', color: p.addressText, background: p.panel.withValues(alpha: 0.7), maxLines: 2),
      );
    }
    return (border: p.border, width: t.border, background: p.panel, chip: null);
  }

  Widget _general(BuildContext context, CpuRegister r) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final value = snapshot.registers[r];
    final s = _state(t, r);
    final letter = r.label[0];
    final wide = snapshot.is386;
    final full = wide ? snapshot.registerValue(r) : value;
    final valueSize = wide ? (compact ? 22.0 : 26.0) : (compact ? 28.0 : 32.0);
    Widget byteBox(String name, int v, RegPart part) => Expanded(
      child: LensAnchor(
        id: Anchors.regPart(r, part),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(1)),
          decoration: BoxDecoration(color: p.subtle.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(t.px(8))),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(name, style: t.mono(14, color: p.muted)),
                SizedBox(width: t.px(8)),
                Text(Fmt.byte(v), style: t.mono(valueSize, weight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
    return LensAnchor(
      id: Anchors.reg(r),
      child: Container(
        padding: EdgeInsets.fromLTRB(t.px(12), t.px(8), t.px(12), t.px(8)),
        decoration: BoxDecoration(
          color: s.background,
          borderRadius: BorderRadius.circular(t.px(12)),
          border: Border.all(color: s.border, width: s.width),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(snapshot.registerLabel(r), style: t.mono(26, weight: FontWeight.w700)),
                SizedBox(width: t.px(8)),
                Flexible(
                  child: Text(
                    _roles[r]!,
                    style: t.sans(15, color: p.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (s.chip != null) ...[
                  SizedBox(width: t.px(6)),
                  Expanded(
                    flex: 2,
                    child: Align(alignment: Alignment.centerRight, child: s.chip),
                  ),
                ],
              ],
            ),
            SizedBox(height: t.px(4)),
            Row(
              children: [
                if (wide) ...[
                  // 80386: the upper 16 bits (no byte names), shaded like
                  // the upper half of a 64-bit register.
                  Expanded(
                    flex: 2,
                    child: Container(
                      padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(1)),
                      decoration: BoxDecoration(color: p.subtle.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(t.px(8))),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text('31–16', style: t.mono(12, color: p.muted)),
                            SizedBox(width: t.px(8)),
                            Text(Fmt.seg(full >> 16), style: t.mono(valueSize, weight: FontWeight.w700, color: p.muted)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: t.px(8)),
                ],
                byteBox('${letter}H', value >> 8, RegPart.high),
                SizedBox(width: t.px(8)),
                byteBox('${letter}L', value & 0xFF, RegPart.low),
              ],
            ),
            SizedBox(height: t.px(4)),
            Text(
              wide ? '${Fmt.dword(full)}h · dec $full' : 'dec $value · ${_binary(value)}',
              style: t.mono(14, color: p.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  static String _binary(int v) {
    final b = v.toRadixString(2).padLeft(16, '0');
    return '${b.substring(0, 4)} ${b.substring(4, 8)} ${b.substring(8, 12)} ${b.substring(12)}';
  }

  Widget _pointer(BuildContext context, CpuRegister r) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final s = _state(t, r);
    final isSp = r == CpuRegister.sp;
    return LensAnchor(
      id: Anchors.reg(r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.px(12), vertical: t.px(6)),
        decoration: BoxDecoration(
          color: s.background,
          borderRadius: BorderRadius.circular(t.px(12)),
          border: Border.all(color: isSp && s.chip == null ? p.stack.withValues(alpha: 0.5) : s.border, width: s.width),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(snapshot.registerLabel(r), style: t.mono(22, weight: FontWeight.w700)),
                SizedBox(width: t.px(6)),
                Flexible(
                  child: Text(
                    s.chip == null ? _roles[r]! : (snapshot.changed[r] == null ? 'ADDRESS' : 'CHANGED'),
                    style: s.chip == null ? t.sans(14, color: p.muted) : t.sans(14, weight: FontWeight.w700, color: s.border),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Text(
              snapshot.is386 ? Fmt.dword(snapshot.registerValue(r)) : Fmt.seg(snapshot.registers[r]),
              style: t.mono(snapshot.is386 ? 20 : (compact ? 24 : 28), weight: FontWeight.w700, color: isSp ? p.stack : null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pairs(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final r = snapshot.registers;
    final access = snapshot.trace?.operandAccesses.firstOrNull;
    final dsSeg = access?.segmentRegister ?? SegReg.ds;
    final ea = snapshot.trace?.effectiveAddress;
    Widget pair(String id, String label, String note, Color color, Color tint, SegReg seg, int? offset, CpuRegister segRegister) {
      final segValue = r.seg(seg);
      final phys = offset == null ? null : physicalAddress(segValue, offset);
      return Expanded(
        child: LensAnchor(
          id: id,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: t.px(12), vertical: t.px(6)),
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(t.px(12)),
              border: Border.all(color: color.withValues(alpha: 0.6), width: t.border),
            ),
            child: Semantics(
              label: '$label $note',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: t.mono(22, weight: FontWeight.w700, color: color),
                      ),
                      SizedBox(width: t.px(8)),
                      Expanded(
                        child: Text(
                          note,
                          style: t.sans(14, color: p.muted),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        LensAnchor(
                          id: Anchors.reg(segRegister),
                          child: Text(Fmt.seg(segValue), style: t.mono(26, weight: FontWeight.w700)),
                        ),
                        Text(':${offset == null ? '----' : Fmt.seg(offset)}', style: t.mono(26, weight: FontWeight.w700)),
                        Text(' → ', style: t.mono(20, color: p.muted)),
                        Text(
                          phys == null ? '-----h' : Fmt.phys(phys),
                          style: t.mono(24, weight: FontWeight.w700, color: p.physical),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            pair(Anchors.pairCode, 'CS:IP', 'next instr.', p.code, p.codeTint, SegReg.cs, r.ip, CpuRegister.cs),
            SizedBox(width: t.px(10)),
            pair(
              Anchors.pairData,
              '${dsSeg.label}:EA',
              'data read',
              p.address,
              p.addressTint,
              dsSeg,
              ea,
              dsSeg == SegReg.ds ? CpuRegister.ds : dsSeg.register,
            ),
            SizedBox(width: t.px(10)),
            pair(Anchors.pairStack, 'SS:SP', 'stack top', p.stack, p.stackTint, SegReg.ss, r.get16(Reg16.sp), CpuRegister.ss),
          ],
        ),
      ],
    );
  }
}

/// The nine flags; a set flag is ink-filled, a just-changed flag is outlined
/// green with its own label.
final class FlagsStrip extends StatelessWidget {
  const FlagsStrip({super.key, required this.snapshot});
  final LensSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final changed = snapshot.pendingFlags ? 0 : (snapshot.trace?.flags.changed ?? 0);
    return LensPanel(
      title: 'Flags',
      trailing: Text(
        changed == 0 ? 'unchanged by last instruction' : 'green = just changed',
        style: t.sans(14, color: changed == 0 ? p.muted : p.changed),
      ),
      child: LensAnchor(
        id: Anchors.flagsStrip,
        child: Row(
          children: [
            for (final f in Flag.displayOrder) ...[
              Expanded(
                child: LensAnchor(
                  id: Anchors.flag(f.name),
                  child: Container(
                    decoration: BoxDecoration(
                      color: snapshot.registers.flag(f.mask) ? p.ink : p.panel,
                      borderRadius: BorderRadius.circular(t.px(10)),
                      border: Border.all(
                        color: changed & f.mask != 0 ? p.changed : p.border,
                        width: changed & f.mask != 0 ? t.emphasis : t.border,
                      ),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: t.px(4), horizontal: t.px(4)),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              f.name,
                              style: t.mono(20, weight: FontWeight.w700, color: snapshot.registers.flag(f.mask) ? p.panel : p.ink),
                            ),
                            Text(
                              snapshot.registers.flag(f.mask) ? '1' : '0',
                              style: t.mono(18, color: snapshot.registers.flag(f.mask) ? p.panel : p.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (f.name != 'CF') SizedBox(width: t.px(6)),
            ],
          ],
        ),
      ),
    );
  }
}
