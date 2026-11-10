import 'dart:io';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:test/test.dart';

String _example(String name) {
  var dir = Directory.current;
  for (var i = 0; i < 5; i++) {
    final f = File('${dir.path}/examples/$name');
    if (f.existsSync()) return f.readAsStringSync();
    dir = dir.parent;
  }
  throw StateError('missing example $name');
}

Machine _load(String source) {
  final out = const Assembler().assemble(source);
  if (!out.ok) fail(out.diagnostics.join('\n'));
  return Machine()..load(out.assembly!.toProgramImage());
}

List<StepTrace> _run(Machine m, int n) => [for (var i = 0; i < n; i++) (m.step() as StepExecuted).trace];

void main() {
  const planner = DataPathPlanner();
  late List<StepTrace> golden;

  setUpAll(() => golden = _run(_load(_example('lecture06_addressing.asm')), 14));

  test('PUSH AX: SP − 2, SS:SP to address bus, AX to memory (mockup)', () {
    final plan = planner.plan(golden[5]);
    expect(plan.labels, ['SP − 2', 'SS:SP to address bus', 'AX to memory']);
    final address = plan.steps[1];
    expect(address.adderText, 'SS×10h + SP = 07000h + FFFCh = 16FFCh');
    expect(address.decoderText, 'opens cell 16FFCh for writing');
    expect(address.flows.where((f) => f.kind == StreamKind.feed).map((f) => f.from), containsAll([DataNode.ss, DataNode.sp]));
    expect(address.flows.last.kind, StreamKind.address);
    final write = plan.steps[2].flows.single;
    expect(write.from, DataNode.ax);
    expect(write.to, DataNode.stack);
    expect(write.value, '1333');
    expect(plan.steps.first.highlight, {DataNode.sp});
  });

  test('MOV CX, [BX+SI]: address from DS, BX, SI, then memory → CX', () {
    final plan = planner.plan(golden[3]);
    expect(plan.labels, ['DS:BX+SI to address bus', 'Memory → CX']);
    final feeds = plan.steps[0].flows.where((f) => f.kind == StreamKind.feed).map((f) => f.from);
    expect(feeds, [DataNode.ds, DataNode.bx, DataNode.si]);
    final load = plan.steps[1].flows.single;
    expect((load.from, load.to, load.value), (DataNode.data, DataNode.cx, '00FF'));
  });

  test('ADD AX, CX goes through the ALU', () {
    final plan = planner.plan(golden[4]);
    expect(plan.labels, ['Operands to the ALU (ADD)', 'ALU → AX']);
    expect(plan.steps[0].flows.map((f) => f.from), [DataNode.ax, DataNode.cx]);
    expect(plan.steps[1].flows.single.value, '1333');
    expect(plan.steps[1].highlight, contains(DataNode.flags));
  });

  test('immediates come from the instruction bytes', () {
    final plan = planner.plan(golden[0]);
    expect(plan.steps.single.flows.single.from, DataNode.instruction);
    expect(plan.steps.single.flows.single.value, '1234');
  });

  test('journey cards for the golden program', () {
    final cards = [for (final t in golden) planner.journey(t)].whereType<JourneyEntry>().toList();
    final byStep = {for (final c in cards) c.step: c.summary};
    expect(byStep[1], 'instruction bytes → AX');
    expect(byStep[4], 'memory 0711Ch → CX');
    expect(byStep[5], 'AX and CX → ALU → AX');
    expect(byStep[6], 'AX → stack 16FFCh');
    expect(byStep[12], 'stack 16FFCh → AX');
    expect(byStep.containsKey(7), isFalse, reason: 'CALL is control flow, not a data transfer');
  });

  test('every example step plans without missing text', () {
    final placeholder = RegExp(r'\{\w+\}|⟨');
    for (final name in ['lecture06_addressing.asm', 'loop_sum.asm', 'string_copy.asm', 'mul_div.asm', 'flags_overflow.asm', 'traffic_lights.asm']) {
      final m = _load(_example(name));
      for (var i = 0; i < 2000; i++) {
        final o = m.step();
        if (o is! StepExecuted) break;
        final plan = planner.plan(o.trace);
        expect(plan.steps, isNotEmpty);
        for (final s in plan.steps) {
          for (final text in [s.label, ?s.adderText, ?s.decoderText]) {
            expect(placeholder.hasMatch(text), isFalse, reason: '$name ${o.trace.decoded}: $text');
          }
        }
        final j = planner.journey(o.trace);
        if (j != null) expect(placeholder.hasMatch(j.summary), isFalse);
      }
    }
  });
}
