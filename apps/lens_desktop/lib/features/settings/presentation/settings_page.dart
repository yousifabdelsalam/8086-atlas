import 'package:emu_core/emu_core.dart';
import 'package:flutter/material.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../../core/app_identity.dart';
import '../../../core/di/app_scope.dart';
import '../../diagnostics/diagnostics_terminal.dart';
import '../domain/app_settings.dart';
import 'settings_controller.dart';
import 'settings_preview.dart';

enum SettingsTab { appearance, diagnostics, about }

/// Settings: appearance and motion, the diagnostics terminal, and the key map.
final class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.onClose, required this.onOpenTutorial, this.initialTab = SettingsTab.appearance});

  final VoidCallback onClose;
  final VoidCallback onOpenTutorial;
  final SettingsTab initialTab;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

final class _SettingsPageState extends State<SettingsPage> {
  late SettingsTab _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final t = LensTheme.of(context);
    final p = t.palette;
    return Container(
      color: p.canvas,
      padding: EdgeInsets.all(t.px(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: t.px(20), vertical: t.px(12)),
            decoration: BoxDecoration(color: p.topBar, borderRadius: BorderRadius.circular(t.px(16))),
            child: Row(
              children: [
                LensButton(label: '‹ Back', shortcut: 'Esc', dark: true, onPressed: widget.onClose),
                SizedBox(width: t.px(20)),
                Text(
                  'Settings',
                  style: t.sans(26, weight: FontWeight.w700, color: p.onTopBar),
                ),
                SizedBox(width: t.px(30)),
                LensSegmented<SettingsTab>(
                  dark: true,
                  values: SettingsTab.values,
                  selected: _tab,
                  label: (v) => switch (v) {
                    SettingsTab.appearance => 'Appearance & motion',
                    SettingsTab.diagnostics => 'Diagnostics',
                    SettingsTab.about => 'Keys & about',
                  },
                  onChanged: (v) => setState(() => _tab = v),
                ),
              ],
            ),
          ),
          SizedBox(height: t.px(16)),
          Expanded(
            child: LensPanel(
              padding: EdgeInsets.all(t.px(20)),
              child: switch (_tab) {
                SettingsTab.appearance => GuideControls.active(context) ? const _PracticeAppearance() : const _AppearanceTab(),
                SettingsTab.diagnostics => DiagnosticsTerminal(
                  store: services.logStore,
                  logger: services.logger.child('diagnostics'),
                  logFolder: services.platform.logFolder,
                  onSave: GuideControls.active(context) ? (_, _) async => false : services.platform.saveText,
                  onOpenFolder: GuideControls.active(context) || services.platform.logFolder == null ? null : services.platform.revealLogs,
                  initialLevel: services.settings.settings.terminalLevel,
                ),
                SettingsTab.about => _AboutTab(onOpenTutorial: widget.onOpenTutorial),
              },
            ),
          ),
        ],
      ),
    );
  }
}

final class _PracticeAppearance extends StatelessWidget {
  const _PracticeAppearance();

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).settings;
    return LayoutBuilder(
      builder: (context, box) {
        final preview = ListenableBuilder(
          listenable: controller,
          builder: (context, _) => SettingsPreview(settings: controller.settings),
        );
        if (box.maxWidth >= 720) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(flex: 2, child: _AppearanceTab()),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(height: box.maxHeight.clamp(0, 285), child: preview),
              ),
            ],
          );
        }
        return Column(
          children: [
            SizedBox(height: box.maxHeight * 0.38, child: preview),
            const SizedBox(height: 8),
            const Expanded(child: _AppearanceTab()),
          ],
        );
      },
    );
  }
}

final class _AppearanceTab extends StatelessWidget {
  const _AppearanceTab();

  Future<void> _toggleLayoutLock(BuildContext context, SettingsController controller) async {
    if (controller.settings.layoutLocked) {
      controller.update((s) => s.copyWith(layoutLocked: false));
      return;
    }
    final practicing = GuideControls.active(context);
    final save = await showDialog<bool>(
      context: context,
      builder: (context) {
        final saveButton = FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save and lock'));
        return AlertDialog(
          title: const Text('Save this layout?'),
          content: const Text('Save the current panel positions, sizes and visibility for the next time you open Atlas.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep editing')),
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Discard and lock')),
            practicing ? GuideHighlight(child: saveButton) : saveButton,
          ],
        );
      },
    );
    if (save != null && context.mounted) {
      controller.finishLayoutEditing(save: save);
      if (save) GuideControls.report(context, 'Save and lock');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).settings;
    final t = LensTheme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final s = controller.settings;
        Widget row(String label, String help, Widget control) => Padding(
          padding: EdgeInsets.only(bottom: t.px(22)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: t.px(360),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: t.sans(20, weight: FontWeight.w700)),
                    Text(help, style: t.sans(15, color: t.palette.muted)),
                  ],
                ),
              ),
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: control),
              ),
            ],
          ),
        );
        final rows = [
          row(
            'Processor',
            'Changing processor reassembles the current source and starts at step zero. The 80386 lesson mode provides 32-bit integer instructions in real mode. x86-64 runs a flat 64-bit program (ORG 100h) with RAX…R15, as a Core i9 does in 64-bit mode.',
            LensSegmented<CpuModel>(
              values: CpuModel.values,
              selected: s.cpuModel,
              label: (model) => switch (model) {
                CpuModel.i8086 => '8086',
                CpuModel.i80386 => '80386 (real mode subset)',
                CpuModel.x64 => 'x86-64 · Core i9 (64-bit)',
              },
              onChanged: (model) => controller.update((settings) => settings.copyWith(cpuModel: model)),
            ),
          ),
          row(
            'Panels',
            'Click an unlocked panel to select it. Drag its blue grip to move it or its edges to resize it. '
                'The controls below the panels can move, zoom, or hide the selection.',
            Wrap(
              spacing: t.px(8),
              runSpacing: t.px(8),
              children: [
                for (final panel in MainPanel.values)
                  LensButton(
                    label: '${s.shows(panel) ? '✓' : '○'}  ${panel.label}',
                    guideId: 'visibility:${panel.label}',
                    compact: true,
                    selected: s.shows(panel),
                    onPressed: () => controller.update((x) => x.toggle(panel)),
                  ),
                LensButton(
                  label: 'Show all',
                  compact: true,
                  onPressed: s.hiddenPanels.isEmpty ? null : () => controller.update((x) => x.showAll()),
                ),
              ],
            ),
          ),
          row(
            'Panel layout',
            'Arrange now resets the grid. Auto-arrange updates the grid when panels are shown or hidden. '
                'Use Ctrl+Z or Ctrl+Shift+Z in the projector view to undo or redo layout edits before locking.',
            Wrap(
              spacing: t.px(8),
              runSpacing: t.px(8),
              children: [
                LensButton(label: 'Arrange now', compact: true, onPressed: () => controller.update((x) => x.arranged())),
                LensButton(
                  label: s.autoArrange ? 'Auto-arrange: on' : 'Auto-arrange: off',
                  compact: true,
                  selected: s.autoArrange,
                  onPressed: () =>
                      controller.update((x) => x.autoArrange ? x.copyWith(autoArrange: false) : x.arranged().copyWith(autoArrange: true)),
                ),
                LensButton(
                  label: s.layoutLocked ? 'Unlock layout' : 'Lock layout',
                  compact: true,
                  selected: s.layoutLocked,
                  onPressed: () => _toggleLayoutLock(context, controller),
                ),
              ],
            ),
          ),
          row(
            'Stage Mode card',
            'The explanation card in Stage Mode. You can also resize it with its corner handle and hide it with H.',
            Row(
              children: [
                LensButton(
                  label: s.stageCardVisible ? 'Shown' : 'Hidden',
                  compact: true,
                  selected: s.stageCardVisible,
                  onPressed: () => controller.update((x) => x.copyWith(stageCardVisible: !x.stageCardVisible)),
                ),
                SizedBox(width: t.px(16)),
                LensButton(
                  label: '−',
                  guideId: 'card −',
                  compact: true,
                  onPressed: s.stageCardScale <= StageOverlay.minCardScale
                      ? null
                      : () => controller.update((x) => x.copyWith(stageCardScale: x.stageCardScale - 0.1)),
                ),
                SizedBox(width: t.px(12)),
                Text('${(s.stageCardScale * 100).round()} %', style: t.mono(22, weight: FontWeight.w700)),
                SizedBox(width: t.px(12)),
                LensButton(
                  label: '+',
                  guideId: 'card +',
                  compact: true,
                  onPressed: s.stageCardScale >= StageOverlay.maxCardScale
                      ? null
                      : () => controller.update((x) => x.copyWith(stageCardScale: x.stageCardScale + 0.1)),
                ),
              ],
            ),
          ),
          row(
            'Theme',
            'Projector Light is tuned for washed-out projectors.',
            LensSegmented<LensThemeKind>(
              values: LensThemeKind.values,
              selected: s.theme,
              label: (k) => switch (k) {
                LensThemeKind.projectorLight => 'Projector Light',
                LensThemeKind.labDark => 'Lab Dark',
                LensThemeKind.highContrast => 'High Contrast',
              },
              onChanged: controller.setTheme,
            ),
          ),
          row(
            'Text size',
            'All panels together (Ctrl + / Ctrl − anywhere); a panel that no longer fits scrolls. Each panel also '
                'has its own A− / A+ on its handle, and the code has one at the bottom of the source panel.',
            Wrap(
              spacing: t.px(12),
              runSpacing: t.px(8),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LensButton(
                  label: '−',
                  guideId: 'zoom −',
                  compact: true,
                  onPressed: s.zoom <= AppSettings.minZoom ? null : () => controller.zoomBy(-0.1),
                ),
                Text('${(s.zoom * 100).round()} %', style: t.mono(22, weight: FontWeight.w700)),
                LensButton(
                  label: '+',
                  guideId: 'zoom +',
                  compact: true,
                  onPressed: s.zoom >= AppSettings.maxZoom ? null : () => controller.zoomBy(0.1),
                ),
                LensButton(
                  label: 'Reset every panel',
                  compact: true,
                  onPressed: s.panelZoom.isEmpty && s.zoom == 1.0 && s.codeZoom == 1.0
                      ? null
                      : () => controller.update((x) => x.copyWith(zoom: 1.0, codeZoom: 1.0, panelZoom: const {})),
                ),
              ],
            ),
          ),
          row(
            'Editor font weight',
            'Choose a stroke weight for the editor and assembled source listing.',
            Wrap(
              spacing: t.px(12),
              runSpacing: t.px(8),
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LensSegmented<EditorFontWeight>(
                  values: EditorFontWeight.values,
                  selected: s.editorFontWeight,
                  label: (w) => w.label,
                  guideId: (w) => 'editor font:${w.label}',
                  onChanged: (w) => controller.update((x) => x.copyWith(editorFontWeight: w)),
                ),
                Text('MOV AX, 1234H', style: t.copyWith(codeWeight: s.editorFontWeight.weight).mono(22)),
              ],
            ),
          ),
          row(
            'Text weight',
            'Thicker text is easier to read from the back of the room.',
            LensSegmented<TextWeight>(
              values: TextWeight.values,
              selected: s.textWeight,
              label: (w) => w.label,
              onChanged: (w) => controller.update((x) => x.copyWith(textWeight: w)),
            ),
          ),
          row(
            'Text colour',
            'Colour of normal text. Coloured labels (changed, address, stack) keep their own colours, because '
                'each one has a meaning.',
            Wrap(
              spacing: t.px(8),
              runSpacing: t.px(8),
              children: [
                for (final (name, argb) in _textColours(s.theme))
                  _Swatch(
                    name: name,
                    colour: argb == null ? LensPalette.of(s.theme).ink : Color(argb),
                    selected: s.textColor == argb,
                    onTap: () => controller.update((x) => x.copyWith(textColor: argb)),
                  ),
              ],
            ),
          ),
          row(
            'Stack and screen',
            'When the program prints: stay on the stack (a dot marks the Screen tab) or switch to the screen.',
            LensSegmented<bool>(
              values: const [false, true],
              selected: s.autoScreen,
              label: (v) => v ? 'Switch to the screen' : 'Stay on the stack',
              onChanged: (v) => controller.update((x) => x.copyWith(autoScreen: v)),
            ),
          ),
          row(
            'Stage Mode motion',
            'Full: every beat with flights. Quick: Address and Result only. Off: no movement.',
            LensSegmented<MotionLevel>(
              values: MotionLevel.values,
              selected: s.motion,
              label: (m) => switch (m) {
                MotionLevel.full => 'Full',
                MotionLevel.quick => 'Quick',
                MotionLevel.off => 'Off',
              },
              onChanged: (m) => controller.update((x) => x.copyWith(motion: m)),
            ),
          ),
          row(
            'Lite mode',
            'For weak classroom GPUs. Auto switches on when frames take over 20 ms for 2 s.',
            Row(
              children: [
                LensSegmented<LiteSetting>(
                  values: LiteSetting.values,
                  selected: s.lite,
                  label: (l) => switch (l) {
                    LiteSetting.auto => 'Auto',
                    LiteSetting.on => 'On',
                    LiteSetting.off => 'Off',
                  },
                  onChanged: (l) => controller.update((x) => x.copyWith(lite: l)),
                ),
                SizedBox(width: t.px(14)),
                LensChip(
                  controller.liteActive ? 'LITE ACTIVE' : 'FULL EFFECTS',
                  color: controller.liteActive ? t.palette.addressText : t.palette.changed,
                  background: controller.liteActive ? t.palette.addressTint : t.palette.changedTint,
                ),
              ],
            ),
          ),
          row(
            'Terminal level',
            'What the diagnostics terminal shows when it opens.',
            LensSegmented<LogLevel>(
              values: LogLevel.values,
              selected: s.terminalLevel,
              label: (l) => l.name,
              onChanged: (l) => controller.update((x) => x.copyWith(terminalLevel: l)),
            ),
          ),
        ];
        // Mount every row in the practice session so an offscreen target
        // can scroll into view when its instruction becomes active.
        return GuideControls.active(context)
            ? SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
              )
            : ListView(children: rows);
      },
    );
  }
}

final class _AboutTab extends StatelessWidget {
  const _AboutTab({required this.onOpenTutorial});

  final VoidCallback onOpenTutorial;

  static const keys = [
    ('Ctrl + E / F5', 'Assemble and leave the editor'),
    ('→ / F8 / PageDown', 'Step forward (Stage: next beat · Chip: next movement)'),
    ('Shift + → / Shift + F8', 'Step over CALL / INT'),
    ('← / F6 / PageUp', 'Step back (Stage / Chip: previous beat)'),
    ('F9', 'Run / pause'),
    ('Space', 'Next beat (Stage Mode / Chip View)'),
    ('S', 'Stage Mode'),
    ('H', 'Stage Mode: hide / show the explanation card'),
    ('M', 'Memory & Stack Spotlight'),
    ('C', 'Chip View (data path)'),
    ('Esc', 'Back to full view'),
    ('B', 'Blank the projector'),
    ('Ctrl + / Ctrl −', 'Zoom'),
    ('Ctrl + Z / Ctrl + Shift + Z', 'Undo / redo layout edits while unlocked'),
    ('F2', 'Breakpoint on the next line'),
    ('Ctrl + O / Ctrl + S', 'Open / save'),
    ('E', 'Edit the program'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final services = AppScope.of(context);
    return ListView(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: LensButton(label: 'Arabic tutorial', compact: true, onPressed: onOpenTutorial),
        ),
        SizedBox(height: t.px(16)),
        Text('Keyboard', style: t.sans(22, weight: FontWeight.w700)),
        SizedBox(height: t.px(10)),
        for (final (k, v) in keys)
          Padding(
            padding: EdgeInsets.symmetric(vertical: t.px(4)),
            child: Row(
              children: [
                SizedBox(width: t.px(260), child: LensChip(k, mono: true)),
                Text(v, style: t.sans(18)),
              ],
            ),
          ),
        SizedBox(height: t.px(24)),
        Text('About', style: t.sans(22, weight: FontWeight.w700)),
        SizedBox(height: t.px(8)),
        Text(
          '$appName $appVersion. Works fully offline: no network access, no telemetry, no updates.\n'
          '${services.platform.storageNote}\n'
          'Free and open source: $appCopyright. Released under the $appLicense.\n'
          'Source code, downloads and issue reports: $appSource\n'
          'Fonts: IBM Plex Sans and JetBrains Mono (SIL Open Font License 1.1).',
          style: t.sans(17, color: t.palette.muted, height: 1.5),
        ),
      ],
    );
  }
}

/// Text colours that read well on each theme ("Theme" = the theme's own).
List<(String, int?)> _textColours(LensThemeKind theme) => theme == LensThemeKind.labDark
    ? const [
        ('Theme', null),
        ('White', 0xFFFFFFFF),
        ('Yellow', 0xFFFDE272),
        ('Mint', 0xFFA6F4C5),
        ('Cyan', 0xFFA5F3FC),
        ('Pink', 0xFFFBCFE8),
      ]
    : const [
        ('Theme', null),
        ('Black', 0xFF000000),
        ('Navy', 0xFF0B2A6F),
        ('Green', 0xFF054F31),
        ('Maroon', 0xFF7A271A),
        ('Purple', 0xFF42307D),
      ];

/// One choice of text colour: a dot of the colour and its name.
final class _Swatch extends StatelessWidget {
  const _Swatch({required this.name, required this.colour, required this.selected, required this.onTap});

  final String name;
  final Color colour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = LensPalette.of(t.kind);
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: t.px(10), vertical: t.px(6)),
          decoration: BoxDecoration(
            color: p.panel,
            borderRadius: BorderRadius.circular(t.px(10)),
            border: Border.all(color: selected ? p.code : p.border, width: selected ? t.emphasis : t.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: t.px(18),
                height: t.px(18),
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.border),
                ),
              ),
              SizedBox(width: t.px(8)),
              Text(
                name,
                style: t.sans(15, weight: FontWeight.w600, color: colour),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
