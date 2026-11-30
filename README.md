# 8086 Atlas

**See every instruction, not just its result.** 8086 Atlas is a free teaching
emulator for the Intel 8086, the 80386 and x86-64. For each instruction it
shows which registers and bytes change, why, and how the data travels through
the processor. It is built for lecture halls and projectors, and as a modern
replacement for emu8086.

[![CI](https://github.com/yousifabdelsalam/8086-atlas/actions/workflows/ci.yml/badge.svg)](https://github.com/yousifabdelsalam/8086-atlas/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Download](https://img.shields.io/github/v/release/yousifabdelsalam/8086-atlas?label=download)](https://github.com/yousifabdelsalam/8086-atlas/releases/latest)

![Stage Mode: MOV CX, [BX+SI] — the two bytes cross on their way into CX (little-endian)](docs/images/stage-mode.png)

## Download

**[Download the latest version for Windows](https://github.com/yousifabdelsalam/8086-atlas/releases/latest)**
(64-bit Windows 10 or 11). Unzip `8086-Atlas-<version>-portable.zip` and run
`8086Atlas.exe`. Nothing is installed and nothing is sent over the network.
Settings and logs stay in a `data` folder next to the program, so it also runs
from a USB stick on lab PCs that reset at every restart.

> Windows SmartScreen may say "Windows protected your PC" the first time,
> because the program is not code-signed. Choose **More info → Run anyway**.

## What it does

* **Three processor modes** (Settings → Processor)
  * **8086**: the real-mode 8086, plus the 80186 forms emu8086 accepts
    (PUSHA/POPA, PUSH immediate, shifts by an immediate count).
  * **80386 (real mode subset)**: the 32-bit registers EAX…EDI, scaled index
    addressing, doubleword moves, MOVSX/MOVZX, SETcc, XADD and the 32-bit
    arithmetic, logic, string and stack forms.
  * **x86-64 · Core i9 (64-bit)**: RAX…R15 with every sub-register, REX
    encodings, flat 64-bit addressing, 8-byte stack, RDX:RAX multiply and
    divide, MOVSXD/CDQE/CQO and the Q string forms. 32-bit writes clear the
    upper half exactly as the CPU does; forms that do not exist in 64-bit mode
    are rejected with an explanation.
* **Stage Mode**: each instruction is played as short beats on the real
  panels (fetch, address, read, move, result), with the values flying to
  where they go and a card explaining each beat.
* **Chip View**: the data path inside the processor: registers, ALU, address
  adder, buses and memory.
* **An assembler** compatible with emu8086 and MASM-style sources: COM and EXE
  programs, `.MODEL`/`.DATA`/`.CODE`, `SEGMENT`, `PROC`, `MACRO`, `EQU`,
  `DUP`, `OFFSET`, `emu8086.inc`, and error messages that say how to fix them.
* **DOS and BIOS services** (INT 10h, 16h, 1Ah, 20h, 21h), a text screen and
  virtual I/O devices.
* **Step back** through any program, breakpoints, run at a chosen speed,
  memory and stack spotlight, projector-friendly themes (including High
  Contrast for washed-out projectors).
* **Exact arithmetic** in every mode, including 64-bit values.
* **Fully offline**: no network access, no telemetry, no account.

| Projector view | Chip View | x86-64 mode |
|---|---|---|
| ![Projector view](docs/images/projector.png) | ![Chip View](docs/images/chip-view.png) | ![x86-64 mode](docs/images/x86-64.png) |

## Build from source

Requirements: [Flutter](https://flutter.dev) 3.44 or newer (Dart 3.12) and the
Visual Studio "Desktop development with C++" workload.

```bash
git clone https://github.com/yousifabdelsalam/8086-atlas.git
cd 8086-atlas
dart pub get
cd apps/lens_desktop
flutter run -d windows
```

The portable Windows package (the version comes from
`apps/lens_desktop/pubspec.yaml`):

```bash
powershell -ExecutionPolicy Bypass -File tools/package_windows.ps1
```

## Tests

```bash
cd packages/emu_core && dart test       # also emu_asm and emu_explain
cd apps/lens_desktop && flutter test     # widgets and screenshots
```

The instruction audit (`packages/emu_explain/test/instruction_audit_test.dart`)
assembles, runs, explains and animates every instruction of the course and of
the emu8086 reference and checks its result. The x86-64 encodings are checked
byte for byte against NASM (`packages/emu_asm/test/x64_test.dart`).

## Project layout

```
apps/lens_desktop     the Windows app
packages/lens_ui      Flutter widgets: panels, Stage Mode, Chip View
packages/emu_explain  step trace → explanations, beats, data path
packages/emu_asm      source → bytes, listing, symbols, diagnostics
packages/emu_core     CPU, memory, ports, BIOS/DOS, trace, undo
packages/emu_devices  virtual devices on the port bus
packages/lens_common  Result, Failure, logging contracts
tools/                packaging scripts
docs/                 architecture, decisions, release notes
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/DECISIONS.md](docs/DECISIONS.md), [docs/PROGRESS.md](docs/PROGRESS.md)
(release notes) and [CONTRIBUTING.md](CONTRIBUTING.md).

## Scope

8086 Atlas teaches the instruction set; it is not a PC emulator. Protected
mode, paging, virtual-8086 mode, x87, SSE and AVX are outside its scope. A
64-bit program runs as one flat program (`ORG 100h`) in a 64 KB space.

## Found a mistake?

Accuracy matters more than anything else here. If the app shows something
that differs from the Intel manuals or a real CPU, please
[open an issue](https://github.com/yousifabdelsalam/8086-atlas/issues/new/choose)
with the program, the step, what the app shows and what you expected.

## License

[MIT](LICENSE) © 2026 Yousif Abdelsalam. The bundled fonts (IBM Plex Sans,
IBM Plex Sans Arabic, JetBrains Mono) are under the SIL Open Font License 1.1.
