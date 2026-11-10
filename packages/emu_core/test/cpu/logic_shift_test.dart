import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import '../support/harness.dart';

void main() {
  group('logic', () {
    test('AND/OR/XOR clear CF and OF', () {
      // STC / MOV AL,0F0h / AND AL,0Fh
      final m = com([0xF9, 0xB0, 0xF0, 0x24, 0x0F]);
      final t = steps(m, 3);
      expect(reg8(m, Reg8.al), 0);
      expect(m, hasFlags({Flag.cf: false, Flag.of: false, Flag.zf: true}));
      expect(t.flags.undefined & Flag.af, Flag.af);
    });

    test('XOR AX,AX zeroes the register', () {
      final m = com([0xB8, 0x34, 0x12, 0x31, 0xC0]);
      steps(m, 2);
      expect(reg(m, Reg16.ax), 0);
      expect(flag(m, Flag.zf), isTrue);
    });

    test('TEST does not write', () {
      final m = com([0xB0, 0x81, 0xA8, 0x80]);
      final t = steps(m, 2);
      expect(reg8(m, Reg8.al), 0x81);
      expect(flag(m, Flag.sf), isTrue); // 81h & 80h = 80h
      expect(t.regWrites, isEmpty);
    });

    test('NOT flips bits and leaves flags alone', () {
      final m = com([0xB0, 0x0F, 0xF6, 0xD0]);
      final t = steps(m, 2);
      expect(reg8(m, Reg8.al), 0xF0);
      expect(t.flags.changed, 0);
    });
  });

  group('shifts and rotates', () {
    test('SHL by 1 sets CF and OF', () {
      final m = com([0xB0, 0xC0, 0xD0, 0xE0]); // SHL AL,1
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0x80);
      expect(m, hasFlags({Flag.cf: true, Flag.of: false, Flag.sf: true}));
    });

    test('SHL by 1 overflow when sign changes', () {
      final m = com([0xB0, 0x40, 0xD0, 0xE0]);
      steps(m, 2);
      expect(flag(m, Flag.of), isTrue);
    });

    test('shift by 0 (CL = 0) changes nothing', () {
      // STC / MOV AL,1 / MOV CL,0 / SHL AL,CL
      final m = com([0xF9, 0xB0, 0x01, 0xB1, 0x00, 0xD2, 0xE0]);
      final t = steps(m, 4);
      expect(reg8(m, Reg8.al), 1);
      expect(flag(m, Flag.cf), isTrue);
      expect(t.flags.changed, 0);
      expect(t.regWrites, isEmpty);
      expect(t.readsWithRole(RegRole.count).single.register, CpuRegister.cx);
    });

    test('CL above 16 is not masked on the 8086', () {
      // MOV AX,FFFF / MOV CL,17 / SHL AX,CL -> 0, last bit out was 0
      final m = com([0xB8, 0xFF, 0xFF, 0xB1, 17, 0xD3, 0xE0]);
      steps(m, 3);
      expect(reg(m, Reg16.ax), 0);
      expect(flag(m, Flag.cf), isFalse);
      expect(flag(m, Flag.zf), isTrue);
    });

    test('SHR by 1 sets OF to the old sign bit', () {
      final m = com([0xB0, 0x81, 0xD0, 0xE8]);
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0x40);
      expect(m, hasFlags({Flag.cf: true, Flag.of: true}));
    });

    test('SAR keeps the sign', () {
      final m = com([0xB0, 0x82, 0xD0, 0xF8]);
      steps(m, 2);
      expect(reg8(m, Reg8.al), 0xC1);
      expect(flag(m, Flag.cf), isFalse);
    });

    test('ROL by CL rotates through the top', () {
      // MOV AL,81h / MOV CL,1 / ROL AL,CL
      final m = com([0xB0, 0x81, 0xB1, 0x01, 0xD2, 0xC0]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 0x03);
      expect(flag(m, Flag.cf), isTrue);
    });

    test('RCR rotates through carry', () {
      // STC / MOV AL,0 / RCR AL,1
      final m = com([0xF9, 0xB0, 0x00, 0xD0, 0xD8]);
      steps(m, 3);
      expect(reg8(m, Reg8.al), 0x80);
      expect(flag(m, Flag.cf), isFalse);
    });

    test('rotates leave ZF alone', () {
      // MOV AL,0 / CMP AL,0 (ZF=1) / MOV AL,1 / ROL AL,1
      final m = com([0xB0, 0x00, 0x3C, 0x00, 0xB0, 0x01, 0xD0, 0xC0]);
      steps(m, 4);
      expect(flag(m, Flag.zf), isTrue);
    });
  });
}
