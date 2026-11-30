import 'dart:typed_data';

import 'package:emu_core/emu_core.dart';
import 'package:test/test.dart';

import '../support/harness.dart';

/// The addressing-modes example, hand-assembled (arr lands at 011Ah).
const golden = [
  0xB8, 0x34, 0x12, // 0100 MOV AX,1234h
  0xBB, 0x1A, 0x01, // 0103 MOV BX,OFFSET arr
  0xBE, 0x02, 0x00, // 0106 MOV SI,2
  0x8B, 0x08, //       0109 MOV CX,[BX+SI]
  0x03, 0xC1, //       010B ADD AX,CX
  0x50, //             010D PUSH AX
  0xE8, 0x02, 0x00, // 010E CALL show
  0x58, //             0111 POP AX
  0xC3, //             0112 RET
  0xB4, 0x0E, //       0113 show: MOV AH,0Eh
  0xB0, 0x41, //       0115 MOV AL,'A'
  0xCD, 0x10, //       0117 INT 10h
  0xC3, //             0119 RET
  0x11, 0x00, 0xFF, 0x00, 0x0B, 0x0A, // 011A arr DW ...
];

void main() {
  group('COM loading', () {
    test('sets up the PSP, segments and stack', () {
      final m = com([0x90]);
      final r = m.registers;
      for (final s in SegReg.values) {
        expect(r.seg(s), 0x0700);
      }
      expect(r.ip, 0x100);
      expect(r.get16(Reg16.sp), 0xFFFE);
      expect(m.memory.read16(0x0700, 0xFFFE), 0);
      expect(m.memory.read16(0x0700, 0), 0x20CD);
      expect(r.flag(Flag.ifl), isTrue);
    });

    test('a final RET returns to PSP:0000 where INT 20h ends the program', () {
      final m = com([0xC3]);
      step(m);
      expect(m.registers.ip, 0);
      final t = step(m);
      expect(t.service!.name, 'int20.terminate');
      expect(m.status.state, MachineState.terminated);
      expect(m.status.exitCode, 0);
    });

    test('too large COM is rejected with a typed failure', () {
      final m = Machine();
      final r = m.load(ComImage(Uint8List(0x10000)));
      expect(r.failureOrNull, isA<LoadFailure>());
      expect(r.failureOrNull!.code, 'loader.com_too_large');
    });
  });

  group('EXE loading', () {
    test('parses MZ and applies relocations', () {
      // Header 32 bytes (2 paragraphs), 1 relocation at module offset 0001.
      // Module: MOV AX, seg (B8 00 00) / HLT, with SS:SP = 0001:0100.
      final module = [0xB8, 0x00, 0x00, 0xF4];
      final total = 32 + module.length;
      final header = Uint8List(32);
      void w(int at, int v) {
        header[at] = v & 0xFF;
        header[at + 1] = v >> 8;
      }

      header[0] = 0x4D;
      header[1] = 0x5A;
      w(0x02, total % 512);
      w(0x04, (total + 511) ~/ 512);
      w(0x06, 1); // relocations
      w(0x08, 2); // header paragraphs
      w(0x0E, 0x0001); // SS
      w(0x10, 0x0100); // SP
      w(0x14, 0x0000); // IP
      w(0x16, 0x0000); // CS
      w(0x18, 0x1C); // relocation table
      w(0x1C, 0x0001); // reloc offset
      w(0x1E, 0x0000); // reloc segment
      final file = Uint8List.fromList([...header, ...module]);
      final m = Machine();
      final r = m.load(ExeImage(file));
      expect(r.isOk, isTrue, reason: '$r');
      final start = 0x0700 + 0x10;
      expect(m.registers.seg(SegReg.cs), start);
      expect(m.registers.seg(SegReg.ss), start + 1);
      expect(m.registers.seg(SegReg.ds), 0x0700);
      step(m);
      expect(reg(m, Reg16.ax), start);
    });

    test('rejects files without MZ', () {
      final r = Machine().load(ExeImage(Uint8List(64)));
      expect(r.failureOrNull!.code, 'loader.exe_bad_signature');
    });
  });

  group('golden program (hand-assembled)', () {
    test('runs end to end with the expected trace facts', () {
      final m = com(golden);
      steps(m, 3);
      final mov = step(m);
      expect(reg(m, Reg16.cx), 0x00FF);
      final read = mov.memAccesses.single;
      expect(read.size, 2);
      expect(read.bytes, [0xFF, 0x00]);
      expect(read.offset, 0x11A + 2);
      expect(mov.effectiveAddress, 0x11C);

      step(m); // ADD AX,CX
      expect(reg(m, Reg16.ax), 0x1333);
      expect(
        m,
        hasFlags({
          Flag.cf: false,
          Flag.zf: false,
          Flag.sf: false,
          Flag.of: false,
          Flag.af: true,
          Flag.pf: true,
        }),
        reason: flagsText(m),
      );

      step(m); // PUSH AX
      expect(reg(m, Reg16.sp), 0xFFFC);
      expect(m.memory.read16(0x0700, 0xFFFC), 0x1333);

      step(m); // CALL show
      expect(m.memory.read16(0x0700, 0xFFFA), 0x0111);

      steps(m, 2); // MOV AH / MOV AL
      final int10 = step(m);
      expect(int10.service!.name, 'int10.teletype');
      expect(int10.screen!.cells.single.newChar, 0x41);
      expect(TextScreen.read(m.memory).rowText(0).trimRight(), 'A');

      steps(m, 2); // RET, POP AX
      expect(reg(m, Reg16.ax), 0x1333);
      step(m); // RET -> PSP:0000
      step(m); // INT 20h
      expect(m.status.state, MachineState.terminated);
    });
  });

  group('undo and seek', () {
    test('stepping back restores state byte for byte', () {
      final m = com(golden);
      final hashes = <String>[m.stateHash()];
      while (m.step() is StepExecuted) {
        hashes.add(m.stateHash());
      }
      expect(m.status.state, MachineState.terminated);
      for (var i = 0; i < 3; i++) {
        expect(m.stepBack(), isTrue);
        expect(m.stateHash(), hashes[hashes.length - 2 - i]);
      }
      expect(m.status.state, MachineState.ready);
    });

    test('step back to the start then forward gives the same hashes', () {
      final m = com(golden);
      final forward = <String>[];
      for (var i = 0; i < 10; i++) {
        step(m);
        forward.add(m.stateHash());
      }
      while (m.stepBack()) {}
      expect(m.stepIndex, 0);
      for (var i = 0; i < 10; i++) {
        step(m);
        expect(m.stateHash(), forward[i]);
      }
    });

    test('seek uses snapshots and lands on identical state', () {
      // Long loop: MOV CX,100 / INC AX / LOOP
      final program = [0xB9, 0x64, 0x00, 0x40, 0xE2, 0xFD, 0xF4];
      final m = com(program, config: const MachineConfig(snapshotInterval: 16));
      final hashes = <int, String>{0: m.stateHash()};
      for (var i = 1; i <= 150; i++) {
        step(m);
        hashes[i] = m.stateHash();
      }
      expect(m.seek(37), 37);
      expect(m.stateHash(), hashes[37]);
      expect(m.seek(120), 120);
      expect(m.stateHash(), hashes[120]);
      expect(m.seek(3), 3);
      expect(m.stateHash(), hashes[3]);
      expect(m.seek(0), 0);
      expect(m.stateHash(), hashes[0]);
    });

    test('state hash is stable across machines', () {
      final a = com(golden);
      final b = com(golden);
      steps(a, 6);
      steps(b, 6);
      expect(a.stateHash(), b.stateHash());
    });
  });

  group('BIOS / DOS services', () {
    test('INT 21h/09h prints a dollar-terminated string', () {
      // MOV DX,0108 / MOV AH,9 / INT 21h / HLT / "Hi$"
      final m = com([0xBA, 0x09, 0x01, 0xB4, 0x09, 0xCD, 0x21, 0xF4, 0x90, 0x48, 0x69, 0x24]);
      final t = steps(m, 3);
      expect(t.service!.details['text'], 'Hi');
      expect(TextScreen.read(m.memory).rowText(0).trimRight(), 'Hi');
      expect(t.screen!.cursorAfter, (0, 2));
    });

    test('INT 21h/01h waits for a key without changing anything', () {
      final m = com([0xB4, 0x01, 0xCD, 0x21, 0xF4]);
      step(m);
      final hash = m.stateHash();
      final outcome = m.step();
      expect(outcome, isA<StepWaiting>());
      expect(m.status.state, MachineState.waitingForKey);
      expect(m.stepIndex, 1);
      expect(m.stateHash(), isNot(hash)); // only the status differs
      m.pushKey(KeyStroke.char('x'));
      final t = step(m);
      expect(reg8(m, Reg8.al), 0x78);
      expect(t.service!.details['char'], 0x78);
      m.stepBack();
      expect(m.keyboard.pending, 1);
      step(m);
      expect(reg8(m, Reg8.al), 0x78);
    });

    test('INT 21h/0Ah reads a line into the buffer', () {
      // MOV DX,0200 / MOV AH,0Ah / INT 21h
      final m = com([0xBA, 0x00, 0x02, 0xB4, 0x0A, 0xCD, 0x21]);
      m.editMemory(dsAddress(0x200), [10]);
      m.keyboard.pushText('hey\n');
      steps(m, 3);
      expect(m.memory.readRange(dsAddress(0x201), 5), [3, 0x68, 0x65, 0x79, 0x0D]);
    });

    test('INT 21h/4Ch terminates with the exit code', () {
      final m = com([0xB8, 0x07, 0x4C, 0xCD, 0x21]);
      steps(m, 2);
      expect(m.status.exitCode, 7);
    });

    test('INT 10h/02h moves the cursor, 09h writes with attribute', () {
      // MOV DX,0305 / MOV AH,2 / INT 10h / MOV AX,0942h / MOV BL,1Eh / MOV CX,2 / INT 10h
      final m = com([
        0xBA, 0x05, 0x03, 0xB4, 0x02, 0xCD, 0x10, //
        0xB8, 0x42, 0x09, 0xB3, 0x1E, 0xB9, 0x02, 0x00, 0xCD, 0x10,
      ]);
      steps(m, 7);
      final screen = TextScreen.read(m.memory);
      expect(screen.cursorRow, 3);
      expect(screen.cursorColumn, 5);
      expect(screen.cells[3][5].char, 0x42);
      expect(screen.cells[3][6].attribute, 0x1E);
    });

    test('unsupported services leave a notice instead of crashing', () {
      final m = com([0xB4, 0x3D, 0xCD, 0x21]);
      final t = steps(m, 2);
      expect(t.service!.supported, isFalse);
      expect(t.notices.single.code, 'bios.unsupported_service');
    });

    test('time services read the injected clock', () {
      final m = Machine(clock: const FixedClock(EmuTime(13, 45, 30)));
      m.load(ComImage(Uint8List.fromList([0xB4, 0x2C, 0xCD, 0x21])));
      steps(m, 2);
      expect(reg8(m, Reg8.ch), 13);
      expect(reg8(m, Reg8.cl), 45);
      expect(reg8(m, Reg8.dh), 30);
    });

    test('direct video memory writes show up on the text screen', () {
      // MOV AX,B800 / MOV ES,AX / MOV BYTE PTR ES:[0002],'Z'
      final m = com([0xB8, 0x00, 0xB8, 0x8E, 0xC0, 0x26, 0xC6, 0x06, 0x02, 0x00, 0x5A]);
      final t = steps(m, 3);
      expect(TextScreen.read(m.memory).cells[0][1].char, 0x5A);
      expect(t.screen!.cells.single.column, 1);
    });
  });
}
