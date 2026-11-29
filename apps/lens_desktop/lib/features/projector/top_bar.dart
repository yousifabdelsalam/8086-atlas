import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/material.dart' show Tooltip;
import 'package:flutter/widgets.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../core/app_identity.dart';
import '../chip/chip_controller.dart';
import '../session/presentation/session_controller.dart';
import '../stage/stage_controller.dart';

/// Callbacks the top bar needs from the page.
final class TopBarActions {
  const TopBarActions({
    required this.onSpotlight,
    required this.onStage,
    required this.onChip,
    required this.onTheme,
    required this.onSettings,
    this.onToggleCard,
    this.onChipTheme,
  });

  final VoidCallback onSpotlight;
  final VoidCallback onStage;
  final VoidCallback onChip;
  final VoidCallback onTheme;
  final VoidCallback onSettings;
  final VoidCallback? onToggleCard;

  /// Chip View: switch between the dark stage and light colours.
  final VoidCallback? onChipTheme;
}

/// 72 px ink bar: logo and file, step controls, speed and counter, and the
/// right-hand tools. In Stage Mode the centre becomes the beat bar.
final class ProjectorTopBar extends StatelessWidget {
  const ProjectorTopBar({
    super.key,
    required this.session,
    required this.stage,
    required this.chip,
    required this.fileName,
    required this.dirty,
    required this.problems,
    required this.actions,
    this.cardVisible = true,
    this.chipLight = false,
  });

  final SessionController session;
  final StageController stage;
  final ChipController chip;
  final String fileName;
  final bool dirty;
  final int problems;
  final TopBarActions actions;

  /// Stage Mode caption card currently shown.
  final bool cardVisible;

  /// Chip View currently in light colours.
  final bool chipLight;

  static const speeds = [0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 30.0, 120.0, 1000.0];
  static const animationSpeeds = [0.1, 0.25, 0.5, 1.0, 2.0, 4.0];

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: t.px(44),
          height: t.px(44),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF1A56DB), borderRadius: BorderRadius.circular(t.px(10))),
          child: Text(
            '86',
            style: t.sans(20, weight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
          ),
        ),
        SizedBox(width: t.px(12)),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: t.px(230)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                appName,
                style: t.sans(20, weight: FontWeight.w700, color: p.onTopBar),
              ),
              Text(
                '$fileName${dirty ? ' •' : ''}',
                style: t.sans(14, color: const Color(0xFFD0D5DD)),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        SizedBox(width: t.px(14)),
        chip.active
            ? const LensChip('CHIP VIEW · DATA PATH', color: Color(0xFF0B1220), background: Color(0xFF6CE9A6))
            : stage.active
            ? const LensChip('STAGE MODE', color: Color(0xFF0B1220), background: Color(0xFFFDB022))
            : const LensChip('PROJECTOR MODE', color: Color(0xFF0B1220), background: Color(0xFFFFFFFF)),
      ],
    );
    final settingsButton = Stack(
      clipBehavior: Clip.none,
      children: [
        LensButton(label: 'Settings', dark: true, compact: true, onPressed: actions.onSettings),
        if (problems > 0)
          Positioned(
            right: -t.px(6),
            top: -t.px(6),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: t.px(6), vertical: t.px(1)),
              decoration: BoxDecoration(color: p.lost, borderRadius: BorderRadius.circular(t.px(10))),
              child: Text(
                '$problems',
                style: t.sans(14, weight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
              ),
            ),
          ),
      ],
    );
    // Stage Mode and Chip View need the room for their own controls: only
    // the way out stays on the right.
    final tools = Wrap(
      spacing: t.px(8),
      runSpacing: t.px(8),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (chip.active)
          LensButton(label: 'Exit chip', shortcut: 'Esc', dark: true, compact: true, selected: true, onPressed: actions.onChip)
        else if (stage.active)
          LensButton(label: 'Exit stage', shortcut: 'Esc', dark: true, compact: true, selected: true, onPressed: actions.onStage)
        else ...[
          LensButton(label: 'Spotlight', shortcut: 'M', dark: true, compact: true, onPressed: actions.onSpotlight),
          LensButton(label: 'Chip', shortcut: 'C', dark: true, compact: true, onPressed: actions.onChip),
          LensButton(label: 'Stage', shortcut: 'S', dark: true, compact: true, onPressed: actions.onStage),
          LensButton(label: 'Theme', dark: true, compact: true, onPressed: actions.onTheme),
          settingsButton,
        ],
      ],
    );
    // Brand, controls and tools flow onto a second line when the window (or
    // the zoom) leaves too little room, instead of shrinking the buttons.
    return Container(
      constraints: BoxConstraints(minHeight: t.px(76)),
      padding: EdgeInsets.symmetric(horizontal: t.px(16), vertical: t.px(10)),
      decoration: BoxDecoration(color: p.topBar, borderRadius: BorderRadius.circular(t.px(16))),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: t.px(16),
        runSpacing: t.px(10),
        children: [brand, chip.active ? _chipBar(t) : (stage.active ? _beatBar(t) : _controls(t)), tools],
      ),
    );
  }

  Widget _controls(LensThemeData t) {
    final s = session.snapshot;
    final enabled = session.loaded;
    return Wrap(
      spacing: 0,
      runSpacing: t.px(8),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        LensButton(label: 'Reset', dark: true, onPressed: enabled ? session.reset : null),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Back', shortcut: '← F6', dark: true, onPressed: enabled && s.stepIndex > 0 ? session.stepBack : null),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Step', shortcut: 'F8 →', primary: true, onPressed: enabled ? session.step : null),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Over', shortcut: '⇧F8', dark: true, onPressed: enabled ? session.stepOver : null),
        SizedBox(width: t.px(8)),
        LensButton(
          label: session.running ? 'Pause' : 'Run',
          shortcut: 'F9',
          dark: true,
          selected: session.running,
          onPressed: enabled ? session.toggleRun : null,
        ),
        SizedBox(width: t.px(14)),
        _speed(t, session.stepsPerSecond, (speed) => session.stepsPerSecond = speed),
        SizedBox(width: t.px(14)),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('step', style: t.sans(14, color: const Color(0xFFD0D5DD))),
            Text(
              '${s.stepIndex}${s.totalSteps == null ? '' : ' / ${s.totalSteps}'}',
              style: t.mono(20, weight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _speed(LensThemeData t, double speed, ValueChanged<double> onChanged, {bool animation = false, bool compact = false}) {
    final options = animation ? animationSpeeds : speeds;
    final index = options.indexWhere((v) => v >= speed);
    final readout = Text(
      '${speed < 1 ? speed : speed.round()} step/s',
      textAlign: TextAlign.center,
      style: t.mono(compact ? 13 : 15, weight: FontWeight.w700, color: const Color(0xFFFFFFFF)),
    );
    return Tooltip(
      message: animation ? 'Pace of the explanation animation' : 'Run (F9) speed in steps per second',
      waitDuration: const Duration(milliseconds: 600),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.px(compact ? 6 : 10), vertical: t.px(compact ? 2 : 4)),
        decoration: BoxDecoration(
          color: const Color(0xFF131C2E),
          borderRadius: BorderRadius.circular(t.px(10)),
          border: Border.all(color: const Color(0xFF33415C), width: t.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Speed', style: t.sans(compact ? 13 : 15, color: const Color(0xFFD0D5DD))),
            SizedBox(width: t.px(compact ? 4 : 8)),
            LensButton(
              label: '−',
              dark: true,
              compact: true,
              onPressed: index <= 0 ? null : () => onChanged(options[index - 1]),
            ),
            SizedBox(
              width: t.px(compact ? 82 : 96),
              child: compact ? FittedBox(fit: BoxFit.scaleDown, child: readout) : readout,
            ),
            LensButton(
              label: '+',
              dark: true,
              compact: true,
              onPressed: index < 0 || index >= options.length - 1 ? null : () => onChanged(options[index + 1]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipBar(LensThemeData t) {
    final s = session.snapshot;
    final plan = chip.plan;
    return Wrap(
      spacing: 0,
      runSpacing: t.px(8),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          plan?.instruction ?? '',
          style: t.mono(22, weight: FontWeight.w700, color: const Color(0xFF84ADFF)),
        ),
        SizedBox(width: t.px(14)),
        Text(
          'step ${s.stepIndex}${s.totalSteps == null ? '' : ' / ${s.totalSteps}'}'
          '${plan == null || plan.steps.isEmpty ? '' : ' · ${plan.steps[chip.stepIndex.clamp(0, plan.steps.length - 1)].label}'}',
          style: t.sans(17, color: const Color(0xFFE9EDF3)),
        ),
        SizedBox(width: t.px(16)),
        LensButton(label: 'Next beat', shortcut: 'Space', primary: true, onPressed: chip.next),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Replay flow', dark: true, onPressed: chip.replay),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Reset', dark: true, onPressed: session.loaded ? chip.reset : null),
        SizedBox(width: t.px(8)),
        _speed(t, chip.stepsPerSecond, (speed) => chip.stepsPerSecond = speed, animation: true),
        SizedBox(width: t.px(8)),
        LensButton(label: chipLight ? 'Dark' : 'Light', dark: true, onPressed: actions.onChipTheme),
        SizedBox(width: t.px(8)),
      ],
    );
  }

  Widget _beatBar(LensThemeData t) {
    final beats = stage.beats;
    final s = session.snapshot;
    return Wrap(
      spacing: 0,
      runSpacing: t.px(8),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('step ${s.stepIndex}${s.totalSteps == null ? '' : ' / ${s.totalSteps}'}', style: t.mono(16, color: const Color(0xFFFFFFFF))),
        SizedBox(width: t.px(10)),
        for (var i = 0; i < beats.length; i++) ...[_beatChip(t, i, beats[i]), SizedBox(width: t.px(6))],
        SizedBox(width: t.px(10)),
        LensButton(label: 'Next beat', shortcut: 'Space', primary: true, compact: true, onPressed: stage.next),
        SizedBox(width: t.px(8)),
        LensButton(label: 'Replay', dark: true, compact: true, onPressed: stage.replay),
        SizedBox(width: t.px(8)),
        LensButton(label: cardVisible ? 'Hide card' : 'Show card', shortcut: 'H', dark: true, compact: true, onPressed: actions.onToggleCard),
        SizedBox(width: t.px(8)),
        LensButton(label: stage.auto ? 'Auto ✓' : 'Auto', dark: true, compact: true, selected: stage.auto, onPressed: stage.toggleAuto),
        SizedBox(width: t.px(8)),
        _speed(t, stage.stepsPerSecond, (speed) => stage.stepsPerSecond = speed, animation: true, compact: true),
        SizedBox(width: t.px(8)),
        LensSegmented<MotionLevel>(
          dark: true,
          values: MotionLevel.values,
          selected: stage.motion,
          label: (m) => switch (m) {
            MotionLevel.full => 'Full',
            MotionLevel.quick => 'Quick',
            MotionLevel.off => 'Off',
          },
          onChanged: stage.setMotion,
        ),
      ],
    );
  }

  Widget _beatChip(LensThemeData t, int i, Beat beat) {
    final now = i == stage.beatIndex;
    final done = i < stage.beatIndex;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.px(8), vertical: t.px(6)),
      decoration: BoxDecoration(
        color: now ? const Color(0xFFFFFFFF) : (done ? const Color(0xFF131C2E) : null),
        borderRadius: BorderRadius.circular(t.px(10)),
        border: Border.all(color: const Color(0xFF33415C), width: t.border),
      ),
      child: Text(
        '${i + 1} ${beat.name}',
        style: t.sans(
          14,
          weight: FontWeight.w600,
          color: now ? const Color(0xFF0B1220) : (done ? const Color(0xFFD0D5DD) : const Color(0xFF98A2B3)),
        ),
      ),
    );
  }
}
