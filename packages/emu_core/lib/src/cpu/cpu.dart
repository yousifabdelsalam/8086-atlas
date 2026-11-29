import '../trace/step_trace.dart';
import 'cpu_core.dart';
import 'instruction.dart';
import 'ops/arithmetic_ops.dart';
import 'ops/control_ops.dart';
import 'ops/transfer_ops.dart';
import 'registers.dart';

/// The 8086 executor: dispatches a decoded instruction to its family.
///
/// Adding an instruction means adding a case here and a method in the matching
/// mixin; nothing else changes (open/closed).
final class Cpu extends CpuCore with ArithmeticOps, TransferOps, ControlOps {
  Cpu({
    required super.regs,
    required super.memory,
    required super.ports,
    required super.services,
    required super.keyboard,
    required super.clock,
    required super.portReader,
  });

  void execute() {
    switch (ins.mnemonic) {
      case Mnemonic.add || Mnemonic.or || Mnemonic.adc || Mnemonic.sbb || Mnemonic.and || Mnemonic.sub || Mnemonic.xor || Mnemonic.cmp:
        execBinaryAlu();
      case Mnemonic.test:
        execTest();
      case Mnemonic.inc || Mnemonic.dec:
        execIncDec();
      case Mnemonic.neg:
        execNeg();
      case Mnemonic.not:
        execNot();
      case Mnemonic.mul || Mnemonic.imul:
        execMul();
      case Mnemonic.div || Mnemonic.idiv:
        execDiv();
      case Mnemonic.daa:
        execDaa(subtract: false);
      case Mnemonic.das:
        execDaa(subtract: true);
      case Mnemonic.aaa:
        execAaa(subtract: false);
      case Mnemonic.aas:
        execAaa(subtract: true);
      case Mnemonic.aam:
        execAam();
      case Mnemonic.aad:
        execAad();
      case Mnemonic.rol || Mnemonic.ror || Mnemonic.rcl || Mnemonic.rcr || Mnemonic.shl || Mnemonic.shr || Mnemonic.setmo || Mnemonic.sar:
        execShift();
      case Mnemonic.mov || Mnemonic.movsx || Mnemonic.movzx:
        execMov();
      case Mnemonic.xchg:
        execXchg();
      case Mnemonic.lea:
        execLea();
      case Mnemonic.lds || Mnemonic.les:
        execLoadFarPointer();
      case Mnemonic.push:
        execPush();
      case Mnemonic.pop:
        execPop();
      case Mnemonic.pusha:
        execPusha();
      case Mnemonic.popa:
        execPopa();
      case Mnemonic.xadd:
        execXadd();
      case Mnemonic.pushf:
        execPushf();
      case Mnemonic.popf:
        execPopf();
      case Mnemonic.lahf:
        execLahf();
      case Mnemonic.sahf:
        execSahf();
      case Mnemonic.cbw:
        execCbw();
      case Mnemonic.cwd:
        execCwd();
      case Mnemonic.xlat:
        execXlat();
      case Mnemonic.salc:
        execSalc();
      case Mnemonic.in_:
        execIn();
      case Mnemonic.out:
        execOut();
      case Mnemonic.movs || Mnemonic.cmps || Mnemonic.scas || Mnemonic.lods || Mnemonic.stos:
        execString();
      case Mnemonic.jmp:
        execJmp();
      case Mnemonic.jmpFar:
        execJmpFar();
      case Mnemonic.call:
        execCall();
      case Mnemonic.callFar:
        execCallFar();
      case Mnemonic.ret:
        execRet();
      case Mnemonic.retf:
        execRetf();
      case Mnemonic.iret:
        execIret();
      case Mnemonic.int_:
        execInt();
      case Mnemonic.into:
        execInto();
      case Mnemonic.jcc:
        execJcc();
      case Mnemonic.setcc:
        execSetcc();
      case Mnemonic.loop || Mnemonic.loope || Mnemonic.loopne || Mnemonic.jcxz:
        execLoop();
      case Mnemonic.hlt:
        execHlt();
      case Mnemonic.clc || Mnemonic.stc || Mnemonic.cmc || Mnemonic.cld || Mnemonic.std || Mnemonic.cli || Mnemonic.sti:
        execFlagOp();
      case Mnemonic.esc:
        // No coprocessor: the 8086 still computes the address and reads it.
        final mem = ins.memoryOperand;
        if (mem != null) ea(mem);
      case Mnemonic.nop || Mnemonic.wait:
        break;
      case Mnemonic.undefined:
        if (regs.model.is64) {
          nextIp = ins.offset;
          fault(
            'cpu.invalid_x64_opcode',
            'Instruction ${ins.bytes.map((b) => hexText(b, pad: 2)).join(' ')} is not valid in 64-bit mode (or is outside the supported x86-64 subset).',
          );
          break;
        }
        if (regs.model == CpuModel.i80386) {
          nextIp = ins.offset;
          fault(
            'cpu.unsupported_386_opcode',
            'Instruction ${ins.bytes.map((b) => hexText(b, pad: 2)).join(' ')} is outside the supported 80386 real-mode subset.',
          );
          break;
        }
        rec.notices.add(
          EmuNotice(
            NoticeLevel.warning,
            'cpu.undefined_opcode',
            'Opcode ${hexText(ins.opcode, pad: 2)} has no defined 8086 '
                'behaviour; it was skipped.',
          ),
        );
    }
  }
}
