import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Goldens are exact on the machine that made them. On CI (GitHub sets
/// `CI=true`) the software rasterizer runs on different CPUs and can shade
/// blurs and anti-aliased edges a few levels differently, so there a golden
/// passes when only a small share of pixels differ and none differs by more
/// than a faint shading step. Every difference is reported either way.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final base = goldenFileComparator;
  if (base is LocalFileComparator && Platform.environment['CI'] == 'true') {
    goldenFileComparator = _CiComparator(base.basedir.resolve('flutter_test_config.dart'));
  }
  await testMain();
}

final class _CiComparator extends LocalFileComparator {
  _CiComparator(super.testFile);

  /// Share of pixels that may differ at all.
  static const _maxDiffPercent = 0.03;

  /// Largest per-channel difference (0–255) still treated as shading drift.
  static const _maxChannelDelta = 48;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(imageBytes, await getGoldenBytes(golden));
    if (result.passed) {
      result.dispose();
      return true;
    }
    final stats = await _DiffStats.of(result);
    final drift = stats != null && result.diffPercent <= _maxDiffPercent && stats.maxDelta <= _maxChannelDelta;
    debugPrint(
      'golden $golden: ${(result.diffPercent * 100).toStringAsFixed(2)}% of pixels differ'
      '${stats == null ? '' : ', $stats'}${drift ? ' (accepted as rasterizer drift)' : ''}',
    );
    if (drift) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

final class _DiffStats {
  _DiffStats(this.maxDelta, this.left, this.top, this.right, this.bottom);

  final int maxDelta;
  final int left, top, right, bottom;

  static Future<_DiffStats?> of(ComparisonResult result) async {
    final master = result.diffs?['masterImage'];
    final test = result.diffs?['testImage'];
    if (master == null || test == null || master.width != test.width || master.height != test.height) return null;
    final a = (await master.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final b = (await test.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final width = master.width;
    var maxDelta = 0;
    var left = width, top = master.height, right = -1, bottom = -1;
    for (var i = 0; i < a.length; i += 4) {
      var d = 0;
      for (var c = 0; c < 4; c++) {
        d = math.max(d, (a[i + c] - b[i + c]).abs());
      }
      if (d == 0) continue;
      maxDelta = math.max(maxDelta, d);
      final p = i ~/ 4;
      final x = p % width, y = p ~/ width;
      left = math.min(left, x);
      right = math.max(right, x);
      top = math.min(top, y);
      bottom = math.max(bottom, y);
    }
    return _DiffStats(maxDelta, left, top, right, bottom);
  }

  @override
  String toString() => 'largest channel difference $maxDelta/255, region ($left,$top)–($right,$bottom)';
}
