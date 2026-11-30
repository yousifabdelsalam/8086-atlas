import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import 'support/asm_harness.dart';

void main() {
  const cases = <String, List<int>>{
    'MOV AX, 1234h': [0xB8, 0x34, 0x12],
    'MOV CX, [BX+SI]': [0x8B, 0x08],
    'MOV CX, [BX][SI]': [0x8B, 0x08],
    'ADD AX, CX': [0x03, 0xC1],
    'MOV AX, CX': [0x8B, 0xC1],
    "MOV AL, 'A'": [0xB0, 0x41],
    'MOV BYTE PTR [BX], 5': [0xC6, 0x07, 0x05],
    'MOV b.[BX], 5': [0xC6, 0x07, 0x05],
    'MOV WORD PTR [BX+2], 1234h': [0xC7, 0x47, 0x02, 0x34, 0x12],
    'MOV [BP], AX': [0x89, 0x46, 0x00],
    'MOV AX, [BP+SI-2]': [0x8B, 0x42, 0xFE],
    'MOV AX, [SI+1000h]': [0x8B, 0x84, 0x00, 0x10],
    'ADD BX, 4': [0x83, 0xC3, 0x04],
    'ADD BX, -1': [0x83, 0xC3, 0xFF],
    'ADD BX, 1000h': [0x81, 0xC3, 0x00, 0x10],
    'ADD AL, 5': [0x04, 0x05],
    'ADD AX, 5': [0x05, 0x05, 0x00],
    'SUB CL, 3': [0x80, 0xE9, 0x03],
    'CMP WORD PTR [DI], 7': [0x83, 0x3D, 0x07],
    'MOV ES:[DI], AL': [0x26, 0x88, 0x05],
    'MOV AL, CS:[SI]': [0x2E, 0x8A, 0x04],
    'MOV AL, [ES:SI]': [0x26, 0x8A, 0x04],
    'MOV AL, [1234h]': [0xA0, 0x34, 0x12],
    'MOV [1234h], AX': [0xA3, 0x34, 0x12],
    'MOV DS, AX': [0x8E, 0xD8],
    'MOV AX, DS': [0x8C, 0xD8],
    'MOV [BX], ES': [0x8C, 0x07],
    'PUSH AX': [0x50],
    'PUSH DS': [0x1E],
    'POP ES': [0x07],
    'PUSH WORD PTR [BX]': [0xFF, 0x37],
    'POP [SI]': [0x8F, 0x04],
    'XCHG AX, BX': [0x93],
    'XCHG BL, CL': [0x86, 0xCB],
    'LEA SI, [BX+DI+5]': [0x8D, 0x71, 0x05],
    'LDS SI, [BX]': [0xC5, 0x37],
    'INC AX': [0x40],
    'DEC DI': [0x4F],
    'INC CL': [0xFE, 0xC1],
    'INC BYTE PTR [BX]': [0xFE, 0x07],
    'DEC WORD PTR [BX]': [0xFF, 0x0F],
    'NEG AL': [0xF6, 0xD8],
    'NOT WORD PTR [SI]': [0xF7, 0x14],
    'MUL BL': [0xF6, 0xE3],
    'IMUL CX': [0xF7, 0xE9],
    'DIV BYTE PTR [SI]': [0xF6, 0x34],
    'IDIV BX': [0xF7, 0xFB],
    'SHL AX, 1': [0xD1, 0xE0],
    'SAL AX, 1': [0xD1, 0xE0],
    'SHR AL, CL': [0xD2, 0xE8],
    'SAR DX, 1': [0xD1, 0xFA],
    'ROL BL, 1': [0xD0, 0xC3],
    'RCR WORD PTR [BX], CL': [0xD3, 0x1F],
    'TEST AL, 80h': [0xA8, 0x80],
    'TEST BX, CX': [0x85, 0xCB],
    'TEST BYTE PTR [SI], 1': [0xF6, 0x04, 0x01],
    'AND AL, 0Fh': [0x24, 0x0F],
    'OR AX, BX': [0x0B, 0xC3],
    'XOR AX, AX': [0x33, 0xC0],
    'IN AL, 60h': [0xE4, 0x60],
    'IN AX, DX': [0xED],
    'OUT 4, AX': [0xE7, 0x04],
    'OUT DX, AL': [0xEE],
    'INT 21h': [0xCD, 0x21],
    'INT 3': [0xCC],
    'INTO': [0xCE],
    'IRET': [0xCF],
    'REP MOVSB': [0xF3, 0xA4],
    'REPE CMPSW': [0xF3, 0xA7],
    'REPNE SCASB': [0xF2, 0xAE],
    'LODSW': [0xAD],
    'STOSB': [0xAA],
    'MOVS BYTE PTR [DI], ES:[SI]': [0x26, 0xA4],
    'XLAT': [0xD7],
    'CBW': [0x98],
    'CWD': [0x99],
    'AAM': [0xD4, 0x0A],
    'AAD': [0xD5, 0x0A],
    'DAA': [0x27],
    'CLC': [0xF8],
    'STD': [0xFD],
    'HLT': [0xF4],
    'NOP': [0x90],
    'LAHF': [0x9F],
    'PUSHF': [0x9C],
    'RET': [0xC3],
    'RET 4': [0xC2, 0x04, 0x00],
    'RETF': [0xCB],
    'JMP \$': [0xEB, 0xFE],
    'JMP BX': [0xFF, 0xE3],
    'CALL [BX]': [0xFF, 0x17],
    'CALL DWORD PTR [BX]': [0xFF, 0x1F],
    'JMP 0F000h:0FFF0h': [0xEA, 0xF0, 0xFF, 0x00, 0xF0],
    'CALL 1234h:5678h': [0x9A, 0x78, 0x56, 0x34, 0x12],
    'LOCK NOP': [0xF0, 0x90],
    // 80186 additions that emu8086 accepts in its 8086 mode.
    'PUSHA': [0x60],
    'POPA': [0x61],
    'PUSH 5': [0x6A, 0x05],
    'PUSH -1': [0x6A, 0xFF],
    'PUSH 1234h': [0x68, 0x34, 0x12],
    'SHL AX, 3': [0xC1, 0xE0, 0x03],
    'SAL BL, 2': [0xC0, 0xE3, 0x02],
    'ROR WORD PTR [BP], 2': [0xC1, 0x4E, 0x00, 0x02],
    'RCL BL, 6': [0xC0, 0xD3, 0x06],
  };

  const cases386 = {
    'PUSHAD': [0x66, 0x60],
    'POPAD': [0x66, 0x61],
    'PUSHFD': [0x66, 0x9C],
    'POPFD': [0x66, 0x9D],
    'CWDE': [0x66, 0x98],
    'CDQ': [0x66, 0x99],
    'MOVSD': [0x66, 0xA5],
    'REP MOVSD': [0xF3, 0x66, 0xA5],
    'STOSD': [0x66, 0xAB],
    'LODSD': [0x66, 0xAD],
    'CMPSD': [0x66, 0xA7],
    'SCASD': [0x66, 0xAF],
    'XADD AX, BX': [0x0F, 0xC1, 0xD8],
    'XADD BL, CL': [0x0F, 0xC0, 0xCB],
    'XADD EAX, ECX': [0x66, 0x0F, 0xC1, 0xC8],
    'PUSHD 4': [0x66, 0x6A, 0x04],
    'PUSH DWORD 12345678h': [0x66, 0x68, 0x78, 0x56, 0x34, 0x12],
  };

  group('encodings', () {
    cases.forEach((line, expected) {
      test(line, () => expect(bytesOf(line), expected));
    });
  });

  group('80386 / 80486 encodings', () {
    cases386.forEach((line, expected) {
      test(line, () {
        final out = const Assembler(model: CpuModel.i80386).assemble(line);
        expect(out.errors, isEmpty, reason: out.diagnostics.join('\n'));
        expect(out.assembly!.image, expected);
      });
    });
    test('the 32-bit forms need the 80386 setting', () {
      for (final line in ['PUSHAD', 'MOVSD', 'XADD AX, BX', 'CWDE']) {
        expect(const Assembler().assemble(line).errors.single.code, 'asm.requires_386', reason: line);
      }
    });
  });

  group('COM far references', () {
    test('a far jump to an own label gets the COM load segment 0700h', () {
      final image = assembleOk('ORG 100h\nJMP FAR PTR there\nthere: HLT').image;
      expect(image.sublist(0, 5), [0xEA, 0x05, 0x01, 0x00, 0x07]);
    });
  });

  group('jumps', () {
    test('backward JMP in range is short', () {
      expect(bytesOf('back: NOP\nJMP back'), [0x90, 0xEB, 0xFD]);
    });

    test('forward JMP is near (MASM rule)', () {
      expect(bytesOf('JMP fwd\nfwd: NOP'), [0xE9, 0x00, 0x00, 0x90]);
    });

    test('JMP SHORT forward', () {
      expect(bytesOf('JMP SHORT fwd\nNOP\nfwd: NOP'), [0xEB, 0x01, 0x90, 0x90]);
    });

    test('Jcc and LOOP are rel8', () {
      expect(bytesOf('top: DEC CX\nJNZ top\nLOOP top'), [0x49, 0x75, 0xFD, 0xE2, 0xFB]);
    });

    test('CALL forward is E8 rel16', () {
      expect(bytesOf('CALL sub1\nRET\nsub1: RET'), [0xE8, 0x01, 0x00, 0xC3, 0xC3]);
    });

    test('out-of-range Jcc becomes J!cc +3 / JMP NEAR', () {
      final source = 'ORG 100h\nJZ far_away\n${'NOP\n' * 200}far_away: RET';
      final image = assembleOk(source).image;
      expect(image.sublist(0, 5), [0x75, 0x03, 0xE9, 200, 0x00]);
    });

    test('RET inside a FAR PROC is RETF', () {
      expect(bytesOf('f PROC FAR\nRET\nf ENDP'), [0xCB]);
    });
  });

  group('data', () {
    test('DB strings, numbers, ? and DUP', () {
      expect(bytesOf("x DB 'Hi', 0Dh, 0Ah, '\$', ?, 2 DUP(7, 8)"),
          [0x48, 0x69, 0x0D, 0x0A, 0x24, 0x00, 7, 8, 7, 8]);
    });

    test('DW little-endian, labels and characters', () {
      expect(bytesOf("start: DW 1234h, start, 'AB'"), [0x34, 0x12, 0x00, 0x01, 0x42, 0x41]);
    });

    test('DD numbers', () {
      expect(bytesOf('DD 12345678h'), [0x78, 0x56, 0x34, 0x12]);
    });

    test('nested DUP', () {
      expect(bytesOf('DB 2 DUP(1, 2 DUP(9))'), [1, 9, 9, 1, 9, 9]);
    });

    test('variables size memory operands', () {
      final source = 'MOV AL, b1\nMOV w1, 5\nINC w1\nRET\nb1 DB 1\nw1 DW 2';
      final image = assembleOk('ORG 100h\n$source').image;
      // MOV AL,[b1] uses A0; MOV w1,5 is C7 06 ...; INC w1 is FF 06 ...
      expect(image[0], 0xA0);
      expect(image.sublist(3, 5), [0xC7, 0x06]);
      expect(image.sublist(9, 11), [0xFF, 0x06]);
    });

    test('EQU, =, \$, OFFSET, LENGTH, SIZE, expressions', () {
      final a = assembleOk('''
ORG 100h
N EQU 5
M = N * 2 + 1
        MOV CX, M
        MOV SI, OFFSET table + 2
        MOV AX, LENGTH table
        MOV BX, SIZE table
        MOV DX, table_end - table
        RET
table   DW 3 DUP(0)
table_end:
''');
      final img = a.image;
      expect(img.sublist(0, 3), [0xB9, 11, 0]);
      final table = a.symbol('table')!.offset!;
      expect(img.sublist(3, 6), [0xBE, (table + 2) & 0xFF, (table + 2) >> 8]);
      expect(img.sublist(6, 9), [0xB8, 3, 0]);
      expect(img.sublist(9, 12), [0xBB, 6, 0]);
      expect(img.sublist(12, 15), [0xBA, 6, 0]);
    });

    test('number formats', () {
      expect(bytesOf('DB 0Ah, 1010b, 12o, 10, 10d, 0x0A'), [10, 10, 10, 10, 10, 10]);
    });

    test('textbook shorthand allows alphabetic hex and compact size modifiers', () {
      expect(bytesOf('MOV AL, D6H\nDIV BYTEPTR[BP]\nMOV CL, A3H\nA3H EQU 5'),
          [0xB0, 0xD6, 0xF6, 0x76, 0, 0xB1, 5]);
    });
  });
}
