import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lens_ui/lens_ui.dart';

import 'core/di/app_scope.dart';
import 'features/projector/projector_page.dart';
import 'features/settings/presentation/settings_page.dart';

/// Root widget: theme, scale-to-window, Lite mode watcher and the two pages.
final class LensDesktopApp extends StatelessWidget {
  const LensDesktopApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      child: MaterialApp(
        title: 'Lens86',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, fontFamily: LensFonts.sans, splashFactory: NoSplash.splashFactory),
        home: const AppShell(),
      ),
    );
  }
}

/// Scales the 1920×1080 projector design to the window, applies the user's
/// theme and zoom, and switches between the projector and settings.
final class AppShell extends StatefulWidget {
  const AppShell({super.key});

  /// Largest zoom applied to the top bar, status line and settings.
  static const chromeZoomLimit = 1.25;

  @override
  State<AppShell> createState() => _AppShellState();
}

final class _AppShellState extends State<AppShell> {
  bool _settingsOpen = false;
  LiteModeMonitor? _monitor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_monitor == null) {
      final settings = AppScope.of(context).settings;
      _monitor = LiteModeMonitor(onSlow: settings.reportSlowFrames)..start();
    }
  }

  @override
  void dispose() {
    _monitor?.stop();
    super.dispose();
  }

  /// The doctor's text colour, if it can be read on this theme (a dark
  /// colour picked for a light theme is ignored on the dark one).
  static Color? _ink(int? argb, LensThemeKind theme) {
    if (argb == null) return null;
    final color = Color(argb);
    final darkText = color.computeLuminance() < 0.4;
    return darkText == (theme != LensThemeKind.labDark) ? color : null;
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    return ListenableBuilder(
      listenable: services.settings,
      builder: (context, _) {
        final settings = services.settings.settings;
        return LayoutBuilder(
          builder: (context, box) {
            final fit = math.min(box.maxWidth / 1920, box.maxHeight / 1080);
            // Zoom enlarges the panels fully (they scroll when they no longer
            // fit); the bars and buttons only grow a little, so they never
            // crowd out the screen.
            final data = LensThemeData(
              kind: settings.theme,
              scale: (fit * math.min(settings.zoom, AppShell.chromeZoomLimit)).clamp(0.35, 3.0),
              liteMode: services.settings.liteActive,
              weightBoost: settings.textWeight.boost,
              ink: _ink(settings.textColor, settings.theme),
            );
            return LensTheme(
              data: data,
              child: Material(
                color: data.palette.canvas,
                child: _settingsOpen
                    ? Focus(
                        autofocus: true,
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                            setState(() => _settingsOpen = false);
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: SettingsPage(onClose: () => setState(() => _settingsOpen = false)),
                      )
                    : ProjectorPage(onOpenSettings: () => setState(() => _settingsOpen = true)),
              ),
            );
          },
        );
      },
    );
  }
}
