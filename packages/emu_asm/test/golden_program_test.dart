import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import 'support/asm_harness.dart';

/// Section 9 of the brief: the golden lecture program, assembled and run end
/// to end. (The BeatPlan assertions live in emu_explain.)
void main() {
  test('lecture06_addressing.asm', () {
    final (m, asm) = load(example('lecture06_addressing.asm'));
    final arr = asm.symbol('arr')!.offset!;
    expect(asm.symbol('arr')!.type, 'WORD');

    StepTrace next() {
      final o = m.step();
      expect(o, isA<StepExecuted>(), reason: '$o');
      return (o as StepExecuted).trace;
    }

    next(); // MOV AX, 1234h
    next(); // MOV BX, OFFSET arr
    expect(m.registers.get16(Reg16.bx), arr);
    next(); // MOV SI, 2

    final mov = next(); // MOV CX, [BX+SI]
    expect(mov.decoded.text, 'MOV CX, [BX+SI]');
    expect(m.registers.get16(Reg16.cx), 0x00FF);
    final reads = mov.memAccesses.where((a) => a.kind == AccessKind.read).toList();
    expect(reads, hasLength(1));
    expect(reads.single.size, 2);
    expect(reads.single.segmentRegister, SegReg.ds);
    expect(reads.single.offset, arr + 2);
    expect(reads.single.bytes, [0xFF, 0x00]);
    expect(mov.effectiveAddress, arr + 2);
    final addressRegs = mov.readsWithRole(RegRole.address).map((r) => r.register).toSet();
    expect(addressRegs, {CpuRegister.bx, CpuRegister.si});
    expect(asm.lineAt(m.program!, mov.csBefore, mov.ipBefore), 7);

    next(); // ADD AX, CX
    final r = m.registers;
    expect(r.get16(Reg16.ax), 0x1333);
    expect(r.flag(Flag.cf), isFalse);
    expect(r.flag(Flag.zf), isFalse);
    expect(r.flag(Flag.sf), isFalse);
    expect(r.flag(Flag.of), isFalse);
    expect(r.flag(Flag.af), isTrue);
    expect(r.flag(Flag.pf), isTrue);

    next(); // PUSH AX
    expect(m.registers.get16(Reg16.sp), 0xFFFC);
    expect(m.memory.read16(m.registers.seg(SegReg.ss), 0xFFFC), 0x1333);

    final call = next(); // CALL show
    final popAx = asm.listing.firstWhere((l) => l.line == 11).offset!;
    expect(call.stack!.ops.single.value, popAx);
    expect(m.memory.read16(m.registers.seg(SegReg.ss), m.registers.get16(Reg16.sp)), popAx);

    next(); // MOV AH, 0Eh
    next(); // MOV AL, 'A'
    final int10 = next(); // INT 10h
    expect(int10.service!.name, 'int10.teletype');
    final screen = TextScreen.read(m.memory);
    expect(screen.cells[0][0].char, 0x41);
    expect(screen.cursorColumn, 1);

    next(); // RET (show)
    next(); // POP AX
    expect(m.registers.get16(Reg16.ax), 0x1333);
    next(); // final RET -> PSP:0000
    final hashes = <String>[m.stateHash()];
    next(); // INT 20h
    expect(m.status.state, MachineState.terminated);
    expect(m.status.exitCode, 0);

    // Stepping back 3 times restores every register and byte exactly.
    final m2 = load(example('lecture06_addressing.asm')).$1;
    final history = <String>[m2.stateHash()];
    while (m2.step() is StepExecuted) {
      history.add(m2.stateHash());
    }
    for (var i = 1; i <= 3; i++) {
      m2.stepBack();
      expect(m2.stateHash(), history[history.length - 1 - i]);
    }
    expect(hashes, isNotEmpty);
  });
}
