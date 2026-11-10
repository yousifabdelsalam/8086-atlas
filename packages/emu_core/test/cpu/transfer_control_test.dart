import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import '../support/harness.dart';

void main() {
  group('MOV and addressing', () {
    test('based-indexed read records address roles and EA', () {
      // MOV BX,0200 / MOV SI,2 / MOV CX,[BX+SI]
      final m = com([0xBB, 0x00, 0x02, 0xBE, 0x02, 0x00, 0x8B, 0x08]);
      m.editMemory(dsAddress(0x202), [0xFF, 0x00]);
      final t = steps(m, 3);
      expect(reg(m, Reg16.cx), 0x00FF);
      expect(t.effectiveAddress, 0x202);
      expect(t.decoded.addressingMode, AddressingMode.basedIndexed);
      expect(t.decoded.text, 'MOV CX, [BX+SI]');
      final roles = t.readsWithRole(RegRole.address).map((r) => r.register);
      expect(roles, containsAll([CpuRegister.bx, CpuRegister.si]));
      final read = t.memAccesses.single;
      expect(read.bytes, [0xFF, 0x00]);
      expect(read.physical, dsAddress(0x202));
      expect(t.writeOf(CpuRegister.cx)!.oldValue, 0);
    });

    test('BP-based operands default to SS', () {
      // MOV BP,10 / MOV AL,[BP+2] with a different SS
      final m = com([0xBD, 0x10, 0x00, 0x8A, 0x46, 0x02]);
      m.editRegister(CpuRegister.ss, 0x0800);
      final t = steps(m, 2);
      expect(t.memAccesses.single.segmentRegister, SegReg.ss);
      expect(t.memAccesses.single.physical, physicalAddress(0x0800, 0x12));
    });

    test('segment override prefix', () {
      // MOV AX,[ES:0004]
      final m = com([0x26, 0xA1, 0x04, 0x00]);
      m.editRegister(CpuRegister.es, 0x0000);
      final t = step(m);
      expect(t.memAccesses.single.segmentRegister, SegReg.es);
      expect(t.decoded.text, 'MOV AX, ES:[0004h]');
    });

    test('immediate to memory needs a size', () {
      final m = com([0xC6, 0x06, 0x00, 0x02, 0x05]); // MOV BYTE PTR [0200],5
      final t = step(m);
      expect(m.memory.read8(dsAddress(0x200)), 5);
      expect(t.decoded.text, 'MOV BYTE PTR [0200h], 5');
    });

    test('XCHG swaps', () {
      final m = com([0xB8, 0x01, 0x00, 0xBB, 0x02, 0x00, 0x93]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 2);
      expect(reg(m, Reg16.bx), 1);
    });

    test('LEA computes an offset without touching memory', () {
      final m = com([0xBB, 0x00, 0x01, 0xBF, 0x02, 0x00, 0x8D, 0x71, 0x05]);
      final t = steps(m, 3);
      expect(reg(m, Reg16.si), 0x107);
      expect(t.memAccesses, isEmpty);
    });

    test('MOV DS, AX', () {
      final m = com([0xB8, 0x00, 0x20, 0x8E, 0xD8]);
      final t = steps(m, 2);
      expect(m.registers.seg(SegReg.ds), 0x2000);
      expect(t.writeOf(CpuRegister.ds), isNotNull);
    });

    test('CBW and CWD sign-extend', () {
      final m = com([0xB0, 0x80, 0x98, 0x99]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 0xFF80);
      expect(reg(m, Reg16.dx), 0xFFFF);
    });

    test('XLAT reads DS:[BX+AL]', () {
      final m = com([0xBB, 0x00, 0x02, 0xB0, 0x03, 0xD7]);
      m.editMemory(dsAddress(0x203), [0x42]);
      final t = steps(m, 3);
      expect(reg8(m, Reg8.al), 0x42);
      expect(t.memAccesses.single.purpose, AccessPurpose.table);
    });

    test('LAHF / SAHF', () {
      final m = com([0xF9, 0x9F, 0xB4, 0x00, 0x9E]); // STC/LAHF/MOV AH,0/SAHF
      steps(m, 2);
      expect(reg8(m, Reg8.ah) & 1, 1);
      steps(m, 2);
      expect(flag(m, Flag.cf), isFalse);
    });
  });

  group('stack', () {
    test('PUSH/POP move a word through SS:SP', () {
      final m = com([0xB8, 0x33, 0x13, 0x50, 0x5B]);
      steps(m, 1);
      final push = step(m);
      expect(reg(m, Reg16.sp), 0xFFFC);
      expect(m.memory.read16(0x0700, 0xFFFC), 0x1333);
      expect(push.stack!.ops.single.isPush, isTrue);
      expect(push.stack!.ops.single.spAfter, 0xFFFC);
      step(m);
      expect(reg(m, Reg16.bx), 0x1333);
      expect(reg(m, Reg16.sp), 0xFFFE);
    });

    test('PUSH SP pushes the decremented value (8086)', () {
      final m = com([0x54]);
      step(m);
      expect(m.memory.read16(0x0700, 0xFFFC), 0xFFFC);
    });

    test('PUSHF/POPF round-trip', () {
      final m = com([0xF9, 0x9C, 0xF8, 0x9D]);
      steps(m, 4);
      expect(flag(m, Flag.cf), isTrue);
    });
  });

  group('control flow', () {
    test('CALL pushes the return address and RET pops it', () {
      // 0100 CALL 0104 / 0103 HLT / 0104 RET
      final m = com([0xE8, 0x01, 0x00, 0xF4, 0xC3]);
      final call = step(m);
      expect(call.flow!.kind, FlowKind.call);
      expect(call.stack!.ops.single.value, 0x0103);
      expect(call.stack!.ops.single.reason, StackReason.returnAddress);
      expect(m.registers.ip, 0x104);
      final ret = step(m);
      expect(ret.flow!.kind, FlowKind.ret);
      expect(m.registers.ip, 0x103);
    });

    test('Jcc taken and not taken', () {
      // MOV AL,1 / CMP AL,1 / JZ +1 / HLT / NOP
      final m = com([0xB0, 0x01, 0x3C, 0x01, 0x74, 0x01, 0xF4, 0x90]);
      final t = steps(m, 3);
      expect(t.flow!.taken, isTrue);
      expect(t.flow!.conditionText, 'ZF = 1');
      expect(t.decoded.text, 'JE 0107h');
      expect(m.registers.ip, 0x107);
    });

    test('LOOP counts CX down', () {
      // MOV CX,3 / INC AX / LOOP -3
      final m = com([0xB9, 0x03, 0x00, 0x40, 0xE2, 0xFD]);
      steps(m, 7);
      expect(reg(m, Reg16.ax), 3);
      expect(reg(m, Reg16.cx), 0);
      expect(m.lastTrace!.flow!.taken, isFalse);
    });

    test('JCXZ jumps when CX is zero', () {
      final m = com([0xE3, 0x01, 0xF4, 0x90]);
      final t = step(m);
      expect(t.flow!.taken, isTrue);
    });

    test('INT to a user vector pushes FLAGS, CS, IP; IRET returns', () {
      // INT 60h / HLT ; handler at 0700:0200 = IRET
      final m = com([0xCD, 0x60, 0xF4]);
      m.editMemory(0x60 * 4, [0x00, 0x02, 0x00, 0x07]);
      m.editMemory(dsAddress(0x200), [0xCF]);
      final t = step(m);
      expect(t.stack!.ops.map((o) => o.reason), [
        StackReason.flags,
        StackReason.interruptReturnSegment,
        StackReason.interruptReturnAddress,
      ]);
      expect(m.registers.ip, 0x200);
      expect(flag(m, Flag.ifl), isFalse);
      final iret = step(m);
      expect(iret.flow!.kind, FlowKind.iret);
      expect(m.registers.ip, 0x102);
      expect(flag(m, Flag.ifl), isTrue);
    });

    test('HLT halts', () {
      final m = com([0xF4]);
      step(m);
      expect(m.status.state, MachineState.halted);
      expect(m.step(), isA<StepStopped>());
    });
  });

  group('strings', () {
    test('REP MOVSB copies one byte per step and keeps IP until done', () {
      // CLD / MOV SI,0200 / MOV DI,0300 / MOV CX,3 / REP MOVSB / HLT
      final m = com([
        0xFC, 0xBE, 0x00, 0x02, 0xBF, 0x00, 0x03, 0xB9, 0x03, 0x00, //
        0xF3, 0xA4, 0xF4,
      ]);
      m.editMemory(dsAddress(0x200), [1, 2, 3]);
      steps(m, 4);
      final first = step(m);
      expect(first.repeat!.finished, isFalse);
      expect(first.repeat!.cxAfter, 2);
      expect(m.registers.ip, 0x10A);
      steps(m, 2);
      expect(m.lastTrace!.repeat!.finished, isTrue);
      expect(m.registers.ip, 0x10C);
      expect(m.memory.readRange(dsAddress(0x300), 3), [1, 2, 3]);
      expect(reg(m, Reg16.si), 0x203);
    });

    test('REPE CMPSB stops at the first difference', () {
      final m = com([
        0xFC, 0xBE, 0x00, 0x02, 0xBF, 0x00, 0x03, 0xB9, 0x05, 0x00, //
        0xF3, 0xA6, 0xF4,
      ]);
      m.editMemory(dsAddress(0x200), [1, 2, 9, 4]);
      m.editMemory(dsAddress(0x300), [1, 2, 3, 4]);
      steps(m, 4);
      while (m.peekNext().mnemonic == Mnemonic.cmps) {
        step(m);
      }
      expect(reg(m, Reg16.cx), 2);
      expect(flag(m, Flag.zf), isFalse);
    });

    test('REP with CX = 0 does nothing', () {
      final m = com([0xF3, 0xAA, 0xF4]);
      final t = step(m);
      expect(t.repeat!.finished, isTrue);
      expect(t.memAccesses, isEmpty);
    });

    test('STD makes string ops go backwards', () {
      final m = com([0xFD, 0xBF, 0x10, 0x03, 0xB0, 0x41, 0xAA]);
      steps(m, 4);
      expect(reg(m, Reg16.di), 0x30F);
    });
  });

  group('ports', () {
    test('OUT latches and IN reads back', () {
      // MOV AX,1234h / OUT 4,AX / IN AL,4
      final m = com([0xB8, 0x34, 0x12, 0xE7, 0x04, 0xE4, 0x04]);
      steps(m, 2);
      expect(m.ports.latched(4), 0x34);
      expect(m.ports.latched(5), 0x12);
      final t = step(m);
      expect(t.portAccesses.single.value, 0x34);
      m.stepBack();
      m.stepBack();
      expect(m.ports.latched(4), 0);
    });
  });
}
