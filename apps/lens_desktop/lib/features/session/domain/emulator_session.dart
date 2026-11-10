import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

/// The running program as the presentation layer sees it. Implemented by
/// `MachineSession`; tests can substitute a fake.
abstract interface class EmulatorSession {
  /// Loads an assembled program (resets everything).
  Result<LoadedProgram> load(Assembly assembly, {required String fileName, required String source});

  /// Shows the source of a program that failed to assemble.
  void showFailed({required String fileName, required String source, required int errors});

  bool get loaded;
  StepOutcome step();
  bool stepBack();
  int seek(int step);
  void reset();
  void pushKey(KeyStroke key);

  /// Builds the current [LensSnapshot] (cached until something changes).
  LensSnapshot get snapshot;

  /// Length in bytes of the instruction at CS:IP.
  int get nextLength;

  /// Mnemonic of the instruction at CS:IP.
  Mnemonic? get nextMnemonic;

  /// Source line of CS:IP.
  int? get nextLine;

  Set<int> get breakpoints;
  void toggleBreakpoint(int line);
}
