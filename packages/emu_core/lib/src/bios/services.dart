import '../cpu/registers.dart';
import '../trace/step_trace.dart';
import 'clock.dart';
import 'keyboard.dart';

/// Where the default interrupt handlers live. Each IVT entry n points at
/// `stubSegment:(stubOffset + n)`, a one-byte IRET. When the CPU executes
/// `INT n` and the vector still points at its stub, the machine runs the
/// service natively (in Dart) instead of jumping there.
abstract final class BiosLayout {
  static const stubSegment = 0xF000;
  static const stubOffset = 0x1000;
  static const iretOpcode = 0xCF;

  /// BIOS data area (segment 0040h).
  static const bdaSegment = 0x0040;
  static const bdaVideoMode = 0x49;
  static const bdaColumns = 0x4A;
  static const bdaCursorPos = 0x50; // column, row for page 0
  static const bdaCursorShape = 0x60;
  static const bdaActivePage = 0x62;

  /// Colour text video memory.
  static const videoSegment = 0xB800;
  static const columns = 80;
  static const rows = 25;
  static const defaultAttribute = 0x07;
}

/// What a native service can do to the machine. Every change goes through
/// this interface so it is traced (and undoable) like CPU work.
abstract interface class ServiceHost {
  int reg16(Reg16 register);
  void setReg16(Reg16 register, int value);
  int reg8(Reg8 register);
  void setReg8(Reg8 register, int value);
  int seg(SegReg register);

  int read8(int segment, int offset);
  void write8(int segment, int offset, int value);

  /// Sets a flag in the FLAGS image that IRET restores.
  void setReturnFlag(int mask, {required bool on});

  KeyboardQueue get keyboard;
  EmuClock get clock;

  /// Ends the program with [exitCode].
  void terminate(int exitCode);

  /// Stops execution like HLT (INT 3, the breakpoint emu8086 stops at).
  void stop();

  /// Stops the machine with a fatal error.
  void fault(String code, String message);

  void notice(EmuNotice notice);
}

/// Outcome of a native service.
sealed class ServiceOutcome {
  const ServiceOutcome(this.call);
  final ServiceCall call;
}

/// The service finished.
final class ServiceDone extends ServiceOutcome {
  const ServiceDone(super.call);
}

/// The service needs a key that is not there yet. The machine rolls the whole
/// step back and waits.
final class ServiceNeedsKey extends ServiceOutcome {
  const ServiceNeedsKey(super.call);
}

/// The BIOS/DOS services implemented in Dart.
abstract interface class InterruptServices {
  /// Whether [vector] has a native implementation.
  bool handles(int vector);

  ServiceOutcome service(int vector, ServiceHost host);
}
