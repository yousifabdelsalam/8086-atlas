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

## M4 — Doctor app, projector view

- `lens_ui`: exact design tokens, three themes (Projector Light, Lab Dark, High Contrast), bundled fonts, `LensAnchor` registry, panels (source with RAN/NEXT, registers with CHANGED / USED FOR ADDRESS chips, flags, insight card, memory with Go-to resolver, stack, BIOS screen), Memory & Stack Spotlight, Stage Mode overlay (dim hole with `Path.combine`, Bézier flights, caption card), Lite-mode frame monitor.
- `lens_desktop` (clean architecture): editor with syntax colours and inline errors, assembler in an isolate, open/save/examples, step / back / over / run / breakpoints / key input, Stage Mode beat bar (Full/Quick/Off/Auto), zoom, themes, blanking, full keyboard map.
- Errors: global capture (framework, platform, zone) → `UnexpectedFailure` → log ring buffer + daily log file → **Settings → Diagnostics terminal** with level/area filters, search, stack traces, copy/save, test-error button and an unseen-errors badge.
- 11 app tests incl. golden screenshots `test/goldens/projector_step4.png` and `stage_beat4.png`; `flutter analyze` clean.
- Stopped for review as the brief requires. Next: M5 Chip View, M6 student web + hall mode, M7 installers.

## M5 — Chip View

- `emu_explain`: `DataPathPlanner` turns each trace into ordered data-path steps (register/bus/ALU/adder/memory flows, adder and decoder text) and one journey card per data transfer; all strings in the i18n table.
- `lens_ui`: `ChipView` on a fixed design canvas: processor frame (control unit with beat chips, registers, 16-bit internal bus, ALU, SP/BP/SI/DI, FLAGS, segment registers, 20-bit address adder) and memory frame (code, data, stack with the receiving cell, ports, address decoder).
- Idle buses are slate bars; active buses are energy streams (repeating 56 px segments shifted by an animation controller, glow from wider low-opacity strokes, none in Lite mode); green data, cyan address, amber register-to-adder feeds; value chips travel along the routes.
- Data journey strip: done / now / later cards; clicking one seeks there and replays its flow. Key C, Space/F8 for the next movement, Replay flow.
- Tests: 6 planner tests (incl. the mockup's PUSH AX story) and a Chip View golden `test/goldens/chip_view_push.png`.

## Release 1.0 — portable Windows package (part of M7)

- `tools/package_windows.ps1` builds `dist/Lens86-<version>-portable/` and a zip (~12.5 MB): `Lens86.exe` with its own icon and version info, Flutter engine, bundled fonts and examples, app-local VC++ runtime, font licences, and a README for hall PCs.
- Portable mode: settings and logs live in `data/` next to the exe (survives Deep Freeze when run from a USB stick); falls back to `%APPDATA%`.
- Verified by unzipping into a fresh folder and running it: starts, reports `portable: true`, auto-loads the golden program, writes its log next to the exe.
- Known limit: Windows' 260-character path limit — keep the folder near the top of a drive (documented in the README).
- Not included: student web app and live sync (M6) — needs a local network decision for the halls.

## 1.0 update — teaching feedback

- Programs without RET stop at their end with an explanation (and an assembler warning) instead of running `ADD [BX+SI], AL` from empty memory.
- Stage Mode: values land only when their flight arrives; ALU, flags, SP, jump and screen output now animate; targets tracked live with fallbacks; anchor registry fixed (memory cells were losing their anchors when rows shifted).
- Stage card: resizable (corner handle, Settings), hideable (H, × button, Settings), remembered.
- Settings → Panels hides any projector panel; the rest reflow.
- Tests: 283 in total, including the user's program and the staged reveal; package rebuilt and verified from a fresh unzip.

## 1.1 — layout, zoom, Stage ALU

- Adaptive panel layout: hidden panels free their space, the rest rearrange and grow (bigger text); draggable dividers, remembered; "Reset panel sizes".
- Zoom: panels scroll instead of squeezing; top bar wraps instead of shrinking buttons; Stage/Chip bars keep only their exit button on the right.
- Stage Mode: stand-in ALU when the insight card is hidden (ADD operands no longer fly to the flags); landing rings.
- Log fixes: settings saves serialized (no more "file is being used by another process"); end-of-program notice logged once, shown in amber.
- Stack placeholder dots no longer wrap.
- Tests: 291 in total (new: layout solver, zoom 200 %, stand-in ALU, save bursts). Package: dist/Lens86-1.1-portable(.zip).

## 1.2 — code size

- Source panel: its own A− / A+ (60–250 %, click the percentage to reset), remembered, also used by the editor. Package: dist/Lens86-1.2-portable(.zip).

## 1.3 — full stack column, Chip View light/dark

- Instruction insight hidden by default; the stack panel shows the whole stack (free slots, SP, every pushed word down to the program's stack bottom) and scrolls to keep SP in view.
- Chip View: dark by default, Light / Dark switch, Reset and speed in its bar; stack rows show the word value and keep their old bytes until the write step lands.
- test/failures images no longer tracked. Package: dist/Lens86-1.3-portable(.zip).

## 1.4 — free canvas, emu8086 stack, text options, browser build

- Panels: move by handle, resize by edges, per-panel text size, snap; hiding never moves the others; Arrange now / Auto-arrange (off) / Lock layout.
- Stack: emu8086 order, compact scrollable column, sliding SP marker, push / pop animation, notes per word; no automatic jump to the Screen (dot on the tab).
- Settings: text weight, text colour; speeds 0.1 and 0.25 step/s; memory rows follow the panel height.
- Browser build (`tools/package_web.ps1` → `dist/Lens86-1.4-web`) with the offline launcher `Start-Lens86.cmd` + `serve.ps1` for 32-bit Windows 7. Verified here in a current Chromium through the launcher's own server (loads, steps with the keyboard, F5 does not reload, settings persist, no network requests). **Not yet tested** in a Windows 7-era browser or on the hall PC.
- Windows package: `dist/Lens86-1.4-portable`. Tests: 43 in the app, all suites green.

- Browser version verified in **Firefox ESR 115.0 32-bit** (the last Firefox for Windows 7), started by the kit launcher from web\browser\firefox: the app starts (2 s on the dev PC) and reports it in the launcher window and data\start-log.txt. Kit: tools/package_kit.ps1 -> dist/Lens86-1.4-kit. Still to do on the real hall PC: speed, and whether PowerShell is allowed.

## 1.7 — every lecture instruction, emu8086 extras, faster web

- Instruction audit (packages/emu_explain/test/instruction_audit_test.dart): every instruction in Lectures 4–7 (and the emu8086 extras) is assembled, run, explained, animated (Stage beats + Chip View steps) and its result checked. All pass.
- New: PUSHA/POPA, PUSH imm (6A/68), shift/rotate by an immediate count (C0/C1) in 8086 mode, as emu8086 accepts them; 386 forms PUSHAD/POPAD, PUSHFD/POPFD, CWDE/CDQ, MOVSD/CMPSD/STOSD/LODSD/SCASD, PUSH DWORD; XADD (486). INT 3 stops the program as in emu8086. COM programs: far references to their own labels get the load segment 0700h.
- Slide errors found while checking (the app is right): Ch5 slide 42 (69H AND D6H = 40H), slide 68 (RCR of AAh by 3 = 95h). Hex constants that start with a letter need a leading 0 (0D6H), as in emu8086.
- Speed (measured with tool/bench_main.dart, release build, headless Edge for the web): Stage Mode worst frame 145 → 50 ms and half the janky frames; the memory grid is painted by one render object instead of ~900 widgets; repaint boundaries around the overlay, chip and panels; flight curves, routes, stream segments and labels cached; disabled buttons faded by colour (no offscreen layer). Steps on the web still cost 25–60 ms of layout on this PC (spread over all panels).
## 1.8 — third processor mode: x86-64 (Core i9, 64-bit mode)

- Settings → Processor: 8086 · 80386 (real mode subset) · x86-64 · Core i9 (64-bit).
- Emulator: 16 registers of 64 bits (RAX…R15 with EAX/AX/AL, R8D/R8W/R8B, SPL…DIL), REX prefixes, 32-bit default operand size, 64-bit pushes/calls/returns, flat addresses (SIB, RIP-relative), MOV r64 with a 64-bit immediate, MOVSXD, CDQE, CQO, MUL/IMUL/DIV/IDIV on RDX:RAX, shifts masked to 63, string ops with RSI/RDI/RCX and Q forms, LOOP/JRCXZ on RCX, XADD, SETcc; 32-bit writes clear bits 32–63. Forms that do not exist in 64-bit mode (PUSHA, BCD, LDS/LES, segment push/pop, far jumps, INC/DEC 40h–4Fh, IN/OUT with RAX) are rejected by the assembler and fault in the emulator.
- 64-bit values are BigInt where they can exceed 53 bits, so the browser build is exact (tested compiled to JavaScript).
- Assembler: NASM-compatible 64-bit encodings (MASM direction bit for reg,reg as in the rest of the app), DQ / QWORD, exact 64-bit literals.
- Explanations and animations: RIP/RSP wording, 8-byte stack beats, flat-address beats, exact 64-bit values, RDX:RAX products, a note when a 32-bit write clears the upper half; Chip View has an R8–R15 block, 64-bit bus and flat address box; the stack panel shows quadword rows; the register panel shows all 16 registers.
- Examples x64_registers.asm and x64_lectures.asm (shown in 64-bit mode). Tests: emu_core 79, emu_asm 277 (+ JS exactness), emu_explain 108, app 61.
- Lecture note: Chapter 4 lists RAX for IN/OUT; there is no 64-bit IN/OUT (the largest is EAX).
## 1.9 — production readiness and open source

- Open source under the MIT License (LICENSE; fonts stay under the SIL OFL 1.1). New README (features, downloads, build, tests, scope), CONTRIBUTING (accuracy rules, how to add an instruction), corrected ARCHITECTURE and package descriptions. Every package ships LICENSE.txt.
- One version source: `appVersion` (app_identity.dart) and pubspec 1.9.0; the About page shows version, copyright and licence (it said 1.4); the package scripts read the version from pubspec.
- Chip View: a register keeps its old value until the value travelling into it lands (the result no longer appears before the ALU delivers it); the stack block no longer wraps past FFFE to 0000.
- Stack panel: with no program loaded (assembly error) it shows "empty" instead of thousands of words.
- 64-bit mode: all 16 registers fit on one screen (one line each), the Examples menu lists only 64-bit programs, "Go to" accepts DS:0100 (base 0), status line reads "x86-64 flat · ORG 100h".
- The "Raise test error" developer button only appears in debug builds.
- Settings: the layout preview title is now English ("Layout preview", "Layout locked" / "Layout can be edited"); the app is English everywhere except the Arabic guided tutorial, which is unchanged.
