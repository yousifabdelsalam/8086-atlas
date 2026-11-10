import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import '../support/harness.dart';

void main() {
  group('ADD / ADC', () {
    test('7Fh + 1 overflows a signed byte', () {
      final m = com([0xB0, 0x7F, 0x04, 0x01]); // MOV AL,7Fh / ADD AL,1
      final t = steps(m, 2);
      expect(reg8(m, Reg8.al), 0x80);
      expect(
        m,
        hasFlags({
          Flag.of: true,
          Flag.sf: true,
          Flag.zf: false,
          Flag.cf: false,
          Flag.af: true,
          Flag.pf: false,
        }),
      );
      expect(t.alu!.a, 0x7F);
      expect(t.alu!.result, 0x80);
      expect(t.flags.changed & Flag.of, Flag.of);
    });

    test('FFh + 1 carries and gives zero', () {
      final m = com([0xB0, 0xFF, 0x04, 0x01]);
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0);
      expect(m, hasFlags({Flag.cf: true, Flag.zf: true, Flag.of: false, Flag.pf: true}));
    });

    test('ADC adds the carry', () {
      // STC / MOV AX,1 / ADC AX,1
      final m = com([0xF9, 0xB8, 0x01, 0x00, 0x15, 0x01, 0x00]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 3);
      expect(flag(m, Flag.cf), isFalse);
    });

    test('word 7FFFh + 1 sets OF and SF', () {
      final m = com([0xB8, 0xFF, 0x7F, 0x05, 0x01, 0x00]);
      steps(m, 2);
      expect(reg(m, Reg16.ax), 0x8000);
      expect(m, hasFlags({Flag.of: true, Flag.sf: true, Flag.cf: false}));
    });
  });

  group('SUB / SBB / CMP / NEG', () {
    test('0 - 1 borrows', () {
      final m = com([0xB0, 0x00, 0x2C, 0x01]); // SUB AL,1
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0xFF);
      expect(m, hasFlags({Flag.cf: true, Flag.sf: true, Flag.af: true, Flag.of: false}));
    });

    test('80h - 1 overflows', () {
      final m = com([0xB0, 0x80, 0x2C, 0x01]);
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0x7F);
      expect(flag(m, Flag.of), isTrue);
    });

    test('CMP sets flags without writing', () {
      final m = com([0xB0, 0x05, 0x3C, 0x05]); // CMP AL,5
      final t = steps(m, 2);
      expect(reg8(m, Reg8.al), 5);
      expect(flag(m, Flag.zf), isTrue);
      expect(t.regWrites, isEmpty);
    });

    test('SBB subtracts the borrow', () {
      final m = com([0xF9, 0xB0, 0x05, 0x1C, 0x02]); // STC/MOV AL,5/SBB AL,2
      steps(m, 3);
      expect(reg8(m, Reg8.al), 2);
    });

    test('NEG sets CF unless the operand is zero', () {
      final m = com([0xB0, 0x05, 0xF6, 0xD8, 0xB0, 0x00, 0xF6, 0xD8]);
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0xFB);
      expect(flag(m, Flag.cf), isTrue);
      steps(m, 2);
      expect(flag(m, Flag.cf), isFalse);
    });
  });

  group('INC / DEC', () {
    test('INC keeps CF', () {
      final m = com([0xF9, 0xB8, 0xFF, 0xFF, 0x40]); // STC/MOV AX,FFFF/INC AX
      steps(m, 3);
      expect(reg(m, Reg16.ax), 0);
      expect(m, hasFlags({Flag.cf: true, Flag.zf: true}));
    });

    test('DEC 8000h overflows', () {
      final m = com([0xB8, 0x00, 0x80, 0x48]);
      steps(m, 2);
      expect(reg(m, Reg16.ax), 0x7FFF);
      expect(flag(m, Flag.of), isTrue);
    });
  });

  group('MUL / IMUL / DIV / IDIV', () {
    test('MUL BL puts the product in AX', () {
      // MOV AL,20 / MOV BL,30 / MUL BL
      final m = com([0xB0, 20, 0xB3, 30, 0xF6, 0xE3]);
      final t = steps(m, 3);
      expect(reg(m, Reg16.ax), 600);
      expect(m, hasFlags({Flag.cf: true, Flag.of: true}));
      expect(t.alu!.upper, 600 >> 8);
    });

    test('MUL BX uses DX:AX', () {
      final m = com([0xB8, 0x00, 0x10, 0xBB, 0x00, 0x10, 0xF7, 0xE3]);
      steps(m, 3);
      expect(reg(m, Reg16.dx), 0x0100);
      expect(reg(m, Reg16.ax), 0x0000);
    });

    test('IMUL BL is signed', () {
      // MOV AL,-2 / MOV BL,3 / IMUL BL
      final m = com([0xB0, 0xFE, 0xB3, 0x03, 0xF6, 0xEB]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 0xFFFA);
      expect(m, hasFlags({Flag.cf: false, Flag.of: false}));
    });

    test('DIV BL gives quotient in AL and remainder in AH', () {
      final m = com([0xB8, 0x07, 0x00, 0xB3, 0x02, 0xF6, 0xF3]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 3);
      expect(reg8(m, Reg8.ah), 1);
    });

    test('DIV by zero raises INT 0 and faults the program', () {
      final m = com([0xB8, 0x07, 0x00, 0xB3, 0x00, 0xF6, 0xF3]);
      final t = steps(m, 3);
      expect(t.flow?.vector, 0);
      expect(t.notices.map((n) => n.code), contains('cpu.divide_error'));
      expect(m.status.state, MachineState.faulted);
      expect(m.step(), isA<StepStopped>());
    });

    test('quotient too large raises INT 0', () {
      final m = com([0xB8, 0x00, 0x10, 0xB3, 0x02, 0xF6, 0xF3]);
      steps(m, 3);
      expect(m.status.state, MachineState.faulted);
    });

    test('IDIV of -128 faults on the 8086', () {
      // MOV AX,-256 / MOV BL,2 / IDIV BL  -> -128
      final m = com([0xB8, 0x00, 0xFF, 0xB3, 0x02, 0xF6, 0xFB]);
      steps(m, 3);
      expect(m.status.state, MachineState.faulted);
    });

    test('IDIV truncates toward zero, remainder takes the dividend sign', () {
      // MOV AX,-7 / MOV BL,2 / IDIV BL -> AL=-3, AH=-1
      final m = com([0xB8, 0xF9, 0xFF, 0xB3, 0x02, 0xF6, 0xFB]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 0xFD);
      expect(reg8(m, Reg8.ah), 0xFF);
    });
  });

  group('BCD', () {
    test('DAA after 15h + 27h gives 42h', () {
      final m = com([0xB0, 0x15, 0x04, 0x27, 0x27]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 0x42);
      expect(flag(m, Flag.cf), isFalse);
    });

    test('DAA after 99h + 1 gives 00h with carry', () {
      final m = com([0xB0, 0x99, 0x04, 0x01, 0x27]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 0x00);
      expect(flag(m, Flag.cf), isTrue);
    });

    test('AAA unpacks 9 + 3', () {
      // MOV AX,0009 / ADD AL,3 / AAA -> AX = 0102h
      final m = com([0xB8, 0x09, 0x00, 0x04, 0x03, 0x37]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 0x0102);
      expect(flag(m, Flag.cf), isTrue);
    });

    test('AAM splits AL into decimal digits', () {
      final m = com([0xB0, 63, 0xD4, 0x0A]);
      steps(m, 2);
      expect(reg(m, Reg16.ax), 0x0603);
    });

    test('AAD joins decimal digits', () {
      final m = com([0xB8, 0x03, 0x06, 0xD5, 0x0A]);
      steps(m, 2);
      expect(reg(m, Reg16.ax), 63);
    });
  });
}
