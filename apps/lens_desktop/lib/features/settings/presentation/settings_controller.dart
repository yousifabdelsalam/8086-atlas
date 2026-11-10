import 'package:flutter/foundation.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../domain/app_settings.dart';

/// Holds the current settings, saves every change, and tracks whether Lite
/// mode is active right now (manual or automatic).
final class SettingsController extends ChangeNotifier {
  SettingsController(this._repository, this._logger);

  final SettingsRepository _repository;
  final Logger _logger;

  AppSettings _settings = const AppSettings();
  bool _autoLite = false;

  AppSettings get settings => _settings;

  bool get liteActive => switch (_settings.lite) {
        LiteSetting.on => true,
        LiteSetting.off => false,
        LiteSetting.auto => _autoLite,
      };

  Future<void> load() async {
    switch (await _repository.load()) {
      case Ok(:final value):
        _settings = value;
      case Err(:final failure):
        _logger.failure(failure);
    }
    notifyListeners();
  }

  void update(AppSettings Function(AppSettings) change) {
    _settings = change(_settings);
    notifyListeners();
    _repository.save(_settings).then((r) {
      if (r case Err(:final failure)) _logger.failure(failure);
    });
  }

  void setTheme(LensThemeKind kind) => update((s) => s.copyWith(theme: kind));

  void cycleTheme() => setTheme(LensThemeKind.values[(_settings.theme.index + 1) % LensThemeKind.values.length]);

  void zoomBy(double delta) => update((s) => s.copyWith(zoom: ((s.zoom + delta) * 10).round() / 10));

  /// Called by the frame monitor.
  void reportSlowFrames(Duration average) {
    if (_settings.lite != LiteSetting.auto || _autoLite) return;
    _autoLite = true;
    _logger.warning('Frames took ${average.inMilliseconds} ms on average; Lite mode switched on.',
        {'budgetMs': 20});
    notifyListeners();
  }
}
