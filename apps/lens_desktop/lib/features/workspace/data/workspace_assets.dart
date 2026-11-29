import 'package:flutter/services.dart';
import 'package:lens_common/lens_common.dart';

import '../domain/workspace.dart';

/// Examples shipped as assets (no network). Works on every platform.
final class AssetExampleRepository implements ExampleRepository {
  const AssetExampleRepository([this._bundle]);
  final AssetBundle? _bundle;

  @override
  List<String> get names => const [
    'lecture06_addressing.asm',
    'chapter05_arithmetic.asm',
    'chapter06_control.asm',
    'chapter07_ports.asm',
    'loop_sum.asm',
    'string_copy.asm',
    'mul_div.asm',
    'flags_overflow.asm',
    'traffic_lights.asm',
    '386_registers.asm',
    '386_lectures.asm',
    'x64_registers.asm',
    'x64_lectures.asm',
  ];

  @override
  Future<Result<SourceDocument>> load(String name) => Result.guardAsync(
    () async {
      final text = await (_bundle ?? rootBundle).loadString('assets/examples/$name');
      return SourceDocument(name: name, text: text);
    },
    category: FailureCategory.storage,
    context: 'Loading example $name',
  );
}
