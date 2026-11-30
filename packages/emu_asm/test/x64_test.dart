import 'dart:io';
import 'dart:typed_data';

import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

/// x86-64 (64-bit mode): encodings checked against NASM (`BITS 64`; for a
/// register-to-register form MASM's direction bit, as in the rest of this
/// app: `MOV RAX, RBX` = 48 8B C3, NASM writes the equivalent 48 89 D8), the
/// decoder's round trip, the errors for forms that do not exist, and the
/// results of running them.
void main() {
  Assembly asm64(String source) {
    final out = const Assembler(model: CpuModel.x64).assemble(source);
    if (!out.ok) fail(out.diagnostics.join('\n'));
    return out.assembly!;
  }

  List<int> bytes(String line) => asm64('ORG 100h\n$line').image.toList();

  const nasm = <String, List<int>>{
    'MOV RAX, RBX': [0x48, 0x8B, 0xC3],
    'MOV R8, RAX': [0x4C, 0x8B, 0xC0],
    'MOV RAX, R15': [0x49, 0x8B, 0xC7],
    'MOV EAX, 1': [0xB8, 0x01, 0x00, 0x00, 0x00],
    'MOV R9D, 2': [0x41, 0xB9, 0x02, 0x00, 0x00, 0x00],
    'MOV AX, 3': [0x66, 0xB8, 0x03, 0x00],
    'MOV RAX, 1': [0x48, 0xC7, 0xC0, 0x01, 0x00, 0x00, 0x00],
    'MOV RAX, -1': [0x48, 0xC7, 0xC0, 0xFF, 0xFF, 0xFF, 0xFF],
    'MOV RAX, 123456789ABCDEF0h': [0x48, 0xB8, 0xF0, 0xDE, 0xBC, 0x9A, 0x78, 0x56, 0x34, 0x12],
    'MOV RCX, 0FFFFFFFFFFFFFFFFh': [0x48, 0xC7, 0xC1, 0xFF, 0xFF, 0xFF, 0xFF],
    'MOV R11, 8000000000000000h': [0x49, 0xBB, 0, 0, 0, 0, 0, 0, 0, 0x80],
    'MOV SIL, 5': [0x40, 0xB6, 0x05],
    'MOV R9B, AL': [0x44, 0x8A, 0xC8],
    'MOV AL, [RBX+RCX*8+10h]': [0x8A, 0x44, 0xCB, 0x10],
    'MOV RAX, QWORD PTR [RSP+8]': [0x48, 0x8B, 0x44, 0x24, 0x08],
    'MOV [RBP], R9': [0x4C, 0x89, 0x4D, 0x00],
    'MOV QWORD PTR [R12], 7': [0x49, 0xC7, 0x04, 0x24, 0x07, 0x00, 0x00, 0x00],
    'MOV EAX, [R13+4]': [0x41, 0x8B, 0x45, 0x04],
    'MOV RDX, [RAX+R10*4]': [0x4A, 0x8B, 0x14, 0x90],
    'MOV EAX, [EBX]': [0x67, 0x8B, 0x03],
    'ADD RAX, 5': [0x48, 0x83, 0xC0, 0x05],
    'ADD RAX, 1000h': [0x48, 0x05, 0x00, 0x10, 0x00, 0x00],
    'ADD R10, R11': [0x4D, 0x03, 0xD3],
    'SUB RSP, 16': [0x48, 0x83, 0xEC, 0x10],
    'ADC RDX, 0': [0x48, 0x83, 0xD2, 0x00],
    'CMP QWORD PTR [RDI], 0': [0x48, 0x83, 0x3F, 0x00],
    'AND RAX, -16': [0x48, 0x83, 0xE0, 0xF0],
    'XOR EAX, EAX': [0x33, 0xC0],
    'TEST RAX, RAX': [0x48, 0x85, 0xC0],
    'NOT R8': [0x49, 0xF7, 0xD0],
    'NEG RAX': [0x48, 0xF7, 0xD8],
    'MUL RBX': [0x48, 0xF7, 0xE3],
    'IMUL QWORD PTR [RSI]': [0x48, 0xF7, 0x2E],
    'DIV RCX': [0x48, 0xF7, 0xF1],
    'IDIV R9': [0x49, 0xF7, 0xF9],
    'INC RCX': [0x48, 0xFF, 0xC1],
    'INC ECX': [0xFF, 0xC1],
    'DEC R15B': [0x41, 0xFE, 0xCF],
    'SHL RAX, 50': [0x48, 0xC1, 0xE0, 0x32],
    'SAR R8, CL': [0x49, 0xD3, 0xF8],
    'ROL RDX, 1': [0x48, 0xD1, 0xC2],
    'PUSH RAX': [0x50],
    'PUSH R12': [0x41, 0x54],
    'POP R15': [0x41, 0x5F],
    'PUSH 5': [0x6A, 0x05],
    'PUSH 1000h': [0x68, 0x00, 0x10, 0x00, 0x00],
    'PUSH QWORD PTR [RBX]': [0xFF, 0x33],
    'POP QWORD PTR [RBX]': [0x8F, 0x03],
    'XCHG RAX, RBX': [0x48, 0x93],
    'XCHG R8, RCX': [0x49, 0x87, 0xC8],
    'LEA RSI, [RBX+8]': [0x48, 0x8D, 0x73, 0x08],
    'LEA RAX, [RAX+RAX*2]': [0x48, 0x8D, 0x04, 0x40],
    'MOVSXD RAX, ECX': [0x48, 0x63, 0xC1],
    'MOVZX RAX, BYTE PTR [RSI]': [0x48, 0x0F, 0xB6, 0x06],
    'MOVSX R8, WORD PTR [RDI]': [0x4C, 0x0F, 0xBF, 0x07],
    'MOVZX EAX, BL': [0x0F, 0xB6, 0xC3],
    'XADD RAX, RBX': [0x48, 0x0F, 0xC1, 0xD8],
    'CBW': [0x66, 0x98],
    'CWDE': [0x98],
    'CDQE': [0x48, 0x98],
    'CQO': [0x48, 0x99],
    'CDQ': [0x99],
    'MOVSQ': [0x48, 0xA5],
    'REP MOVSQ': [0xF3, 0x48, 0xA5],
    'REP STOSB': [0xF3, 0xAA],
    'STOSD': [0xAB],
    'PUSHFQ': [0x9C],
    'POPF': [0x9D],
    'IN EAX, DX': [0xED],
    'IN AL, 60h': [0xE4, 0x60],
    'OUT DX, AX': [0x66, 0xEF],
    'INT 21h': [0xCD, 0x21],
    'RET': [0xC3],
    'RET 16': [0xC2, 0x10, 0x00],
    'JMP RAX': [0xFF, 0xE0],
    'CALL R11': [0x41, 0xFF, 0xD3],
    'SETNE AL': [0x0F, 0x95, 0xC0],
  };

  group('x86-64 encodings match NASM', () {
    nasm.forEach((line, expected) {
      test(line, () => expect(bytes(line), expected, reason: line));
    });
  });

  test('the decoder prints each encoding back', () {
    const decoder = Decoder(model: CpuModel.x64);
    nasm.forEach((line, expected) {
      final memory = Memory()..writeRange(physicalAddress(0x0700, 0x100), Uint8List.fromList([...expected, 0x90]));
      final d = decoder.decode(memory, 0x0700, 0x100);
      expect(d.mnemonic, isNot(Mnemonic.undefined), reason: line);
      expect(d.length, expected.length, reason: line);
    });
  });

  test('a variable is an absolute address and DQ holds 64 bits exactly', () {
    final a = asm64('ORG 100h\nMOV [v], RAX\nRET\nv DQ 0FEDCBA9876543210h');
    expect(a.image.sublist(0, 8), [0x48, 0x89, 0x04, 0x25, 0x09, 0x01, 0x00, 0x00]);
    expect(a.image.sublist(9), [0x10, 0x32, 0x54, 0x76, 0x98, 0xBA, 0xDC, 0xFE]);
  });

  test('near jumps and calls are rel32', () {
    final a = asm64('ORG 100h\nCALL f\nJMP NEAR PTR f\nf: RET');
    expect(a.image.toList(), [0xE8, 0x05, 0, 0, 0, 0xE9, 0x00, 0, 0, 0, 0xC3]);
  });

  test('forms that do not exist in 64-bit mode are errors', () {
    String code(String line) {
      final out = const Assembler(model: CpuModel.x64).assemble('ORG 100h\n$line');
      expect(out.ok, isFalse, reason: line);
      return out.errors.first.code;
    }

    expect(code('PUSHA'), 'asm.invalid_x64');
    expect(code('AAA'), 'asm.invalid_x64');
    expect(code('PUSH EAX'), 'asm.push_size');
    expect(code('PUSH DS'), 'asm.x64_segment');
    expect(code('MOV AH, SIL'), 'asm.x64_high_byte');
    expect(code('MOV AL, [BX+SI]'), 'asm.x64_address');
    expect(code('ADD RAX, 100000000h'), 'asm.value_too_large');
    expect(code('IN RAX, DX'), 'asm.operand_kind');
    expect(code('MOVZX RAX, ECX'), 'asm.operand_kind');
    final exe = const Assembler(model: CpuModel.x64).assemble('#make_EXE#\n.MODEL SMALL\n.CODE\nstart: MOV AX, 1\nEND start');
    expect(exe.errors.map((e) => e.code), contains('asm.x64_flat'));
  });

  (Machine, Assembly) run(String source) {
    final a = asm64('ORG 100h\n$source');
    final m = Machine(model: CpuModel.x64);
    expect(m.load(a.toProgramImage()).isOk, isTrue);
    for (var i = 0; i < 10000; i++) {
      final s = m.step();
      if (s is! StepExecuted) break;
    }
    return (m, a);
  }

  BigInt reg(Machine m, Reg16 r) => m.registers.get64(r.register);
  BigInt hex(String h) => BigInt.parse(h, radix: 16);

  test('64-bit arithmetic is exact (and flags are right)', () {
    final (m, _) = run('''
MOV RAX, 0FFFFFFFFFFFFFFFFh
ADD RAX, 1
SETC BL
MOV RCX, 7FFFFFFFFFFFFFFFh
INC RCX
SETO BH
MOV RDX, 1
SHL RDX, 50
MOV R8, 123456789h
MOV R9, R8
SUB R9, 1
HLT''');
    expect(reg(m, Reg16.ax), BigInt.zero);
    expect(m.registers.get8(Reg8.bl), 1); // carry out of bit 63
    expect(m.registers.get8(Reg8.bh), 1); // signed overflow
    expect(reg(m, Reg16.cx), hex('8000000000000000'));
    expect(reg(m, Reg16.dx), BigInt.one << 50);
    expect(reg(m, Reg16.r9), hex('123456788'));
  });

  test('32-bit writes clear the upper half; 8/16-bit writes keep it', () {
    final (m, _) = run('''
MOV RAX, -1
MOV EAX, 5
MOV RBX, -1
MOV BX, 5
MOV RCX, -1
MOV CL, 0
HLT''');
    expect(reg(m, Reg16.ax), BigInt.from(5));
    expect(reg(m, Reg16.bx), hex('FFFFFFFFFFFF0005'));
    expect(reg(m, Reg16.cx), hex('FFFFFFFFFFFFFF00'));
  });

  test('MUL / DIV use RDX:RAX (128 bits)', () {
    final (m, _) = run('''
MOV RAX, 0FFFFFFFFFFFFFFFFh
MOV RBX, 2
MUL RBX
MOV R10, RDX
MOV R11, RAX
MOV RAX, 100
CQO
MOV RCX, -7
IDIV RCX
HLT''');
    expect(reg(m, Reg16.r10), BigInt.one);
    expect(reg(m, Reg16.r11), hex('FFFFFFFFFFFFFFFE'));
    expect(reg(m, Reg16.ax), hex('FFFFFFFFFFFFFFF2')); // -14
    expect(reg(m, Reg16.dx), BigInt.two); // 100 = -7 × -14 + 2
  });

  test('PUSH / POP / CALL / RET move 8 bytes; memory and strings', () {
    final (m, _) = run('''
MOV RSP, 0F000h
MOV RAX, 1122334455667788h
PUSH RAX
POP R12
CALL f
MOV RSI, OFFSET src
MOV RDI, OFFSET dst
MOV RCX, 2
CLD
REP MOVSQ
MOV R13, [dst+8]
MOVSXD R14, DWORD PTR [minus3]
HLT
f: MOV R15, RSP
RET
src DQ 1, 0AAAAAAAAAAAAAAAAh
dst DQ 0, 0
minus3 DD -3''');
    expect(reg(m, Reg16.r12), hex('1122334455667788'));
    expect(reg(m, Reg16.r15), BigInt.from(0xF000 - 8));
    expect(reg(m, Reg16.sp), BigInt.from(0xF000));
    expect(reg(m, Reg16.r13), hex('AAAAAAAAAAAAAAAA'));
    expect(reg(m, Reg16.r14), hex('FFFFFFFFFFFFFFFD'));
    expect(reg(m, Reg16.cx), BigInt.zero);
  });

  test('LOOP counts RCX; a final RET ends the program through INT 20h', () {
    final (m, _) = run('''
XOR EAX, EAX
MOV ECX, 5
again: ADD RAX, RCX
LOOP again
RET''');
    expect(reg(m, Reg16.ax), BigInt.from(15));
    expect(m.status.state, MachineState.terminated);
  });

  test('DOS output works in 64-bit mode', () {
    final (m, _) = run(r'''
MOV AH, 9
LEA RDX, [msg]
INT 21h
RET
msg DB 'Hi 64$' ''');
    expect(TextScreen.read(m.memory).text, contains('Hi 64'));
  });

  test('the bundled x86-64 examples run to the end', () {
    for (final name in ['x64_registers.asm', 'x64_instructions.asm']) {
      var dir = Directory.current;
      File? file;
      for (var i = 0; i < 5 && file == null; i++) {
        final f = File('${dir.path}/apps/lens_desktop/assets/examples/$name');
        if (f.existsSync()) file = f;
        dir = dir.parent;
      }
      final (m, _) = run(file!.readAsStringSync().replaceFirst('ORG 100h', ''));
      expect(m.status.state, MachineState.terminated, reason: '$name: ${m.status.message}');
    }
    final (m, a) = run(
      File(
        '${Directory.current.path}/../../apps/lens_desktop/assets/examples/x64_registers.asm',
      ).readAsStringSync().replaceFirst('ORG 100h', ''),
    );
    final total = a.symbols.firstWhere((s) => s.name == 'total');
    expect(m.memory.read8(physicalAddress(0x0700, total.offset!)), 60);
  });
}
