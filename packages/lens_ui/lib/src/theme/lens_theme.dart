import 'package:flutter/widgets.dart';

/// The three themes of the brief.
enum LensThemeKind { projectorLight, labDark, highContrast }

/// Colour tokens. Each meaning has exactly one colour (and a tint), so a colour
/// is never reused for something else. Every coloured state also carries a
/// text label in the widgets.
@immutable
final class LensPalette {
  const LensPalette({
    required this.ink,
    required this.canvas,
    required this.panel,
    required this.border,
    required this.muted,
    required this.code,
    required this.codeTint,
    required this.changed,
    required this.changedTint,
    required this.changedBright,
    required this.address,
    required this.addressTint,
    required this.addressText,
    required this.stack,
    required this.stackTint,
    required this.physical,
    required this.physicalTint,
    required this.physicalBright,
    required this.breakpoint,
    required this.lost,
    required this.topBar,
    required this.onTopBar,
    required this.subtle,
  });

  final Color ink;
  final Color canvas;
  final Color panel;
  final Color border;
  final Color muted;
  final Color code;
  final Color codeTint;
  final Color changed;
  final Color changedTint;
  final Color changedBright;
  final Color address;
  final Color addressTint;
  final Color addressText;
  final Color stack;
  final Color stackTint;
  final Color physical;
  final Color physicalTint;
  final Color physicalBright;
  final Color breakpoint;
  final Color lost;
  final Color topBar;
  final Color onTopBar;

  /// Quiet fill for empty cells and chips.
  final Color subtle;

  /// Stage Mode / Chip View colours (same in every theme).
  static const stageBackground = Color(0xFF070B14);
  static const stagePanel = Color(0xFF131C2E);
  static const stageBorder = Color(0xFF33415C);
  static const stageDim = Color(0xD1060A12); // rgba(6,10,18,0.82)

  static const projectorLight = LensPalette(
    ink: Color(0xFF0B1220),
    canvas: Color(0xFFE9EDF3),
    panel: Color(0xFFFFFFFF),
    border: Color(0xFFC9D1DC),
    muted: Color(0xFF475467),
    code: Color(0xFF1A56DB),
    codeTint: Color(0xFFE3ECFF),
    changed: Color(0xFF067647),
    changedTint: Color(0xFFDCFAE6),
    changedBright: Color(0xFF6CE9A6),
    address: Color(0xFFDC6803),
    addressTint: Color(0xFFFFFAEB),
    addressText: Color(0xFF93370D),
    stack: Color(0xFF6927DA),
    stackTint: Color(0xFFEFE6FF),
    physical: Color(0xFF0E7490),
    physicalTint: Color(0xFFECFDFF),
    physicalBright: Color(0xFF22CCEE),
    breakpoint: Color(0xFFC01048),
    lost: Color(0xFFD92D20),
    topBar: Color(0xFF0B1220),
    onTopBar: Color(0xFFFFFFFF),
    subtle: Color(0xFFF2F4F7),
  );

  static const labDark = LensPalette(
    ink: Color(0xFFE9EDF3),
    canvas: Color(0xFF070B14),
    panel: Color(0xFF131C2E),
    border: Color(0xFF33415C),
    muted: Color(0xFF98A2B3),
    code: Color(0xFF84ADFF),
    codeTint: Color(0xFF1A2B52),
    changed: Color(0xFF6CE9A6),
    changedTint: Color(0xFF0D3B27),
    changedBright: Color(0xFF6CE9A6),
    address: Color(0xFFFDB022),
    addressTint: Color(0xFF3A2808),
    addressText: Color(0xFFFEC84B),
    stack: Color(0xFFBDB4FE),
    stackTint: Color(0xFF2B1F55),
    physical: Color(0xFF22CCEE),
    physicalTint: Color(0xFF0B3340),
    physicalBright: Color(0xFF22CCEE),
    breakpoint: Color(0xFFF670C7),
    lost: Color(0xFFF97066),
    topBar: Color(0xFF0B1220),
    onTopBar: Color(0xFFFFFFFF),
    subtle: Color(0xFF1B2538),
  );

  static const highContrast = LensPalette(
    ink: Color(0xFF000000),
    canvas: Color(0xFFFFFFFF),
    panel: Color(0xFFFFFFFF),
    border: Color(0xFF000000),
    muted: Color(0xFF1D2939),
    code: Color(0xFF0B3FB3),
    codeTint: Color(0xFFD1E0FF),
    changed: Color(0xFF054F31),
    changedTint: Color(0xFFC6F6D5),
    changedBright: Color(0xFF6CE9A6),
    address: Color(0xFFB54708),
    addressTint: Color(0xFFFEF0C7),
    addressText: Color(0xFF7A2E0E),
    stack: Color(0xFF4A1FB8),
    stackTint: Color(0xFFE4D9FF),
    physical: Color(0xFF0B4A5E),
    physicalTint: Color(0xFFCFF9FE),
    physicalBright: Color(0xFF22CCEE),
    breakpoint: Color(0xFF9F0B3A),
    lost: Color(0xFFB42318),
    topBar: Color(0xFF000000),
    onTopBar: Color(0xFFFFFFFF),
    subtle: Color(0xFFEAECF0),
  );

  static LensPalette of(LensThemeKind kind) => switch (kind) {
    LensThemeKind.projectorLight => projectorLight,
    LensThemeKind.labDark => labDark,
    LensThemeKind.highContrast => highContrast,
  };

  /// The same palette with another colour for normal text.
  LensPalette withInk(Color ink) => LensPalette(
    ink: ink,
    canvas: canvas,
    panel: panel,
    border: border,
    muted: muted,
    code: code,
    codeTint: codeTint,
    changed: changed,
    changedTint: changedTint,
    changedBright: changedBright,
    address: address,
    addressTint: addressTint,
    addressText: addressText,
    stack: stack,
    stackTint: stackTint,
    physical: physical,
    physicalTint: physicalTint,
    physicalBright: physicalBright,
    breakpoint: breakpoint,
    lost: lost,
    topBar: topBar,
    onTopBar: onTopBar,
    subtle: subtle,
  );
}

/// Fonts bundled in this package.
abstract final class LensFonts {
  static const sans = 'IBMPlexSans';
  static const mono = 'JetBrainsMono';
  static const projectionMono = 'JetBrainsMonoProjection';
  static const package = 'lens_ui';
}

/// Theme data for every Lens86 widget: palette, scale and stroke weights.
@immutable
final class LensThemeData {
  const LensThemeData({
    this.kind = LensThemeKind.projectorLight,
    this.scale = 1.0,
    this.liteMode = false,
    this.weightBoost = 0,
    this.ink,
    this.codeWeight,
  });

  final LensThemeKind kind;

  /// Multiplies every size; 1.0 is the 1920×1080 projector layout.
  final double scale;

  /// Weak-GPU mode: no glows, simpler animation.
  final bool liteMode;

  /// Makes all text thicker by this many weight steps (0–2), for readers at
  /// the back of the room.
  final int weightBoost;

  /// The instructor's own colour for normal text (null = the theme's).
  final Color? ink;

  /// An explicit JetBrains Mono weight, scoped to the source and editor.
  final FontWeight? codeWeight;

  LensPalette get palette => ink == null ? LensPalette.of(kind) : LensPalette.of(kind).withInk(ink!);
  bool get highContrast => kind == LensThemeKind.highContrast;
  bool get dark => kind == LensThemeKind.labDark;

  /// Panel border width (1.5 px, thicker in High Contrast).
  double get border => (highContrast ? 2.5 : 1.5) * scale;

  /// Emphasis border for changed / address tiles (3 px).
  double get emphasis => (highContrast ? 4.0 : 3.0) * scale;

  double px(double v) => v * scale;

  FontWeight _w(FontWeight w) {
    final steps = (highContrast ? 1 : 0) + weightBoost;
    if (steps == 0) return w;
    final i = FontWeight.values.indexOf(w);
    return FontWeight.values[(i + steps).clamp(0, FontWeight.values.length - 1)];
  }

  /// UI text (IBM Plex Sans). Never below 14 px at scale 1.
  TextStyle sans(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height, double? spacing}) => TextStyle(
    fontFamily: LensFonts.sans,
    package: LensFonts.package,
    fontSize: (size < 14 ? 14 : size) * scale,
    fontWeight: _w(weight),
    color: color ?? palette.ink,
    height: height,
    letterSpacing: spacing,
  );

  /// Code, values and addresses (JetBrains Mono).
  TextStyle mono(double size, {FontWeight weight = FontWeight.w500, Color? color, double? height}) => TextStyle(
    fontFamily: codeWeight == null ? LensFonts.mono : LensFonts.projectionMono,
    package: LensFonts.package,
    fontSize: (size < 14 ? 14 : size) * scale,
    fontWeight: codeWeight ?? _w(weight),
    color: color ?? palette.ink,
    height: height,
  );

  LensThemeData copyWith({LensThemeKind? kind, double? scale, bool? liteMode, FontWeight? codeWeight}) => LensThemeData(
    kind: kind ?? this.kind,
    scale: scale ?? this.scale,
    liteMode: liteMode ?? this.liteMode,
    weightBoost: weightBoost,
    codeWeight: codeWeight ?? this.codeWeight,
    // A custom text colour belongs to the theme it was picked for.
    ink: kind == null || kind == this.kind ? ink : null,
  );

  @override
  bool operator ==(Object other) =>
      other is LensThemeData &&
      other.kind == kind &&
      other.scale == scale &&
      other.liteMode == liteMode &&
      other.weightBoost == weightBoost &&
      other.codeWeight == codeWeight &&
      other.ink == ink;

  @override
  int get hashCode => Object.hash(kind, scale, liteMode, weightBoost, ink, codeWeight);
}

/// Provides [LensThemeData] to the widget tree.
final class LensTheme extends InheritedWidget {
  const LensTheme({super.key, required this.data, required super.child});

  final LensThemeData data;

  static LensThemeData of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LensTheme>()?.data ?? const LensThemeData();

  @override
  bool updateShouldNotify(LensTheme oldWidget) => oldWidget.data != data;
}
