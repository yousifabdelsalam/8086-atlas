// Dev-only frame benchmark (not shipped). Same scenes on both targets:
//   flutter build windows --release -t tool/bench_main.dart   (→ %TEMP%\lens86_bench.json)
//   flutter build web --release -t tool/bench_main.dart       (→ console "LENS86-BENCH …")
// Measures, per scene: frames drawn, the gap between frames (what the eye
// sees) and the Dart work per frame (begin + draw frame). On Windows also the
// engine's raster time.
import 'dart:async';
import 'dart:convert';
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_desktop/core/di/app_scope.dart';
import 'package:lens_desktop/core/errors/error_reporter.dart';
import 'package:lens_desktop/core/logging/log_store.dart';
import 'package:lens_desktop/core/platform/app_platform.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';
import 'package:lens_ui/lens_ui.dart';

import 'bench_out.dart';

/// Times each phase of a frame once [BenchBinding.timing] is on.
final class BenchBinding extends WidgetsFlutterBinding {
  bool timing = false;
  final Map<String, List<double>> phases = {};
  final Stopwatch _w = Stopwatch();

  void _lap(String phase) {
    (phases[phase] ??= []).add(_w.elapsedMicroseconds / 1000);
    _w
      ..reset()
      ..start();
  }

  @override
  void drawFrame() {
    if (!timing) return super.drawFrame();
    _w
      ..reset()
      ..start();
    if (rootElement != null) buildOwner!.buildScope(rootElement!);
    _lap('build');
    rootPipelineOwner.flushLayout();
    _lap('layout');
    rootPipelineOwner
      ..flushCompositingBits()
      ..flushPaint();
    _lap('paint');
    for (final view in renderViews) {
      view.compositeFrame();
    }
    rootPipelineOwner.flushSemantics();
    _lap('composite');
    buildOwner!.finalizeTree();
  }
}

Future<void> main() async {
  final binding = BenchBinding();
  final logStore = LogStore();
  final logger = Logger('bench', sink: logStore);
  final s = AppServices.create(logger: logger, logStore: logStore, platform: createAppPlatform(), errors: ErrorReporter(logger));
  await s.settings.load();
  await s.workspace.loadExample('lecture06_addressing.asm');
  runApp(LensDesktopApp(services: s, offerTutorial: false));
  Future<void> wait(int ms) => Future.delayed(Duration(milliseconds: ms));
  await wait(2500);

  // Dart work per frame: from onBeginFrame to the end of onDrawFrame.
  final dispatcher = PlatformDispatcher.instance;
  final begin = dispatcher.onBeginFrame!;
  final draw = dispatcher.onDrawFrame!;
  final watch = Stopwatch();
  final work = <double>[];
  final gaps = <double>[];
  final raster = <double>[];
  Duration? last;
  dispatcher.onBeginFrame = (t) {
    if (last != null) gaps.add((t - last!).inMicroseconds / 1000);
    last = t;
    watch
      ..reset()
      ..start();
    begin(t);
  };
  dispatcher.onDrawFrame = () {
    draw();
    work.add(watch.elapsedMicroseconds / 1000);
  };
  if (!kIsWeb) {
    SchedulerBinding.instance.addTimingsCallback((List<FrameTiming> f) => raster.addAll(f.map((e) => e.rasterDuration.inMicroseconds / 1000)));
  }

  final asm = await s.workspace.assemble();
  s.session.load(asm!, fileName: 'bench.asm', source: s.workspace.document.text);
  await wait(1500);

  final out = <String, Object>{};
  Map<String, num> stats(List<double> v) {
    if (v.isEmpty) return {'n': 0};
    final x = [...v]..sort();
    double r(double d) => (d * 100).round() / 100;
    return {'avg': r(x.reduce((a, b) => a + b) / x.length), 'p50': r(x[x.length ~/ 2]), 'p90': r(x[(x.length * 9) ~/ 10]), 'max': r(x.last)};
  }

  Future<void> scene(String name, int ms, int every, void Function() action) async {
    work.clear();
    binding.phases.clear();
    binding.timing = true;
    gaps.clear();
    raster.clear();
    last = null;
    final timer = every > 0 ? Timer.periodic(Duration(milliseconds: every), (_) => action()) : null;
    await wait(ms);
    timer?.cancel();
    await wait(200);
    binding.timing = false;
    out[name] = {
      'frames': work.length,
      'fps': (work.length / (ms / 1000)).toStringAsFixed(1),
      'gap': stats(gaps.where((g) => g < 1000).toList()),
      'janky>33ms': gaps.where((g) => g > 33.4 && g < 1000).length,
      'work': stats(work),
      for (final e in binding.phases.entries) e.key: stats(e.value),
      if (raster.isNotEmpty) 'raster': stats(raster),
    };
  }

  await scene('step', 6000, 150, () {
    if (!s.session.step()) s.session.reset();
  });
  for (final panel in MainPanel.values) {
    s.settings.update((x) => x.copyWith(hiddenPanels: {panel}));
    await wait(400);
    await scene('step-no-${panel.name}', 4000, 150, () {
      if (!s.session.step()) s.session.reset();
    });
    (out['step-no-${panel.name}']! as Map).removeWhere((k, _) => k != 'layout' && k != 'paint');
  }
  s.settings.update((x) => x.copyWith(hiddenPanels: {}));
  await wait(400);
  s.session.reset();
  s.stage
    ..setMotion(MotionLevel.full)
    ..enter();
  await wait(500);
  await scene('stage', 10000, 450, s.stage.next);
  s.stage.exit();
  s.session.reset();
  await wait(500);
  s.chip.enter();
  await wait(500);
  await scene('chip', 8000, 600, s.chip.next);
  s.chip.exit();
  await wait(1500);
  await scene('idle', 2000, 0, () {});

  benchOut('LENS86-BENCH ${jsonEncode(out)}');
}
