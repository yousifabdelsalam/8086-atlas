import 'package:flutter/material.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../core/di/app_scope.dart';
import '../../core/logging/log_store.dart';
import '../settings/domain/app_settings.dart';
import '../workspace/data/workspace_assets.dart';
import '../workspace/domain/workspace.dart';
import 'practice_steps.dart';
import 'tutorial_page.dart';

/// The regular Atlas workspace with its own program, preferences and guide.
final class PracticeTour extends StatefulWidget {
  const PracticeTour({super.key, required this.onClose, required this.workspace});

  final VoidCallback onClose;
  final Widget workspace;

  @override
  State<PracticeTour> createState() => _PracticeTourState();
}

final class _PracticeTourState extends State<PracticeTour> {
  AppServices? _practice;
  int _index = 0;
  int? _reviewIndex;
  final _practiced = <int>{};
  bool _wasRunning = false;

  int get _shownIndex => _reviewIndex ?? _index;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_practice != null) return;
    final actual = AppScope.of(context);
    final store = LogStore();
    const examples = AssetExampleRepository();
    _practice = AppServices.create(
      logger: Logger('practice', sink: store),
      logStore: store,
      platform: actual.platform,
      errors: actual.errors,
      examples: examples,
      settingsRepository: const _PracticeSettings(),
      sourceFiles: _PracticeFiles(examples),
    );
    _practice!.session.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    _practice?.session.removeListener(_sessionChanged);
    _practice?.dispose();
    _practice?.logStore.dispose();
    super.dispose();
  }

  void _advance({required bool practiced}) {
    final current = _shownIndex;
    if (current >= practiceSteps.length) return;
    final next = current + 1;
    setState(() {
      if (practiced) _practiced.add(current);
      if (_reviewIndex == null) {
        _index = next;
      } else {
        _reviewIndex = next == _index ? null : next;
      }
    });
    if (next < practiceSteps.length && practiceSteps[next].target == 'Arrange now') {
      // Set up a visible change even if showing the panels restored the original grid.
      _practice!.settings.update((settings) {
        final memory = settings.panelLayout[MainPanel.memory];
        if (memory == null) return settings;
        final offset = memory.left >= 0.075 ? -0.075 : (1 - memory.right).clamp(0.0, 0.075);
        return settings.withPanelRect(MainPanel.memory, memory.shift(Offset(offset, 0)));
      });
    }
  }

  void _onAction(Object action) {
    if (!mounted || _shownIndex >= practiceSteps.length) return;
    final step = practiceSteps[_shownIndex];
    if (!step.actions.contains(action)) return;
    final stage = _practice!.stage;
    final moving = stage.active && stage.beatIndex < stage.beats.length && stage.beats[stage.beatIndex].flights.isNotEmpty;
    final ready = switch (step.check) {
      PracticeCheck.movementBeat => moving && stage.motion == MotionLevel.full,
      PracticeCheck.motionOff => moving && stage.motion == MotionLevel.off,
      _ => true,
    };
    if (ready) _advance(practiced: true);
  }

  void _sessionChanged() {
    final session = _practice!.session;
    final justStopped = _wasRunning && !session.running;
    _wasRunning = session.running;
    if (!justStopped || _shownIndex >= practiceSteps.length) return;
    if (practiceSteps[_shownIndex].check != PracticeCheck.callBreakpoint) return;
    final snapshot = session.snapshot;
    final line = snapshot.nextLine;
    if (line == null || !snapshot.breakpoints.contains(line)) return;
    final row = snapshot.program.rows.where((r) => r.line == line).firstOrNull;
    if (row == null) return;
    final parts = SourceParts.parse(row.text);
    if (parts.mnemonic.toUpperCase() == 'CALL' && parts.operands.trim().toLowerCase() == 'show') {
      _advance(practiced: true);
    }
  }

  void _returnKeyboardFocus() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context?.findAncestorWidgetOfExactType<_PracticeBanner>() != null) {
      focus!.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  void _skipStep() {
    _returnKeyboardFocus();
    _advance(practiced: false);
  }

  void _previous() {
    _returnKeyboardFocus();
    setState(() => _reviewIndex = _shownIndex - 1);
  }

  @override
  Widget build(BuildContext context) {
    final shownIndex = _shownIndex;
    final step = shownIndex < practiceSteps.length ? practiceSteps[shownIndex] : null;
    return Material(
      color: const Color(0xFFE8EDF5),
      child: SafeArea(
        child: Column(
          children: [
            _PracticeBanner(
              step: step,
              index: shownIndex,
              practiced: _practiced.length,
              onBack: shownIndex > 0 ? _previous : null,
              onNext: _reviewIndex == null ? null : _skipStep,
              onSkip: _skipStep,
              onClose: widget.onClose,
            ),
            Expanded(
              child: AppScope(
                services: _practice!,
                child: GuideControls(target: step?.target, onAction: _onAction, child: widget.workspace),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _PracticeBanner extends StatelessWidget {
  const _PracticeBanner({
    required this.step,
    required this.index,
    required this.practiced,
    required this.onBack,
    required this.onNext,
    required this.onSkip,
    required this.onClose,
  });

  final PracticeStep? step;
  final int index;
  final int practiced;
  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final VoidCallback onSkip;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    const white = Color(0xFFFFFFFF);
    const gold = Color(0xFFFDB022);
    final current = step;
    final compact = MediaQuery.sizeOf(context).width < 880;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: double.infinity,
        height: compact ? 144 : 94,
        decoration: const BoxDecoration(
          color: Color(0xFF15233B),
          border: Border(bottom: BorderSide(color: gold, width: 3)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final instruction = SingleChildScrollView(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        current == null ? 'التدريب خلص' : tutorialCopy('${current.section}  •  {${index + 1}/${practiceSteps.length}}'),
                        style: tutorialText(19, gold, bold: true),
                      ),
                      Text(
                        tutorialCopy(current?.instruction ?? 'جرّبت {$practiced} خطوة. اضغط «افتح البرنامج» عشان ترجع لشغلك.'),
                        style: tutorialText(18, white),
                      ),
                    ],
                  ),
                ),
              );
              final controls = Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onBack != null)
                    TextButton(
                      onPressed: onBack,
                      child: Text('الخطوة اللي قبلها', style: tutorialText(16, white)),
                    ),
                  if (onNext != null)
                    TextButton(
                      onPressed: onNext,
                      child: Text('الخطوة اللي بعدها', style: tutorialText(16, white)),
                    )
                  else if (current != null)
                    TextButton(
                      onPressed: onSkip,
                      child: Text('عدّي الخطوة', style: tutorialText(16, white)),
                    ),
                  OutlinedButton(
                    onPressed: onClose,
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFF91A5C5))),
                    child: Text(current == null ? 'افتح البرنامج' : 'اخرج من التدريب', style: tutorialText(16, white, bold: true)),
                  ),
                ],
              );
              return compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: instruction),
                        controls,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: instruction),
                        const SizedBox(width: 20),
                        controls,
                      ],
                    );
            },
          ),
        ),
      ),
    );
  }
}

final class _PracticeSettings implements SettingsRepository {
  const _PracticeSettings();

  @override
  Future<Result<AppSettings>> load() async => const Ok(AppSettings());

  @override
  Future<Result<void>> save(AppSettings settings) async => const Ok(null);
}

final class _PracticeFiles implements SourceFileRepository {
  _PracticeFiles(this.examples);

  final ExampleRepository examples;
  SourceDocument? _saved;

  @override
  Future<Result<SourceDocument?>> open() async => switch (_saved) {
    final SourceDocument document => Ok(document),
    null => await examples.load(practiceExample),
  };

  @override
  Future<Result<SourceDocument?>> save(SourceDocument document, {bool saveAs = false}) async =>
      Ok(_saved = document.copyWith(dirty: false));

  @override
  Future<Result<SourceDocument>> read(String path) => examples.load(practiceExample);
}
