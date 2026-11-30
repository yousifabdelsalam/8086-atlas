import 'package:emu_core/emu_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

/// x86-64 mode end to end in the UI: the 64-bit register panel, the 8-byte
/// stack, Stage Mode and Chip View must render every step without an error
/// or an overflow.
void main() {
  setUpAll(loadLensFonts);

  testWidgets('x86-64 program in the projector, Stage Mode and Chip View', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    addTearDown(s.dispose);
    await tester.runAsync(() async {
      // Lite mode off: a slow CI machine must not switch it on mid-test.
      s.settings.update((x) => x.copyWith(cpuModel: CpuModel.x64, lite: LiteSetting.off));
      await s.workspace.loadExample('x64_registers.asm');
      final asm = await s.workspace.assemble(model: CpuModel.x64);
      expect(asm, isNotNull);
      s.session.load(asm!, fileName: 'x64_registers.asm', source: s.workspace.document.text);
    });
    await tester.pumpWidget(LensDesktopApp(services: s, offerTutorial: false));
    await tester.pump();
    expect(find.byType(RegistersPanel), findsOneWidget);
    expect(find.text('RAX'), findsWidgets);

    // Plain stepping.
    for (var i = 0; i < 8; i++) {
      s.session.step();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: 'step ${i + 1}');
    }
    await expectLater(find.byType(LensDesktopApp), matchesGoldenFile('goldens/x64_projector.png'));

    // Stage Mode through a PUSH and a scaled memory read.
    s.stage
      ..setMotion(MotionLevel.full)
      ..enter();
    await tester.pump();
    for (var i = 0; i < 30; i++) {
      s.stage.next();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'stage beat ${i + 1}');
    }
    s.stage.exit();
    await tester.pump(const Duration(milliseconds: 500));

    // Chip View.
    s.session.reset();
    s.chip.enter();
    await tester.pump();
    for (var i = 0; i < 25; i++) {
      s.chip.next();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'chip step ${i + 1}');
    }
    await expectLater(find.byType(LensDesktopApp), matchesGoldenFile('goldens/x64_chip.png'));
    s.chip.exit();
    await tester.pumpWidget(const SizedBox());
  });
}
