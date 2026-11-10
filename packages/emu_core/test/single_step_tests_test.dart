@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

/// Runs the public per-instruction 8088 suite (SingleStepTests/8088, MIT
/// licence) when it is present locally. Download it yourself into
/// `packages/emu_core/test_data/8088/` (the `*.json.gz` files plus
/// `8088.json` metadata). Without it, this test skips cleanly.
///
/// Set `LENS86_SST_LIMIT` to cap the number of cases per file (default 200).
void main() {
  final dir = Directory('test_data/8088');
  final files = dir.existsSync()
      ? (dir
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.json.gz'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];

  if (files.isEmpty) {
    test('SingleStepTests 8088 suite', () {},
        skip: 'test_data/8088 not present — see the comment in this file');
    return;
  }

  final metadata = _Metadata.load(File('${dir.path}/8088.json'));
  final limit = int.tryParse(Platform.environment['LENS86_SST_LIMIT'] ?? '') ?? 200;

  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.json.gz', '');
    final opcodeInfo = metadata.lookup(name);
    if (opcodeInfo == null || !opcodeInfo.runnable) continue;
    test('SingleStepTests $name', () {
      final cases = (jsonDecode(utf8.decode(gzip.decode(file.readAsBytesSync())))
              as List<Object?>)
          .cast<Map<String, Object?>>();
      final failures = <String>[];
      for (final c in cases.take(limit)) {
        final error = _runCase(c, opcodeInfo.flagsMask);
        if (error != null) failures.add(error);
        if (failures.length >= 5) break;
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }
}

const _regNames = {
  'ax': CpuRegister.ax,
  'bx': CpuRegister.bx,
  'cx': CpuRegister.cx,
  'dx': CpuRegister.dx,
  'cs': CpuRegister.cs,
  'ss': CpuRegister.ss,
  'ds': CpuRegister.ds,
  'es': CpuRegister.es,
  'sp': CpuRegister.sp,
  'bp': CpuRegister.bp,
  'si': CpuRegister.si,
  'di': CpuRegister.di,
  'ip': CpuRegister.ip,
  'flags': CpuRegister.flags,
};

String? _runCase(Map<String, Object?> c, int flagsMask) {
  final initial = c['initial']! as Map<String, Object?>;
  final finalState = c['final']! as Map<String, Object?>;
  final m = Machine();
  final regs = (initial['regs']! as Map<String, Object?>).cast<String, int>();
  regs.forEach((k, v) => m.editRegister(_regNames[k]!, v));
  for (final pair in (initial['ram']! as List<Object?>).cast<List<Object?>>()) {
    m.editMemory(pair[0]! as int, [pair[1]! as int]);
  }

  final start = m.registers.ip;
  final startCs = m.registers.seg(SegReg.cs);
  for (var guard = 0; guard < 70000; guard++) {
    final outcome = m.step();
    if (outcome is! StepExecuted) break;
    final repeat = outcome.trace.repeat;
    final sameIp = m.registers.ip == start && m.registers.seg(SegReg.cs) == startCs;
    if (repeat == null || repeat.finished || !sameIp) break;
  }

  final expected = Map<String, int>.from(regs)
    ..addAll((finalState['regs']! as Map<String, Object?>).cast<String, int>());
  final mismatches = <String>[];
  expected.forEach((k, v) {
    final r = _regNames[k]!;
    var actual = m.registers[r];
    var want = v;
    if (r == CpuRegister.flags) {
      actual &= flagsMask;
      want &= flagsMask;
    }
    if (actual != want) {
      mismatches.add('$k=${actual.toRadixString(16)} want ${want.toRadixString(16)}');
    }
  });
  for (final pair in (finalState['ram']! as List<Object?>).cast<List<Object?>>()) {
    final actual = m.memory.read8(pair[0]! as int);
    if (actual != pair[1]) {
      mismatches.add('[${(pair[0]! as int).toRadixString(16)}]=$actual want ${pair[1]}');
    }
  }
  return mismatches.isEmpty ? null : '${c['name']}: ${mismatches.join(', ')}';
}

final class _OpcodeInfo {
  const _OpcodeInfo({required this.runnable, required this.flagsMask});
  final bool runnable;
  final int flagsMask;
}

final class _Metadata {
  _Metadata(this._opcodes);

  factory _Metadata.load(File file) {
    if (!file.existsSync()) return _Metadata(const {});
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    return _Metadata((json['opcodes'] as Map<String, Object?>?) ?? const {});
  }

  final Map<String, Object?> _opcodes;

  /// [name] is `"00"` or `"F6.4"` (opcode with a ModRM reg extension).
  _OpcodeInfo? lookup(String name) {
    final parts = name.toUpperCase().split('.');
    Object? entry = _opcodes[parts[0]];
    if (entry is Map<String, Object?> && parts.length > 1) {
      final reg = entry['reg'];
      entry = reg is Map<String, Object?> ? reg[parts[1]] : null;
    }
    if (entry is! Map<String, Object?>) {
      return const _OpcodeInfo(runnable: true, flagsMask: 0xFFFF);
    }
    final status = entry['status'] as String? ?? 'normal';
    final mask = entry['flags-mask'] as int? ?? 0xFFFF;
    return _OpcodeInfo(
      runnable: status == 'normal' || status == 'alias' || status == 'undocumented',
      flagsMask: mask,
    );
  }
}
