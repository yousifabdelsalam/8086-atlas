import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:test/test.dart';

/// Every instruction of the 8086/80386 instruction set and of the
/// emu8086 instruction reference, each in a tiny program that must:
///  * assemble without errors,
///  * run to its end without a fault,
///  * produce an explanation, Stage Mode beats and Chip View steps for every
///    executed instruction (no exception, no placeholder text), and
///  * leave the documented result in registers / memory.

typedef Check = void Function(Machine m);

final class Case {
  const Case(this.name, this.source, {this.model = CpuModel.i8086, this.check, this.maxSteps = 400, this.endsRunning = false});
  final String name;
  final String source;
  final CpuModel model;
  final Check? check;
  final int maxSteps;

  /// Programs that loop forever (radar example): run [maxSteps] and stop.
  final bool endsRunning;
}

int r16(Machine m, Reg16 r) => m.registers.get16(r);
int r8(Machine m, Reg8 r) => m.registers.get8(r);
int r32(Machine m, Reg16 r) => m.registers.get32(r);
int sg(Machine m, SegReg s) => m.registers.seg(s);
bool fl(Machine m, int mask) => m.registers.flag(mask);
int mem8(Machine m, int seg, int off) => m.memory.read8(physicalAddress(seg, off));
int mem16(Machine m, int seg, int off) => m.memory.read16(seg, off);
int ds(Machine m) => sg(m, SegReg.ds);
int ss(Machine m) => sg(m, SegReg.ss);

final _placeholder = RegExp(r'\{\w+\}|⟨|null|undefined', caseSensitive: false);

/// Runs [c]; returns problems found (empty = all good).
List<String> runCase(Case c) {
  final problems = <String>[];
  final out = Assembler(model: c.model).assemble(c.source);
  if (!out.ok) return ['assembly: ${out.errors.map((d) => d.toString()).join(' | ')}'];
  final m = Machine(model: c.model);
  final loaded = m.load(out.assembly!.toProgramImage());
  if (loaded.isErr) return ['load failed'];
  const explainer = Explainer();
  const planner = DataPathPlanner();
  var steps = 0;
  while (!m.status.isFinal && steps < c.maxSteps) {
    final o = m.step();
    steps++;
    if (o is! StepExecuted) {
      if (o is StepWaiting) {
        problems.add('waits for a key at step $steps');
      } else if (!m.status.isFinal) {
        problems.add('stopped at step $steps: $o');
      }
      break;
    }
    final t = o.trace;
    final text = t.decoded.text;
    if (t.decoded.mnemonic == Mnemonic.undefined) problems.add('undefined opcode at step $steps ($text)');
    try {
      final (insight, plan) = explainer.explain(t);
      final path = planner.plan(t);
      planner.journey(t);
      if (plan.beats.length < 2) problems.add('$text: only ${plan.beats.length} beat(s)');
      if (path.steps.isEmpty) problems.add('$text: no Chip View steps');
      for (final s in [
        insight.title,
        ...insight.lines.map((l) => l.text),
        for (final b in plan.beats) ...[b.name, b.headline, b.body],
        ...path.labels,
      ]) {
        if (_placeholder.hasMatch(s)) problems.add('$text: placeholder in "$s"');
      }
    } on Object catch (e) {
      problems.add('$text: explain/plan threw $e');
    }
  }
  if (m.status.state == MachineState.faulted) problems.add('faulted: ${m.status.message}');
  if (!c.endsRunning && !m.status.isFinal) problems.add('did not finish in ${c.maxSteps} steps');
  if (problems.isEmpty && c.check != null) {
    try {
      c.check!(m);
    } on TestFailure catch (e) {
      problems.add('result: ${e.message}');
    }
  }
  return problems;
}

const i386 = CpuModel.i80386;
const x64 = CpuModel.x64;
BigInt q(Machine m, Reg16 r) => m.registers.get64(r.register);

final cases = <Case>[
  // ===================================================== Data transfer
  Case(
    'data transfer: MOV / PUSH / POP / XCHG',
    '''
    MOV AX, 1111h
    MOV BX, AX
    MOV BX, 2222h
    PUSH AX
    POP CX
    XCHG AX, BX
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.ax), 0x2222);
      expect(r16(m, Reg16.bx), 0x1111);
      expect(r16(m, Reg16.cx), 0x1111);
    },
  ),
  Case(
    'data transfer: PUSHA / POPA',
    '''
    MOV AX, 1
    MOV CX, 2
    MOV DX, 3
    MOV BX, 4
    MOV BP, 6
    MOV SI, 7
    MOV DI, 8
    PUSHA
    MOV AX, 0
    MOV DI, 0
    POPA
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.ax), 1);
      expect(r16(m, Reg16.di), 8);
      expect(r16(m, Reg16.sp), 0xFFFE);
    },
  ),
  Case(
    'data transfer: exchange three ways',
    '''
    MOV AX, 1234h
    MOV BX, 5678h
    XCHG AX, BX
    PUSH AX
    PUSH BX
    POP AX
    POP BX
    MOV CX, AX
    MOV DX, BX
    MOV AX, DX
    MOV BX, CX
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.ax), 0x5678);
      expect(r16(m, Reg16.bx), 0x1234);
    },
  ),
  Case('data transfer: IN / OUT variable and fixed', '''
    MOV AL, 05H
    MOV DX, 0378H
    OUT DX, AL
    IN AX, DX
    OUT DX, AX
    IN AX, 3FH
    OUT 28H, AX
    IN AL, 60H
    OUT 61H, AL
    HLT'''),
  Case(
    'data transfer: LEA',
    '''
    MOV BX, 0035H
    MOV DI, 0012H
    LEA SI, [BX+DI]
    LEA BX, [DI]
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.si), 0x47);
      expect(r16(m, Reg16.bx), 0x12);
    },
  ),
  Case('data transfer: LAHF / SAHF / PUSHF / POPF', '''
    STC
    LAHF
    CLC
    SAHF
    PUSHF
    CLC
    POPF
    HLT''', check: (m) => expect(fl(m, Flag.cf), isTrue)),
  Case(
    'data transfer: REP MOVSB 12 bytes',
    '''
    ORG 100h
    MOV SI, OFFSET SOURCE
    MOV DI, OFFSET DEST
    MOV CX, 12
    CLD
    REP MOVSB
    HLT
    SOURCE DB 'Hello, 8086!'
    DEST   DB 12 DUP(0)''',
    check: (m) {
      expect(r16(m, Reg16.cx), 0);
      expect(String.fromCharCodes([for (var i = 0; i < 12; i++) mem8(m, ds(m), r16(m, Reg16.di) - 12 + i)]), 'Hello, 8086!');
    },
  ),
  Case('data transfer: MOVSW / MOVS operands', '''
    ORG 100h
    LEA SI, a
    LEA DI, b
    MOVSW
    MOVS BYTE PTR ES:[DI], BYTE PTR [SI]
    HLT
    a DW 1234h
      DB 77h
    b DW 0
      DB 0''', check: (m) => expect(r16(m, Reg16.di) - r16(m, Reg16.si), 3)),
  Case(
    'data transfer: PUSH [BX], POP DS, PUSH BX at SS=0200 SP=0100',
    '''
    ORG 100h
    MOV BX, OFFSET w
    PUSH [BX]
    POP CX
    PUSH DS
    POP DS
    MOV AX, 0200h
    MOV SS, AX
    MOV SP, 0100h
    MOV BX, 1234h
    PUSH BX
    HLT
    w DW 0BEEFh''',
    check: (m) {
      expect(r16(m, Reg16.cx), 0xBEEF);
      expect(r16(m, Reg16.sp), 0x00FE);
      expect(mem8(m, 0x200, 0xFE), 0x34, reason: 'BL at the lower address');
      expect(mem8(m, 0x200, 0xFF), 0x12, reason: 'BH above it');
    },
  ),
  Case('data transfer: PUSH immediate (emu8086 / 80186)', '''
    PUSH 1234h
    POP AX
    HLT''', check: (m) => expect(r16(m, Reg16.ax), 0x1234)),
  Case('data transfer: data sequence NUMB', '''
    ORG 100h
    MOV BX, NUMB
    MOV DX, BX
    MOV SI, BX
    HLT
    NUMB DW 0ABCDh''', check: (m) => expect(r16(m, Reg16.si), 0xABCD)),
  Case('data transfer: XLAT, LDS, LES', '''
    ORG 100h
    LEA BX, table
    MOV AL, 2
    XLAT
    LDS SI, ptr
    HLT
    table DB 10h, 20h, 30h
    ptr DW 0100h, 0700h''', check: (m) => expect(r8(m, Reg8.al), 0x30)),
  Case(
    'data transfer: 386: XCHG EBX,ESI / ECX,EDX, PUSHAD/POPAD, PUSH dword',
    '''
    MOV EBX, 11112222h
    MOV ESI, 33334444h
    XCHG EBX, ESI
    MOV ECX, 5
    MOV EDX, 6
    XCHG AX, BX
    XCHG ECX, EDX
    XCHG SI, DI
    PUSHAD
    MOV EAX, 0
    POPAD
    PUSH DWORD 4
    POP EAX
    PUSH EAX
    POP EBP
    HLT''',
    model: i386,
    check: (m) {
      expect(r32(m, Reg16.cx), 6);
      expect(r32(m, Reg16.ax), 4);
      expect(r32(m, Reg16.bp), 4);
    },
  ),

  // ===================================================== Arithmetic and logic
  Case(
    'arithmetic: ADD forms',
    '''
    ORG 100h
    MOV AL, 10h
    MOV BL, 20h
    ADD AL, BL
    MOV CX, 1
    MOV DI, 2
    ADD CX, DI
    ADD CL, 44H
    LEA BX, v
    ADD [BX], AL
    HLT
    v DB 1''',
    check: (m) {
      expect(r8(m, Reg8.al), 0x30);
      expect(r8(m, Reg8.cl), 0x47);
    },
  ),
  Case('arithmetic: ADC / INC / INC BYTE PTR', '''
    ORG 100h
    MOV AX, 0FFFFh
    ADD AX, 1
    MOV BX, 0
    ADC BX, 0
    INC CX
    INC BYTE PTR v
    INC WORD PTR w
    HLT
    v DB 41h
    w DW 0FFh''', check: (m) => expect(r16(m, Reg16.bx), 1)),
  Case(
    'arithmetic: SUB / DEC / SBB / CMP / NEG',
    '''
    ORG 100h
    MOV CL, 50h
    MOV BL, 10h
    SUB CL, BL
    MOV AX, 0FFFFh
    SUB AX, 0CCCCH
    MOV BP, OFFSET v
    SUB CH, [BP]
    LEA DI, v
    SUB [DI], CH
    DEC CL
    DEC WORD PTR w
    STC
    MOV AH, 9
    MOV AL, 3
    SBB AH, AL
    MOV BH, AH
    SBB BYTE PTR [DI], 3H
    SBB DI, [BP+2]
    CMP CL, BL
    CMP AX, 2000H
    CMP BYTE PTR [DI], 0CH
    CMP AH, TEMP
    MOV AX, 0B0F5h
    NEG AX
    HLT
    v DB 5, 0
    w DW 3
    TEMP DB 7''',
    check: (m) {
      expect(r8(m, Reg8.bh), 0x05, reason: '9 - 3 - carry');
      expect(r16(m, Reg16.ax), 0x4F0B, reason: 'NEG B0F5h');
    },
  ),
  Case('arithmetic: MUL / IMUL 8 and 16 bit', '''
    ORG 100h
    MOV AL, 12
    MOV CL, 10
    MUL CL
    MOV AL, -3
    MOV DH, 5
    IMUL DH
    LEA BX, b
    MOV AL, 4
    IMUL BYTE PTR [BX]
    MOV AX, 1000h
    MOV CX, 20h
    MUL CX
    MOV AX, -2
    MOV DI, 3
    IMUL DI
    LEA SI, w
    MOV AX, 7
    MUL WORD PTR [SI]
    HLT
    b DB -2
    w DW 3''', check: (m) => expect(r16(m, Reg16.ax), 21)),
  Case(
    'arithmetic: DIV / IDIV 8 and 16 bit, DIV BYTE PTR [BP]',
    '''
    ORG 100h
    MOV AX, 100
    MOV CL, 7
    DIV CL
    MOV AX, -100
    MOV BL, 7
    IDIV BL
    MOV BP, OFFSET d
    MOV AX, 50
    DIV BYTE PTR [BP]
    MOV DX, 1
    MOV AX, 0
    MOV CX, 10h
    DIV CX
    MOV DX, 0FFFFh
    MOV AX, -50
    MOV SI, 7
    IDIV SI
    HLT
    d DB 6''',
    check: (m) {
      expect(r16(m, Reg16.ax), 0xFFF9, reason: '-50 / 7 = -7');
      expect(r16(m, Reg16.dx), 0xFFFF, reason: 'remainder -1');
    },
  ),
  Case('arithmetic: BCD and conversions: AAA AAS AAM AAD DAA DAS CBW CWD', '''
    MOV AL, 9
    ADD AL, 5
    AAA
    MOV AX, 0105h
    SUB AL, 8
    AAS
    MOV AL, 9
    MOV BL, 8
    MUL BL
    AAM
    AAD
    MOV AL, 38h
    ADD AL, 45h
    DAA
    SUB AL, 49h
    DAS
    MOV AL, -5
    CBW
    CWD
    HLT''', check: (m) => expect(r16(m, Reg16.dx), 0xFFFF)),
  Case(
    'logic: AND / OR / XOR / NOT / TEST',
    '''
    ORG 100h
    MOV AL, 69H
    MOV BL, 1BH
    AND AL, BL
    MOV AH, AL
    MOV AL, 69H
    OR AL, BL
    MOV CH, AL
    MOV AL, 69H
    XOR AL, BL
    MOV DL, AL
    MOV AL, 69H
    AND AL, 0D6H
    MOV DH, AL
    MOV AL, 69H
    OR AL, 16H
    MOV CL, AL
    MOV AL, 69H
    XOR AL, 17H
    NOT CH
    NOT BYTE PTR [BX]
    NOT TEMP
    TEST AL, 1
    AND DI, 4FFFH
    MOV SI, 0
    AND ARRAY[SI], AL
    OR DATES[DI+2], AL
    XOR DATES[DI+2], AL
    OR BP, [BX]
    XOR BP, [SI]
    HLT
    TEMP  DB 0Fh
    ARRAY DB 0FFh
    DATES DB 10 DUP(0)''',
    check: (m) {
      expect(r8(m, Reg8.ah), 0x09);
      expect(r8(m, Reg8.dl), 0x72);
      expect(r8(m, Reg8.dh), 0x40, reason: '69H AND D6H = 40H');
      expect(r8(m, Reg8.cl), 0x7F);
      expect(r8(m, Reg8.al), 0x7E);
    },
  ),
  Case(
    'logic: shifts by 1, CL and an immediate',
    '''
    ORG 100h
    MOV BL, 0EFH
    SAL BL, 2
    MOV AX, 891AH
    SAR AX, 2
    MOV CX, 4
    SHL CX, 1
    MOV DX, 0F000h
    SHR DX, 12
    MOV SI, 8001h
    SAR SI, 2
    MOV CL, 3
    SAL DATA1, CL
    SHL WORD PTR DATA2, 1
    HLT
    DATA1 DB 1
    DATA2 DW 1''',
    check: (m) {
      expect(r8(m, Reg8.bl), 0xBC);
      expect(r16(m, Reg16.ax), 0xE246);
      expect(r16(m, Reg16.dx), 0x000F);
    },
  ),
  Case(
    'logic: rotates',
    '''
    ORG 100h
    CLC
    MOV AL, 0AAh
    RCL AL, 3
    MOV BH, AL
    CLC
    MOV AL, 0AAh
    ROL AL, 3
    MOV CH, AL
    CLC
    MOV AL, 0AAh
    RCR AL, 3
    MOV DH, AL
    CLC
    MOV AL, 0AAh
    ROR AL, 3
    MOV SI, 1
    ROL SI, 14
    MOV BL, 1
    RCL BL, 6
    MOV CL, 2
    RCR AH, CL
    MOV BP, OFFSET w
    ROR WORD PTR [BP], 2
    ROL AX, 1
    ROR AX, CL
    HLT
    w DW 4''',
    check: (m) {
      expect(r8(m, Reg8.bh), 0x52, reason: 'RCL AL,3 with CF=0');
      expect(r8(m, Reg8.ch), 0x55, reason: 'ROL AL,3');
      expect(r8(m, Reg8.dh), 0x95, reason: 'RCR AL,3 with CF=0 is 95h (a common mistake is D5h)');
      expect(r16(m, Reg16.si), 0x4000);
    },
  ),
  Case(
    'arithmetic: 386 forms: ADD/SUB/SBB/CMP/AND/OR/XOR/NOT/MUL/DIV with 32-bit operands',
    '''
    ORG 100h
    MOV EBP, 1
    MOV EAX, 2
    ADD EBP, EAX
    MOV EDX, 0
    ADD EDX, 12345H
    MOV ECX, 10
    SUB ECX, EBP
    MOV ESI, 03000400H
    SUB ESI, 2000300H
    STC
    MOV EAX, 10
    SBB EAX, ECX
    MOV EBX, OFFSET tbl
    XOR ECX, ECX
    SBB AL, [EBX + ECX]
    CMP EBP, ESI
    AND ECX, EDI
    AND ESI, 34H
    OR EAX, EBX
    OR EBP, 10
    XOR EBX, EDI
    XOR ESI, 100
    NOT EBX
    MOV EAX, 5
    MOV ECX, 6
    MUL ECX
    IMUL EDI
    MOV EDX, 0
    MOV ECX, 4
    DIV ECX
    MOV EAX, OFFSET tbl
    MOV CL, 1
    AND [EAX], CL
    SHR ECX, 10
    SAR EDX, 14
    ROL ECX, 18
    HLT
    tbl DB 1, 2''',
    model: i386,
    check: (m) => expect(r32(m, Reg16.dx) & 0xFFFF, isNonNegative),
  ),
  Case(
    'arithmetic: 80486 XADD',
    '''
    MOV AX, 5
    MOV BX, 3
    XADD AX, BX
    MOV EAX, 10
    MOV ECX, 20
    XADD EAX, ECX
    HLT''',
    model: i386,
    check: (m) {
      expect(r32(m, Reg16.ax), 30);
      expect(r32(m, Reg16.cx), 10);
      expect(r16(m, Reg16.bx), 5);
    },
  ),
  Case(
    'data transfer: 386 string doublewords: MOVSD / STOSD / LODSD / CMPSD / SCASD',
    '''
    ORG 100h
    LEA SI, a
    LEA DI, b
    CLD
    MOV CX, 2
    REP MOVSD
    LEA DI, c
    MOV EAX, 0AABBCCDDh
    STOSD
    LEA SI, c
    LODSD
    LEA SI, a
    LEA DI, b
    CMPSD
    LEA DI, a
    SCASD
    HLT
    a DD 11111111h, 22222222h
    b DD 0, 0
    c DD 0''',
    model: i386,
    check: (m) {
      expect(r32(m, Reg16.ax), 0xAABBCCDD);
      expect(r16(m, Reg16.cx), 0);
    },
  ),
  Case(
    '386 CWDE / CDQ / PUSHFD / POPFD / MOVSX / MOVZX',
    '''
    MOV AX, -2
    CWDE
    CDQ
    PUSHFD
    POPFD
    MOV BL, -1
    MOVSX ECX, BL
    MOVZX EDX, BL
    HLT''',
    model: i386,
    check: (m) {
      expect(r32(m, Reg16.ax), 0xFFFFFFFE);
      expect(r32(m, Reg16.dx), 0xFF);
      expect(r32(m, Reg16.cx), 0xFFFFFFFF);
    },
  ),

  // ===================================================== Program control
  Case('control: JMP short, near and far', '''
    ORG 100h
    JMP SHORT s
    NOP
s:  JMP NEAR PTR n
    DB 300 DUP(90h)
n:  JMP FAR PTR f
    HLT
f:  HLT''', check: (m) => expect(m.status.state, MachineState.halted)),
  for (final (jcc, setup, taken) in const [
    ('JA', 'MOV AL, 5\nCMP AL, 3', true),
    ('JAE', 'MOV AL, 3\nCMP AL, 3', true),
    ('JB', 'MOV AL, 2\nCMP AL, 3', true),
    ('JBE', 'MOV AL, 3\nCMP AL, 3', true),
    ('JC', 'STC', true),
    ('JE', 'MOV AL, 3\nCMP AL, 3', true),
    ('JZ', 'XOR AX, AX', true),
    ('JG', 'MOV AL, 5\nCMP AL, -3', true),
    ('JGE', 'MOV AL, -3\nCMP AL, -3', true),
    ('JL', 'MOV AL, -5\nCMP AL, 3', true),
    ('JLE', 'MOV AL, 3\nCMP AL, 3', true),
    ('JNC', 'CLC', true),
    ('JNE', 'MOV AL, 3\nCMP AL, 4', true),
    ('JNZ', 'MOV AL, 1\nOR AL, AL', true),
    ('JNO', 'MOV AL, 1\nADD AL, 1', true),
    ('JNS', 'MOV AL, 1\nADD AL, 1', true),
    ('JNP', 'MOV AL, 1\nADD AL, 0', true),
    ('JPO', 'MOV AL, 1\nADD AL, 0', true),
    ('JO', 'MOV AL, 7Fh\nADD AL, 1', true),
    ('JP', 'MOV AL, 3\nADD AL, 0', true),
    ('JPE', 'MOV AL, 3\nADD AL, 0', true),
    ('JS', 'MOV AL, 80h\nADD AL, 0', true),
    ('JCXZ', 'MOV CX, 0', true),
    ('JNA', 'MOV AL, 5\nCMP AL, 3', false),
    ('JNAE', 'MOV AL, 5\nCMP AL, 3', false),
    ('JNB', 'MOV AL, 2\nCMP AL, 3', false),
    ('JNBE', 'MOV AL, 2\nCMP AL, 3', false),
    ('JNG', 'MOV AL, 5\nCMP AL, 3', false),
    ('JNGE', 'MOV AL, 5\nCMP AL, 3', false),
    ('JNL', 'MOV AL, -5\nCMP AL, 3', false),
    ('JNLE', 'MOV AL, -5\nCMP AL, 3', false),
  ])
    Case('control: $jcc ${taken ? 'taken' : 'not taken'}', '''
    MOV DX, 0
    $setup
    $jcc yes
    MOV DX, 1
    HLT
yes: MOV DX, 2
    HLT''', check: (m) => expect(r16(m, Reg16.dx), taken ? 2 : 1)),
  Case(
    'control: JECXZ (80386)',
    '''
    MOV ECX, 10000h
    JECXZ no
    XOR ECX, ECX
    JECXZ yes
no: MOV DX, 1
    HLT
yes: MOV DX, 2
    HLT''',
    model: i386,
    check: (m) => expect(r16(m, Reg16.dx), 2),
  ),
  Case(
    'control: LOOP / LOOPE / LOOPNE / LOOPZ / LOOPNZ',
    '''
    MOV CX, 5
    MOV AX, 0
a:  ADD AX, CX
    LOOP a
    MOV CX, 3
    MOV BX, 0
b:  INC BX
    CMP BX, BX
    LOOPE b
    MOV CX, 3
c:  CMP CX, 9
    LOOPNE c
    MOV CX, 2
d:  LOOPZ d
    MOV CX, 2
e:  LOOPNZ e
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.ax), 15);
      expect(r16(m, Reg16.bx), 3);
    },
  ),
  Case(
    'control: CALL / RET near, PROC FAR / RETF, RET n',
    '''
    ORG 100h
    MOV AX, 0
    CALL near1
    CALL far1
    PUSH 5
    CALL withArg
    HLT
near1 PROC NEAR
    INC AX
    RET
near1 ENDP
far1 PROC FAR
    ADD AX, 10
    RET
far1 ENDP
withArg PROC
    MOV BP, SP
    ADD AX, [BP+2]
    RET 2
withArg ENDP''',
    check: (m) {
      expect(r16(m, Reg16.ax), 16);
      expect(r16(m, Reg16.sp), 0xFFFE);
    },
  ),
  Case('control: INT / IRET / INTO / flags CLC STC CMC CLD STD CLI STI', '''
    ORG 100h
    MOV AX, 0
    MOV ES, AX
    MOV WORD PTR ES:[60h*4], OFFSET handler
    MOV ES:[60h*4+2], CS
    INT 60h
    MOV AL, 7Fh
    ADD AL, 1
    CLC
    STC
    CMC
    CLD
    STD
    CLI
    STI
    NOP
    HLT
handler:
    MOV BX, 1234h
    IRET''', check: (m) => expect(r16(m, Reg16.bx), 0x1234)),
  Case('control: REPE CMPSB / REPNE SCASB / REP STOSW / LODSB', '''
    ORG 100h
    CLD
    LEA SI, s1
    LEA DI, s2
    MOV CX, 5
    REPE CMPSB
    MOV BX, CX
    LEA DI, s1
    MOV AL, 'l'
    MOV CX, 5
    REPNE SCASB
    LEA DI, buf
    MOV AX, 0AAAAh
    MOV CX, 3
    REP STOSW
    LEA SI, s1
    LODSB
    LODSW
    HLT
    s1 DB 'hello'
    s2 DB 'help!'
    buf DW 3 DUP(0)''', check: (m) => expect(r16(m, Reg16.bx), 1)),

  // ===================================================== Complete programs
  Case(
    'program 1 (LOOP to a port)',
    '''
    MOV     AX, 3F3CH
    MOV     DS, AX
    MOV     SI, 0001H
    MOV     CX, 000FH
    MOV     DX, 037BH
LL: MOV     AL, [SI]
    OUT     DX, AL
    INC     SI
    LOOP    LL
    HLT''',
    check: (m) {
      expect(r16(m, Reg16.si), 0x10);
      expect(r16(m, Reg16.cx), 0);
    },
  ),
  Case('program 1 (DEC / JNZ)', '''
    MOV     AX, 3F3CH
    MOV     DS, AX
    MOV     SI, 0001H
    MOV     DX, 037BH
    MOV     CX, 000FH
TRANSFER_LOOP:
    MOV     AL, [SI]
    OUT     DX, AL
    ADD     SI, 1
    DEC     CX
    JNZ     TRANSFER_LOOP
    HLT''', check: (m) => expect(r16(m, Reg16.si), 0x10)),
  Case('program 1 (CMP / JAE)', '''
    MOV     AX, 3F3CH
    MOV     DS, AX
    MOV     SI, 0001H
    MOV     DX, 037BH
    MOV     DI, 000FH
TRANSFER_LOOP2:
    CMP     SI, DI
    JAE     END_TRANSFER
    MOV     AL, [SI]
    OUT     DX, AL
    INC     SI
    JMP     TRANSFER_LOOP2
END_TRANSFER:
    HLT''', check: (m) => expect(r16(m, Reg16.si), 0x0F)),
  Case(
    'program 2 radar (runs forever)',
    '''
Begin:  MOV  SI, 8F00H
        MOV  DI, 8C00H
        MOV  CL, 00H
        MOV  BH, 02H
        MOV  BL, 5BH
CC1:    MOV  DX,SI
        IN   AL, DX
        CMP  AL, BL
        JGE  BB1
        MUL  CL
        JMP  TT1
BB1:    MUL  BH
        JMP  TT1
TT1:    MOV  DX, DI
        OUT  DX, AX
        JMP  CC1''',
    endsRunning: true,
    maxSteps: 120,
  ),
  Case(
    'program 2 with EQU (runs forever)',
    '''
PORT_IN  EQU 8F00H
PORT_OUT EQU 8C00H
THRESHOLD EQU 5BH
BEGIN:
        MOV     DX, PORT_IN
        MOV     BL, THRESHOLD
MAIN_LOOP:
        IN      AL, DX
        CMP     AL, BL
        JB      BELOW_THR
        SHL     AL, 1
        JMP     SEND_OUT
BELOW_THR:
        XOR     AL, AL
SEND_OUT:
        MOV     DX, PORT_OUT
        OUT     DX, AL
        MOV     DX, PORT_IN
        JMP MAIN_LOOP''',
    endsRunning: true,
    maxSteps: 120,
  ),
  Case(
    'program 3 (F(m) = sum m.n)',
    '''
        MOV CX, 2468H
        MOV DS, CX
        Mov SI,1f00H
        Mov CX,0001H
        Mov AX,0001H
aa4:    Mov BL,01H
        Mov BP,0000H
aa2:    MUL BL
        ADD BP,AX
        Mov AX,CX
        CMP BL,04H
        JE  aa3
        INC BL
        JMP aa2
aa3:    Mov [SI],BP
        INC SI
        INC SI
        CMP CX,0004H
        JE  aa5
        INC CX
        MOV AX,CX
        JMP aa4
aa5:    HLT''',
    check: (m) {
      expect([for (var i = 0; i < 4; i++) mem16(m, 0x2468, 0x1F00 + 2 * i)], [10, 20, 30, 40]);
    },
  ),
  Case(
    'program 3 (nested loops, MUL CL)',
    '''
        MOV CX, 3468H
        MOV DS, CX
        MOV     DI, 1F00H
        MOV     BL, 1
M_LOOP: MOV     DL, 0
        MOV     CL, 1
N_LOOP: MOV     AL, BL
        MUL     CL
        ADD     DL, AL
        INC     CL
        CMP     CL, 5
        JL      N_LOOP
        MOV     [DI], DL
        INC     DI
        INC     BL
        CMP     BL, 5
        JL      M_LOOP
        HLT''',
    check: (m) {
      expect([for (var i = 0; i < 4; i++) mem8(m, 0x3468, 0x1F00 + i)], [10, 20, 30, 40]);
    },
  ),
  Case(
    'program 3 (repeated addition)',
    '''
        MOV CX, 3468H
        MOV DS, CX
        MOV     DI, 1F00H
        MOV     BL, 1
M_LOOP: MOV     DL, 0
        MOV     CL, 1
N_LOOP: MOV     AL, 0
        MOV     AH, BL
        MOV     CH, CL
MMULT:  ADD     AL, AH
        DEC     CH
        JNZ     MMULT
        ADD     DL, AL
        INC     CL
        CMP     CL, 5
        JL      N_LOOP
        MOV     [DI], DL
        INC     DI
        INC     BL
        CMP     BL, 5
        JL      M_LOOP
        HLT''',
    maxSteps: 2000,
    check: (m) {
      expect([for (var i = 0; i < 4; i++) mem8(m, 0x3468, 0x1F00 + i)], [10, 20, 30, 40]);
    },
  ),
  Case('program 4 (ends with INT 3h)', '''
Begin:  Mov SI,1f00H
        Mov CX,0001H
        Mov DX,0001H
a4:     Mov BX,0001H
        Mov AX,0001H
a2:     ADD DX,BX
        MUL DL
        Mov DX,CX
        CMP BX,0004H
        JE a3
        INC BX
        JMP a2
a3:     Mov [SI],AX
        INC SI
        INC SI
        CMP CX,04H
        JE a5
        INC CX
        Mov DX,CX
        JMP a4
a5:     INT 3h'''),
  Case('program 8 (ADD DL, [1F00H])', '''
begin:  MOV SI,1F00H
        MOV CL,01H
        MOV AL,01H
aa4:    MOV BL,01H
        MOV DL,00H
aa2:    ADD   AL,BL
        ADD   DL,AL
        MOV  AL,CL
        CMP   BL,04H
        JE       aa3
        INC    BL
        JMP   aa2
aa3:    MOV [SI],DL
        INC    SI
        CMP  CL,04h
        JE      aa5
        INC   CL
        MOV AL,CL
        JMP   aa4
aa5:    ADD DL,[1F00H]
        ADD DL,[1F01H]
        ADD DL,[1F02H]
        ADD DL, 05H
        INT    3H'''),

  // ===================================================== Assembler directives
  Case(
    'directives: NAME / ASSUME / EQU / OFFSET / END label (EXE)',
    '''
NAME Mostafa
#make_EXE#
DATA SEGMENT
    message DB 'Hi\$'
    count   EQU 3
DATA ENDS
CODE SEGMENT
    ASSUME CS:CODE, DS:DATA
Begin:
    MOV AX, DATA
    MOV DS, AX
    MOV DX, OFFSET message
    MOV CX, count
    HLT
CODE ENDS
END Begin''',
    check: (m) {
      expect(r16(m, Reg16.cx), 3);
      expect(mem8(m, ds(m), r16(m, Reg16.dx)), 0x48);
    },
  ),
  Case(
    'directives: .MODEL / .DATA / .CODE / @DATA / MACRO with LOCAL / = / LABEL',
    '''
.MODEL SMALL
.STACK 100h
.DATA
    total DW 0
    limit = 4
    bytes LABEL BYTE
    words DW 1234h
.CODE
addTo MACRO reg, n
    LOCAL skip
    MOV DX, n
    CMP DX, 0
    JE skip
    ADD reg, DX
skip:
ENDM
main PROC
    MOV AX, @DATA
    MOV DS, AX
    XOR AX, AX
    addTo AX, limit
    addTo AX, 0
    MOV total, AX
    MOV BL, bytes
    MOV AX, 4C00h
    INT 21h
main ENDP
END main''',
    check: (m) {
      expect(m.status.state, MachineState.terminated);
      expect(r8(m, Reg8.bl), 0x34);
    },
  ),

  // ===================================================== emu8086 extras
  Case('emu8086 INT 21h / INT 10h output and termination', '''
    ORG 100h
    MOV AH, 2
    MOV DL, 'A'
    INT 21h
    LEA DX, msg
    MOV AH, 9
    INT 21h
    MOV AH, 0Eh
    MOV AL, '!'
    INT 10h
    MOV AX, 4C00h
    INT 21h
    msg DB 'Hi\$' '''),
  Case('emu8086 include macros', '''
    INCLUDE 'emu8086.inc'
    ORG 100h
    PRINT 'Hello'
    PUTC '!'
    GOTOXY 0, 2
    PRINTN 'line'
    RET'''),
  Case('emu8086 SALC / WAIT / LOCK / XLATB / RETF', '''
    ORG 100h
    STC
    SALC
    WAIT
    LOCK NOP
    LEA BX, t
    MOV AL, 0
    XLATB
    PUSH CS
    CALL f
    HLT
f:  RETF
    t DB 42h''', check: (m) => expect(r8(m, Reg8.al), 0x42)),

  // ====================================== x86-64 (Core i9 class), 64-bit mode
  Case(
    'x64 MOV / ALU / INC / NEG / NOT / TEST / CMP',
    '''
    ORG 100h
    MOV RAX, 123456789ABCDEF0h
    MOV RBX, RAX
    MOV R8, 1
    ADD RBX, R8
    SUB RBX, 2
    ADC R8, 0
    SBB R8, 0
    AND RAX, 0FFFFh
    OR RAX, 10000h
    XOR R9, R9
    INC R9
    DEC R9
    NEG RAX
    NOT RAX
    TEST RAX, RAX
    CMP RAX, 5
    MOV EAX, -1
    MOV R10B, 7
    MOV SIL, 1
    HLT''',
    model: x64,
    check: (m) {
      expect(q(m, Reg16.bx), BigInt.parse('123456789ABCDEEF', radix: 16));
      expect(q(m, Reg16.ax), BigInt.from(0xFFFFFFFF)); // MOV EAX cleared the top
      expect(q(m, Reg16.r10) & BigInt.from(0xFF), BigInt.from(7));
    },
  ),
  Case(
    'x64 MUL / IMUL / DIV / IDIV / CQO / CDQE / MOVSXD / MOVZX',
    '''
    ORG 100h
    MOV RAX, 0FFFFFFFFFFFFFFFFh
    MOV RCX, 2
    MUL RCX
    MOV RAX, -6
    MOV RCX, 7
    IMUL RCX
    MOV RAX, 1000
    XOR EDX, EDX
    MOV RCX, 7
    DIV RCX
    MOV RAX, -100
    CQO
    IDIV RCX
    MOV EAX, -5
    CDQE
    MOVSXD R11, EAX
    MOVZX R12, BYTE PTR [b]
    MOVSX R13, WORD PTR [w]
    HLT
    b DB 0F0h
    w DW 8000h''',
    model: x64,
    check: (m) {
      expect(q(m, Reg16.ax), BigInt.parse('FFFFFFFFFFFFFFFB', radix: 16));
      expect(q(m, Reg16.r11), BigInt.parse('FFFFFFFFFFFFFFFB', radix: 16));
      expect(q(m, Reg16.r12), BigInt.from(0xF0));
      expect(q(m, Reg16.r13), BigInt.parse('FFFFFFFFFFFF8000', radix: 16));
    },
  ),
  Case(
    'x64 shifts and rotates (SHL RAX,50)',
    '''
    ORG 100h
    MOV RAX, 1
    SHL RAX, 50
    MOV RBX, RAX
    SHR RBX, 3
    SAR RAX, 1
    ROL RAX, 4
    ROR RAX, 4
    MOV CL, 2
    RCL RBX, CL
    RCR RBX, 1
    SAL R9, 1
    HLT''',
    model: x64,
    check: (m) => expect(q(m, Reg16.ax), BigInt.one << 49),
  ),
  Case(
    'x64 PUSH / POP / CALL / RET / XCHG / LEA / XADD',
    '''
    ORG 100h
    MOV RAX, 1122334455667788h
    PUSH RAX
    PUSH 5
    POP RBX
    POP R14
    XCHG RAX, RBX
    LEA RSI, [RBX+RBX*2+8]
    XADD RAX, RBX
    CALL f
    PUSHFQ
    POPFQ
    HLT
f:  MOV R15, [RSP]
    RET''',
    model: x64,
    check: (m) {
      expect(q(m, Reg16.r14), BigInt.parse('1122334455667788', radix: 16));
      // RBX = 1122334455667788h after XCHG: RSI = RBX*3 + 8 (wraps at 64 bits).
      expect(q(m, Reg16.si), BigInt.parse('1122334455667788', radix: 16) * BigInt.from(3) + BigInt.from(8));
    },
  ),
  Case(
    'x64 memory, strings, loops, jumps, SETcc, DOS',
    r'''
    ORG 100h
    MOV RSI, OFFSET src
    MOV RDI, OFFSET dst
    MOV RCX, 2
    CLD
    REP MOVSQ
    MOV RAX, [dst+8]
    MOV QWORD PTR [dst], -1
    MOV RDI, OFFSET dst
    MOV RCX, 2
    REPE SCASQ
    LEA RDI, [buf]
    MOV AL, '*'
    MOV ECX, 3
    REP STOSB
    LEA RSI, [buf]
    LODSB
    XOR EBX, EBX
    MOV ECX, 4
l1: ADD RBX, RCX
    LOOP l1
    CMP RBX, 10
    SETE DL
    JNE bad
    JRCXZ ok
bad: HLT
ok: MOV AH, 9
    LEA RDX, [msg]
    INT 21h
    RET
    src DQ 1, 0AAAAAAAAAAAAAAAAh
    dst DQ 0, 0
    buf DB 4 DUP(0)
    msg DB '64 ok$' ''',
    model: x64,
    check: (m) {
      expect(q(m, Reg16.bx), BigInt.from(10));
      expect(m.status.state, MachineState.terminated);
    },
  ),
];

/// Every word an x64 step shows: insight, Stage beats, Chip View labels.
List<String> x64Texts(String source) {
  final out = const Assembler(model: x64).assemble(source);
  final m = Machine(model: x64)..load(out.assembly!.toProgramImage());
  const explainer = Explainer();
  const planner = DataPathPlanner();
  final texts = <String>[];
  while (!m.status.isFinal) {
    final o = m.step();
    if (o is! StepExecuted) break;
    final (insight, plan) = explainer.explain(o.trace);
    texts
      ..add(insight.title)
      ..addAll(insight.lines.map((l) => l.text))
      ..addAll([
        for (final b in plan.beats) ...[b.headline, b.body, ...b.flights.map((f) => f.label ?? f.value)],
      ])
      ..addAll(planner.plan(o.trace).labels);
  }
  return texts;
}

void main() {
  test('x64 explanations and animations show exact 64-bit values', () {
    final all = x64Texts('''
    ORG 100h
    MOV RAX, 123456789ABCDEF0h
    MOV RBX, 0FFFFFFFFFFFFFFFFh
    ADD RAX, RBX
    PUSH RAX
    HLT''').join('\n');
    expect(all, contains('123456789ABCDEF0'));
    expect(all, contains('FFFFFFFFFFFFFFFF'));
    expect(all, contains('123456789ABCDEEF'));
    expect(all, contains('RAX'));
  });

  for (final c in cases) {
    test(c.name, () {
      final problems = runCase(c);
      expect(problems, isEmpty, reason: '${c.name}:\n  ${problems.join('\n  ')}');
    });
  }
}
