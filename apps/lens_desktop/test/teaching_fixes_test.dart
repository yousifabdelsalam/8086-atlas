import 'dart:ui' as ui;

import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/material.dart' show Scrollbar;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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

const _stackLesson = '''
MOV AX, 1234H
MOV BX, 5678H
PUSH AX
PUSH BX
POP DX
POP CX
END
''';

Future<AppServices> _pump(WidgetTester tester, {String? source, String example = 'lecture06_addressing.asm', GlobalKey? boundaryKey}) async {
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
  final app = LensDesktopApp(services: s, offerTutorial: false);
  await tester.pumpWidget(boundaryKey == null ? app : RepaintBoundary(key: boundaryKey, child: app));
  await tester.pump();
  return s;
}

Future<List<int>?> _redPixels(WidgetTester tester, GlobalKey boundaryKey, List<(int, int)> points) => tester.runAsync(() async {
  final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return [for (final (x, y) in points) bytes.getUint8((y * image.width + x) * 4)];
  } finally {
    image.dispose();
  }
});

void main() {
  setUpAll(loadLensFonts);

  testWidgets('END completes the stack lesson without decoding past the last POP', (tester) async {
    final s = await _pump(tester, source: _stackLesson);
    expect(find.text('8086 Atlas'), findsOneWidget);
    expect(s.workspace.output!.warnings.single.code, 'asm.no_program_end');
    expect(s.session.snapshot.totalSteps, 6);
    for (var i = 0; i < 6; i++) {
      expect(s.session.step(), isTrue);
    }
    expect(s.session.snapshot.registers.get16(Reg16.dx), 0x5678);
    expect(s.session.snapshot.registers.get16(Reg16.cx), 0x1234);
    expect(s.session.snapshot.status.state, MachineState.completed);
    expect(s.session.snapshot.nextInstruction, isNull);
    expect(s.session.nextLength, 0);
    expect(s.session.step(), isFalse, reason: 'must not execute past POP CX');
    expect(s.session.snapshot.stepIndex, 6);
    expect(s.session.message, contains('End of program'));
    expect(s.session.messageIsNotice, isFalse);
    s.session.step(); // stepping again does not log it again
    expect(s.logStore.records.where((r) => r.failureCode == 'emu.ran_off_end'), hasLength(1));
    expect(s.session.message, isNot(contains('ADD')));
    s.session.stepBack();
    expect(s.session.snapshot.status.state, MachineState.ready);
    expect(s.session.snapshot.nextInstruction, 'POP CX');
    s.session.seek(12);
    expect(s.session.snapshot.stepIndex, 6);
    expect(s.session.snapshot.status.state, MachineState.completed);
    await tester.pumpAndSettle();
  });

  testWidgets('Stage Mode adjusts SP in place and reveals POP CX when the value lands', (tester) async {
    final s = await _pump(tester, source: _stackLesson);
    for (var i = 0; i < 3; i++) {
      expect(s.session.step(), isTrue);
    }
    final push = s.session.snapshot.plan!;
    expect(push.beats.singleWhere((beat) => beat.kind == BeatKind.stack).focus, Anchors.reg(CpuRegister.sp));
    expect(push.beats.expand((beat) => beat.flights).map((flight) => flight.from), isNot(contains(Anchors.alu)));
    for (var i = 0; i < 3; i++) {
      expect(s.session.step(), isTrue);
    }
    await tester.pumpAndSettle();
    s.stage.enter();
    await tester.pumpAndSettle();
    while (s.stage.beats[s.stage.beatIndex].kind != BeatKind.stack) {
      s.stage.next();
      await tester.pumpAndSettle();
    }
    expect(s.stage.beats[s.stage.beatIndex].flights, isEmpty);
    expect(find.text('ALU'), findsNothing);
    final adjustingSp = s.session.snapshot.staged(
      registers: s.stage.revealRegisters,
      stackPointer: s.stage.revealStackPointer,
      memory: s.stage.revealMemory,
      flags: s.stage.revealFlags,
    );
    expect(adjustingSp.registers.get16(Reg16.sp), 0xFFFE);
    expect(adjustingSp.registers.get16(Reg16.cx), 0);
    s.stage.next();
    await tester.pump();
    final flight = s.stage.beats[s.stage.beatIndex].flights.single;
    expect(flight.from, Anchors.stack(0xFFFC));
    expect(flight.to, Anchors.reg(CpuRegister.cx));
    expect(s.stage.revealRegisters, isFalse);
    await tester.pumpAndSettle();
    expect(s.stage.revealRegisters, isTrue);
    expect(s.session.snapshot.registers.get16(Reg16.cx), 0x1234);
  });

  testWidgets('Stage Mode reveals MUL and DIV register values after their result flights', (tester) async {
    final s = await _pump(tester, source: 'MOV AL, 25\nMOV BL, 12\nMUL BL\nMOV BL, 7\nDIV BL\nEND');
    for (final (steps, expected, headline) in [
      (3, 0x012C, 'AX = 012Ch'),
      (2, 0x062A, 'AL = 2Ah · AH = 06h'),
    ]) {
      for (var i = 0; i < steps; i++) {
        expect(s.session.step(), isTrue);
      }
      s.stage.enter();
      await tester.pumpAndSettle();
      while (s.stage.beats[s.stage.beatIndex].kind != BeatKind.result) {
        s.stage.next();
        await tester.pump();
      }
      expect(find.text(headline), findsOneWidget);
      expect(s.stage.revealRegisters, isFalse);
      expect(s.stage.beats[s.stage.beatIndex].flights, isNotEmpty);
      await tester.pumpAndSettle();
      expect(s.stage.revealRegisters, isTrue);
      expect(s.session.snapshot.registers.get16(Reg16.ax), expected);
      s.stage.exit();
    }
  });

  testWidgets('Stage Mode draws a destination for a general OUT port', (tester) async {
    final s = await _pump(tester, source: 'MOV DX, 037Bh\nMOV AL, 42h\nOUT DX, AL\nHLT\nEND');
    for (var i = 0; i < 3; i++) {
      expect(s.session.step(), isTrue);
    }
    await tester.pumpAndSettle();
    s.stage.enter();
    await tester.pumpAndSettle();
    s.stage.next();
    await tester.pumpAndSettle();
    s.stage.next();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1125));
    final result = s.stage.beats[s.stage.beatIndex];
    expect(result.flights.single.to, Anchors.port(0x037B));
    expect(find.text('42h goes to port 037Bh'), findsOneWidget);
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/stage_io_port.png'));
    await tester.pumpAndSettle();
  });

  testWidgets('a jump into data still stops with an address error', (tester) async {
    final s = await _pump(tester, source: 'ORG 100h\nJMP dataBytes\ndataBytes: DB 0, 0\nEND');
    expect(s.session.step(), isTrue);
    expect(s.session.snapshot.status.state, MachineState.faulted);
    expect(s.session.snapshot.nextInstruction, isNull);
    expect(s.session.message, contains('outside the assembled code'));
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

  testWidgets('Stage Mode keeps the focus and landing spotlights oval', (tester) async {
    final registry = AnchorRegistry();
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: boundaryKey,
          child: AnchorScope(
            registry: registry,
            child: LensTheme(
              data: const LensThemeData(),
              child: Stack(
                children: [
                  const Positioned.fill(child: ColoredBox(color: Color(0xFFFFFFFF))),
                  const Positioned(
                    left: 100,
                    top: 50,
                    child: LensAnchor(id: 'source', child: SizedBox(width: 50, height: 30)),
                  ),
                  const Positioned(
                    left: 100,
                    top: 170,
                    child: LensAnchor(id: 'focus', child: SizedBox(width: 250, height: 180)),
                  ),
                  const Positioned(
                    left: 500,
                    top: 170,
                    child: LensAnchor(id: 'destination', child: SizedBox(width: 50, height: 30)),
                  ),
                  Positioned.fill(
                    child: StageOverlay(
                      registry: registry,
                      beats: const [
                        Beat(
                          kind: BeatKind.move,
                          name: 'Move',
                          headline: '',
                          body: '',
                          focus: 'focus',
                          flights: [Flight(value: 'FF', from: 'source', to: 'destination')],
                        ),
                      ],
                      beatIndex: 0,
                      instruction: 'MOV',
                      cardVisible: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Future<List<int>?> sample(List<(int, int)> points) => _redPixels(tester, boundaryKey, points);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(await sample([(525, 185)]), [lessThan(100)], reason: 'the second oval appears only near landing');

    await tester.pumpAndSettle();
    expect(await sample([(101, 171), (348, 348), (80, 260), (80, 145)]), [255, 255, 255, lessThan(100)]);
    expect(await sample([(525, 185), (491, 185), (491, 162), (425, 185)]), [255, 255, lessThan(100), lessThan(100)]);
  });

  testWidgets('a wide source line keeps its Stage spotlight near the visible row', (tester) async {
    final boundary = GlobalKey();
    final source = 'ORG 100h\nMOV AX, 1234h\nRET\n; ${'wide source comment ' * 12}';
    final s = await _pump(tester, source: source, boundaryKey: boundary);
    s.settings.update((settings) => settings.copyWith(stageCardVisible: false));
    s.stage.enter();
    await tester.pumpAndSettle();

    final overlay = tester.widget<StageOverlay>(find.byType(StageOverlay));
    final row = overlay.registry.globalRectOf(Anchors.codeLine(2))!;
    final panel = tester.getRect(find.byType(SourcePanel));
    expect(row.right, greaterThan(panel.right + 150), reason: 'the source must actually overflow');
    final y = row.center.dy.round();
    final inside = (panel.left + panel.width * 0.75).round();
    final registerSide = (panel.right + 75).round();
    final pixels = await _redPixels(tester, boundary, [(inside, y), (registerSide, y)]);
    expect(pixels, [greaterThan(140), lessThan(100)]);
  });

  testWidgets('the processor setting reassembles source and adapts Stage and Chip View', (tester) async {
    final s = await _pump(tester);
    s.workspace.edit('''
      ORG 100h
      MOV EAX, 12345678h
      MOV EBX, OFFSET items
      MOV ESI, 1
      MOV EDI, [EBX+ESI*4]
      RET
      items DD 0, 11223344h
    ''');
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('80386 (real mode subset)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('‹ Back'));
    await tester.pumpAndSettle();
    expect(s.session.loaded, isTrue);
    expect(s.session.snapshot.registers.model, CpuModel.i80386);
    expect(AppSettings.fromJson(s.settings.settings.toJson()).cpuModel, CpuModel.i80386);
    expect(find.text('EAX'), findsOneWidget);
    expect(find.textContaining('32-bit with byte and word aliases'), findsOneWidget);
    expect(s.session.step(), isTrue);
    await tester.pumpAndSettle();
    expect(find.textContaining('12345678h'), findsWidgets);
    s.stage.enter();
    await tester.pumpAndSettle();
    expect(s.stage.beats[1].flights.single.value, '12345678');
    final staged = s.session.snapshot.staged(registers: false, memory: true, flags: true);
    expect(staged.registers.get32(Reg16.ax), 0);
    s.stage.exit();
    for (var i = 0; i < 3; i++) {
      expect(s.session.step(), isTrue);
    }
    s.chip.enter();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('80386 REAL MODE'), findsOneWidget);
    expect(find.text('INTERNAL DATA BUS · 32 BIT'), findsOneWidget);
    expect(find.textContaining('EBX+ESI*4 to address bus'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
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

  testWidgets('hiding a panel never moves or resizes the others; auto-arrange is opt-in', (tester) async {
    final s = await _pump(tester);
    await tester.pumpAndSettle();
    final registers = tester.getRect(find.byType(RegistersPanel));
    final source = tester.getRect(find.byType(SourcePanel));
    final stack = tester.getRect(find.byType(StackPanel));
    final memory = tester.getRect(find.byType(MemoryPanel));
    s.settings.update((x) => x.toggle(MainPanel.memory));
    await tester.pumpAndSettle();
    expect(find.byType(MemoryPanel), findsNothing);
    expect(tester.getRect(find.byType(RegistersPanel)), registers);
    expect(tester.getRect(find.byType(SourcePanel)), source);
    expect(tester.getRect(find.byType(StackPanel)), stack);
    // Shown again: back in its old place.
    s.settings.update((x) => x.toggle(MainPanel.memory));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(MemoryPanel)), memory);
    // With auto-arrange on, the rest grow into the freed space.
    s.settings.update((x) => x.arranged().copyWith(autoArrange: true).toggle(MainPanel.source).toggle(MainPanel.memory));
    await tester.pumpAndSettle();
    expect(find.byType(SourcePanel), findsNothing);
    expect(tester.getSize(find.byType(RegistersPanel)).width, greaterThan(registers.width * 1.2));
    // Stage Mode still works without the source panel (flights fall back).
    s.stage.enter();
    await tester.pumpAndSettle();
    expect(find.byType(StageOverlay), findsOneWidget);
  });

  testWidgets('a panel can be moved by its handle and resized by its edge, alone', (tester) async {
    final s = await _pump(tester);
    await tester.pumpAndSettle();
    final registers = tester.getRect(find.byType(RegistersPanel));
    final memoryFrame = find.byKey(const ValueKey(MainPanel.memory));
    final memory = tester.getRect(memoryFrame);
    // Make the memory shorter by dragging its top edge down.
    await tester.dragFrom(memory.topCenter + const Offset(0, 3), const Offset(0, 90));
    await tester.pumpAndSettle();
    final shorter = tester.getRect(memoryFrame);
    expect(shorter.height, closeTo(memory.height - 90, 12));
    expect(shorter.bottom, closeTo(memory.bottom, 1));
    expect(tester.getRect(find.byType(RegistersPanel)), registers, reason: 'only the memory changed');
    // Resizing selects the panel and shows its controls below the canvas.
    final handle = find.text('Move · Memory');
    expect(handle, findsOneWidget);
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/panel_handle.png'));
    await tester.drag(handle, const Offset(-300, -60));
    await tester.pumpAndSettle();
    final moved = tester.getRect(memoryFrame);
    expect(moved.left, lessThan(shorter.left - 200));
    expect(moved.size.width, closeTo(shorter.width, 1));
    expect(tester.getRect(find.byType(RegistersPanel)), registers);
    expect(s.settings.settings.panelRects.keys.last, MainPanel.memory, reason: 'the moved panel is on top');
    // The blue grip also moves the panel directly from its top edge.
    await tester.dragFrom(moved.topCenter + const Offset(0, 4), const Offset(90, 40));
    await tester.pumpAndSettle();
    final movedByGrip = tester.getRect(memoryFrame);
    expect(movedByGrip.left, greaterThan(moved.left + 40));
    expect(movedByGrip.size, moved.size);
    // Its own text size.
    await tester.tap(find.byTooltip('Bigger text in this panel'));
    await tester.pumpAndSettle();
    expect(s.settings.settings.panelZoom[MainPanel.memory], closeTo(1.1, 1e-9));
    // Locked: no handle.
    s.settings.update((x) => x.copyWith(layoutLocked: true));
    await tester.pumpAndSettle();
    expect(find.text('Move · Memory'), findsNothing);
  });

  testWidgets('select from inside a panel, undo and redo hiding, then lock', (tester) async {
    final s = await _pump(tester);
    await tester.pumpAndSettle();
    final memory = find.byType(MemoryPanel);
    final address = find.descendant(of: memory, matching: find.byType(AddressField));
    final memoryBefore = tester.getRect(memory);
    final addressBefore = tester.getRect(address);
    final source = find.byType(SourcePanel);
    final sourceBefore = tester.getRect(source);
    final outline = find.byKey(const ValueKey(('selected outline', MainPanel.memory)));
    expect(outline, findsNothing);
    await tester.tapAt(tester.getRect(memory).center);
    await tester.pumpAndSettle();
    expect(outline, findsOneWidget);
    expect(find.text('Move · Memory'), findsOneWidget);
    expect(tester.getRect(memory), memoryBefore);
    expect(tester.getRect(address), addressBefore);
    await tester.tap(address);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.descendant(of: address, matching: find.byType(EditableText))).focusNode.hasFocus, isTrue);
    await tester.tapAt(sourceBefore.center);
    await tester.pumpAndSettle();
    expect(outline, findsNothing);
    expect(tester.getRect(memory), memoryBefore);
    expect(tester.getRect(source), sourceBefore);
    await tester.tapAt(memoryBefore.center);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide'));
    await tester.pumpAndSettle();
    expect(memory, findsNothing);

    Future<void> undoOrRedo({bool redo = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (redo) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      if (redo) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await undoOrRedo();
    expect(memory, findsOneWidget);
    await undoOrRedo(redo: true);
    expect(memory, findsNothing);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lock layout'));
    await tester.pumpAndSettle();
    expect(find.text('Save this layout?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(s.settings.settings.layoutLocked, isFalse);
    await tester.tap(find.text('Lock layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and lock'));
    await tester.pumpAndSettle();
    expect(s.settings.settings.layoutLocked, isTrue);
    expect(s.settings.settings.shows(MainPanel.memory), isFalse);
  });

  testWidgets('the editor weight setting affects source and typing, keeps text undo', (tester) async {
    final s = await _pump(tester, source: _stackLesson);
    final original = s.workspace.document.text;
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final preview = find.text('MOV AX, 1234H');
    await tester.scrollUntilVisible(preview, 220);
    final extraBold = find.descendant(
      of: find.ancestor(of: preview, matching: find.byType(Wrap)).first,
      matching: find.text('Extra bold'),
    );
    await tester.tap(extraBold);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(preview).style!.fontWeight, FontWeight.w800);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<SourcePanel>(find.byType(SourcePanel)).codeWeight, FontWeight.w800);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    final editable = find.byType(EditableText).first;
    final editor = tester.widget<EditableText>(editable);
    expect(editor.style.fontWeight, FontWeight.w800);
    s.settings.update((x) => x.toggle(MainPanel.flags));
    editor.controller.selection = TextSelection.collapsed(offset: original.length);
    await tester.pump(const Duration(milliseconds: 510));
    await tester.enterText(editable, '${original}NOP');
    await tester.pump(const Duration(milliseconds: 510));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(s.settings.settings.shows(MainPanel.flags), isFalse);
    expect(s.workspace.document.text, original);
  });

  testWidgets('Tab indents the editor and keeps its keyboard focus', (tester) async {
    final s = await _pump(tester, source: _stackLesson);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    final editor = tester.widget<EditableText>(find.byType(EditableText).first);
    editor.controller.selection = const TextSelection.collapsed(offset: 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(editor.focusNode.hasPrimaryFocus, isTrue);
    expect(editor.controller.text, '    $_stackLesson');
    expect(editor.controller.selection.extentOffset, 4);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(editor.controller.selection.extentOffset, 3);
    expect(s.session.snapshot.stepIndex, 0);
  });

  testWidgets('address arrows edit the field, then step after a click outside it', (tester) async {
    final s = await _pump(tester, source: _stackLesson);
    s.settings.update((s) => s.copyWith(layoutLocked: true));
    await tester.pumpAndSettle();
    for (final spotlight in [false, true]) {
      if (spotlight) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
        await tester.pumpAndSettle();
        expect(find.byType(MemorySpotlight), findsOneWidget);
      }
      final field = find.byType(AddressField);
      final input = tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));
      await tester.tap(field);
      await tester.pump();
      expect(input.focusNode.hasPrimaryFocus, isTrue);
      input.controller.selection = const TextSelection.collapsed(offset: 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(input.controller.selection.extentOffset, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(input.controller.selection.extentOffset, 2);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(input.controller.selection, const TextSelection(baseOffset: 2, extentOffset: 3));
      final textBounds = tester.getRect(find.descendant(of: field, matching: find.byType(EditableText)));
      final mouse = await tester.startGesture(
        Offset(textBounds.left + 48, textBounds.center.dy),
        kind: ui.PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(-34, 0));
      await mouse.up();
      await tester.pump();
      expect(input.controller.selection.isCollapsed, isFalse);
      expect(s.session.snapshot.stepIndex, 0);

      await tester.tap(find.text('Go to'));
      await tester.pump();
      expect(input.focusNode.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      expect(s.session.snapshot.stepIndex, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(s.session.snapshot.stepIndex, 0);
    }
  });

  testWidgets('M opens Spotlight at the typed symbol before and after Enter', (tester) async {
    final s = await _pump(tester);
    final snapshot = s.session.snapshot;
    final target = AddressResolver(snapshot.registers, snapshot.program).resolve('Arr')!;
    final input = find.descendant(of: find.byType(AddressField), matching: find.byType(EditableText));

    for (final submit in [false, true]) {
      await tester.enterText(input, 'Arr');
      if (submit) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      expect(tester.widget<EditableText>(input).focusNode.hasPrimaryFocus, isTrue);
      if (submit) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      if (submit) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();

      expect(find.byType(MemorySpotlight), findsOneWidget);
      expect(tester.widget<EditableText>(input).controller.text, 'Arr');
      expect(find.text(target.segOff), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(MemorySpotlight), findsNothing);
      expect(tester.widget<EditableText>(input).controller.text, 'Arr');
    }
  });

  testWidgets('the Stack panel stays on the stack when the program prints (a dot marks Screen)', (tester) async {
    final s = await _pump(tester);
    while (s.session.snapshot.trace?.decoded.text != 'INT 10h') {
      expect(s.session.step(), isTrue);
    }
    await tester.pumpAndSettle();
    expect(find.byType(StackPanel), findsOneWidget);
    expect(find.byType(TextScreenPanel), findsNothing);
    expect(find.text('Screen •'), findsOneWidget);
    await tester.tap(find.text('Screen •'));
    await tester.pumpAndSettle();
    expect(find.byType(TextScreenPanel), findsOneWidget);
    expect(find.text('Screen •'), findsNothing);
    // The old behaviour is an option.
    s.session.reset();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stack').last);
    s.settings.update((x) => x.copyWith(autoScreen: true));
    while (s.session.snapshot.trace?.decoded.text != 'INT 10h') {
      s.session.step();
    }
    await tester.pumpAndSettle();
    expect(find.byType(TextScreenPanel), findsOneWidget);
  });

  testWidgets('text weight and colour apply to the panels; speed goes down to 0.1 step/s', (tester) async {
    final s = await _pump(tester);
    await tester.pumpAndSettle();
    TextStyle title() => tester.widget<Text>(find.text('CPU registers')).style!;
    final before = title();
    s.settings.update((x) => x.copyWith(textWeight: TextWeight.extraBold, textColor: 0xFF0B2A6F));
    await tester.pumpAndSettle();
    expect(title().fontWeight!.value, greaterThan(before.fontWeight!.value));
    expect(title().color, const Color(0xFF0B2A6F));
    // A dark colour is ignored on the dark theme (it would be unreadable).
    s.settings.update((x) => x.copyWith(theme: LensThemeKind.labDark));
    await tester.pumpAndSettle();
    expect(title().color, LensPalette.labDark.ink);
    s.session.stepsPerSecond = 0.1;
    expect(s.session.stepsPerSecond, 0.1);
    await tester.pumpAndSettle();
    expect(find.text('0.1 step/s'), findsOneWidget);
  });

  testWidgets('ADD operands fly into a stand-in ALU (not the flags)', (tester) async {
    final s = await _pump(tester, source: _noEnding);
    s.settings.update((x) => x.copyWith(hiddenPanels: {MainPanel.memory}));
    for (var i = 0; i < 4; i++) {
      s.session.step();
    }
    s.stage.enter(); // beats of ADD AX, 2222H (the step just run)
    await tester.pumpAndSettle();
    expect(s.session.snapshot.plan?.instruction, startsWith('ADD'));
    s.stage.next(); // Operands: both values fly to the ALU
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1100));
    final beat = s.stage.beats[s.stage.beatIndex];
    expect(beat.flights.map((f) => f.to), everyElement(Anchors.alu));
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/stage_alu_standin.png'));
    await tester.pumpAndSettle();
  });

  testWidgets('zooming in never squeezes panels: they scroll instead', (tester) async {
    final s = await _pump(tester);
    s.settings.update((x) => x.copyWith(zoom: 2.0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no overflow errors');
    expect(find.byType(Scrollbar), findsWidgets);
    // The registers keep their full design proportions (no "Accumula…").
    expect(find.text('Accumulator'), findsOneWidget);
    // Buttons stay full size: the top bar wraps instead of shrinking them.
    final step = tester.getSize(find.text('Step').first);
    expect(step.height, greaterThan(18));
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/zoom_200.png'));
  });

  testWidgets('A+ / A− zoom only the code lines, and the size is remembered', (tester) async {
    final s = await _pump(tester);
    await tester.pumpAndSettle();
    final line = find.text('ORG').first;
    final title = find.text('CPU registers');
    final before = tester.getSize(line).height;
    final titleBefore = tester.getSize(title).height;
    Finder sourceControl(String text) => find.descendant(of: find.byType(SourcePanel), matching: find.text(text));
    for (var i = 0; i < 5; i++) {
      await tester.tap(sourceControl('A+'));
      await tester.pumpAndSettle();
    }
    expect(s.settings.settings.codeZoom, closeTo(1.5, 1e-9));
    expect(tester.getSize(line).height, closeTo(before * 1.5, 1));
    expect(tester.getSize(title).height, titleBefore, reason: 'other panels unchanged');
    await tester.tap(sourceControl('150 %'));
    await tester.pumpAndSettle();
    expect(s.settings.settings.codeZoom, 1.0);
    expect(AppSettings.fromJson(const AppSettings(codeZoom: 1.7).toJson()).codeZoom, closeTo(1.7, 1e-9));
  });

  testWidgets('the stack panel shows the whole stack as one column', (tester) async {
    final s = await _pump(tester, source: _noEnding);
    for (var i = 0; i < 5; i++) {
      s.session.step(); // … PUSH AX
    }
    await tester.pumpAndSettle();
    final stack = find.byType(StackPanel);
    Finder inStack(String text) => find.descendant(of: stack, matching: find.text(text));
    // emu8086 order: the oldest word (return to DOS) at the top, the pushed
    // word below it at SP, then the free slots, all in compact rows.
    expect(inStack('FFFE'), findsOneWidget);
    expect(inStack('FFFC'), findsOneWidget);
    expect(inStack('3456'), findsOneWidget);
    expect(inStack('FFE0'), findsOneWidget);
    expect(tester.getTopLeft(inStack('FFFE')).dy, lessThan(tester.getTopLeft(inStack('FFFC')).dy));
    expect(tester.getTopLeft(inStack('FFFC')).dy, lessThan(tester.getTopLeft(inStack('FFFA')).dy));
    expect(tester.getSize(inStack('FFFC')).height, lessThan(40), reason: 'compact rows');
    expect(tester.getSize(stack).height, greaterThan(600), reason: 'the stack has its own full column');
    // Every word says what it is.
    expect(inStack('return to DOS (PSP:0000)'), findsOneWidget);
    expect(inStack('PUSH AX'), findsOneWidget);
    expect(inStack('2 words · 4 bytes'), findsOneWidget);
    // POP: the word is released but still in memory, and the row says so.
    s.session.step(); // POP DX
    await tester.pumpAndSettle();
    expect(inStack('popped · the value stays in memory'), findsOneWidget);
    expect(inStack('3456'), findsOneWidget);
    expect(inStack('1 word · 2 bytes'), findsOneWidget);
  });

  testWidgets('the stack names return addresses (golden: PUSH then CALL)', (tester) async {
    final s = await _pump(tester);
    while (s.session.snapshot.trace?.decoded.text.startsWith('CALL') != true) {
      expect(s.session.step(), isTrue);
    }
    await tester.pumpAndSettle();
    final stack = find.byType(StackPanel);
    expect(find.descendant(of: stack, matching: find.text('PUSH AX')), findsOneWidget);
    expect(find.descendant(of: stack, matching: find.textContaining('return to 0111')), findsOneWidget);
    expect(find.descendant(of: stack, matching: find.text('3 words · 6 bytes')), findsOneWidget);
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/stack_after_call.png'));
  });

  testWidgets('a deep stack scrolls and keeps SP in view', (tester) async {
    final s = await _pump(tester, source: 'MOV CX, 40\nagain: PUSH CX\nLOOP again\nRET\n');
    for (var i = 0; i < 81; i++) {
      s.session.step();
    }
    await tester.pumpAndSettle();
    final stack = find.byType(StackPanel);
    expect(
      find.descendant(of: stack, matching: find.text('40 words · 80 bytes')),
      findsNothing,
      reason: '41 with the DOS word',
    );
    expect(find.descendant(of: stack, matching: find.text('41 words · 82 bytes')), findsOneWidget);
    // SP (FFFE − 80 = FFAE) is on screen; the oldest word has scrolled away.
    expect(find.descendant(of: stack, matching: find.text('FFAE')), findsOneWidget);
    expect(find.descendant(of: stack, matching: find.text('FFFE')), findsNothing);
  });

  testWidgets('Chip View: dark by default, Light / Dark switch, Reset and speed in its bar', (tester) async {
    final s = await _pump(tester, source: _noEnding);
    for (var i = 0; i < 4; i++) {
      s.session.step();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<ChipView>(find.byType(ChipView)).light, isFalse);
    await tester.tap(find.text('Light'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.settings.settings.chipLight, isTrue);
    expect(tester.widget<ChipView>(find.byType(ChipView)).light, isTrue);
    s.chip
      ..next() // PUSH AX: SP − 2
      ..next(); //          SS:SP to the address bus
    s.chip.next(); //       AX to memory
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2000));
    await expectLater(find.byType(AppShell), matchesGoldenFile('goldens/chip_view_light.png'));
    await tester.pump(const Duration(milliseconds: 300));
    final before = s.chip.stepsPerSecond;
    await tester.tap(find.text('+'));
    await tester.pump();
    expect(s.chip.stepsPerSecond, greaterThan(before));
    expect(s.session.stepsPerSecond, 2);
    await tester.tap(find.text('Reset'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.session.snapshot.stepIndex, 0);
    expect(s.chip.active, isTrue, reason: 'Chip View stays open after Reset');
    await tester.tap(find.text('Dark'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.settings.settings.chipLight, isFalse);
    await tester.pumpWidget(const SizedBox()); // stop the endless stream animation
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
