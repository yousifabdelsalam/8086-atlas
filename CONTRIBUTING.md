# Contributing to 8086 Atlas

Thank you for helping. Corrections from instructors and students are the most
valuable contributions: if the app shows something that differs from the
Intel manuals or from a real CPU, please open an issue with the program, the
step, what the app shows and what you expected.

## Ground rules

* **Accuracy first.** Every change to the emulator or the assembler needs a
  test that pins the exact bytes, register values or flags (see
  `packages/emu_explain/test/instruction_audit_test.dart` for the pattern).
* **The core stays pure Dart.** Nothing under `packages/emu_*` or
  `packages/lens_common` may import Flutter, read the clock or use randomness;
  the same core runs on Windows, in the browser and in `dart test`.
* **Dependencies point down only** (app → lens_ui → emu_explain → emu_asm /
  emu_core → lens_common). New third-party packages need a one-line reason in
  `docs/DEPENDENCIES.md`.
* **Offline.** No network access, telemetry or update checks.
* **64-bit values are BigInt** wherever they can exceed 53 bits; JavaScript
  has no 64-bit integers.

## Before you send a change

```bash
dart analyze                     # must report no issues
cd packages/emu_core && dart test   # and in packages/emu_asm, packages/emu_explain
cd apps/lens_desktop && flutter test
```

Golden (screenshot) tests live in `apps/lens_desktop/test/goldens/`. If a
visual change is intended, run `flutter test --update-goldens`, look at the
new images, and say in the change why they moved.

Code is formatted with `dart format -l 140`. Keep comments about *why*, not
*what*; record lasting design choices in `docs/DECISIONS.md`.

## Adding an instruction

1. Decoder: one `case` in `packages/emu_core/lib/src/cpu/decoder.dart`
   (or `decoder64.dart` for 64-bit mode).
2. Executor: one `case` in `Cpu.execute` and a method in the matching family
   mixin under `cpu/ops/`.
3. Assembler: `packages/emu_asm/lib/src/encoder.dart` (or `encoder64.dart`).
4. Explanation: its family in `emu_explain/lib/src/facts.dart`, texts in
   `l10n/strings_en.dart`.
5. Tests: exact encoding, result, and an audit case so its explanation and
   animations are checked too.
