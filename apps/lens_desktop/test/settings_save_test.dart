import 'package:flutter_test/flutter_test.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_desktop/features/settings/presentation/settings_controller.dart';

/// Counts overlapping writes: the log showed "file is being used by another
/// process" when a drag sent dozens of saves at once.
final class _SlowRepository implements SettingsRepository {
  int running = 0;
  int maxRunning = 0;
  final List<double> written = [];

  @override
  Future<Result<AppSettings>> load() async => const Ok(AppSettings());

  @override
  Future<Result<void>> save(AppSettings settings) async {
    running++;
    maxRunning = running > maxRunning ? running : maxRunning;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    written.add(settings.stageCardScale);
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
    expect(repo.written.last, closeTo(0.6 + 49 * 0.02, 1e-9));
  });
}
