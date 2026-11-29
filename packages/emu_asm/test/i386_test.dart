import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

void main() {
  test('doubleword multiply and divide preserve exact products and signed remainders', () {
    final output = const Assembler(model: CpuModel.i80386).assemble('''
      MOV EAX, 0FFFFFFFFh
      MOV ECX, EAX
      MUL ECX
      DIV ECX
      MOV EAX, -7
      MOV ECX, 3
      IMUL ECX
      MOV EDI, OFFSET divisor
      IDIV DWORD PTR [EDI]
      HLT
      divisor DD 2
    ''');
    expect(output.errors, isEmpty);
    final machine = Machine(model: CpuModel.i80386);
    expect(machine.load(output.assembly!.toProgramImage()).isOk, isTrue);
    StepTrace step() => (machine.step() as StepExecuted).trace;
    step();
    step();
    final beforeMul = machine.stateHash();
    var trace = step();
    expect((trace.alu!.upper, trace.alu!.result), (0xFFFFFFFE, 1));
    expect(machine.registers.flag(Flag.cf), isTrue);
    expect(machine.registers.flag(Flag.of), isTrue);
    expect(machine.stepBack(), isTrue);
    expect(machine.stateHash(), beforeMul);
    step();
    trace = step();
    expect((trace.alu!.dividendHigh, trace.alu!.a), (0xFFFFFFFE, 1));
    expect((trace.alu!.upper, trace.alu!.result), (0, 0xFFFFFFFF));
    step();
    step();
    trace = step();
    expect((trace.alu!.upper, trace.alu!.result), (0xFFFFFFFF, 0xFFFFFFEB));
    expect(machine.registers.flag(Flag.cf), isFalse);
    step();
    trace = step();
    expect(trace.decoded.text, 'IDIV DWORD PTR [EDI]');
    expect(trace.operandAccesses.single.bytes, [2, 0, 0, 0]);
    expect(machine.registers.get32(Reg16.ax), 0xFFFFFFF6);
    expect(machine.registers.get32(Reg16.dx), 0xFFFFFFFF);
  });

  test('doubleword divide overflow raises interrupt zero without writing a quotient', () {
    final assembler = const Assembler(model: CpuModel.i80386);
    for (final divisor in [0, 1]) {
      final program = assembler.assemble('MOV EDX, 1\nMOV EAX, 0\nMOV ECX, $divisor\nDIV ECX\nHLT').assembly!;
      final machine = Machine(model: CpuModel.i80386);
      expect(machine.load(program.toProgramImage()).isOk, isTrue);
      for (var i = 0; i < 3; i++) {
        expect(machine.step(), isA<StepExecuted>());
      }
      machine.step();
      final trace = machine.lastTrace!;
      expect(trace.flow?.vector, 0);
      expect(trace.alu, isNull);
      expect(machine.registers.get32(Reg16.ax), 0);
      expect(machine.registers.get32(Reg16.dx), 1);
      expect(
        trace.stack!.ops.firstWhere((op) => op.reason == StackReason.interruptReturnAddress).value,
        trace.ipBefore,
      );
    }
  });

  test('near Jcc, JECXZ and SETcc use the 80386 encodings and preserve flags on SETcc', () {
    const source = '''
      MOV ECX, 10000h
      JECXZ fail
      JCXZ only_word_is_zero
    fail: HLT
    only_word_is_zero:
      MOV AL, 80h
      CMP AL, 1
      SETL BL
      SETGE BYTE PTR [marked]
      JL NEAR done
      HLT
    done: HLT
    marked DB 99
    ''';
    expect(const Assembler().assemble('JECXZ done\ndone: HLT').errors, isNotEmpty);
    expect(const Assembler().assemble('SETE AL').errors, isNotEmpty);
    final output = const Assembler(model: CpuModel.i80386).assemble(source);
    expect(output.errors, isEmpty);
    final machine = Machine(model: CpuModel.i80386);
    expect(machine.load(output.assembly!.toProgramImage()).isOk, isTrue);
    StepTrace step() => (machine.step() as StepExecuted).trace;
    step();
    final wide = step();
    expect(wide.bytes.take(2), [0x67, 0xE3]);
    expect(wide.flow!.taken, isFalse);
    expect(wide.flow!.conditionText, contains('ECX = 00010000h'));
    expect(step().flow!.taken, isTrue);
    step();
    final flags = step().flags.after;
    final set = step();
    expect(set.bytes, [0x0F, 0x9C, 0xC3]);
    expect(set.flags.after, flags);
    expect(machine.registers.get8(Reg8.bl), 1);
    final setMemory = step();
    expect(setMemory.operandAccesses.single.value, 0);
    expect(setMemory.flags.after, flags);
    final near = step();
    expect(near.bytes.take(2), [0x0F, 0x8C]);
    expect(near.flow!.taken, isTrue);
  });

  test('the 80386 assembler, decoder, traces and undo agree', () {
    const source = '''
      ORG 100h
      MOV EAX, 7FFFFFFFh
      ADD EAX, 1
      MOV AL, 80h
      MOVSX ECX, AL
      MOVZX EDX, AL
      MOV EBX, OFFSET items
      MOV ESI, 1
      MOV EDI, [EBX+ESI*4]
      RET
      items DD 0, 11223344h
    ''';
    expect(const Assembler().assemble(source).ok, isFalse);
    final output = const Assembler(model: CpuModel.i80386).assemble(source);
    expect(output.errors, isEmpty, reason: output.diagnostics.map((e) => e.message).join('\n'));
    final program = output.assembly!;
    expect(program.image.take(6), [0x66, 0xB8, 0xFF, 0xFF, 0xFF, 0x7F]);
    final machine = Machine(model: program.model);
    expect(machine.load(program.toProgramImage()).isOk, isTrue);
    expect(machine.registers.flags & 0xF000, 0);
    expect(machine.step(), isA<StepExecuted>());
    final beforeAdd = machine.stateHash();
    expect(machine.step(), isA<StepExecuted>());
    expect(machine.registers.get32(Reg16.ax), 0x80000000);
    expect(machine.registers.flag(Flag.of), isTrue);
    expect(machine.registers.flag(Flag.cf), isFalse);
    expect(machine.stepBack(), isTrue);
    expect(machine.stateHash(), beforeAdd);
    for (var i = 0; i < 7; i++) {
      expect(machine.step(), isA<StepExecuted>());
    }
    expect(machine.registers.get32(Reg16.ax), 0x80000080);
    expect(machine.registers.get32(Reg16.cx), 0xFFFFFF80);
    expect(machine.registers.get32(Reg16.dx), 0x80);
    expect(machine.registers.get32(Reg16.di), 0x11223344);
    final trace = machine.lastTrace!;
    expect(trace.decoded.text, 'MOV EDI, [EBX+ESI*4]');
    expect(trace.decoded.memoryOperand!.sib, 0xB3);
    expect(trace.operandAccesses.single.bytes, [0x44, 0x33, 0x22, 0x11]);
    expect(trace.operandAccesses.single.value, 0x11223344);
  });

  test('doubleword stack transfers preserve both words and step back', () {
    final assembly = const Assembler(model: CpuModel.i80386).assemble('''
      ORG 100h
      MOV EAX, 89ABCDEFh
      PUSH EAX
      POP ECX
      RET
    ''').assembly!;
    final machine = Machine(model: assembly.model);
    machine.load(assembly.toProgramImage());
    machine.step();
    final originalSp = machine.registers.get16(Reg16.sp);
    expect(machine.step(), isA<StepExecuted>());
    expect(machine.registers.get16(Reg16.sp), originalSp - 4);
    expect(machine.lastTrace!.stack!.ops.single.size, 4);
    expect(machine.lastTrace!.memAccesses.single.bytes, [0xEF, 0xCD, 0xAB, 0x89]);
    final pushed = machine.stateHash();
    expect(machine.step(), isA<StepExecuted>());
    expect(machine.registers.get32(Reg16.cx), 0x89ABCDEF);
    expect(machine.registers.get16(Reg16.sp), originalSp);
    expect(machine.stepBack(), isTrue);
    expect(machine.stateHash(), pushed);
  });

  test('LEA can calculate a full offset but real mode stops a load past the segment limit', () {
    final assembly = const Assembler(model: CpuModel.i80386).assemble('''
      ORG 100h
      MOV EBX, 10000h
      LEA EAX, [EBX+4]
      MOV ECX, [EBX+4]
      RET
    ''').assembly!;
    final machine = Machine(model: assembly.model);
    machine.load(assembly.toProgramImage());
    machine.step();
    expect(machine.step(), isA<StepExecuted>());
    expect(machine.registers.get32(Reg16.ax), 0x10004);
    expect(machine.step(), isA<StepStopped>());
    expect(machine.status.message, contains('segment limit'));
    expect(machine.registers.get32(Reg16.cx), 0);
  });
}
