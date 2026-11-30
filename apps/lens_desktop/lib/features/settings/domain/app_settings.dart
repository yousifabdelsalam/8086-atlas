import 'dart:ui';

import 'package:emu_core/emu_core.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../projector/layout/main_panel.dart';
import '../../projector/layout/panel_arranger.dart';

export '../../projector/layout/main_panel.dart';

/// Lite mode: automatic (switches on when frames are slow), or forced.
enum LiteSetting { auto, on, off }

/// How thick all text is drawn.
enum TextWeight {
  normal('Normal', 0),
  bold('Bold', 1),
  extraBold('Extra bold', 2);

  const TextWeight(this.label, this.boost);
  final String label;

  /// Font-weight steps added to every text.
  final int boost;
}

enum EditorFontWeight {
  theme('Default', null),
  semibold('Semi-bold', FontWeight.w600),
  bold('Bold', FontWeight.w700),
  extraBold('Extra bold', FontWeight.w800);

  const EditorFontWeight(this.label, this.weight);
  final String label;
  final FontWeight? weight;
}

/// User preferences. Immutable; change with [copyWith].
final class AppSettings {
  const AppSettings({
    this.theme = LensThemeKind.projectorLight,
    this.cpuModel = CpuModel.i8086,
    this.zoom = 1.0,
    this.motion = MotionLevel.full,
    this.lite = LiteSetting.auto,
    this.speed = 1.0,
    this.terminalLevel = LogLevel.info,
    this.lastFile,
    this.hiddenPanels = const {},
    this.stageCardScale = 1.0,
    this.stageCardVisible = true,
    this.codeZoom = 1.0,
    this.chipLight = false,
    this.panelRects = const {},
    this.panelZoom = const {},
    this.autoArrange = false,
    this.layoutLocked = false,
    this.autoScreen = false,
    this.textWeight = TextWeight.normal,
    this.editorFontWeight = EditorFontWeight.theme,
    this.textColor,
  });

  /// Unknown or broken values fall back to defaults instead of failing.
  factory AppSettings.fromJson(Map<String, Object?> json) {
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) => values.where((v) => v.name == name).firstOrNull ?? fallback;
    double number(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    MainPanel? panel(String name) => MainPanel.values.where((p) => p.name == name).firstOrNull;
    const d = AppSettings();
    final hidden = json['hiddenPanels'];
    final rects = <MainPanel, Rect>{};
    if (json['panelRects'] case final Map<String, Object?> m) {
      for (final e in m.entries) {
        final p = panel(e.key);
        final v = e.value;
        if (p == null || v is! List || v.length != 4 || v.any((x) => x is! num)) continue;
        final n = [for (final x in v) (x as num).toDouble()];
        if (n[2] <= 0 || n[3] <= 0) continue;
        rects[p] = Rect.fromLTWH(n[0], n[1], n[2], n[3]);
      }
    }
    final zooms = <MainPanel, double>{};
    if (json['panelZoom'] case final Map<String, Object?> m) {
      for (final e in m.entries) {
        final p = panel(e.key);
        if (p != null && e.value is num) {
          zooms[p] = (e.value! as num).toDouble().clamp(PanelArranger.minZoom, PanelArranger.maxZoom);
        }
      }
    }
    return AppSettings(
      theme: pick(LensThemeKind.values, json['theme'], d.theme),
      cpuModel: pick(CpuModel.values, json['cpuModel'], d.cpuModel),
      zoom: number(json['zoom'], d.zoom).clamp(minZoom, maxZoom),
      motion: pick(MotionLevel.values, json['motion'], d.motion),
      lite: pick(LiteSetting.values, json['lite'], d.lite),
      speed: number(json['speed'], d.speed).clamp(0.1, 1000),
      terminalLevel: pick(LogLevel.values, json['terminalLevel'], d.terminalLevel),
      lastFile: json['lastFile'] as String?,
      hiddenPanels: hidden is List ? {for (final name in hidden) ...MainPanel.values.where((p) => p.name == name)} : d.hiddenPanels,
      stageCardScale: number(json['stageCardScale'], d.stageCardScale).clamp(StageOverlay.minCardScale, StageOverlay.maxCardScale),
      stageCardVisible: json['stageCardVisible'] is bool ? json['stageCardVisible']! as bool : d.stageCardVisible,
      chipLight: json['chipLight'] == true,
      codeZoom: number(json['codeZoom'], d.codeZoom).clamp(SourcePanel.minCodeZoom, SourcePanel.maxCodeZoom),
      panelRects: rects,
      panelZoom: zooms,
      autoArrange: json['autoArrange'] == true,
      layoutLocked: json['layoutLocked'] == true,
      autoScreen: json['autoScreen'] == true,
      textWeight: pick(TextWeight.values, json['textWeight'], d.textWeight),
      editorFontWeight: pick(EditorFontWeight.values, json['editorFontWeight'], d.editorFontWeight),
      textColor: json['textColor'] is int ? json['textColor']! as int : null,
    );
  }

  final LensThemeKind theme;
  final CpuModel cpuModel;

  /// Text size of all panels (1.0–2.0); panels that no longer fit scroll.
  final double zoom;
  final MotionLevel motion;
  final LiteSetting lite;

  /// Steps per second in Run, and the animation speed factor in Stage Mode.
  final double speed;

  /// Lowest level shown by default in the diagnostics terminal.
  final LogLevel terminalLevel;
  final String? lastFile;

  /// Projector panels the user switched off.
  final Set<MainPanel> hiddenPanels;

  /// Size of the Stage Mode caption card (corner handle), and whether it
  /// is shown (H).
  final double stageCardScale;
  final bool stageCardVisible;

  /// Size of the code lines in the source panel (its own A− / A+).
  final double codeZoom;

  /// Chip View in light colours (default: the dark stage).
  final bool chipLight;

  /// Where the instructor put each panel, as fractions of the canvas; the last
  /// entry is drawn on top. Empty = the automatic layout. Hidden panels keep
  /// their entry, so they return to the same place.
  final Map<MainPanel, Rect> panelRects;

  /// Each panel's own text size, on top of [zoom] (1.0 = fits its box).
  final Map<MainPanel, double> panelZoom;

  /// Re-arrange all panels whenever one is shown or hidden. Off by default:
  /// hiding a panel leaves the others exactly where they are.
  final bool autoArrange;

  /// Hides the move / resize handles so nothing shifts while presenting.
  final bool layoutLocked;

  /// Switch the Stack panel to the Screen when the program prints. Off by
  /// default: a dot on the Screen tab shows there is new output.
  final bool autoScreen;

  /// Thickness of all text.
  final TextWeight textWeight;
  final EditorFontWeight editorFontWeight;

  /// The instructor's colour for normal text (ARGB), or null for the theme's.
  final int? textColor;

  static const minZoom = 1.0;
  static const maxZoom = 2.0;

  bool shows(MainPanel panel) => !hiddenPanels.contains(panel);

  Set<MainPanel> get visiblePanels => {
    for (final p in MainPanel.values)
      if (shows(p)) p,
  };

  /// Where every visible panel is drawn (fractions), last on top.
  Map<MainPanel, Rect> get panelLayout => PanelArranger.resolve(visiblePanels, panelRects);

  static const Object _keep = Object();

  AppSettings copyWith({
    LensThemeKind? theme,
    CpuModel? cpuModel,
    double? zoom,
    MotionLevel? motion,
    LiteSetting? lite,
    double? speed,
    LogLevel? terminalLevel,
    String? lastFile,
    Set<MainPanel>? hiddenPanels,
    double? stageCardScale,
    bool? stageCardVisible,
    double? codeZoom,
    bool? chipLight,
    Map<MainPanel, Rect>? panelRects,
    Map<MainPanel, double>? panelZoom,
    bool? autoArrange,
    bool? layoutLocked,
    bool? autoScreen,
    TextWeight? textWeight,
    EditorFontWeight? editorFontWeight,
    Object? textColor = _keep,
  }) => AppSettings(
    theme: theme ?? this.theme,
    cpuModel: cpuModel ?? this.cpuModel,
    zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
    motion: motion ?? this.motion,
    lite: lite ?? this.lite,
    speed: speed ?? this.speed,
    terminalLevel: terminalLevel ?? this.terminalLevel,
    lastFile: lastFile ?? this.lastFile,
    hiddenPanels: hiddenPanels ?? this.hiddenPanels,
    stageCardScale: (stageCardScale ?? this.stageCardScale).clamp(StageOverlay.minCardScale, StageOverlay.maxCardScale),
    stageCardVisible: stageCardVisible ?? this.stageCardVisible,
    chipLight: chipLight ?? this.chipLight,
    codeZoom: (codeZoom ?? this.codeZoom).clamp(SourcePanel.minCodeZoom, SourcePanel.maxCodeZoom),
    panelRects: panelRects ?? this.panelRects,
    panelZoom: panelZoom ?? this.panelZoom,
    autoArrange: autoArrange ?? this.autoArrange,
    layoutLocked: layoutLocked ?? this.layoutLocked,
    autoScreen: autoScreen ?? this.autoScreen,
    textWeight: textWeight ?? this.textWeight,
    editorFontWeight: editorFontWeight ?? this.editorFontWeight,
    textColor: identical(textColor, _keep) ? this.textColor : textColor as int?,
  );

  /// Every panel's current rectangle, visible or remembered: what gets
  /// stored once the instructor changes the layout by hand.
  Map<MainPanel, Rect> get _materialized => {
    for (final e in panelRects.entries)
      if (!shows(e.key)) e.key: e.value,
    ...panelLayout,
  };

  /// Shows or hides one panel. The other panels stay exactly where they
  /// are: a hidden panel leaves a hole, a shown one takes its old place if
  /// that is still free, else the largest empty area. With [autoArrange]
  /// everything is tidied instead.
  AppSettings toggle(MainPanel panel) {
    final hide = shows(panel);
    final hidden = hide ? {...hiddenPanels, panel} : ({...hiddenPanels}..remove(panel));
    if (autoArrange) return copyWith(hiddenPanels: hidden, panelRects: const {});
    final rects = _materialized;
    if (!hide) {
      final previous = rects.remove(panel);
      final others = {
        for (final e in rects.entries)
          if (shows(e.key)) e.key: e.value,
      };
      rects[panel] = PanelArranger.place(panel, others, previous: previous);
    }
    return copyWith(hiddenPanels: hidden, panelRects: rects);
  }

  /// Shows every panel (each placed like [toggle] does).
  AppSettings showAll() {
    var s = this;
    for (final p in MainPanel.values) {
      if (!s.shows(p)) s = s.toggle(p);
    }
    return s;
  }

  /// The instructor moved or resized [panel]: it is stored and drawn on top.
  AppSettings withPanelRect(MainPanel panel, Rect fractions) {
    final rects = _materialized..remove(panel);
    return copyWith(panelRects: {...rects, panel: fractions});
  }

  /// One panel's own text size (1.0 forgets it).
  AppSettings withPanelZoom(MainPanel panel, double zoom) => copyWith(
    panelZoom: zoom == 1.0
        ? ({...panelZoom}..remove(panel))
        : {...panelZoom, panel: zoom.clamp(PanelArranger.minZoom, PanelArranger.maxZoom)},
  );

  /// Back to the tidy automatic layout of the visible panels, with every
  /// panel's text fitted to its box.
  AppSettings arranged() => copyWith(panelRects: const {}, panelZoom: const {});

  Map<String, Object?> toJson() => {
    'theme': theme.name,
    'cpuModel': cpuModel.name,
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
    'panelRects': {
      for (final e in panelRects.entries) e.key.name: [e.value.left, e.value.top, e.value.width, e.value.height],
    },
    'panelZoom': {for (final e in panelZoom.entries) e.key.name: e.value},
    'autoArrange': autoArrange,
    'layoutLocked': layoutLocked,
    'autoScreen': autoScreen,
    'textWeight': textWeight.name,
    'editorFontWeight': editorFontWeight.name,
    'textColor': textColor,
  };
}

/// Persists [AppSettings].
abstract interface class SettingsRepository {
  Future<Result<AppSettings>> load();
  Future<Result<void>> save(AppSettings settings);
}
