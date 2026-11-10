import 'dart:io';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

/// Assembles [source] and fails the test on any error.
Assembly assembleOk(String source, {IncludeResolver includes = const NoIncludes()}) {
  final out = Assembler(includes: includes).assemble(source);
  if (!out.ok) fail(out.diagnostics.join('\n'));
  return out.assembly!;
}

/// The bytes one instruction line assembles to (COM, ORG 100h).
List<int> bytesOf(String line) => assembleOk('ORG 100h\n$line').image.toList();

/// The first error for [source].
AsmDiagnostic errorOf(String source) {
  final out = const Assembler().assemble(source);
  final errors = out.errors.toList();
  if (errors.isEmpty) fail('expected an error for:\n$source');
  return errors.first;
}

/// Assembles and loads into a fresh machine.
(Machine, Assembly) load(String source, {List<IoDevice> devices = const []}) {
  final asm = assembleOk(source);
  final m = Machine(devices: devices);
  final r = m.load(asm.toProgramImage());
  expect(r.isOk, isTrue, reason: '$r');
  return (m, asm);
}

/// Steps until the program stops (or [limit] steps).
void runToEnd(Machine m, {int limit = 100000}) {
  for (var i = 0; i < limit; i++) {
    if (m.step() is! StepExecuted) return;
  }
  fail('program did not stop within $limit steps');
}

String example(String name) {
  var dir = Directory.current;
  for (var i = 0; i < 5; i++) {
    final f = File('${dir.path}/examples/$name');
    if (f.existsSync()) return f.readAsStringSync();
    dir = dir.parent;
  }
  throw StateError('examples/$name not found');
}

String screenText(Machine m) => TextScreen.read(m.memory).text;
