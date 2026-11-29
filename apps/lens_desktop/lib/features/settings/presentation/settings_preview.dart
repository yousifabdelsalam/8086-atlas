import 'package:emu_core/emu_core.dart';
import 'package:flutter/material.dart';
import 'package:lens_ui/lens_ui.dart';

import '../../tutorial/tutorial_page.dart';
import '../domain/app_settings.dart';

/// Shows how the practice settings affect the actual projector layout.
final class SettingsPreview extends StatelessWidget {
  const SettingsPreview({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final locked = settings.layoutLocked ? 'الترتيب متثبت' : 'الترتيب قابل للتعديل';
    return LensPanel(
      background: p.subtle,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('معاينة شكل العرض', textDirection: TextDirection.rtl, style: tutorialText(17, p.ink, bold: true)),
          Text(locked, textDirection: TextDirection.rtl, style: tutorialText(13, p.muted)),
          const SizedBox(height: 6),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: AspectRatio(
                aspectRatio: 1.95,
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, box) => Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final MapEntry(:key, :value) in settings.panelLayout.entries)
                          Positioned.fromRect(
                            key: ValueKey(('settings preview', key)),
                            rect: Rect.fromLTWH(
                              value.left * box.maxWidth,
                              value.top * box.maxHeight,
                              value.width * box.maxWidth,
                              value.height * box.maxHeight,
                            ),
                            child: _panel(t, key),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (settings.stageCardVisible)
            Align(
              alignment: Alignment.centerRight,
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.topBar, borderRadius: BorderRadius.circular(5)),
                child: Padding(
                  padding: EdgeInsets.all(5 * settings.stageCardScale),
                  child: Text(
                    'Stage Mode card · ${(settings.stageCardScale * 100).round()}%',
                    style: TextStyle(
                      fontFamily: t.sans(15).fontFamily,
                      color: p.onTopBar,
                      fontSize: (11 * settings.stageCardScale).clamp(8, 20),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _panel(LensThemeData t, MainPanel panel) {
    final p = t.palette;
    final detail = switch (panel) {
      MainPanel.source => switch (settings.cpuModel) {
        CpuModel.i80386 => 'MOV EAX, 1234h',
        CpuModel.x64 => 'MOV RAX, 1234h',
        CpuModel.i8086 => 'MOV AX, 1234h',
      },
      MainPanel.registers => switch (settings.cpuModel) {
        CpuModel.i80386 => 'EAX = 00001234',
        CpuModel.x64 => 'RAX = 0000000000001234',
        CpuModel.i8086 => 'AX = 1234',
      },
      MainPanel.flags => 'ZF 0   CF 0',
      MainPanel.memory => 'B8 34 12',
      MainPanel.stack => 'FFFE  0000',
    };
    final zoom = settings.zoom * (settings.panelZoom[panel] ?? 1) * (panel == MainPanel.source ? settings.codeZoom : 1);
    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: settings.layoutLocked ? p.border : p.code),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(panel.label, style: t.sans(16, weight: FontWeight.w700).copyWith(fontSize: 9)),
              Text(
                detail,
                style: t
                    .copyWith(codeWeight: panel == MainPanel.source ? settings.editorFontWeight.weight : null)
                    .mono(16, color: p.code)
                    .copyWith(fontSize: (8 * zoom).clamp(5, 22)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
