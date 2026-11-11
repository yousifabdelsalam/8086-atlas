import 'package:emu_core/emu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../core/di/app_scope.dart';
import '../settings/domain/app_settings.dart';
import '../workspace/presentation/code_editor.dart';
import 'layout/adaptive_grid.dart';
import 'layout/panel_layout.dart';
import 'top_bar.dart';

enum _View { full, spotlight }

enum _BottomRight { stack, screen }

/// The doctor's projector view (brief 6.2) with Stage Mode, the spotlight,
/// the editor and the keyboard map.
final class ProjectorPage extends StatefulWidget {
  const ProjectorPage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  State<ProjectorPage> createState() => _ProjectorPageState();
}

final class _ProjectorPageState extends State<ProjectorPage> {
  final AnchorRegistry _anchors = AnchorRegistry();
  final FocusNode _focus = FocusNode(debugLabel: 'projector');
  _View _view = _View.full;
  _BottomRight _bottomRight = _BottomRight.stack;
  SourceTab _tab = SourceTab.source;
  bool _editing = false;
  bool _blank = false;
  int _lastStep = -1;

  /// The opened program (last file or the golden example) is assembled and
  /// loaded right away, so the projector is ready without pressing F5.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !AppScope.of(context).session.loaded) _assembleAndLoad();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- actions

  Future<void> _assembleAndLoad() async {
    final s = AppScope.of(context);
    final assembly = await s.workspace.assemble();
    if (!mounted) return;
    final doc = s.workspace.document;
    if (assembly == null) {
      s.session.showFailed(fileName: doc.name, source: doc.text, errors: s.workspace.output?.errors.length ?? 1);
      setState(() => _editing = true);
      return;
    }
    s.stage.exit();
    final r = s.session.load(assembly, fileName: doc.name, source: doc.text);
    if (r.isOk) setState(() => _editing = false);
    _focus.requestFocus();
  }

  Future<void> _loadExample(String name) async {
    final s = AppScope.of(context);
    if (await s.workspace.loadExample(name)) await _assembleAndLoad();
  }

  Future<void> _open() async {
    final s = AppScope.of(context);
    if (await s.workspace.open()) {
      s.settings.update((x) => x.copyWith(lastFile: s.workspace.document.path));
      await _assembleAndLoad();
    }
  }

  void _toggleStage() {
    final s = AppScope.of(context);
    if (_editing) return;
    setState(() => _view = _View.full);
    s.chip.exit();
    s.stage.toggle(reducedMotion: MediaQuery.of(context).disableAnimations);
  }

  /// Shows or hides the Stage Mode caption card (H); remembered in settings.
  void _toggleCard() {
    final settings = AppScope.of(context).settings;
    settings.update((x) => x.copyWith(stageCardVisible: !x.stageCardVisible));
  }

  void _toggleChip() {
    final s = AppScope.of(context);
    if (_editing) return;
    s.stage.exit();
    setState(() => _view = _View.full);
    s.chip.toggle();
  }

  void _escape() {
    final s = AppScope.of(context);
    if (s.chip.active) {
      s.chip.exit();
    } else if (s.stage.active) {
      s.stage.exit();
    } else if (_view != _View.full) {
      setState(() => _view = _View.full);
    } else if (_blank) {
      setState(() => _blank = false);
    } else if (_editing && s.session.loaded) {
      setState(() => _editing = false);
    }
    _focus.requestFocus();
  }

  void _toggleBreakpointHere() {
    final s = AppScope.of(context);
    final line = s.session.snapshot.nextLine;
    if (line != null) s.session.toggleBreakpoint(line);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final s = AppScope.of(context);
    final key = event.logicalKey;
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed;
    final shift = keys.isShiftPressed;

    // Function keys and Ctrl shortcuts work everywhere, even in the editor.
    if (key == LogicalKeyboardKey.f5) {
      _assembleAndLoad();
      return KeyEventResult.handled;
    }
    if (ctrl && (key == LogicalKeyboardKey.equal || key == LogicalKeyboardKey.add || key == LogicalKeyboardKey.numpadAdd)) {
      s.settings.zoomBy(0.1);
      return KeyEventResult.handled;
    }
    if (ctrl && (key == LogicalKeyboardKey.minus || key == LogicalKeyboardKey.numpadSubtract)) {
      s.settings.zoomBy(-0.1);
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyO) {
      _open();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyS) {
      s.workspace.save(saveAs: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _escape();
      return KeyEventResult.handled;
    }
    if (_editing) return KeyEventResult.ignored;

    final stepKey = key == LogicalKeyboardKey.f8 || key == LogicalKeyboardKey.pageDown || key == LogicalKeyboardKey.arrowRight;
    if (stepKey && shift) {
      s.session.stepOver();
      return KeyEventResult.handled;
    }
    if (stepKey) {
      if (s.chip.active) {
        s.chip.next();
      } else {
        s.stage.active ? s.stage.next() : s.session.step();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f6 || key == LogicalKeyboardKey.pageUp || key == LogicalKeyboardKey.arrowLeft) {
      if (s.chip.active) {
        s.chip.previous();
      } else {
        s.stage.active ? s.stage.previous() : s.session.stepBack();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f9) {
      s.session.toggleRun();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f2) {
      _toggleBreakpointHere();
      return KeyEventResult.handled;
    }

    // While the program waits for input, typing goes to the program.
    if (s.session.snapshot.waitingForKey) {
      final stroke = _strokeFor(event);
      if (stroke != null) {
        s.session.pushKey(stroke);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.space && (s.stage.active || s.chip.active)) {
      s.chip.active ? s.chip.next() : s.stage.next();
      return KeyEventResult.handled;
    }
    switch (key) {
      case LogicalKeyboardKey.keyS:
        _toggleStage();
      case LogicalKeyboardKey.keyM:
        s.stage.exit();
        s.chip.exit();
        setState(() => _view = _view == _View.spotlight ? _View.full : _View.spotlight);
      case LogicalKeyboardKey.keyC:
        _toggleChip();
      case LogicalKeyboardKey.keyB:
        setState(() => _blank = !_blank);
      case LogicalKeyboardKey.keyH when s.stage.active:
        _toggleCard();
      case LogicalKeyboardKey.keyE:
        setState(() => _editing = true);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static KeyStroke? _strokeFor(KeyEvent e) {
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) return KeyStroke.enter;
    if (e.logicalKey == LogicalKeyboardKey.backspace) return KeyStroke.backspace;
    final c = e.character;
    if (c == null || c.isEmpty) return null;
    final unit = c.codeUnitAt(0);
    return unit < 0x80 ? KeyStroke(unit) : null;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: Listenable.merge([s.session, s.stage, s.chip, s.workspace, s.logStore, s.settings]),
        builder: (context, _) {
          final snapshot = s.session.snapshot;
          _autoSwitchBottomRight(snapshot);
          return AnchorScope(registry: _anchors, child: _blank ? _blankScreen(context) : _content(context, snapshot));
        },
      ),
    );
  }

  void _autoSwitchBottomRight(LensSnapshot snapshot) {
    if (snapshot.stepIndex == _lastStep) return;
    _lastStep = snapshot.stepIndex;
    final trace = snapshot.trace;
    if (snapshot.waitingForKey || (trace?.screen?.cells.isNotEmpty ?? false)) {
      _bottomRight = _BottomRight.screen;
    } else if (trace?.stack != null) {
      _bottomRight = _BottomRight.stack;
    }
  }

  Widget _blankScreen(BuildContext context) {
    final t = LensTheme.of(context);
    return GestureDetector(
      onTap: () => setState(() => _blank = false),
      child: Container(
        color: const Color(0xFF000000),
        alignment: Alignment.bottomRight,
        padding: EdgeInsets.all(t.px(20)),
        child: Text('Projector blanked · press B', style: t.sans(14, color: const Color(0xFF344054))),
      ),
    );
  }

  Widget _content(BuildContext context, LensSnapshot snapshot) {
    final s = AppScope.of(context);
    final t = LensTheme.of(context);
    if (_view == _View.spotlight) {
      return MemorySpotlight(
        snapshot: snapshot,
        nextLength: s.session.nextLength,
        onExit: () => setState(() => _view = _View.full),
        onStep: s.session.step,
        onBack: s.session.stepBack,
      );
    }
    final gap = t.px(16);
    final stage = s.stage;
    return Container(
      color: t.palette.canvas,
      padding: EdgeInsets.all(t.px(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProjectorTopBar(
            session: s.session,
            stage: stage,
            chip: s.chip,
            fileName: s.workspace.document.name,
            dirty: s.workspace.document.dirty,
            problems: s.logStore.unseenProblems,
            cardVisible: s.settings.settings.stageCardVisible,
            chipLight: s.settings.settings.chipLight,
            actions: TopBarActions(
              onSpotlight: () {
                stage.exit();
                s.chip.exit();
                setState(() => _view = _View.spotlight);
              },
              onStage: _toggleStage,
              onChip: _toggleChip,
              onTheme: s.settings.cycleTheme,
              onSettings: widget.onOpenSettings,
              onToggleCard: _toggleCard,
              onChipTheme: () => s.settings.update((x) => x.copyWith(chipLight: !x.chipLight)),
            ),
          ),
          if (s.session.message != null) _statusStrip(t, s.session.message!, snapshot),
          SizedBox(height: gap),
          Expanded(
            child: s.chip.active
                ? _chipView(context, snapshot)
                : Stack(
                    children: [
                      Positioned.fill(child: _grid(context, snapshot, gap)),
                      if (stage.active && stage.beats.isNotEmpty)
                        Positioned.fill(
                          child: StageOverlay(
                            registry: _anchors,
                            beats: stage.beats,
                            beatIndex: stage.beatIndex.clamp(0, stage.beats.length - 1),
                            instruction: snapshot.plan?.instruction ?? '',
                            motion: stage.motion,
                            speed: s.session.stepsPerSecond.clamp(0.5, 4),
                            replayToken: stage.replayToken,
                            onLanded: stage.landed,
                            cardVisible: s.settings.settings.stageCardVisible,
                            cardScale: s.settings.settings.stageCardScale,
                            onCardScale: (v) => s.settings.update((x) => x.copyWith(stageCardScale: v)),
                            onHideCard: _toggleCard,
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _chipView(BuildContext context, LensSnapshot snapshot) {
    final s = AppScope.of(context);
    final t = LensTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(t.px(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ChipView(
              snapshot: snapshot,
              plan: s.chip.plan,
              stepIndex: s.chip.stepIndex,
              replayToken: s.chip.replayToken,
              speed: s.session.stepsPerSecond.clamp(0.5, 4),
              light: s.settings.settings.chipLight,
            ),
          ),
          SizedBox(
            height: t.px(150),
            child: JourneyStrip(
              entries: s.chip.journey,
              currentStep: snapshot.stepIndex,
              onSelect: s.chip.select,
              light: s.settings.settings.chipLight,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusStrip(LensThemeData t, String message, LensSnapshot snapshot) {
    final p = t.palette;
    final warn = snapshot.waitingForKey || snapshot.status.state == MachineState.faulted || AppScope.of(context).session.messageIsNotice;
    return Container(
      margin: EdgeInsets.only(top: t.px(10)),
      padding: EdgeInsets.symmetric(horizontal: t.px(16), vertical: t.px(8)),
      decoration: BoxDecoration(
        color: warn ? p.addressTint : p.changedTint,
        borderRadius: BorderRadius.circular(t.px(10)),
        border: Border.all(color: warn ? p.address : p.changed, width: t.border),
      ),
      child: Text(
        message,
        style: t.sans(18, weight: FontWeight.w600, color: warn ? p.addressText : p.changed),
      ),
    );
  }

  /// Design sizes (1920×1080 at scale 1) of the projector panels. With
  /// everything shown they reproduce the original grid exactly.
  static const _specs = [
    PanelSpec(MainPanel.source, width: 640, height: 420),
    PanelSpec(MainPanel.registers, width: 680, height: 650, flexible: false),
    PanelSpec(MainPanel.flags, width: 520, height: 132, flexible: false),
    PanelSpec(MainPanel.insight, width: 520, height: 360),
    PanelSpec(MainPanel.memory, width: 680, height: 278),
    PanelSpec(MainPanel.stack, width: 520, height: 278),
  ];

  /// The visible panels, arranged by [AdaptiveGrid]: hidden panels free their
  /// space and the rest grow (bigger text) or can be resized by dragging.
  Widget _grid(BuildContext context, LensSnapshot snapshot, double gap) {
    final s = AppScope.of(context);
    final t = LensTheme.of(context);
    final settings = s.settings.settings;
    // In Stage Mode the panels show values only once their flight has landed.
    final staged = s.stage.active
        ? snapshot.staged(registers: s.stage.revealRegisters, memory: s.stage.revealMemory, flags: s.stage.revealFlags)
        : snapshot;
    List<MainPanel> shown(List<MainPanel> panels) => [
      for (final p in panels)
        if (settings.shows(p)) p,
    ];
    final columns = [
      shown([MainPanel.source]),
      shown([MainPanel.registers, MainPanel.memory]),
      shown([MainPanel.flags, MainPanel.insight, MainPanel.stack]),
    ].where((c) => c.isNotEmpty).toList();
    if (columns.isEmpty) {
      return Center(
        child: Text(
          'Every panel is hidden. Turn some back on in Settings → Appearance & motion → Panels.',
          style: t.sans(22, color: t.palette.muted),
        ),
      );
    }
    return AdaptiveGrid<MainPanel>(
      specs: _specs,
      defaultColumns: columns,
      pinnedFirst: MainPanel.source,
      gap: gap,
      // The window minus the page padding and a one-line top bar.
      arrangeSize: Size(MediaQuery.sizeOf(context).width - t.px(48), MediaQuery.sizeOf(context).height - t.px(48 + 76) - gap),
      // The grid measures panels against the window fit; zoom goes on top.
      zoom: settings.zoom,
      overrides: settings.layouts,
      onOverride: (sig, o) => s.settings.update((x) => x.withLayout(sig, o)),
      builders: {
        MainPanel.source: (context) => _left(context, snapshot),
        MainPanel.registers: (context) => RegistersPanel(snapshot: staged),
        MainPanel.flags: (context) => FlagsStrip(snapshot: staged),
        MainPanel.insight: (context) => InsightCard(
          snapshot: snapshot,
          running: s.stage.active,
          onPredict: snapshot.nextInstruction == null
              ? null
              : () => s.logger.info('Prediction polls come with live sessions (milestone M6).'),
        ),
        MainPanel.memory: (context) =>
            MemoryPanel(snapshot: staged, nextLength: s.session.nextLength, onSpotlight: () => setState(() => _view = _View.spotlight)),
        MainPanel.stack: (context) => _bottomRightPanel(context, staged),
      },
    );
  }

  Widget _bottomRightPanel(BuildContext context, LensSnapshot snapshot) {
    final toggle = LensSegmented<_BottomRight>(
      values: _BottomRight.values,
      selected: _bottomRight,
      label: (v) => v == _BottomRight.stack ? 'Stack' : 'Screen',
      onChanged: (v) => setState(() => _bottomRight = v),
    );
    return _bottomRight == _BottomRight.stack
        ? StackPanel(snapshot: snapshot, rows: 4, action: toggle)
        : TextScreenPanel(snapshot: snapshot, action: toggle);
  }

  Widget _left(BuildContext context, LensSnapshot snapshot) {
    final s = AppScope.of(context);
    final t = LensTheme.of(context);
    final tools = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LensButton(
          label: _editing ? 'Done' : 'Edit',
          shortcut: _editing ? 'F5' : 'E',
          compact: true,
          selected: _editing,
          onPressed: _editing ? _assembleAndLoad : () => setState(() => _editing = true),
        ),
        SizedBox(width: t.px(6)),
        LensButton(label: 'Open', compact: true, onPressed: _open),
        SizedBox(width: t.px(6)),
        PopupMenuButton<String>(
          tooltip: 'Lecture examples',
          onSelected: _loadExample,
          itemBuilder: (context) => [
            for (final name in s.workspace.exampleNames)
              PopupMenuItem(
                value: name,
                child: Text(name, style: t.mono(16)),
              ),
          ],
          child: IgnorePointer(
            child: LensButton(label: 'Examples', compact: true, onPressed: () {}),
          ),
        ),
      ],
    );
    if (!_editing) {
      return SourcePanel(
        snapshot: snapshot,
        tab: _tab,
        onTab: (v) => setState(() => _tab = v),
        onToggleBreakpoint: s.session.toggleBreakpoint,
        trailing: tools,
        codeZoom: s.settings.settings.codeZoom,
        onCodeZoom: (v) => s.settings.update((x) => x.copyWith(codeZoom: v)),
      );
    }
    return LensPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.all(t.px(12)),
            child: Row(
              children: [
                Text('Editor', style: t.sans(21, weight: FontWeight.w700)),
                SizedBox(width: t.px(10)),
                if (s.workspace.busy) Text('assembling…', style: t.sans(15, color: t.palette.muted)),
                const Spacer(),
                LensButton(label: 'Save', shortcut: 'Ctrl+S', compact: true, onPressed: s.workspace.save),
                SizedBox(width: t.px(6)),
                tools,
              ],
            ),
          ),
          Expanded(
            child: Material(
              type: MaterialType.transparency,
              child: LensTheme(
                // The editor follows the source panel's own code size (A− / A+).
                data: t.copyWith(scale: t.scale * s.settings.settings.codeZoom),
                child: CodeEditor(
                  text: s.workspace.document.text,
                  revision: s.workspace.revision,
                  diagnostics: s.workspace.diagnostics,
                  onChanged: s.workspace.edit,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
