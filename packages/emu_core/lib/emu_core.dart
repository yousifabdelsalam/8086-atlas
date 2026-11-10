/// Pure-Dart 8086 emulator core for Lens86.
///
/// Start with [Machine]: load a [ProgramImage], call [Machine.step] and read
/// the returned [StepTrace]. No Flutter, no clock, no randomness: the same
/// program and inputs always produce the same state.
library;

export 'src/bios/clock.dart';
export 'src/bios/keyboard.dart';
export 'src/bios/pc_bios.dart';
export 'src/bios/services.dart' show BiosLayout, InterruptServices, ServiceHost,
    ServiceOutcome, ServiceDone, ServiceNeedsKey;
export 'src/bios/text_screen.dart';
export 'src/cpu/alu.dart' show Alu;
export 'src/cpu/decoder.dart';
export 'src/cpu/instruction.dart';
export 'src/cpu/registers.dart';
export 'src/io/io.dart';
export 'src/loader/program_image.dart';
export 'src/machine/machine.dart';
export 'src/machine/status.dart';
export 'src/memory/memory.dart';
export 'src/trace/step_trace.dart';
