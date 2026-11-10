import 'dart:typed_data';

import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

/// Loads [bytes] as a COM program (CS = DS = SS = ES = 0700h, IP = 0100h).
Machine com(List<int> bytes, {MachineConfig config = const MachineConfig()}) {
  final m = Machine(config: config);
  final r = m.load(ComImage(Uint8List.fromList(bytes)));
  expect(r.isOk, isTrue, reason: '$r');
  return m;
}

/// Steps once and returns the trace (fails the test otherwise).
StepTrace step(Machine m) {
  final outcome = m.step();
  if (outcome is! StepExecuted) fail('expected a step, got $outcome');
  return outcome.trace;
}

/// Steps [n] times and returns the last trace.
StepTrace steps(Machine m, int n) {
  late StepTrace last;
  for (var i = 0; i < n; i++) {
    last = step(m);
  }
  return last;
}

int reg(Machine m, Reg16 r) => m.registers.get16(r);
int reg8(Machine m, Reg8 r) => m.registers.get8(r);
bool flag(Machine m, int mask) => m.registers.flag(mask);

/// Physical address of DS:[offset] for the default COM segment.
int dsAddress(int offset) => physicalAddress(ComImage.defaultSegment, offset);

/// Sets flags before a test step.
void setFlags(Machine m, int flags) => m.editRegister(CpuRegister.flags, flags);

Matcher hasFlags(Map<int, bool> expected) => predicate<Machine>((m) {
      for (final e in expected.entries) {
        if (m.registers.flag(e.key) != e.value) return false;
      }
      return true;
    }, 'flags $expected');

String flagsText(Machine m) => [
      for (final f in Flag.displayOrder)
        '${f.name}=${m.registers.flag(f.mask) ? 1 : 0}',
    ].join(' ');
