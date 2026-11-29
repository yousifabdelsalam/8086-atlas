import 'package:flutter/foundation.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../domain/app_settings.dart';

/// Holds preferences and the in-progress layout while the canvas is unlocked.
final class SettingsController extends ChangeNotifier {
  SettingsController(this._repository, this._logger);

  final SettingsRepository _repository;
  final Logger _logger;

  AppSettings _settings = const AppSettings();
  AppSettings _savedLayout = const AppSettings();
  final _layoutUndo = <AppSettings>[];
  final _layoutRedo = <AppSettings>[];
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
    _savedLayout = _settings;
    _clearLayoutHistory();
    notifyListeners();
  }

  void update(AppSettings Function(AppSettings) change) {
    final next = change(_settings);
    if (next == _settings) return;
    if (next.layoutLocked != _settings.layoutLocked) {
      _clearLayoutHistory();
      _savedLayout = next;
    } else if (!_sameLayout(next, _settings)) {
      if (next.layoutLocked) {
        _savedLayout = next;
      } else {
        _layoutUndo.add(_settings);
        _layoutRedo.clear();
      }
    }
    _settings = next;
    notifyListeners();
    _scheduleSave();
  }

  void undoLayout() => _restoreLayout(_layoutUndo, _layoutRedo);
  void redoLayout() => _restoreLayout(_layoutRedo, _layoutUndo);

  void finishLayoutEditing({required bool save}) {
    if (_settings.layoutLocked) return;
    update((s) => (save ? s : _withLayout(s, _savedLayout)).copyWith(layoutLocked: true));
  }

  void _restoreLayout(List<AppSettings> from, List<AppSettings> to) {
    if (_settings.layoutLocked || from.isEmpty) return;
    to.add(_settings);
    _settings = _withLayout(_settings, from.removeLast());
    notifyListeners();
  }

  void _clearLayoutHistory() {
    _layoutUndo.clear();
    _layoutRedo.clear();
  }

  static AppSettings _withLayout(AppSettings settings, AppSettings layout) => settings.copyWith(
    hiddenPanels: layout.hiddenPanels,
    panelRects: layout.panelRects,
    panelZoom: layout.panelZoom,
    autoArrange: layout.autoArrange,
  );

  static bool _sameLayout(AppSettings a, AppSettings b) =>
      setEquals(a.hiddenPanels, b.hiddenPanels) &&
      mapEquals(a.panelRects, b.panelRects) &&
      listEquals(a.panelRects.keys.toList(), b.panelRects.keys.toList()) &&
      mapEquals(a.panelZoom, b.panelZoom) &&
      a.autoArrange == b.autoArrange;

  /// Serialize writes because the repository uses a shared temporary file.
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
      final preferences = _settings.layoutLocked ? _settings : _withLayout(_settings, _savedLayout);
      if (await _repository.save(preferences) case Err(:final failure)) _logger.failure(failure);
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
