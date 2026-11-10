# Decisions

Choices made where the brief was silent, ambiguous, or in conflict with real
8086 behaviour. Real 8086 behaviour wins.

| # | Decision | Why |
|---|---|---|
| D-001 | **REP string instructions execute one iteration per step.** IP stays on the instruction until CX reaches 0 (or the REPE/REPNE condition ends it). `StepTrace.repeat` carries CX before/after and `finished`. | Matches the hardware (interrupts arrive between iterations), keeps each trace small, and lets the UI show "repeat shown as a counter". |
| D-002 | **Native BIOS/DOS services.** Each IVT entry n points at `F000:1000+n`, a one-byte IRET. When `INT n` finds its vector unchanged, the service runs in Dart inside the same step: push FLAGS/CS/IP, service, pop. If a program installs its own vector, the CPU jumps there as usual. | The trace shows the real push/vector-lookup sequence, programs can hook vectors, and services stay deterministic and undoable (their memory writes go through the traced host). |
| D-003 | **Keyboard waits roll the step back.** An input service with no key returns `StepWaiting`; the machine undoes the partial step and the status becomes `waitingForKey`. | The step either happens completely or not at all; undo and hashes stay exact. |
| D-004 | **A COM program's final RET is two steps:** RET to PSP:0000, then `INT 20h` (`int20.terminate`). | This is what DOS does and it is worth seeing once. |
| D-005 | **Undefined flags.** Logic ops and shifts clear AF. MUL/IMUL/DIV/IDIV leave SF/ZF/AF/PF unchanged. Shifts by more than 1 compute OF from the last single-bit step. Each trace reports `FlagsDelta.undefined`, so the UI can label them "undefined" instead of explaining a value. | The SingleStepTests flag masks treat these as undefined; we keep a documented, deterministic choice. |
| D-006 | **IDIV cannot return the most negative quotient** (−128 / −32768): it raises INT 0, as on the 8086/8088. | Real 8086 behaviour. |
| D-007 | **Divide error pushes the address of the next instruction.** | 8086 behaviour (the 286 changed it). The default INT 0 handler faults the program with a clear message. |
| D-008 | **Undocumented opcodes:** 60–6F alias 70–7F, C0/C1/C8/C9 alias C2/C3/CA/CB, 82 aliases 80, D6 is SALC, D0–D3 /6 is SETMO, 0F is POP CS, 8C/8E use only the low 2 bits of `reg`, F1 is LOCK. FE /2–7, and LEA/LDS/LES/far CALL/far JMP with a register operand, are skipped with a `cpu.undefined_form` notice. | Follow the 8086 where documented by test suites; never crash on odd bytes. |
| D-009 | **The trap flag does not raise INT 1** in this version. | The emulator already single-steps; programs that rely on TF are rare in lectures. Revisit with the devices lab. |
| D-010 | **Traffic lights on port 4:** a 12-bit word, bit `approach × 3 + lamp`, approaches N/E/S/W, lamps R/Y/G. | The brief names the device and `OUT 4, AX`; the exact emu8086 bit layout is not documented in the brief. |
| D-011 | **Memory is fully writable**, including the BIOS area at F0000h. | Simpler and matches emu8086; programs in a lecture do not depend on ROM protection. |
| D-012 | **Video mode 13h** (graphics) is not emulated in the MVP; INT 10h/00h with any mode clears the text screen. | Listed for "Later (v1)" in the brief. |
| D-013 | **DOS version (INT 21h/30h)** reports 5.0. | A common, harmless answer. |
| D-014 | **The golden program has no padding:** `arr` follows the code at 011Ah, so `OFFSET arr` = 011Ah (the mockups show 0120h with NOP filler). Tests check `OFFSET arr + 2`, not a fixed address. | An assembler should not invent padding. |
| D-015 | A shared pure-Dart package **`lens_common`** was added (Result, Failure, Logger contracts). | Every layer needs the same error and logging vocabulary without depending on Flutter. |
| D-016 | **Trace retention:** traces older than 200 000 steps are dropped; their undo data is kept, so step-back stays unlimited. | Bounds memory during long Run sessions. |
| D-017 | **State hash** is two 32-bit FNV-1a digests over registers, all memory, port latches, keyboard index and status, computed with 32-bit-safe arithmetic. | Identical result on the Dart VM and in JavaScript. |
