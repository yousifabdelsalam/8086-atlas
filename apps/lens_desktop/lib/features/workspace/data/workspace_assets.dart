import 'package:flutter/services.dart';
import 'package:lens_common/lens_common.dart';

import '../domain/workspace.dart';

/// Examples shipped as assets (no network). Works on every platform.
final class AssetExampleRepository implements ExampleRepository {
  const AssetExampleRepository([this._bundle]);
  final AssetBundle? _bundle;

  @override
  List<String> get names => const [
    'addressing_modes.asm',
    'arithmetic.asm',
    'control_flow.asm',
    'io_ports.asm',
    'loop_sum.asm',
    'string_copy.asm',
    'mul_div.asm',
    'flags_overflow.asm',
    'traffic_lights.asm',
    '386_registers.asm',
    '386_instructions.asm',
    'x64_registers.asm',
    'x64_instructions.asm',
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
