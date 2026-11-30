# 8086 Atlas

A teaching emulator for the Intel 8086, the 80386 and x86-64 that **shows**
every instruction instead of only running it: which registers and bytes
change, why, and how the data travels through the processor. Built for lecture
halls and projectors, and as a modern, free replacement for emu8086.

Free and open source under the [MIT License](LICENSE).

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
* **An assembler** compatible with emu8086 and MASM-style sources: COM and EXE
  programs, `.MODEL`/`.DATA`/`.CODE`, `SEGMENT`, `PROC`, `MACRO`, `EQU`,
  `DUP`, `OFFSET`, `emu8086.inc` and friendly error messages with fixes.
* **DOS and BIOS services** (INT 10h, 16h, 1Ah, 20h, 21h), a text screen and
  virtual I/O devices.
* **Explanations for every step**: an insight card with the exact
  calculation, Stage Mode (each instruction played as short animated beats on
  the real panels) and Chip View (the data path inside the processor).
* **Step back** through any program, breakpoints, run at a chosen speed.
* **Exact arithmetic everywhere**, including 64-bit values in the browser
  build.
* **Fully offline**: no network access, no telemetry, no account.

## Download and run

| Package | For | How |
|---|---|---|
| `8086-Atlas-<version>-portable.zip` | 64-bit Windows 10/11 | Unzip, run `8086Atlas.exe`. Nothing is installed. |
| `8086-Atlas-<version>-web.zip` | Any PC with a modern browser (also 32-bit Windows 7) | Unzip, double-click `Start-8086Atlas.cmd`. |
| `8086-Atlas-<version>-kit.zip` | Lab PCs you do not control | Both of the above plus a portable Firefox; `Start-8086Atlas.cmd` picks the right one. |

In portable mode, settings and logs are kept in a `data` folder next to the
program, so it also works from a USB stick on PCs that reset at reboot.

## Build from source

Requirements: [Flutter](https://flutter.dev) 3.44 or newer (Dart 3.12), and on
Windows the Visual Studio "Desktop development with C++" workload.

```bash
dart pub get
flutter run -d windows --target apps/lens_desktop/lib/main.dart
```

Packages (the version comes from `apps/lens_desktop/pubspec.yaml`):

```bash
powershell -ExecutionPolicy Bypass -File tools/package_windows.ps1
powershell -ExecutionPolicy Bypass -File tools/package_web.ps1
powershell -ExecutionPolicy Bypass -File tools/package_kit.ps1 -Firefox <folder with firefox.exe>
```

## Tests

```bash
dart test packages/emu_core packages/emu_asm packages/emu_explain
cd apps/lens_desktop && flutter test
```

The instruction audit (`packages/emu_explain/test/instruction_audit_test.dart`)
assembles, runs, explains and animates every instruction of the course and of
the emu8086 reference and checks its result. The x86-64 encodings are checked
byte for byte against NASM (`packages/emu_asm/test/x64_test.dart`), and
`x64_js_test.dart` proves 64-bit values stay exact when compiled to
JavaScript (`dart test -p chrome`).

## Project layout

```
apps/lens_desktop     the app (Windows and browser builds)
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

## License

[MIT](LICENSE) © 2026 Yousif Abdelsalam. The bundled fonts (IBM Plex Sans,
IBM Plex Sans Arabic, JetBrains Mono) are under the SIL Open Font License 1.1.
