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
    final next = change(_settings);
    if (next == _settings) return;
    _settings = next;
    notifyListeners();
    _scheduleSave();
  }

  /// One write at a time: changes that arrive while a write is running (a
  /// drag sends dozens per second) are folded into one more write of the
  /// latest settings. Two writes racing on the same temporary file is what
  /// produced "file is being used by another process".
  bool _saving = false;
  bool _dirty = false;

  /// Completes when every pending change is on disk (used by tests).
  Future<void> get saved async {
    while (_saving) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  void _scheduleSave() {
    _dirty = true;
    if (!_saving) _drain();
  }

  Future<void> _drain() async {
    _saving = true;
    while (_dirty) {
      _dirty = false;
      if (await _repository.save(_settings) case Err(:final failure)) _logger.failure(failure);
    }
    _saving = false;
  }

  void setTheme(LensThemeKind kind) => update((s) => s.copyWith(theme: kind));

  void cycleTheme() => setTheme(LensThemeKind.values[(_settings.theme.index + 1) % LensThemeKind.values.length]);

  void zoomBy(double delta) => update((s) => s.copyWith(zoom: ((s.zoom + delta) * 10).round() / 10));

  /// Called by the frame monitor.
  void reportSlowFrames(Duration average) {
    if (_settings.lite != LiteSetting.auto || _autoLite) return;
    _autoLite = true;
    _logger.warning('Frames took ${average.inMilliseconds} ms on average; Lite mode switched on.', {'budgetMs': 20});
    notifyListeners();
  }
}
