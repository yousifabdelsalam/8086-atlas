import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../projector/layout/panel_layout.dart';

/// Lite mode: automatic (switches on when frames are slow), or forced.
enum LiteSetting { auto, on, off }

/// The panels of the projector view that can be hidden to give the others
/// more room (and bigger text at a higher zoom).
enum MainPanel {
  source('Source code'),
  registers('CPU registers'),
  flags('Flags'),
  insight('Instruction insight'),
  memory('Memory'),
  stack('Stack & screen');

  const MainPanel(this.label);
  final String label;
}

/// User preferences. Immutable; change with [copyWith].
final class AppSettings {
  const AppSettings({
    this.theme = LensThemeKind.projectorLight,
    this.zoom = 1.0,
    this.motion = MotionLevel.full,
    this.lite = LiteSetting.auto,
    this.speed = 1.0,
    this.terminalLevel = LogLevel.info,
    this.lastFile,
    this.hiddenPanels = const {MainPanel.insight},
    this.stageCardScale = 1.0,
    this.stageCardVisible = true,
    this.layouts = const {},
    this.codeZoom = 1.0,
    this.chipLight = false,
  });

  /// Unknown or broken values fall back to defaults instead of failing.
  factory AppSettings.fromJson(Map<String, Object?> json) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) => values.where((v) => v.name == name).firstOrNull ?? fallback;
    double number(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    const d = AppSettings();
    final hidden = json['hiddenPanels'];
    return AppSettings(
      theme: pick(LensThemeKind.values, json['theme'], d.theme),
      zoom: number(json['zoom'], d.zoom).clamp(minZoom, maxZoom),
      motion: pick(MotionLevel.values, json['motion'], d.motion),
      lite: pick(LiteSetting.values, json['lite'], d.lite),
      speed: number(json['speed'], d.speed).clamp(0.25, 1000),
      terminalLevel: pick(LogLevel.values, json['terminalLevel'], d.terminalLevel),
      lastFile: json['lastFile'] as String?,
      hiddenPanels: hidden is List ? {for (final name in hidden) ...MainPanel.values.where((p) => p.name == name)} : d.hiddenPanels,
      stageCardScale: number(json['stageCardScale'], d.stageCardScale).clamp(StageOverlay.minCardScale, StageOverlay.maxCardScale),
      stageCardVisible: json['stageCardVisible'] is bool ? json['stageCardVisible']! as bool : d.stageCardVisible,
      chipLight: json['chipLight'] == true,
      codeZoom: number(json['codeZoom'], d.codeZoom).clamp(SourcePanel.minCodeZoom, SourcePanel.maxCodeZoom),
      layouts: switch (json['layouts']) {
        final Map<String, Object?> m => {
          for (final e in m.entries)
            if (e.value case final Map<String, Object?> o) e.key: LayoutOverride.fromJson(o),
        },
        _ => const {},
      },
    );
  }

  final LensThemeKind theme;

  /// 1.0–2.0 on top of the automatic fit-to-window scale.
  final double zoom;
  final MotionLevel motion;
  final LiteSetting lite;

  /// Steps per second in Run, and the animation speed factor in Stage Mode.
  final double speed;

  /// Lowest level shown by default in the diagnostics terminal.
  final LogLevel terminalLevel;
  final String? lastFile;

  /// Projector panels the doctor switched off; the others take their space.
  /// The instruction insight starts hidden so the stack gets a full column
  /// (Stage Mode then draws its own ALU); Settings → Panels brings it back.
  final Set<MainPanel> hiddenPanels;

  /// Size of the Stage Mode caption card (corner handle), and whether it
  /// is shown (H).
  final double stageCardScale;
  final bool stageCardVisible;

  /// Panel sizes the doctor set by dragging the dividers, per arrangement
  /// of visible panels. Empty = automatic.
  final Map<String, LayoutOverride> layouts;

  /// Size of the code lines in the source panel (its own A− / A+).
  final double codeZoom;

  /// Chip View in light colours (default: the dark stage).
  final bool chipLight;

  static const minZoom = 1.0;
  static const maxZoom = 2.0;

  bool shows(MainPanel panel) => !hiddenPanels.contains(panel);

  AppSettings copyWith({
    LensThemeKind? theme,
    double? zoom,
    MotionLevel? motion,
    LiteSetting? lite,
    double? speed,
    LogLevel? terminalLevel,
    String? lastFile,
    Set<MainPanel>? hiddenPanels,
    double? stageCardScale,
    bool? stageCardVisible,
    Map<String, LayoutOverride>? layouts,
    double? codeZoom,
    bool? chipLight,
  }) => AppSettings(
    theme: theme ?? this.theme,
    zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
    motion: motion ?? this.motion,
    lite: lite ?? this.lite,
    speed: speed ?? this.speed,
    terminalLevel: terminalLevel ?? this.terminalLevel,
    lastFile: lastFile ?? this.lastFile,
    hiddenPanels: hiddenPanels ?? this.hiddenPanels,
    stageCardScale: (stageCardScale ?? this.stageCardScale).clamp(StageOverlay.minCardScale, StageOverlay.maxCardScale),
    stageCardVisible: stageCardVisible ?? this.stageCardVisible,
    layouts: layouts ?? this.layouts,
    chipLight: chipLight ?? this.chipLight,
    codeZoom: (codeZoom ?? this.codeZoom).clamp(SourcePanel.minCodeZoom, SourcePanel.maxCodeZoom),
  );

  /// Stores (or with null, forgets) the divider sizes of one arrangement.
  AppSettings withLayout(String signature, LayoutOverride? override) =>
      copyWith(layouts: override == null ? ({...layouts}..remove(signature)) : {...layouts, signature: override});

  /// Shows or hides one panel.
  AppSettings toggle(MainPanel panel) =>
      copyWith(hiddenPanels: shows(panel) ? {...hiddenPanels, panel} : ({...hiddenPanels}..remove(panel)));

  Map<String, Object?> toJson() => {
    'theme': theme.name,
    'zoom': zoom,
    'motion': motion.name,
    'lite': lite.name,
    'speed': speed,
    'terminalLevel': terminalLevel.name,
    'lastFile': lastFile,
    'hiddenPanels': [for (final p in hiddenPanels) p.name],
    'stageCardScale': stageCardScale,
    'stageCardVisible': stageCardVisible,
    'codeZoom': codeZoom,
    'chipLight': chipLight,
    'layouts': {for (final e in layouts.entries) e.key: e.value.toJson()},
  };
}

/// Persists [AppSettings].
abstract interface class SettingsRepository {
  Future<Result<AppSettings>> load();
  Future<Result<void>> save(AppSettings settings);
}
