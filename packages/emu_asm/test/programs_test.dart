import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_devices/emu_devices.dart';
import 'package:test/test.dart';

import 'support/asm_harness.dart';

void main() {
  group('macros', () {
    test('parameters, LOCAL labels and two expansions', () {
      final (m, _) = load('''
ORG 100h
ADDN MACRO reg, n
        LOCAL again
        MOV CX, n
again:  INC reg
        LOOP again
ENDM
        ADDN AX, 3
        ADDN BX, 2
        RET
''');
      runToEnd(m);
      expect(m.registers.get16(Reg16.ax), 3);
      expect(m.registers.get16(Reg16.bx), 2);
    });

    test('listing marks macro lines and the source map points at the call', () {
      final asm = assembleOk('ORG 100h\nTWO MACRO\nNOP\nNOP\nENDM\nTWO\nRET');
      expect(asm.listing.where((l) => l.macroName == 'TWO'), hasLength(2));
      expect(asm.sourceMap.lineAt(0), 6);
      expect(asm.sourceMap.lineAt(1), 6);
      expect(asm.sourceMap.lineAt(2), 7);
    });
  });

  group('emu8086.inc', () {
    test('PRINT, PRINTN, PUTC and GOTOXY', () {
      final (m, _) = load('''
INCLUDE 'emu8086.inc'
ORG 100h
        PRINTN 'Hello'
        PUTC 'X'
        GOTOXY 10, 3
        PRINT 'there'
        RET
''');
      runToEnd(m);
      final screen = TextScreen.read(m.memory);
      expect(screen.rowText(0).trimRight(), 'Hello');
      expect(screen.rowText(1).trimRight(), 'X');
      expect(screen.rowText(3).trimRight(), '${' ' * 10}there');
    });

    test('PRINT_NUM and PRINT_NUM_UNS', () {
      final (m, _) = load('''
INCLUDE emu8086.inc
ORG 100h
        MOV AX, -123
        CALL PRINT_NUM
        PUTC ' '
        MOV AX, 65535
        CALL PRINT_NUM_UNS
        PUTC ' '
        MOV AX, 0
        CALL PRINT_NUM
        RET
DEFINE_PRINT_NUM
DEFINE_PRINT_NUM_UNS
''');
      runToEnd(m);
      expect(screenText(m), '-123 65535 0');
    });

    test('SCAN_NUM reads a signed number with backspace', () {
      final (m, _) = load('''
INCLUDE 'emu8086.inc'
ORG 100h
        CALL SCAN_NUM
        RET
DEFINE_SCAN_NUM
''');
      m.keyboard.pushText('-45');
      m.keyboard.push(KeyStroke.backspace);
      m.keyboard.pushText('7\n');
      runToEnd(m);
      expect(m.registers.get16(Reg16.cx), (-47) & 0xFFFF);
      expect(screenText(m), '-47');
    });

    test('GET_STRING and PRINT_STRING', () {
      final (m, _) = load('''
INCLUDE 'emu8086.inc'
ORG 100h
        LEA DI, buffer
        MOV DX, 10
        CALL GET_STRING
        PUTC 13
        PUTC 10
        LEA SI, buffer
        CALL PRINT_STRING
        RET
buffer  DB 10 DUP(?)
DEFINE_GET_STRING
DEFINE_PRINT_STRING
''');
      m.keyboard.pushText('abc\n');
      runToEnd(m);
      expect(screenText(m), 'abc\nabc');
    });

    test('PTHIS prints the text after the CALL and returns past it', () {
      final (m, _) = load('''
INCLUDE 'emu8086.inc'
ORG 100h
        CALL PTHIS
        DB 'inline', 0
        MOV AX, 7
        RET
DEFINE_PTHIS
''');
      runToEnd(m);
      expect(screenText(m), 'inline');
      expect(m.registers.get16(Reg16.ax), 7);
    });

    test('CLEAR_SCREEN and CURSOROFF', () {
      final (m, _) = load('''
INCLUDE 'emu8086.inc'
ORG 100h
        PRINT 'junk'
        CURSOROFF
        CALL CLEAR_SCREEN
        PUTC 'Z'
        RET
DEFINE_CLEAR_SCREEN
''');
      runToEnd(m);
      expect(screenText(m), 'Z');
    });

    test('user include files', () {
      final asm = assembleOk('INCLUDE "my.inc"\nORG 100h\nMOV AX, K\nRET',
          includes: MapIncludes({'my.inc': 'K EQU 42'}));
      expect(asm.image.sublist(0, 3), [0xB8, 42, 0]);
    });
  });

  group('EXE', () {
    test('segments, @DATA relocation and INT 21h output', () {
      final (m, asm) = load('''
#make_EXE#
data SEGMENT
msg     DB 'EXE works\$'
data ENDS

stack SEGMENT STACK
        DW 64 DUP(0)
stack ENDS

code SEGMENT
start:  MOV AX, data
        MOV DS, AX
        LEA DX, msg
        MOV AH, 9
        INT 21h
        MOV AX, 4C00h
        INT 21h
code ENDS
END start
''');
      expect(asm.format, ProgramFormat.exe);
      expect(asm.image[0], 0x4D);
      runToEnd(m);
      expect(screenText(m), 'EXE works');
      expect(m.status.exitCode, 0);
      final loaded = m.program!;
      expect(m.registers.seg(SegReg.ss), isNot(loaded.pspSegment));
    });

    test('simplified directives .MODEL/.DATA/.CODE/.STACK', () {
      final (m, _) = load('''
.MODEL SMALL
.STACK 100h
.DATA
value   DW 7
.CODE
main:   MOV AX, @DATA
        MOV DS, AX
        MOV AX, value
        ADD AX, value
        MOV result, AX
        MOV AH, 4Ch
        INT 21h
.DATA
result  DW ?
END main
''');
      runToEnd(m);
      expect(m.registers.get16(Reg16.ax) & 0xFF00, 0x4C00);
      expect(m.status.state, MachineState.terminated);
    });
  });

  group('formats', () {
    test('BIN uses #LOAD_SEGMENT# and register settings', () {
      final asm = assembleOk('#make_BIN#\n#LOAD_SEGMENT=0500#\n#LOAD_OFFSET=0000#\n#AX=1234#\nHLT');
      final image = asm.toProgramImage() as BinImage;
      expect(image.loadSegment, 0x0500);
      expect(image.loadOffset, 0);
      expect(image.registers[CpuRegister.ax], 0x1234);
    });

    test('BOOT pads to 512 bytes at 7C00h', () {
      final asm = assembleOk('#make_BOOT#\nORG 7C00h\nJMP \$');
      expect(asm.image, hasLength(512));
      expect(asm.toProgramImage(), isA<BootImage>());
    });

    test('#start=device# is reported', () {
      final asm = assembleOk('#start=traffic_lights.exe#\nORG 100h\nRET');
      expect(asm.options.devices, ['traffic_lights.exe']);
    });
  });

  group('example programs', () {
    test('loop_sum leaves 15 in total', () {
      final (m, asm) = load(example('loop_sum.asm'));
      runToEnd(m);
      final total = asm.symbol('total')!.offset!;
      expect(m.memory.read16(0x0700, total), 15);
    });

    test('string_copy prints the copied text', () {
      final (m, _) = load(example('string_copy.asm'));
      runToEnd(m);
      expect(screenText(m), 'Hello, 8086!');
    });

    test('mul_div', () {
      final (m, _) = load(example('mul_div.asm'));
      for (var i = 0; i < 3; i++) {
        m.step();
      }
      expect(m.registers.get16(Reg16.ax), 300);
      for (var i = 0; i < 2; i++) {
        m.step();
      }
      expect(m.registers.get16(Reg16.dx), 4);
      expect(m.registers.get16(Reg16.ax), 0x93E0);
      for (var i = 0; i < 2; i++) {
        m.step();
      }
      expect(m.registers.get16(Reg16.ax), 42857);
      expect(m.registers.get16(Reg16.dx), 1);
      runToEnd(m);
    });

    test('flags_overflow', () {
      final (m, _) = load(example('flags_overflow.asm'));
      m
        ..step()
        ..step();
      expect(m.registers.flag(Flag.of), isTrue);
      expect(m.registers.flag(Flag.cf), isFalse);
      m
        ..step()
        ..step();
      expect(m.registers.flag(Flag.cf), isTrue);
      expect(m.registers.flag(Flag.zf), isTrue);
    });

    test('traffic_lights drives the device', () {
      final lights = TrafficLightsDevice();
      final (m, asm) = load(example('traffic_lights.asm'), devices: [lights]);
      expect(asm.options.devices, ['traffic_lights.exe']);
      m
        ..step()
        ..step()
        ..step();
      expect(lights.isOn(Approach.north, Lamp.green), isTrue);
      expect(lights.isOn(Approach.east, Lamp.red), isTrue);
      runToEnd(m);
      for (final a in Approach.values) {
        expect(lights.isOn(a, Lamp.red), isTrue);
      }
    });
  });

  group('outputs', () {
    test('symbols table', () {
      final asm = assembleOk('ORG 100h\nstart: MOV AX, N\nRET\nN EQU 3\nv DW 1, 2');
      final v = asm.symbol('v')!;
      expect(v.type, 'WORD');
      expect(v.count, 2);
      expect(v.isVariable, isTrue);
      expect(asm.symbol('start')!.offset, 0x100);
      expect(asm.symbol('N')!.value, 3);
    });

    test('listing has addresses and bytes', () {
      final asm = assembleOk('ORG 100h\nMOV AX, 1\nRET');
      final mov = asm.listing.firstWhere((l) => l.line == 2);
      expect(mov.offset, 0x100);
      expect(mov.bytes, [0xB8, 1, 0]);
    });

    test('regions separate code and data', () {
      final asm = assembleOk('ORG 100h\nRET\nx DB 1, 2');
      expect(asm.regions.first.kind, RegionKind.code);
      expect(asm.regions.last.kind, RegionKind.data);
      expect(asm.regions.last.symbol, 'x');
    });

    test('the assembler never throws, even on garbage', () {
      final out = const Assembler().assemble('\u0000\u0001 ]]] ::: [[[ ,,,');
      expect(out.ok, isFalse);
    });
  });
}
