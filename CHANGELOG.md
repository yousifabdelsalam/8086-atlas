# Changelog

## 1.9.2

- 80386 mode: the EAX, EBX, ECX and EDX cards show all 4 bytes: the upper
  16 bits (shaded), then the H and L bytes, with the full value in hex and
  decimal underneath.

## 1.9.1

- Stepping uses the arrow keys and the on-screen buttons only: → steps
  forward, ← steps back, Shift + → steps over a CALL or INT. F8 and F6 are
  no longer used. PageDown / PageUp still step, for presentation clickers.
- The Back, Step and Over buttons show their arrow keys.

## 1.9.0 — first public release

8086 Atlas is a teaching emulator that shows every instruction instead of only
running it. This first public release includes:

### Processor modes
- **8086**, including the 80186 forms emu8086 accepts (PUSHA/POPA, PUSH
  immediate, shifts and rotates by an immediate count) and emu8086's INT 3
  behaviour (the program stops).
- **80386, real-mode subset**: EAX…EDI, scaled index addressing, doubleword
  moves, stack and string forms (PUSHAD/POPAD, PUSHFD/POPFD, CWDE/CDQ,
  MOVSD/CMPSD/STOSD/LODSD/SCASD), MOVSX/MOVZX, SETcc and the 80486 XADD.
- **x86-64 (64-bit mode)**: RAX…R15 with all sub-registers (EAX/AX/AL,
  R8D/R8W/R8B, SPL…DIL), REX encodings, flat addressing (SIB and
  RIP-relative), 8-byte stack, MOV with a 64-bit immediate, MOVSXD/CDQE/CQO,
  MUL/IMUL/DIV/IDIV on RDX:RAX, the Q string forms and LOOP/JRCXZ on RCX.
  32-bit writes clear the upper half; forms that do not exist in 64-bit mode
  are rejected with an explanation. 64-bit values are exact everywhere.

### Seeing the instruction
- **Insight card** with the exact calculation, flags and encoding.
- **Stage Mode**: each instruction played as beats (fetch, address, read,
  move, result) on the real panels, with travelling values and an explanation
  card; Full, Quick and Off motion levels, auto-play, replay.
- **Chip View**: the data path inside the processor (registers, ALU, address
  adder, internal bus, memory, ports) with a journey of every data transfer.
  Registers keep their old value until the incoming value arrives.
- Registers with CHANGED / USED FOR ADDRESS markers, flags, memory grid with a
  Go-to box, stack column with notes for every word, BIOS text screen, memory
  and stack spotlight.

### Assembler and environment
- emu8086- and MASM-compatible assembler: COM, EXE, BIN and BOOT output,
  `.MODEL`/`.DATA`/`.CODE`, `SEGMENT`, `PROC`, `MACRO` with `LOCAL`, `EQU`,
  `DUP`, `OFFSET`/`SEG`, built-in `emu8086.inc`, listing, symbols and error
  messages with a fix for each.
- DOS and BIOS services (INT 10h, 16h, 1Ah, 20h, 21h), virtual I/O devices.
- Unlimited step back, breakpoints, step over, run at a chosen speed.

### For presenting
- Projector Light, Lab Dark and High Contrast themes; text size, weight and
  colour; freely movable and resizable panels with a layout lock; projector
  blanking; full keyboard control.
- Portable: runs from its folder or a USB stick, keeps settings and logs next
  to the program, works fully offline.

### Quality
- Every instruction is checked by an automatic audit: assembled, run,
  explained, animated, and its result verified. x86-64 encodings are checked
  byte for byte against NASM.
- Open source under the MIT License.
