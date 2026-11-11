import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/widgets.dart';

import '../anchors/lens_anchor.dart';
import '../model/lens_snapshot.dart';
import '../theme/lens_theme.dart';
import '../widgets/common.dart';

/// Maps a span role to its token colour.
Color roleColor(LensThemeData t, SpanRole role) {
  final p = t.palette;
  return switch (role) {
    SpanRole.plain => p.ink,
    SpanRole.code => p.code,
    SpanRole.changed => p.changed,
    SpanRole.address => p.addressText,
    SpanRole.stack => p.stack,
    SpanRole.physical => p.physical,
  };
}

/// "Instruction insight": what just ran, why, and the numbers behind it.
final class InsightCard extends StatelessWidget {
  const InsightCard({super.key, required this.snapshot, this.onPredict, this.running = false});

  final LensSnapshot snapshot;
  final VoidCallback? onPredict;

  /// Stage Mode is playing this instruction.
  final bool running;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final insight = snapshot.insight;
    final header = insight == null
        ? 'READY'
        : '${running ? 'RUNNING' : 'JUST RAN'}${insight.line == null ? '' : ' · LINE ${insight.line}'}';
    return LensAnchor(
      id: Anchors.insight,
      child: LensPanel(
        title: 'Instruction insight',
        borderColor: insight == null ? null : p.changed,
        borderWidth: insight == null ? null : t.border * 1.4,
        trailing: LensChip(header, color: p.changed, background: p.changedTint),
        child: insight == null ? _empty(t) : _body(context, t, insight),
      ),
    );
  }

  Widget _empty(LensThemeData t) => Align(
    alignment: Alignment.topLeft,
    child: Text(
      snapshot.nextInstruction == null ? 'Assemble a program (F5) to begin.' : 'Press Step (F8) to run ${snapshot.nextInstruction}.',
      style: t.sans(20, color: t.palette.muted),
    ),
  );

  Widget _body(BuildContext context, LensThemeData t, Insight insight) {
    final p = t.palette;
    final parts = insight.instruction.split(' ');
    final mnemonic = parts.first;
    final rest = parts.skip(1).join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$mnemonic ',
                  style: t.mono(34, weight: FontWeight.w700, color: p.code),
                ),
                TextSpan(
                  text: rest,
                  style: t.mono(34, weight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: t.px(6)),
        Text(insight.title, style: t.sans(19, height: 1.3)),
        SizedBox(height: t.px(10)),
        Expanded(
          // The calculation lines are where the ALU "works" in the projector
          // view: Stage Mode flies operands here.
          child: LensAnchor(
            id: Anchors.alu,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (var i = 0; i < insight.lines.length; i++)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.px(8)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: t.px(26),
                          height: t.px(26),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: i == insight.lines.length - 1 ? p.changed : p.ink, shape: BoxShape.circle),
                          child: Text(
                            '${i + 1}',
                            style: t.sans(14, weight: FontWeight.w700, color: p.panel),
                          ),
                        ),
                        SizedBox(width: t.px(10)),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                for (final s in insight.lines[i].spans)
                                  TextSpan(
                                    text: s.text,
                                    style: t.mono(
                                      18,
                                      color: roleColor(t, s.role),
                                      weight: s.role == SpanRole.plain ? FontWeight.w500 : FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final f in insight.flags)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.px(6)),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${f.name} = ${f.value ? 1 : 0}${f.undefined ? ' (undefined)' : ''}: ',
                            style: t.mono(16, weight: FontWeight.w700, color: f.undefined ? p.muted : p.changed),
                          ),
                          TextSpan(
                            text: f.reason,
                            style: t.sans(16, color: p.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                for (final n in insight.notes)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.px(6)),
                    child: Text('⚠ $n', style: t.sans(16, color: p.lost)),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: t.px(6)),
        Wrap(
          spacing: t.px(8),
          runSpacing: t.px(6),
          children: [
            LensChip('bytes ${insight.bytes}', mono: true, bold: false),
            if (insight.modrm != null) LensChip('ModRM ${insight.modrm}', mono: true, bold: false),
            LensChip(insight.addressingMode, bold: false),
          ],
        ),
        Container(
          margin: EdgeInsets.only(top: t.px(10)),
          padding: EdgeInsets.only(top: t.px(10)),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: p.border, width: t.border),
            ),
          ),
          child: Row(
            children: [
              Text(
                'NEXT ',
                style: t.sans(16, weight: FontWeight.w700, color: p.code, spacing: 0.6),
              ),
              Expanded(
                child: Text(
                  snapshot.nextInstruction ?? '—',
                  style: t.mono(20, weight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onPredict != null) LensButton(label: 'Ask class to predict', onPressed: onPredict, compact: true),
            ],
          ),
        ),
      ],
    );
  }
}
