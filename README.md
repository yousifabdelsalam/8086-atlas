# Lens86

An 8086 teaching emulator that shows every instruction instead of only running
it: what changed, why, and how the data moved. A replacement for emu8086
built for lecture halls.

* `apps/lens_desktop`: the instructor's Windows app (projector view).
* `packages/*`: the pure-Dart emulator core, assembler and explainer.

## Release

A ready-to-run, fully offline Windows package (no install, works on Deep Freeze PCs):

```bash
powershell -ExecutionPolicy Bypass -File tools/package_windows.ps1
```

Output: `dist/Lens86-1.0-portable/` (run `Lens86.exe`) and `dist/Lens86-1.0-portable.zip`.

## Develop

```bash
dart pub get
dart analyze
dart test packages/emu_core
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/DECISIONS.md](docs/DECISIONS.md)
and [docs/PROGRESS.md](docs/PROGRESS.md).
