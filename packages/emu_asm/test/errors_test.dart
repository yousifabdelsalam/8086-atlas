import 'package:emu_asm/emu_asm.dart';
import 'package:test/test.dart';

import 'support/asm_harness.dart';

void main() {
  test('segment register with a number (brief example)', () {
    final e = errorOf('ORG 100h\nMOV DS, 100');
    expect(e.code, 'asm.segment_immediate');
    expect(e.message, contains("Segment registers can't take a number directly"));
    expect(e.hint, 'MOV AX, 100 then MOV DS, AX');
    expect(e.line, 2);
  });

  test('unknown size (brief example)', () {
    final e = errorOf('ORG 100h\nMOV [BX], 5');
    expect(e.code, 'asm.size_unknown');
    expect(e.hint, contains('MOV BYTE PTR [BX], 5'));
    expect(e.hint, contains('WORD PTR'));
  });

  test('typo suggests the closest instruction', () {
    final e = errorOf('MOVE AX, BX');
    expect(e.code, 'asm.unknown_mnemonic');
    expect(e.hint, 'Did you mean MOV?');
    expect(e.column, 1);
    expect(e.length, 4);
  });

  test('a lone word suggests a missing colon', () {
    expect(errorOf('start\nNOP').hint, contains('start:'));
  });

  test('registers that cannot address memory', () {
    final e = errorOf('MOV AX, [DX]');
    expect(e.code, 'asm.bad_address_registers');
    expect(e.hint, contains('MOV BX, DX'));
  });

  test('two base registers', () {
    expect(errorOf('MOV AX, [BX+BP]').code, 'asm.bad_address_registers');
  });

  test('undefined symbol', () {
    final e = errorOf('JMP nowhere');
    expect(e.code, 'asm.undefined_symbol');
    expect(e.message, contains('nowhere'));
  });

  test('duplicate label', () {
    final e = errorOf('a: NOP\na: NOP');
    expect(e.code, 'asm.duplicate_symbol');
    expect(e.line, 2);
  });

  test('shift count must be 1, CL or a number', () {
    final e = errorOf('SHL AX, BL');
    expect(e.code, 'asm.shift_count');
    expect(e.hint, contains('CL'));
  });

  test('PUSH works on words, not bytes', () {
    expect(errorOf('PUSH AL').code, 'asm.push_byte');
  });

  test('byte overflow', () {
    expect(errorOf('MOV AL, 300').code, 'asm.value_too_large');
  });

  test('size mismatch', () {
    final e = errorOf('MOV AL, BX');
    expect(e.code, 'asm.size_mismatch');
    expect(e.message, contains('AL is a byte'));
  });

  test('memory to memory', () {
    expect(errorOf('MOV a, b\na DW 1\nb DW 2').code, 'asm.mem_to_mem');
  });

  test('LOOP out of range is an error with a fix', () {
    final e = errorOf('top: ${'NOP\n' * 200}LOOP top');
    expect(e.code, 'asm.jump_out_of_range');
  });

  test('unterminated string', () {
    expect(errorOf("DB 'oops").code, 'asm.unterminated_string');
  });

  test('bad number explains hex suffix', () {
    final e = errorOf('MOV AX, 12AB');
    expect(e.code, 'asm.bad_number');
    expect(e.hint, contains('12ABh'));
  });

  test('macro without ENDM', () {
    expect(errorOf('X MACRO\nNOP').code, 'asm.macro_unterminated');
  });

  test('missing include file', () {
    expect(errorOf('INCLUDE missing.inc').code, 'asm.include_not_found');
  });

  test('several errors are all reported with lines', () {
    final out = const Assembler().assemble('MOV DS, 1\nNOP\nMOV [BX], 1\nFOO');
    expect(out.errors.map((e) => e.line), [1, 3, 4]);
    expect(out.toResult().failureOrNull, isA<AsmFailure>());
  });

  test('errors inside a macro point at the call line', () {
    final out = const Assembler().assemble('BAD MACRO\nMOV DS, 1\nENDM\nNOP\nBAD');
    final e = out.errors.single;
    expect(e.line, 5);
    expect(e.expandedFrom, 'macro BAD');
  });

  test('a program without RET / INT 21h at the end gets a warning', () {
    final out = const Assembler().assemble('ORG 100h\nMOV AX, 1234h\nPUSH AX\nPOP DX\n');
    expect(out.ok, isTrue);
    final w = out.warnings.single;
    expect(w.code, 'asm.no_program_end');
    expect(w.line, 4);
    expect(w.hint, contains('RET'));
    expect(const Assembler().assemble('ORG 100h\nMOV AX, 1\nRET').warnings, isEmpty);
  });
}
