@Tags(['bench'])
library;

import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/app.dart';
import 'package:lens_ui/lens_ui.dart';

import 'support/test_app.dart';

/// Frame-cost benchmark (not part of the normal run):
///   flutter test --tags bench --run-skipped test/perf_bench_test.dart
/// (debug-mode numbers; for real ones use tool/bench_main.dart)
/// Pumps the heaviest scenes frame by frame at 1920×1080 and prints the CPU
/// time per frame (animations + build + layout + paint recording).
void main() {
  setUpAll(loadLensFonts);

  testWidgets('frame cost per scene', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = testServices();
    addTearDown(s.dispose);
    await tester.runAsync(() async {
      await s.workspace.loadExample('lecture06_addressing.asm');
      final asm = await s.workspace.assemble();
      s.session.load(asm!, fileName: 't.asm', source: s.workspace.document.text);
    });
    await tester.pumpWidget(LensDesktopApp(services: s, offerTutorial: false));
    await tester.pump();

    Future<Map<String, Object>> scene(int frames, int every, void Function() action) async {
      final times = <int>[];
      for (var i = 0; i < frames; i++) {
        if (every > 0 && i % every == 0) action();
        // Real time: the test clock is fake, Timeline.now is not.
        final start = Timeline.now;
        await tester.pump(const Duration(microseconds: 16667));
        times.add(Timeline.now - start);
      }
      final spikes = [for (var i = 0; i < times.length; i++) if (times[i] > 12000) '$i:${times[i] ~/ 1000}'];
      times.sort();
      final total = times.fold(0, (a, b) => a + b);
      double ms(int us) => (us / 10).round() / 100;
      return {'avg': ms(total ~/ times.length), 'p90': ms(times[(times.length * 9) ~/ 10]), 'max': ms(times.last), 'spikes': spikes.take(16).join(' ')};
    }

    // Warm-up.
    await scene(60, 10, () {
      if (!s.session.step()) s.session.reset();
    });
    s.session.reset();
    await tester.pump();

    final results = <String, Object>{};
    s.stage
      ..setMotion(MotionLevel.full)
      ..enter();
    results['stage'] = await scene(360, 27, s.stage.next);
    s.stage.exit();
    s.session.reset();
    await tester.pump();

    s.chip.enter();
    results['chip'] = await scene(300, 36, s.chip.next);
    s.chip.exit();
    s.session.reset();
    await tester.pump();

    results['step'] = await scene(240, 9, () {
      if (!s.session.step()) s.session.reset();
    });
    results['idle'] = await scene(120, 0, () {});

    final line = 'LENS86-BENCH ${jsonEncode(results)}';
    // ignore: avoid_print
    print(line);
    final out = Platform.environment['LENS_BENCH_OUT'];
    if (out != null) File(out).writeAsStringSync('$line\n', mode: FileMode.append);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 5)));
}
