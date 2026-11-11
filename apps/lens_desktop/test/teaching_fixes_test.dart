import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

/// The user's program from the bug report: no RET at the end.
const _noEnding = '''
MOV AX, 1234H
MOV BX, AX
MOV CX, AX

ADD AX, 2222H


PUSH AX
POP DX
''';

Future<AppServices> _pump(WidgetTester tester, {String? source, String example = 'lecture06_addressing.asm'}) async {
  tester.view
    ..physicalSize = const Size(1920, 1080)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = testServices();
  addTearDown(s.dispose);
  await tester.runAsync(() async {
    if (source != null) {
      s.workspace.edit(source);
    } else {
      await s.workspace.loadExample(example);
    }
    final asm = await s.workspace.assemble();
    s.session.load(asm!, fileName: 't.asm', source: s.workspace.document.text);
  });
  await tester.pumpWidget(LensDesktopApp(services: s));
  await tester.pump();
  return s;
}

void main() {
  setUpAll(loadLensFonts);

  testWidgets('a program without RET stops at its end instead of running ADD [BX+SI], AL', (tester) async {
    final s = await _pump(tester, source: _noEnding);
    expect(s.workspace.output!.warnings.single.code, 'asm.no_program_end');
    expect(s.session.snapshot.totalSteps, 6);
    for (var i = 0; i < 6; i++) {
      expect(s.session.step(), isTrue);
    }
    expect(s.session.snapshot.registers.get16(Reg16.dx), 0x3456);
    expect(s.session.step(), isFalse, reason: 'must not execute past POP DX');
    expect(s.session.snapshot.stepIndex, 6);
    expect(s.session.message, contains('ran past its last instruction'));
    expect(s.session.message, contains('ADD [BX+SI], AL'));
    expect(s.logStore.records.any((r) => r.failureCode == 'emu.ran_off_end'), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('Stage Mode shows a value only after its flight lands', (tester) async {
    final s = await _pump(tester);
    for (var i = 0; i < 3; i++) {
      s.session.step();
    }
    s.stage.enter(); // beats of MOV SI, 2
    await tester.pumpAndSettle();
    while (s.session.snapshot.plan?.instruction != 'MOV CX, [BX+SI]') {
      s.stage.next();
      await tester.pump();
    }
    expect(s.stage.beatIndex, 0);
    // The machine already ran the step, but the panels still show CX = 0000.
    expect(s.session.snapshot.registers.get16(Reg16.cx), 0x00FF);
    expect(s.stage.revealRegisters, isFalse);
    final staged = s.session.snapshot.staged(registers: s.stage.revealRegisters, memory: true, flags: true);
    expect(staged.registers.get16(Reg16.cx), 0);
    expect(staged.changed, isEmpty);
    for (var i = 0; i < 3; i++) {
      s.stage.next(); // Address, Read, Move
      await tester.pump();
    }
    expect(s.stage.beats[s.stage.beatIndex].kind, BeatKind.move);
    expect(s.stage.revealRegisters, isFalse, reason: 'still flying');
    await tester.pumpAndSettle(); // the flight lands
    expect(s.stage.revealRegisters, isTrue);
    expect(find.textContaining('CHANGED · was 0000'), findsOneWidget);
  });

  testWidgets('fast stepping keeps the light on the current target', (tester) async {
    final s = await _pump(tester);
    s.stage.enter();
    await tester.pump();
    // Hammer next without waiting for animations.
    for (var i = 0; i < 12; i++) {
      s.stage.next();
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(find.byType(StageOverlay), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('H hides the Stage card and the setting is remembered', (tester) async {
    final s = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pumpAndSettle();
    expect(find.textContaining('BEAT 1 OF'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    expect(find.textContaining('BEAT 1 OF'), findsNothing);
    expect(s.settings.settings.stageCardVisible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
    await tester.pumpAndSettle();
    expect(find.textContaining('BEAT 1 OF'), findsOneWidget);
  });

  testWidgets('hidden panels disappear and the rest take their space', (tester) async {
    final s = await _pump(tester);
    final before = tester.getSize(find.byType(RegistersPanel)).width;
    s.settings.update((x) => x.copyWith(hiddenPanels: {MainPanel.source, MainPanel.memory}));
    await tester.pumpAndSettle();
    expect(find.byType(MemoryPanel), findsNothing);
    expect(find.byType(SourcePanel), findsNothing);
    expect(find.byType(InsightCard), findsOneWidget);
    expect(tester.getSize(find.byType(RegistersPanel)).width, greaterThan(before * 1.3));
    // Stage Mode still works without the source panel (flights fall back).
    s.stage.enter();
    await tester.pumpAndSettle();
    expect(find.byType(StageOverlay), findsOneWidget);
  });

  test('new settings survive a save / load round trip', () {
    const settings = AppSettings(hiddenPanels: {MainPanel.flags}, stageCardScale: 1.4, stageCardVisible: false);
    final back = AppSettings.fromJson(settings.toJson());
    expect(back.hiddenPanels, {MainPanel.flags});
    expect(back.stageCardScale, closeTo(1.4, 1e-9));
    expect(back.stageCardVisible, isFalse);
    expect(const AppSettings().toggle(MainPanel.memory).shows(MainPanel.memory), isFalse);
  });
}
