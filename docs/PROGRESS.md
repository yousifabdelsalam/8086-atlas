# Progress

## M1 — Core

- Workspace scaffold: `lens_common`, `emu_core`, `emu_devices`, docs; `dart analyze` clean.
- `emu_core`: full 8086 instruction set (all addressing modes, prefixes, REP, BCD, MUL/DIV with INT 0, far control flow, IN/OUT, undocumented aliases), recorded `StepTrace`.
- COM/EXE/BIN/BOOT loading with a PSP; native INT 10h/16h/20h/21h/1Ah/15h services with key waits; 80×25 text screen at B800h.
- Unlimited step-back (28-byte register snapshot + old bytes per step), COW page snapshots every 1000 steps, `seek`, cross-platform state hash.
- 85 tests (per instruction family, loader, services, undo, devices, Result/Logger), loader, services and undo; SingleStepTests 8088 loader skips cleanly when `test_data/8088` is absent.

## M2 — Assembler

- `emu_asm`: lexer → preprocessor (INCLUDE, MACRO/ENDM with LOCAL and `&`) → expressions → operands → encoder → size/resolve/emit passes.
- Every 8086 form, all number formats, `$`, OFFSET/SEG/LOW/HIGH/TYPE/SIZE/LENGTH, DB/DW/DD with DUP, PROC/ENDP (FAR → RETF), SEGMENT/ENDS, `.MODEL/.DATA/.CODE/.STACK`, `END label`; COM, EXE (MZ + relocations), BIN and BOOT output.
- Built-in `emu8086.inc` (PRINT, PRINTN, PUTC, GOTOXY, CURSOROFF/ON, SCAN_NUM, PRINT_NUM(_UNS), PRINT_STRING, PTHIS, GET_STRING, CLEAR_SCREEN), each tested by running it.
- Listing, symbol table, code/data regions, source map; plain-words errors with line, column, code and a fix (both brief examples covered).
- 153 tests, including the golden program end to end (section 9 minus the BeatPlan part, which is M3) and every example program.

## M3 — Explain

- `emu_explain`: `Explainer.explain(trace)` → `Insight` (title, colour-tagged calculation lines, flag reasons, bytes, ModRM, addressing mode) + `BeatPlan` (beats with focus anchors and flights).
- 22 instruction families, one template each, filled only from the trace; Quick mode keeps the Address and Result beats.
- Every sentence lives in an i18n table (`stringsEn`, ~300 keys); Arabic is a second map with the same keys.
- Anchor ids (`reg.CX.lo`, `mem.0711C`, `stack.FFFC`, `pair.DS:EA`, `code.line.n`…) are defined once in `Anchors` and shared with the UI.
- 14 tests including the brief's golden BeatPlan (Fetch → Address → Read → Move → Result, FF → `reg.CX.lo`, 00 → `reg.CX.hi`) and a sweep of every example program for missing text.
