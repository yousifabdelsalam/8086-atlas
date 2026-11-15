import 'package:flutter/material.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../../core/di/app_scope.dart';
import '../../diagnostics/diagnostics_terminal.dart';
import '../domain/app_settings.dart';

enum SettingsTab { appearance, diagnostics, about }

/// Settings: appearance and motion, the diagnostics terminal, and the key map.
final class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.onClose, this.initialTab = SettingsTab.appearance});

  final VoidCallback onClose;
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
                SettingsTab.appearance => const _AppearanceTab(),
                SettingsTab.diagnostics => DiagnosticsTerminal(
                  store: services.logStore,
                  logger: services.logger.child('diagnostics'),
                  logFolder: services.paths.logs,
                  initialLevel: services.settings.settings.terminalLevel,
                ),
                SettingsTab.about => const _AboutTab(),
              },
            ),
          ),
        ],
      ),
    );
  }
}

final class _AppearanceTab extends StatelessWidget {
  const _AppearanceTab();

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
        return ListView(
          children: [
            row(
              'Panels',
              'Show or hide panels. The others stay exactly where they are. On the projector view, point at the top '
                  'edge of a panel for its handle (move, text size, hide) and drag its edges or corners to resize it.',
              Wrap(
                spacing: t.px(8),
                runSpacing: t.px(8),
                children: [
                  for (final panel in MainPanel.values)
                    LensButton(
                      label: '${s.shows(panel) ? '✓' : '○'}  ${panel.label}',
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
              'Arrange now puts the visible panels back in a tidy grid. Auto-arrange does that every time a panel is '
                  'shown or hidden (off: nothing moves by itself). Lock hides the handles during a lecture.',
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
                    label: s.layoutLocked ? 'Layout locked' : 'Lock layout',
                    compact: true,
                    selected: s.layoutLocked,
                    onPressed: () => controller.update((x) => x.copyWith(layoutLocked: !x.layoutLocked)),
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
                  LensButton(label: '−', compact: true, onPressed: s.zoom <= AppSettings.minZoom ? null : () => controller.zoomBy(-0.1)),
                  Text('${(s.zoom * 100).round()} %', style: t.mono(22, weight: FontWeight.w700)),
                  LensButton(label: '+', compact: true, onPressed: s.zoom >= AppSettings.maxZoom ? null : () => controller.zoomBy(0.1)),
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
              'Text weight',
              'Thicker text is easier to read from the back of the hall.',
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
          ],
        );
      },
    );
  }
}

final class _AboutTab extends StatelessWidget {
  const _AboutTab();

  static const keys = [
    ('F5', 'Assemble and load'),
    ('→ / F8 / PageDown', 'Step forward (Stage: next beat · Chip: next movement)'),
    ('Shift + → / Shift + F8', 'Step over CALL / INT'),
    ('← / F6 / PageUp', 'Step back (Stage / Chip: previous beat)'),
    ('F9', 'Run / pause'),
    ('Space', 'Next beat (Stage Mode)'),
    ('S', 'Stage Mode'),
    ('H', 'Stage Mode: hide / show the explanation card'),
    ('M', 'Memory & Stack Spotlight'),
    ('C', 'Chip View (data path)'),
    ('Esc', 'Back to full view'),
    ('B', 'Blank the projector'),
    ('Ctrl + / Ctrl −', 'Zoom'),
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
          'Lens86 1.3. Works fully offline: no network access, no telemetry, no updates.\n'
          '${services.paths.portable ? 'Portable mode: settings and logs are kept in the "data" folder next to Lens86.exe '
                    '(run it from a USB stick so they survive Deep Freeze).' : 'Settings and logs are kept in your Windows profile.'}\n'
          'Settings: ${services.paths.settings.path}\nLogs: ${services.paths.logs.path}\n'
          'Fonts: IBM Plex Sans and JetBrains Mono (SIL Open Font License).',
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
