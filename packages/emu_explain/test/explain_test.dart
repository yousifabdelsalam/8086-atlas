import 'dart:io';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:test/test.dart';

/// Minimal adapter from an assembly to the explainer's context (the desktop
/// app has its own, richer one).
final class _AsmContext implements ExplainContext {
  _AsmContext(this.asm, this.machine);
  final Assembly asm;
  final Machine machine;

  int get _base => asm.imageBase(machine.program!);

  @override
  int? lineFor(int cs, int ip) => asm.lineAt(machine.program!, cs, ip);

  @override
  String? labelFor(int cs, int offset) {
    for (final s in asm.symbols) {
      if (s.isLabel && s.offset == offset) return s.name;
    }
    return null;
  }

  @override
  String? variableAt(int physical) {
    for (final s in asm.symbols.where((s) => s.isVariable)) {
      final start = _base + s.offset! - asm.origin;
      final end = start + s.size * s.count;
      if (physical >= start && physical < end) {
        final index = (physical - start) ~/ s.size;
        return s.count > 1 ? '${s.name}[$index]' : s.name;
      }
    }
    return null;
  }
}

(Machine, Explainer) _load(String source, {CpuModel model = CpuModel.i8086}) {
  final out = Assembler(model: model).assemble(source);
  if (!out.ok) fail(out.diagnostics.join('\n'));
  final m = Machine(model: model);
  expect(m.load(out.assembly!.toProgramImage()).isOk, isTrue);
  return (m, Explainer(context: _AsmContext(out.assembly!, m)));
}

StepTrace _step(Machine m) => (m.step() as StepExecuted).trace;

String _example(String name) {
  var dir = Directory.current;
  for (var i = 0; i < 5; i++) {
    for (final folder in ['examples', 'apps/lens_desktop/assets/examples']) {
      final f = File('${dir.path}/$folder/$name');
      if (f.existsSync()) return f.readAsStringSync();
    }
    dir = dir.parent;
  }
  throw StateError('missing example $name');
}

void main() {
  test('chapter examples execute and produce Stage and Chip View steps', () {
    const planner = DataPathPlanner();
    const examples = {
      'chapter05_arithmetic.asm': CpuModel.i8086,
      'chapter06_control.asm': CpuModel.i8086,
      'chapter07_ports.asm': CpuModel.i8086,
      '386_lectures.asm': CpuModel.i80386,
    };
    final missing = RegExp(r'\{\w+\}|⟨');
    for (final entry in examples.entries) {
      final (machine, explainer) = _load(_example(entry.key), model: entry.value);
      final traces = <StepTrace>[];
      for (var i = 0; i < 200 && !machine.status.isFinal; i++) {
        final trace = _step(machine);
        expect(trace.decoded.mnemonic, isNot(Mnemonic.undefined));
        final (insight, plan) = explainer.explain(trace);
        final path = planner.plan(trace);
        expect(plan.beats.length, greaterThan(1), reason: '${entry.key}: ${trace.decoded}');
        expect(path.steps, isNotEmpty);
        for (final text in [
          insight.title,
          ...insight.lines.map((line) => line.text),
          for (final beat in plan.beats) ...[beat.name, beat.headline, beat.body],
          ...path.labels,
        ]) {
          expect(text, isNot(matches(missing)), reason: '${entry.key}: ${trace.decoded}');
        }
        traces.add(trace);
      }
      expect(machine.status.state, MachineState.halted, reason: entry.key);
      if (entry.key == 'chapter05_arithmetic.asm') {
        final adc = traces.firstWhere((t) => t.decoded.mnemonic == Mnemonic.adc);
        final operands = explainer.beats(adc).beats.singleWhere((b) => b.kind == BeatKind.operands);
        expect(operands.flights.map((f) => (f.from, f.to, f.value)), contains((Anchors.flag('CF'), Anchors.alu, 'CF 1')));
      }
      if (entry.key == 'chapter06_control.asm') {
        expect(machine.registers.get16(Reg16.ax), 6);
        for (final mnemonic in [Mnemonic.callFar, Mnemonic.retf]) {
          final trace = traces.singleWhere((t) => t.decoded.mnemonic == mnemonic);
          final stack = explainer.beats(trace).beats.singleWhere((b) => b.kind == BeatKind.stack);
          expect(stack.flights, hasLength(2));
          expect(trace.flow!.far, isTrue);
          expect(trace.csAfter, isNot(trace.csBefore));
        }
        final jump = traces.singleWhere((t) => t.decoded.mnemonic == Mnemonic.jmpFar);
        expect(jump.csAfter, isNot(jump.csBefore));
        expect(explainer.beats(jump).beats.last.flights.map((f) => f.to), contains(Anchors.reg(CpuRegister.cs)));
      }
      if (entry.key == 'chapter07_ports.asm') {
        expect(machine.ports.latched(0x037B), 0x0F);
        expect(traces.where((t) => t.portAccesses.any((a) => a.port == 0x037B)), hasLength(15));
        expect(machine.ports.latched(0x8C00), 0xC0);
        final input = traces.singleWhere((t) => t.decoded.mnemonic == Mnemonic.in_);
        expect(explainer.beats(input).beats.last.flights.single.from, Anchors.port(0x8F00));
        expect(planner.plan(input).steps.last.flows.single.from, DataNode.ports);
      }
      if (entry.value == CpuModel.i80386) {
        final mul = traces.singleWhere((t) => t.decoded.mnemonic == Mnemonic.mul);
        expect(explainer.beats(mul).beats.singleWhere((b) => b.kind == BeatKind.compute).body, contains('00000001FFFFFFFEh'));
        expect(explainer.beats(mul).beats.singleWhere((b) => b.kind == BeatKind.result).headline, 'EDX = 00000001h · EAX = FFFFFFFEh');
        final set = traces.firstWhere((t) => t.decoded.mnemonic == Mnemonic.setcc);
        expect(explainer.beats(set).beats.last.flights.single.to, Anchors.reg8(Reg8.bl));
        expect(planner.plan(set).steps.last.flows.single.from, DataNode.flags);
        final tests = traces.where((t) => t.decoded.mnemonicText == 'JECXZ');
        expect(tests.map((t) => t.flow!.taken), [false, true]);
        expect(explainer.beats(tests.first).beats[1].headline, 'JECXZ checks ECX');
      }
    }
  });

  group('golden program (brief section 9)', () {
    late Machine m;
    late Explainer ex;
    late StepTrace movCx;

    setUp(() {
      (m, ex) = _load(_example('lecture06_addressing.asm'));
      for (var i = 0; i < 3; i++) {
        _step(m);
      }
      movCx = _step(m);
    });

    test('BeatPlan for MOV CX, [BX+SI] is Fetch, Address, Read, Move, Result', () {
      final plan = ex.beats(movCx);
      expect(plan.names, ['Fetch', 'Address', 'Read', 'Move', 'Result']);
      final move = plan.beats[3];
      expect(move.flights, hasLength(2));
      expect(move.flights[0].value, 'FF');
      expect(move.flights[0].to, 'reg.CX.lo');
      expect(move.flights[1].value, '00');
      expect(move.flights[1].to, 'reg.CX.hi');
      expect(move.headline, 'The word travels from memory to CX');
      expect(move.body, contains('little-endian'));
      expect(plan.quick.map((b) => b.name), ['Address', 'Result']);
      expect(plan.beats.first.focus, 'code.line.7');
      expect(plan.beats[1].focus, Anchors.pairData);
      expect(plan.beats[1].flights.map((f) => f.from), ['reg.BX', 'reg.SI']);
    });

    test('Insight shows the four calculation lines', () {
      final insight = ex.insight(movCx);
      expect(insight.instruction, 'MOV CX, [BX+SI]');
      expect(insight.title, 'Copy one word from memory into CX');
      expect(insight.addressingMode, 'based-indexed');
      expect(insight.bytes, '8B 08');
      expect(insight.modrm, '00·001·000');
      final lines = insight.lines.map((l) => l.text).toList();
      expect(lines[0], 'EA = BX + SI = 011Ah + 0002h = 011Ch');
      expect(lines[1], 'Physical = DS×10h + EA = 07000h + 011Ch = 0711Ch');
      expect(lines[2], 'Read FF 00 → little-endian → 00FFh');
      expect(lines[3], 'CX ← 00FFh (was 0000h)');
      expect(insight.lines[1].spans.last.role, SpanRole.physical);
      expect(insight.lines[0].spans.last.role, SpanRole.address);
    });

    test('ADD AX, CX explains the flags', () {
      final add = _step(m);
      final insight = ex.insight(add);
      expect(insight.title, 'Add CX to AX');
      final flags = {for (final f in insight.flags) f.name: f};
      expect(flags['AF']!.value, isTrue);
      expect(flags['AF']!.reason, 'a carry went from bit 3 into bit 4');
      expect(flags['PF']!.reason, contains('even'));
      final plan = ex.beats(add);
      expect(plan.names, ['Fetch', 'Operands', 'Compute', 'Result', 'Flags']);
      expect(plan.beats[1].flights.map((f) => f.to), everyElement(Anchors.alu));
    });

    test('PUSH, CALL, INT and RET follow their templates', () {
      _step(m); // ADD
      final push = _step(m);
      expect(ex.beats(push).names, ['Fetch', 'SP − 2', 'Address', 'Write']);
      expect(ex.beats(push).beats.last.focus, 'stack.FFFC');
      final call = _step(m);
      final callPlan = ex.beats(call);
      expect(callPlan.names, ['Fetch', 'Push return', 'Jump']);
      expect(ex.insight(call).title, 'Call show: remember where to come back');
      _step(m);
      _step(m);
      final int10 = _step(m);
      final intPlan = ex.beats(int10);
      expect(intPlan.names, ['Fetch', 'Push FLAGS, CS, IP', 'Look up vector', 'Service']);
      expect(intPlan.beats.last.body, "AH = 0Eh: print the character in AL ('A').");
      expect(intPlan.beats.last.focus, Anchors.screen);
      final ret = _step(m);
      expect(ex.beats(ret).names, ['Fetch', 'Pop return', 'Jump']);
    });
  });

  group('families', () {
    test('signed overflow reason (7Fh + 1)', () {
      final (m, ex) = _load('ORG 100h\nMOV AL, 7Fh\nADD AL, 1');
      _step(m);
      final of = ex.insight(_step(m)).flags.firstWhere((f) => f.name == 'OF');
      expect(of.value, isTrue);
      expect(of.reason, '127 + 1 does not fit in a signed byte (-128..127)');
    });

    test('MOV reg, imm: Fetch, Move, Result with a flight from the code', () {
      final (m, ex) = _load('ORG 100h\nMOV AX, 1234h');
      final plan = ex.beats(_step(m));
      expect(plan.names, ['Fetch', 'Move', 'Result']);
      expect(plan.beats[1].flights.single.from, 'code.line.2');
      expect(plan.beats[1].flights.single.to, 'reg.AX');
    });

    test('MOV mem, reg: Fetch, Address, Move, Write, Result', () {
      final (m, ex) = _load('ORG 100h\nMOV AX, 1333h\nMOV total, AX\nRET\ntotal DW 0');
      _step(m);
      final t = _step(m);
      final plan = ex.beats(t);
      expect(plan.names, ['Fetch', 'Address', 'Move', 'Write', 'Result']);
      expect(plan.beats[2].flights.map((f) => f.value), ['33', '13']);
      expect(ex.insight(t).lines.first.text, contains('total'));
    });

    test('POP: Fetch, Address, Read, SP + 2, Result', () {
      final (m, ex) = _load('ORG 100h\nPUSH AX\nPOP BX');
      _step(m);
      expect(ex.beats(_step(m)).names, ['Fetch', 'Address', 'Read', 'SP + 2', 'Result']);
    });

    test('Jcc taken and fall through', () {
      final (m, ex) = _load('ORG 100h\nCMP AX, 0\nJZ done\nNOP\ndone: RET');
      _step(m);
      final jz = _step(m);
      expect(ex.beats(jz).names, ['Fetch', 'Test', 'Jump']);
      expect(ex.insight(jz).title, 'JE: ZF = 1, so the jump to done is taken');
      final (m2, ex2) = _load('ORG 100h\nCMP AX, 1\nJZ done\nNOP\ndone: RET');
      _step(m2);
      expect(ex2.beats(_step(m2)).names, ['Fetch', 'Test', 'Fall through']);
    });

    test('LOOP tests CX', () {
      final (m, ex) = _load('ORG 100h\nMOV CX, 2\nagain: LOOP again');
      _step(m);
      final plan = ex.beats(_step(m));
      expect(plan.beats[1].focus, 'reg.CX');
      expect(ex.insight(m.lastTrace!).title, 'Count CX down and go back to again');
    });

    test('MUL and DIV', () {
      final (m, ex) = _load('ORG 100h\nMOV AL, 25\nMOV BL, 12\nMUL BL\nMOV BL, 7\nDIV BL');
      _step(m);
      _step(m);
      final mul = _step(m);
      expect(ex.beats(mul).names, ['Fetch', 'Operands', 'Compute', 'Result', 'Flags']);
      expect(ex.insight(mul).lines.map((l) => l.text), contains(startsWith('25 × 12 = 300')));
      final mulBeats = ex.beats(mul).beats;
      expect(mulBeats.singleWhere((b) => b.kind == BeatKind.compute).body, contains('012Ch'));
      final product = mulBeats.singleWhere((b) => b.kind == BeatKind.result).flights.single;
      expect((product.from, product.to, product.value), (Anchors.alu, Anchors.reg(CpuRegister.ax), '012C'));
      _step(m);
      final div = _step(m);
      expect(ex.insight(div).lines.map((l) => l.text), contains('300 ÷ 7 = 42 remainder 6'));
      final divBeats = ex.beats(div).beats;
      expect(divBeats.singleWhere((b) => b.kind == BeatKind.compute).body, contains('012Ch ÷ 07h'));
      expect(
        divBeats.singleWhere((b) => b.kind == BeatKind.result).flights.map((f) => (f.from, f.to, f.value)),
        [(Anchors.alu, Anchors.reg8(Reg8.al), '2A'), (Anchors.alu, Anchors.reg8(Reg8.ah), '06')],
      );
    });

    test('word MUL and DIV fly each result half to its implicit destination', () {
      final (m, ex) = _load('ORG 100h\nMOV AX, 0FFFFh\nMOV BX, 2\nMUL BX\nMOV AX, 6\nMOV BX, 3\nDIV BX');
      _step(m);
      _step(m);
      const ax = CpuRegister.ax;
      const dx = CpuRegister.dx;
      final mul = ex.beats(_step(m)).beats;
      expect(mul.singleWhere((b) => b.kind == BeatKind.compute).body, contains('0001FFFEh'));
      expect(mul.singleWhere((b) => b.kind == BeatKind.result).flights.map((f) => (f.from, f.to, f.value)), [
        (Anchors.alu, Anchors.reg(ax), 'FFFE'),
        (Anchors.alu, Anchors.reg(dx), '0001'),
      ]);
      _step(m);
      _step(m);
      final div = ex.beats(_step(m)).beats;
      expect(div.singleWhere((b) => b.kind == BeatKind.operands).flights.map((f) => (f.from, f.value)), contains((Anchors.reg(dx), '0001')));
      expect(div.singleWhere((b) => b.kind == BeatKind.result).flights.map((f) => (f.from, f.to, f.value)), [
        (Anchors.alu, Anchors.reg(ax), '5557'),
        (Anchors.alu, Anchors.reg(dx), '0001'),
      ]);
    });

    test('REP MOVSB shows the repeat counter', () {
      final (m, ex) = _load("ORG 100h\nCLD\nLEA SI, a\nLEA DI, b\nMOV CX, 2\nREP MOVSB\nRET\na DB 'xy'\nb DB 2 DUP(?)");
      for (var i = 0; i < 4; i++) {
        _step(m);
      }
      final first = _step(m);
      final plan = ex.beats(first);
      expect(plan.names, ['Fetch', 'Address SI', 'Read', 'Address DI', 'Write', 'SI/DI step']);
      expect(plan.beats.last.body, contains('CX is now 1'));
      expect(ex.insight(first).lines.map((l) => l.text), contains(startsWith('CX: 2 → 1')));
    });

    test('OUT moves the value to the port', () {
      final (m, ex) = _load('ORG 100h\nMOV AX, 0249h\nOUT 4, AX');
      _step(m);
      final plan = ex.beats(_step(m));
      expect(plan.names, ['Fetch', 'Port', 'Value out']);
      expect(plan.beats.last.flights.single.to, 'port.4');
    });
  });

  test('every example program explains every step without missing text', () {
    const names = [
      'lecture06_addressing.asm',
      'loop_sum.asm',
      'string_copy.asm',
      'mul_div.asm',
      'flags_overflow.asm',
      'traffic_lights.asm',
    ];
    final placeholder = RegExp(r'\{\w+\}|⟨');
    for (final name in names) {
      final (m, ex) = _load(_example(name));
      for (var i = 0; i < 2000; i++) {
        final o = m.step();
        if (o is! StepExecuted) break;
        final (insight, plan) = ex.explain(o.trace);
        final texts = [
          insight.title,
          ...insight.lines.map((l) => l.text),
          ...insight.flags.map((f) => f.reason),
          for (final b in plan.beats) ...[b.name, b.headline, b.body],
        ];
        for (final text in texts) {
          expect(placeholder.hasMatch(text), isFalse, reason: '$name step ${o.trace.stepIndex}: "$text"');
        }
        expect(plan.beats.first.kind, BeatKind.fetch);
        expect(plan.beats.length, greaterThanOrEqualTo(2), reason: '$name ${o.trace.decoded}');
      }
    }
  });

  group('movement', () {
    test('flags and jump targets have flights, while PUSH adjusts SP in place', () {
      final (m, ex) = _load('ORG 100h\nMOV AL, 7Fh\nADD AL, 1\nPUSH AX\nJMP done\nNOP\ndone: RET');
      _step(m);
      final add = ex.beats(_step(m));
      final flags = add.byKind(BeatKind.flags)!;
      expect(flags.flights.map((f) => f.to), containsAll(['flags.OF', 'flags.SF', 'flags.AF']));
      expect(flags.flights.every((f) => f.from == Anchors.alu), isTrue);
      final push = ex.beats(_step(m));
      final spMinus = push.beats[1];
      expect(spMinus.focus, Anchors.reg(CpuRegister.sp));
      expect(spMinus.flights, isEmpty);
      expect(spMinus.body, contains('FFFCh'));
      final jmp = ex.beats(_step(m));
      expect(jmp.byKind(BeatKind.jump)!.flights.single.to, Anchors.pairCode);
    });

    test('a printed character flies onto the screen', () {
      final (m, ex) = _load("ORG 100h\nMOV AH, 0Eh\nMOV AL, 'A'\nINT 10h\nRET");
      _step(m);
      _step(m);
      final service = ex.beats(_step(m)).byKind(BeatKind.service)!;
      expect(service.flights.single.value, "'A'");
      expect(service.flights.single.from, 'reg.AX.lo');
      expect(service.flights.single.to, Anchors.screen);
    });
  });
}

