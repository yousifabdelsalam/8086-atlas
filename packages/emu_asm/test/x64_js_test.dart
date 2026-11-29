import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

/// The 64-bit results must be exact in the browser build (JavaScript numbers
/// are only exact to 53 bits). Run with: dart test -p chrome test/x64_js_test.dart
void main() {
  test('x86-64 arithmetic is exact when compiled to JavaScript', () {
    final out = const Assembler(model: CpuModel.x64).assemble('''
MOV RAX, 0FFFFFFFFFFFFFFFFh
MOV RBX, 2
MUL RBX
MOV R10, RDX
MOV R11, RAX
MOV RCX, 123456789ABCDEF1h
ADD RCX, 1
MOV RDX, 1
SHL RDX, 63
SAR RDX, 3
MOV RAX, -100
CQO
MOV RSI, 7
IDIV RSI
PUSH RCX
POP R12
HLT''');
    expect(out.ok, isTrue, reason: out.diagnostics.join('\n'));
    final m = Machine(model: CpuModel.x64)..load(out.assembly!.toProgramImage());
    while (m.step() is StepExecuted) {}
    String q(Reg16 r) => U64.hex(m.registers.get64(r.register));
    expect(q(Reg16.r10), '0000000000000001');
    expect(q(Reg16.r11), 'FFFFFFFFFFFFFFFE');
    expect(q(Reg16.r12), '123456789ABCDEF2');
    expect(q(Reg16.cx), '123456789ABCDEF2');
    expect(q(Reg16.ax), 'FFFFFFFFFFFFFFF2'); // -14
    expect(q(Reg16.dx), 'FFFFFFFFFFFFFFFE'); // -2
  });
}
