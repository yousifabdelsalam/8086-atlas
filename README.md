# 8086 Atlas

An 8086 teaching emulator that shows every instruction instead of only running
it: what changed, why, and how the data moved. A replacement for emu8086
built for lecture halls.

* `apps/lens_desktop`: the instructor's Windows app (projector view).
* `packages/*`: the pure-Dart emulator core, assembler and explainer.

## Processor setting

Open **Settings → Processor** to choose 8086 or the 80386 real-mode lesson
subset. Changing the processor reassembles the current source and restarts it
at step zero. The 80386 option adds the eight 32-bit general registers, scaled
index addressing, doubleword moves and stack transfers, sign and zero
extension, and 32-bit add, subtract, logic, compare, and shifts. Open
`386_registers.asm` from Examples for a walkthrough.

The 80386 lesson mode uses 8086 Atlas's real-mode memory and BIOS environment.
Protected mode, paging, virtual-8086 mode, and the rest of the 80386
instruction set are outside this release.

## Release

A ready-to-run, fully offline Windows package (no install, works on Deep Freeze PCs):

```bash
powershell -ExecutionPolicy Bypass -File tools/package_windows.ps1
```

Output: `dist/8086-Atlas-1.4-portable/` (run `8086Atlas.exe`) and `dist/8086-Atlas-1.4-portable.zip`.

## Develop

```bash
dart pub get
dart analyze
dart test packages/emu_core
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/DECISIONS.md](docs/DECISIONS.md)
and [docs/PROGRESS.md](docs/PROGRESS.md).
