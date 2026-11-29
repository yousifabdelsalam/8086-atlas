import 'package:flutter_test/flutter_test.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_desktop/features/settings/presentation/settings_controller.dart';

/// Counts overlapping writes: the log showed "file is being used by another
/// process" when a drag sent dozens of saves at once.
final class _SlowRepository implements SettingsRepository {
  int running = 0;
  int maxRunning = 0;
  final List<AppSettings> written = [];

  @override
  Future<Result<AppSettings>> load() async => Ok(written.lastOrNull ?? const AppSettings());

  @override
  Future<Result<void>> save(AppSettings settings) async {
    running++;
    maxRunning = running > maxRunning ? running : maxRunning;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    written.add(AppSettings.fromJson(settings.toJson()));
    running--;
    return const Ok(null);
  }
}

void main() {
  test('a burst of changes is saved one write at a time, ending with the latest', () async {
    final repo = _SlowRepository();
    final controller = SettingsController(repo, Logger('test'));
    for (var i = 0; i < 50; i++) {
      controller.update((s) => s.copyWith(stageCardScale: 0.6 + i * 0.02));
    }
    await controller.saved;
    expect(repo.maxRunning, 1);
    expect(repo.written.length, lessThan(5), reason: 'bursts are folded together');
    expect(repo.written.last.stageCardScale, closeTo(0.6 + 49 * 0.02, 1e-9));
  });

  test('draft layout survives undo and redo but is persisted only on confirmation', () async {
    final repo = _SlowRepository();
    final controller = SettingsController(repo, Logger('test'));
    addTearDown(controller.dispose);
    final memory = controller.settings.panelLayout[MainPanel.memory]!;
    controller.update((s) => s.withPanelRect(MainPanel.memory, memory.translate(-0.05, -0.05)));
    final moved = controller.settings.panelLayout[MainPanel.memory];
    controller.update((s) => s.toggle(MainPanel.memory));
    controller.update((s) => s.copyWith(editorFontWeight: EditorFontWeight.extraBold));
    await controller.saved;
    expect(repo.written.last.shows(MainPanel.memory), isTrue);
    expect(repo.written.last.panelLayout[MainPanel.memory], memory);
    expect(repo.written.last.editorFontWeight, EditorFontWeight.extraBold);

    controller.undoLayout();
    expect(controller.settings.panelLayout[MainPanel.memory], moved);
    controller.undoLayout();
    expect(controller.settings.panelLayout[MainPanel.memory], memory);
    controller.redoLayout();
    expect(controller.settings.panelLayout[MainPanel.memory], moved);
    controller.redoLayout();
    expect(controller.settings.shows(MainPanel.memory), isFalse);
    controller.undoLayout();
    controller.finishLayoutEditing(save: true);
    await controller.saved;

    final reopened = SettingsController(repo, Logger('test'));
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.settings.layoutLocked, isTrue);
    expect(reopened.settings.panelLayout[MainPanel.memory], moved);
    reopened.update((s) => s.copyWith(layoutLocked: false));
    reopened.update((s) => s.toggle(MainPanel.memory));
    reopened.finishLayoutEditing(save: false);
    await reopened.saved;
    expect(repo.written.last.panelLayout[MainPanel.memory], moved);
    expect(repo.written.last.layoutLocked, isTrue);
  });
}
