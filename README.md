# Lens86

An 8086 teaching emulator that shows every instruction instead of only running
it: what changed, why, and how the data moved. A replacement for emu8086
built for lecture halls.

* `apps/lens_desktop`: the instructor's Windows app (projector view).
* `packages/*`: the pure-Dart emulator core, assembler and explainer.

## Develop

```bash
dart pub get
dart analyze
dart test packages/emu_core
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/DECISIONS.md](docs/DECISIONS.md)
and [docs/PROGRESS.md](docs/PROGRESS.md).
