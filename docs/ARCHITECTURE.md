# 8086 Atlas architecture

8086 Atlas (internal package prefix `lens`) is a teaching replacement for
emu8086. One Flutter app is built twice: as a Windows program and as a browser
build for PCs that cannot run it (32-bit Windows 7). Both run the **same
pure-Dart emulator**; `AppPlatform` (io / web) is the only place they differ
(settings storage, files, logs, where the assembler runs).

## Layers

```
apps/lens_desktop  (Flutter: Windows and web builds)
        │  presentation · application · data · domain per feature
        ▼
packages/lens_ui      Flutter widgets: tokens, panels, Stage Mode, anchors
        ▼
packages/emu_explain  StepTrace → Insight + BeatPlan            (pure Dart)
packages/emu_asm      source → bytes, listing, symbols, errors   (pure Dart)
packages/emu_devices  virtual devices on the port bus            (pure Dart)
packages/emu_core     CPU, memory, ports, BIOS/DOS, trace, undo  (pure Dart)
packages/lens_common  Result, Failure, Logger contracts          (pure Dart)
```

Dependencies point **down only**. Nothing under `packages/emu_*` or
`lens_common` imports Flutter, reads the clock, or uses randomness, so the
core runs unchanged on the Dart VM, in the browser and in `dart test`, and a
non-Flutter shell (for older Windows 7 PCs) stays possible.

## emu_core in one picture

```
Machine.step()
  ├─ Decoder.decode(CS:IP)            pure; also used by disassembly views
  ├─ Cpu.execute()                    dispatch → family mixins
  │    └─ CpuCore helpers             every reg/mem/port/stack access
  │         └─ TraceRecorder          records the trace *while* executing
  │                                   + reverse delta (old bytes, old ports)
  ├─ INT n on a default vector → PcBios (native service through ServiceHost,
  │                                      so its writes are traced and undoable)
  └─ history: [StepTrace + _StepDelta] … snapshots every 1000 steps (COW pages)
```

* **StepTrace** is the single source of truth for the UI: highlights, insight
  text, beats and flights are all derived from it.
* **Undo** stores a 28-byte register snapshot plus `(address, old byte)` pairs
  per step. **Snapshots** share 4 KB pages copy-on-write, so one costs about
  256 pointers until memory is written.
* **Seek** chooses between undoing step by step and restoring the nearest
  snapshot and re-executing, whichever is shorter.
* **Determinism**: keyboard input is an append-only log with a read index;
  port reads are logged per step and replayed; the clock is injected.

## SOLID in practice

| Principle | Where |
|---|---|
| Single responsibility | Decoder only decodes; `Alu` only computes flags; `TraceRecorder` only records; `PcBios` only services interrupts. |
| Open/closed | New instruction = one `case` in `Cpu.execute` + one method in a family mixin. New BIOS service = one `case`. New device = one `IoDevice`. |
| Liskov | `MemoryView` is honoured by live `Memory` and immutable `MemorySnapshot`. |
| Interface segregation | Services see `ServiceHost` (registers, memory, keyboard, clock), not the whole CPU. Devices see two methods. |
| Dependency inversion | The core depends on `InterruptServices`, `EmuClock`, `IoDevice` and `LogSink` abstractions; the app injects the implementations. |

## Error handling

Errors are **values**, not surprises:

1. Every expected failure is a subclass of `Failure` (`lens_common`) with a
   stable `code` (`loader.com_too_large`, `asm.size_unknown`…), a
   plain-words `message`, an optional `hint`, a `category` and a `severity`.
2. Operations that can fail return `Result<T>` (`Ok` / `Err`). Callers must
   pattern-match; nothing throws across a layer boundary.
3. Things the guest program does wrong are **not** failures of the app: they
   become `EmuNotice`s in the `StepTrace` (divide error, unsupported service,
   missing `$` terminator) and are also logged.
4. A genuine emulator bug inside a step is caught by `Machine.step`, the step is
   rolled back, and `StepFailed(EmulatorFailure)` is returned with the stack
   trace. The machine stays usable.
5. In the apps, uncaught errors are captured at three levels
   (`FlutterError.onError`, `PlatformDispatcher.onError`, the root zone) and
   turned into `UnexpectedFailure`s.

Everything is logged through `Logger` into a `LogSink`. The desktop app's sink
fans out to an in-memory ring buffer and a rolling log file. The
**Diagnostics terminal** (Settings → Diagnostics) shows the buffer live with
filters by level and category, search, expandable stack traces, copy and
export. See `apps/lens_desktop/README.md`.

## Desktop app structure (clean architecture)

```
lib/
  main.dart · bootstrap.dart          error zones, DI composition root
  core/                               DI container, logging sinks, errors
  features/<feature>/
    domain/        entities, repository interfaces, use cases (pure Dart)
    data/          repository implementations (files, isolates)
    presentation/  controllers (ChangeNotifier) + widgets
```

Controllers depend on use cases, use cases on repository *interfaces*; the
composition root wires implementations. State management is the SDK's
`ChangeNotifier` / `ListenableBuilder` (no third-party state package).
