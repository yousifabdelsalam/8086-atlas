import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/features/projector/layout/main_panel.dart';
import 'package:lens_desktop/features/projector/projector_page.dart';
import 'package:lens_desktop/features/tutorial/practice_steps.dart';
import 'package:lens_desktop/features/tutorial/practice_tour.dart';
import 'package:lens_desktop/features/tutorial/tutorial_page.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

void main() {
  setUpAll(() async {
    await loadLensFonts();
    final arabic = FontLoader('packages/lens_ui/IBMPlexSansArabic');
    for (final face in ['Regular', 'Bold']) {
      arabic.addFont(rootBundle.load('packages/lens_ui/assets/fonts/IBMPlexSansArabic-$face.ttf'));
    }
    await arabic.load();
  });

  void setViewport(WidgetTester tester, Size size) {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('the welcome is skippable and appears on each launch', (tester) async {
    setViewport(tester, const Size(1024, 768));
    final services = testServices();
    addTearDown(services.dispose);
    await tester.pumpWidget(LensDesktopApp(services: services));
    await tester.pumpAndSettle();

    expect(find.byType(ProjectorPage), findsNothing);
    final start = find.text('ابدأ التدريب');
    expect(Directionality.of(tester.element(start)), TextDirection.rtl);
    await tester.tap(find.text('تخطي'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectorPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(LensDesktopApp(services: services));
    await tester.pumpAndSettle();
    expect(start, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TutorialPage), findsNothing);
    expect(find.byType(ProjectorPage), findsOneWidget);
  });

  testWidgets('Lecture 6 guide advances through real Atlas controls and keeps the main program separate', (tester) async {
    setViewport(tester, const Size(1366, 768));
    final services = testServices();
    addTearDown(services.dispose);
    await tester.runAsync(() async {
      await rootBundle.loadString('assets/examples/$practiceExample');
      await services.workspace.loadExample('chapter07_ports.asm');
    });
    await tester.pumpWidget(LensDesktopApp(services: services, offerTutorial: false));
    await tester.pumpAndSettle();
    final original = services.workspace.document;
    final preferences = services.settings.settings;

    Future<void> click(String text, {bool settle = true}) async {
      final target = find.text(text).hitTestable();
      expect(target, findsOneWidget, reason: 'click $text');
      await tester.tap(target);
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
    }

    Future<void> key(LogicalKeyboardKey key, {bool ctrl = false, bool shift = false, bool settle = true}) async {
      if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
    }

    await click('Settings');
    await click('Keys & about');
    await click('Arabic tutorial');
    await click('ابدأ التدريب');
    final sandbox = AppScope.of(tester.element(find.byType(ProjectorPage)));
    expect(sandbox, isNot(same(services)));

    final guide = find.byType(GuideControls);
    Finder highlight() => find.byWidgetPredicate((w) => w is GuideHighlight && w.highlighted);
    var index = 0;
    void progress() {
      final step = practiceSteps[index++];
      expect(find.text(tutorialCopy(step.instruction)), findsOneWidget, reason: 'exercise $index');
      expect(tester.widget<GuideControls>(guide).target, step.target);
    }

    progress();
    await tester.tap(find.byTooltip('Lecture examples'));
    await tester.pumpAndSettle();
    await click(practiceExample);
    await tester.runAsync(() => rootBundle.loadString('assets/examples/$practiceExample'));
    await tester.pumpAndSettle();
    expect(sandbox.workspace.document.name, practiceExample);
    progress();
    await click('Machine code');
    progress();
    await click('Symbols');
    progress();
    await click('Source');
    progress();
    await click('Step');
    expect(find.text(tutorialCopy(practiceSteps[index - 1].instruction)), findsOneWidget);
    await key(LogicalKeyboardKey.arrowLeft);
    await key(LogicalKeyboardKey.arrowRight);
    expect(sandbox.session.snapshot.stepIndex, 1);
    progress();
    await key(LogicalKeyboardKey.arrowLeft);
    progress();
    await click('Step');
    progress();
    await click('Back');
    progress();
    await key(LogicalKeyboardKey.keyS);
    expect(sandbox.stage.active, isTrue);
    expect(find.text('0.5 step/s'), findsOneWidget);
    progress();
    await key(LogicalKeyboardKey.space);
    progress();
    await click('Next beat');
    expect(sandbox.stage.beats[sandbox.stage.beatIndex].flights, isEmpty);
    expect(find.text(tutorialCopy(practiceSteps[index - 1].instruction)), findsOneWidget);
    await key(LogicalKeyboardKey.arrowLeft);
    await key(LogicalKeyboardKey.arrowLeft);
    await click('Next beat');
    expect(sandbox.stage.beats[sandbox.stage.beatIndex].flights, isNotEmpty);
    progress();
    final replay = sandbox.stage.replayToken;
    await click('Replay');
    expect(sandbox.stage.replayToken, replay + 1);
    progress();
    await key(LogicalKeyboardKey.keyH);
    expect(sandbox.settings.settings.stageCardVisible, isFalse);
    progress();
    await key(LogicalKeyboardKey.keyH);
    expect(sandbox.settings.settings.stageCardVisible, isTrue);
    for (final button in ['+', '−', 'Quick']) {
      progress();
      await click(button);
    }
    expect(sandbox.stage.beats.map((b) => b.name), ['Result']);
    progress();
    await click('Off');
    expect(sandbox.stage.beats.length, 3);
    await key(LogicalKeyboardKey.space);
    for (final button in ['Full', 'Auto', 'Auto ✓']) {
      progress();
      await click(button);
    }
    expect(sandbox.stage.stepsPerSecond, 0.5);
    progress();
    await key(LogicalKeyboardKey.escape);
    progress();
    await key(LogicalKeyboardKey.keyC, settle: false);
    expect(sandbox.chip.active, isTrue);
    expect(find.text('0.5 step/s'), findsOneWidget);
    for (final button in ['Next beat', 'Replay flow', '+', '−', 'Light', 'Dark', 'Reset', 'Exit chip']) {
      progress();
      await click(button, settle: button == 'Exit chip');
    }
    expect(sandbox.session.stepsPerSecond, 2);

    progress();
    await click('Run', settle: false);
    progress();
    await click('Pause');
    progress();
    await click('Reset');
    for (var i = 0; i < 2; i++) {
      progress();
      await key(LogicalKeyboardKey.f2);
    }
    progress();
    final callBreakpoint = highlight().hitTestable();
    expect(callBreakpoint, findsOneWidget);
    await tester.tap(callBreakpoint);
    await tester.pumpAndSettle();
    progress();
    await click('Run', settle: false);
    expect(find.text(tutorialCopy(practiceSteps[index - 1].instruction)), findsOneWidget);
    for (var i = 0; i < 16 && sandbox.session.running; i++) {
      await tester.pump(const Duration(milliseconds: 450));
    }
    expect(sandbox.session.running, isFalse);
    expect(sandbox.session.snapshot.stepIndex, 6);
    progress();
    await click('Over');
    expect(sandbox.session.snapshot.stepIndex, 11);
    progress();
    await click('Screen');
    final screen = find.byType(TextScreenPanel);
    expect(tester.widget<TextScreenPanel>(screen).zoom, TextScreenPanel.defaultZoom);
    final larger = find.descendant(of: screen, matching: find.text('A+'));
    await tester.tap(larger);
    await tester.pumpAndSettle();
    expect(tester.widget<TextScreenPanel>(screen).zoom, greaterThan(TextScreenPanel.defaultZoom));
    await tester.tap(find.descendant(of: screen, matching: find.text('A−')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextScreenPanel>(screen).zoom, closeTo(TextScreenPanel.defaultZoom, 0.001));
    progress();
    await click('Stack');

    progress();
    await key(LogicalKeyboardKey.keyE);
    expect(find.byType(EditableText), findsWidgets);
    progress();
    await tester.enterText(
      find.byType(EditableText).first,
      sandbox.workspace.document.text.replaceFirst('ORG 100h', 'ORG 100h\n        MOV AX, 1234H'),
    );
    await tester.pumpAndSettle();
    progress();
    await key(LogicalKeyboardKey.keyS, ctrl: true);
    progress();
    await key(LogicalKeyboardKey.keyE, shift: true);
    expect(find.text('Editor'), findsOneWidget);
    await key(LogicalKeyboardKey.keyE, ctrl: true);
    expect(find.text('Editor'), findsNothing);
    progress();
    await click('Open');
    expect(sandbox.workspace.document.text, contains('ORG 100h\n        MOV AX, 1234H'));
    progress();
    final address = find.descendant(of: find.byType(AddressField), matching: find.byType(EditableText));
    await tester.enterText(address, 'arr');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    progress();
    expect(tester.widget<EditableText>(address).focusNode.hasPrimaryFocus, isTrue);
    await key(LogicalKeyboardKey.keyM);
    for (final text in ['SS:SP', 'Dec', 'Hex']) {
      progress();
      await click(text);
    }
    progress();
    await key(LogicalKeyboardKey.escape);

    progress();
    await key(LogicalKeyboardKey.equal, ctrl: true, shift: true);
    expect(sandbox.settings.settings.zoom, 1.1);
    progress();
    await key(LogicalKeyboardKey.minus, ctrl: true);
    progress();
    await click('A+');
    expect(tester.widget<GuideControls>(guide).target, 'A−');
    await click('الخطوة اللي قبلها');
    expect(tester.widget<GuideControls>(guide).target, 'A+');
    await tester.tap(highlight().hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<GuideControls>(guide).target, 'A−');
    // The first code zoom click also selects the Source panel.
    progress();
    await tester.tap(highlight().hitTestable());
    await tester.pumpAndSettle();
    progress();
    final memory = find.byKey(const ValueKey(MainPanel.memory));
    await tester.tapAt(tester.getRect(memory).center);
    await tester.pumpAndSettle();
    progress();
    var bounds = tester.getRect(memory);
    await tester.dragFrom(Offset(bounds.center.dx, bounds.top + 2), const Offset(-42, -24));
    await tester.pumpAndSettle();
    progress();
    bounds = tester.getRect(memory);
    await tester.dragFrom(Offset(bounds.right - 2, bounds.center.dy), const Offset(-52, 0));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      progress();
      await tester.tap(highlight().hitTestable());
      await tester.pumpAndSettle();
    }
    expect(sandbox.settings.settings.shows(MainPanel.memory), isFalse);
    progress();
    await key(LogicalKeyboardKey.keyZ, ctrl: true);
    expect(sandbox.settings.settings.shows(MainPanel.memory), isTrue);
    progress();
    await key(LogicalKeyboardKey.keyZ, ctrl: true, shift: true);
    expect(sandbox.settings.settings.shows(MainPanel.memory), isFalse);

    for (final button in ['Settings', '○  Memory']) {
      progress();
      await click(button);
    }
    final flagsPreview = find.byKey(const ValueKey(('settings preview', MainPanel.flags)));
    final memoryPreview = find.byKey(const ValueKey(('settings preview', MainPanel.memory)));
    expect(memoryPreview, findsOneWidget);
    progress();
    await click('✓  Flags');
    expect(flagsPreview, findsNothing);
    await click('Show all');
    expect(flagsPreview, findsOneWidget);
    progress();
    final movedMemory = tester.getRect(memoryPreview);
    await click('Arrange now');
    expect(tester.getRect(memoryPreview), isNot(movedMemory));
    progress();
    await click('Auto-arrange: off');
    final registers = find.byKey(const ValueKey(('settings preview', MainPanel.registers)));
    final originalRegisters = tester.getRect(registers);
    progress();
    await click('✓  Memory');
    expect(memoryPreview, findsNothing);
    expect(tester.getRect(registers), isNot(originalRegisters));
    for (final button in ['Show all', 'Lock layout', 'Save and lock', 'Unlock layout']) {
      progress();
      await click(button);
    }
    for (var i = 0; i < 3; i++) {
      progress();
      await tester.tap(highlight().hitTestable());
      await tester.pumpAndSettle();
    }
    for (final button in [
      'Reset every panel',
      'Extra bold',
      'High Contrast',
      '80386 (real mode subset)',
      '8086',
      'Diagnostics',
      'Keys & about',
      '‹ Back',
      'Theme',
    ]) {
      progress();
      if (button == 'Extra bold') {
        await tester.tap(highlight().hitTestable());
        await tester.pumpAndSettle();
      } else {
        await click(button);
      }
    }
    for (var i = 0; i < 2; i++) {
      progress();
      await key(LogicalKeyboardKey.keyB);
    }

    expect(index, practiceSteps.length);
    expect(find.text('التدريب خلص'), findsOneWidget);
    await click('افتح البرنامج');
    expect(find.byType(PracticeTour), findsNothing);
    expect(services.workspace.document, same(original));
    expect(services.settings.settings, same(preferences));
    expect(tester.takeException(), isNull);
  });

  testWidgets('practice fits the hall viewport and can be left at any time', (tester) async {
    setViewport(tester, const Size(1024, 768));
    final services = testServices();
    addTearDown(services.dispose);
    await tester.pumpWidget(LensDesktopApp(services: services));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ابدأ التدريب'));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectorPage), findsOneWidget);
    await tester.tap(find.text('عدّي الخطوة'));
    await tester.pumpAndSettle();
    expect(tester.widget<GuideControls>(find.byType(GuideControls)).target, 'Machine code');
    await tester.tap(find.text('الخطوة اللي قبلها'));
    await tester.pumpAndSettle();
    expect(find.text(tutorialCopy(practiceSteps[0].instruction)), findsOneWidget);
    expect(tester.widget<GuideControls>(find.byType(GuideControls)).target, 'Examples');
    await tester.tap(find.text('الخطوة اللي بعدها'));
    await tester.pumpAndSettle();
    expect(tester.widget<GuideControls>(find.byType(GuideControls)).target, 'Machine code');
    await tester.tap(find.text('اخرج من التدريب'));
    await tester.pumpAndSettle();
    expect(find.byType(PracticeTour), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long Chapter 7 labels fit without touching the mnemonic column', (tester) async {
    setViewport(tester, const Size(1920, 1080));
    final services = testServices();
    addTearDown(services.dispose);
    await tester.runAsync(() => services.workspace.loadExample('chapter07_ports.asm'));
    services.settings.update((s) => s.copyWith(codeZoom: 0.9));
    await tester.pumpWidget(LensDesktopApp(services: services, offerTutorial: false));
    await tester.pumpAndSettle();
    for (final label in ['OUTPUT_PORT', 'THRESHOLD', 'send_samples:']) {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      final box = tester.renderObject<RenderParagraph>(finder);
      expect(box.size.width, greaterThan(box.getMaxIntrinsicWidth(double.infinity)), reason: label);
    }
  });
}
