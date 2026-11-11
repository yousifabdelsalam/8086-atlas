import 'dart:async';
import 'dart:io';

import 'package:emu_core/emu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/core/errors/error_reporter.dart';
import 'package:lens_desktop/core/logging/file_log_sink.dart';
import 'package:lens_desktop/core/logging/log_store.dart';
import 'package:lens_desktop/core/platform/app_paths.dart';
import 'package:lens_desktop/features/diagnostics/diagnostics_terminal.dart';
import 'package:lens_desktop/features/settings/data/json_settings_repository.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

Future<AppServices> _loaded(String example) async {
  final s = testServices();
  await s.workspace.loadExample(example);
  final asm = await s.workspace.assemble();
  s.session.load(asm!, fileName: example, source: s.workspace.document.text);
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('logging and errors', () {
    test('LogStore keeps a bounded ring buffer and counts problems', () async {
      final store = LogStore(capacity: 3);
      final log = Logger('t', sink: store);
      for (var i = 0; i < 5; i++) {
        log.info('m$i');
      }
      log.error('boom');
      expect(store.total, 3);
      expect(store.records.last.message, 'boom');
      expect(store.unseenProblems, 1);
      store.markSeen();
      expect(store.unseenProblems, 0);
    });

    test('ErrorReporter turns framework errors into logged failures', () {
      final store = LogStore();
      final previous = FlutterError.onError;
      addTearDown(() => FlutterError.onError = previous);
      ErrorReporter(Logger('t', sink: store)).install();
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: StateError('layout broke'),
          library: 'rendering library',
        ),
      );
      final r = store.records.single;
      expect(r.level, LogLevel.error);
      expect(r.category, FailureCategory.ui);
      expect(r.message, contains('layout broke'));
      expect(r.stackTrace, isNotNull);
    });

    test('FileLogSink writes lines to today\'s file', () async {
      final dir = Directory.systemTemp.createTempSync('lens86_logs');
      final sink = FileLogSink.open(
        dir,
        now: DateTime(2026, 11, 11),
      ).valueOrNull!;
      Logger('t', sink: sink).warning('disk works');
      await sink.close();
      final text = File('${dir.path}/lens86-20261111.log').readAsStringSync();
      expect(text, contains('WARNING'));
      expect(text, contains('disk works'));
    });
  });

  group('portable mode', () {
    test('settings and logs live next to the exe when that folder is writable', () {
      final dir = Directory.systemTemp.createTempSync('lens86_usb');
      final paths = AppPaths.resolve(executable: '${dir.path}${Platform.pathSeparator}Lens86.exe');
      expect(paths.portable, isTrue);
      expect(paths.root.path, '${dir.path}${Platform.pathSeparator}data');
      expect(paths.settings.path, endsWith('data${Platform.pathSeparator}settings.json'));
    });
  });

  group('settings', () {
    test('round-trips and survives a corrupt file', () async {
      final dir = Directory.systemTemp.createTempSync('lens86_settings');
      final repo = JsonSettingsRepository(File('${dir.path}/settings.json'));
      await repo.save(
        const AppSettings(theme: LensThemeKind.labDark, zoom: 1.5),
      );
      final loaded = (await repo.load()).valueOrNull!;
      expect(loaded.theme, LensThemeKind.labDark);
      expect(loaded.zoom, 1.5);
      File('${dir.path}/settings.json').writeAsStringSync('{oops');
      expect(
        (await repo.load()).failureOrNull?.code,
        'storage.settings_corrupt',
      );
    });
  });

  group('session', () {
    test('assembly errors are logged for the terminal', () async {
      final s = testServices();
      s.workspace.edit('ORG 100h\nMOV DS, 100');
      expect(await s.workspace.assemble(), isNull);
      final r = s.logStore.records.firstWhere(
        (r) => r.failureCode == 'asm.segment_immediate',
      );
      expect(r.category, FailureCategory.assembler);
      expect(r.message, contains('Fix: MOV AX, 100 then MOV DS, AX'));
    });

    test('step, back, step over and total steps', () async {
      final s = await _loaded('lecture06_addressing.asm');
      final c = s.session;
      expect(c.snapshot.totalSteps, 14);
      for (var i = 0; i < 6; i++) {
        c.step();
      }
      expect(c.snapshot.nextInstruction, startsWith('CALL'));
      c.stepOver();
      expect(c.snapshot.nextInstruction, 'POP AX');
      expect(c.snapshot.registers.get16(Reg16.ax) & 0xFF, 0x41);
      c.stepBack();
      expect(c.snapshot.nextInstruction, 'RET');
      c.reset();
      expect(c.snapshot.stepIndex, 0);
    });

    test('keyboard input completes a waiting service', () async {
      final s = testServices();
      s.workspace.edit('ORG 100h\nMOV AH, 1\nINT 21h\nRET');
      final asm = await s.workspace.assemble();
      s.session.load(
        asm!,
        fileName: 'k.asm',
        source: s.workspace.document.text,
      );
      s.session.step();
      expect(s.session.step(), isFalse);
      expect(s.session.snapshot.waitingForKey, isTrue);
      s.session.pushKey(KeyStroke.char('z'));
      expect(s.session.snapshot.registers.get8(Reg8.al), 0x7A);
    });

    test('breakpoints stop Run', () async {
      final s = await _loaded('loop_sum.asm');
      s.session.toggleBreakpoint(9); // MOV total, AX
      s.session.stepsPerSecond = 1000;
      s.session.run();
      final completer = Completer<void>();
      void check() {
        if (!s.session.running && !completer.isCompleted) completer.complete();
      }

      s.session.addListener(check);
      // Drive the ticker manually.
      for (var i = 0; i < 50 && s.session.running; i++) {
        SchedulerBindingDriver.tick(i * 16);
      }
      expect(s.session.snapshot.nextLine, 9);
      expect(s.session.message, contains('Breakpoint'));
    });
  });

  group('diagnostics terminal', () {
    setUpAll(loadLensFonts);

    testWidgets('filters by level and expands stack traces', (tester) async {
      tester.view
        ..physicalSize = const Size(1600, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = LogStore();
      final log = Logger('app', sink: store);
      log.info('hello info');
      log.failure(
        UnexpectedFailure.from(
          StateError('kaboom'),
          StackTrace.current,
          context: 'Test',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LensTheme(
              data: const LensThemeData(scale: 0.8),
              child: DiagnosticsTerminal(
                store: store,
                logger: log,
                logFolder: Directory.systemTemp,
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('hello info'), findsOneWidget);
      expect(find.textContaining('kaboom'), findsOneWidget);
      await tester.tap(find.text('error 1'));
      await tester.pump();
      expect(find.textContaining('hello info'), findsNothing);
      await tester.tap(find.textContaining('kaboom'));
      await tester.pump();
      expect(find.textContaining('app_behaviour_test.dart'), findsWidgets);
    });
  });
}

/// Calls the session ticker's frame callbacks without a real vsync.
abstract final class SchedulerBindingDriver {
  static void tick(int ms) {
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleBeginFrame(Duration(milliseconds: ms));
    binding.handleDrawFrame();
  }
}
