import 'package:emu_core/emu_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

/// Brief M4: screenshots of the projector view at step 4 of the golden
/// program and of Stage Mode at beat 4. Regenerate with:
///   flutter test --update-goldens test/projector_golden_test.dart
void main() {
  setUpAll(loadLensFonts);

  Future<AppServices> pumpGolden(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = testServices();
    addTearDown(services.dispose);
    await tester.runAsync(() async {
      await services.workspace.loadExample('lecture06_addressing.asm');
      final assembly = await services.workspace.assemble();
      final doc = services.workspace.document;
      services.session.load(assembly!, fileName: doc.name, source: doc.text);
    });
    await tester.pumpWidget(LensDesktopApp(services: services));
    for (var i = 0; i < 4; i++) {
      services.session.step();
    }
    await tester.pumpAndSettle();
    return services;
  }

  testWidgets('projector view at step 4 (MOV CX, [BX+SI])', (tester) async {
    final services = await pumpGolden(tester);
    final s = services.session.snapshot;
    expect(s.stepIndex, 4);
    expect(s.registers.get16(Reg16.cx), 0x00FF);
    expect(find.text('NEXT ▸ IP'), findsOneWidget);
    expect(find.textContaining('CHANGED · was 0000'), findsOneWidget);
    expect(find.text('USED FOR ADDRESS'), findsWidgets);
    // Default layout: no insight card, the stack gets a full column.
    expect(find.byType(InsightCard), findsNothing);
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/projector_step4.png'));
    // The insight card is still one click away in Settings → Panels.
    services.settings.update((x) => x.toggle(MainPanel.insight));
    await tester.pumpAndSettle();
    expect(find.text('Copy one word from memory into CX'), findsOneWidget);
  });

  testWidgets('Chip View: PUSH AX, step 3 "AX to memory" (M5)', (tester) async {
    final services = await pumpGolden(tester);
    services.session
      ..step() // ADD AX, CX
      ..step(); // PUSH AX
    services.chip.enter();
    await tester.pump();
    services.chip
      ..next()
      ..next();
    expect(services.chip.plan!.labels, ['SP − 2', 'SS:SP to address bus', 'AX to memory']);
    expect(services.chip.stepIndex, 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ChipView), findsOneWidget);
    expect(find.text('receiving 1333h'), findsOneWidget);
    final journey = services.chip.journey;
    expect(journey.map((j) => j.summary), containsAll(['instruction bytes → AX', 'AX → stack 16FFCh', 'stack 16FFCh → AX']));
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/chip_view_push.png'));

    // Clicking a journey card seeks there and replays its flow.
    services.chip.select(4);
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 4);
    expect(services.chip.plan!.instruction, 'MOV CX, [BX+SI]');
    expect(services.chip.stepIndex, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Stage caption avoids the lit element and can be dragged', (tester) async {
    final services = await pumpGolden(tester);
    services.stage.enter();
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      services.stage.next();
      await tester.pumpAndSettle();
    }
    final caption = find.ancestor(of: find.text('BEAT 4 OF 5 · MOVE'), matching: find.byType(Container)).first;
    final lit = tester.getRect(find.text('Count'));
    final before = tester.getRect(caption);
    expect(before.overlaps(lit), isFalse, reason: 'caption $before covers the CX tile $lit');
    await tester.drag(find.text('BEAT 4 OF 5 · MOVE'), const Offset(-200, 150));
    await tester.pump();
    final after = tester.getRect(caption);
    expect(after.topLeft.dx, lessThan(before.topLeft.dx));
    expect(find.textContaining('Pinned ·'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('the opened program is assembled on startup (no F5 needed)', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = testServices();
    addTearDown(services.dispose);
    await tester.runAsync(() => services.workspace.loadExample('lecture06_addressing.asm'));
    expect(services.session.loaded, isFalse);
    await tester.pumpWidget(LensDesktopApp(services: services));
    await tester.pump();
    await tester.pump();
    expect(services.session.loaded, isTrue);
    expect(services.session.snapshot.nextInstruction, 'MOV AX, 1234h');
    await tester.pumpAndSettle();
  });

  testWidgets('arrow keys step forward and back everywhere', (tester) async {
    final services = await pumpGolden(tester); // at step 4
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 5);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 4);

    // Stage Mode: arrows move between beats.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(services.stage.beatIndex, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(services.stage.beatIndex, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Spotlight: Step / Back buttons and arrows.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pumpAndSettle();
    expect(find.byType(MemorySpotlight), findsOneWidget);
    await tester.tap(find.text('Step'));
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 5);
    await tester.tap(find.text('Back'));
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 4);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(services.session.snapshot.stepIndex, 5);
    await tester.pumpAndSettle();
  });

  testWidgets('Stage Mode at beat 4 (Move: the bytes cross)', (tester) async {
    final services = await pumpGolden(tester);
    services.stage.enter();
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      services.stage.next();
      await tester.pumpAndSettle();
    }
    expect(services.stage.beatIndex, 3);
    expect(services.stage.beats[3].name, 'Move');
    expect(find.text('BEAT 4 OF 5 · MOVE'), findsOneWidget);
    expect(find.byType(StageOverlay), findsOneWidget);
    // Freeze the flight half-way so the crossing bytes are visible.
    await tester.pumpWidget(LensDesktopApp(services: services));
    services.stage.replay();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/stage_beat4.png'));
    await tester.pumpAndSettle();
  });
}
