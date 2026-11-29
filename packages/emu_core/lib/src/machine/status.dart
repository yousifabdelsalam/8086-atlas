/// What the machine is doing between steps.
enum MachineState {
  /// Can execute the next instruction.
  ready,

  /// An input service is waiting for a key; stepping does nothing until one
  /// is pushed.
  waitingForKey,

  /// HLT executed.
  halted,

  /// The program ended (INT 20h, INT 21h/4Ch, RET to the PSP).
  terminated,

  /// A fatal condition such as an unhandled divide error.
  faulted,

  /// The teaching session reached the end of its assembled code.
  completed,
}

/// Immutable status value.
final class MachineStatus {
  const MachineStatus._(this.state, {this.exitCode, this.message});

  factory MachineStatus.terminated(int exitCode) =>
      MachineStatus._(MachineState.terminated, exitCode: exitCode);

  factory MachineStatus.faulted(String message) =>
      MachineStatus._(MachineState.faulted, message: message);

  static const ready = MachineStatus._(MachineState.ready);
  static const halted = MachineStatus._(MachineState.halted);
  static const waitingForKey = MachineStatus._(MachineState.waitingForKey);
  static const completed = MachineStatus._(MachineState.completed);

  final MachineState state;
  final int? exitCode;
  final String? message;

  /// True when no further instruction will run without going back or resetting.
  bool get isFinal =>
      state == MachineState.terminated ||
      state == MachineState.faulted ||
      state == MachineState.halted ||
      state == MachineState.completed;

  @override
  bool operator ==(Object other) =>
      other is MachineStatus &&
      other.state == state &&
      other.exitCode == exitCode &&
      other.message == message;

  @override
  int get hashCode => Object.hash(state, exitCode, message);

  @override
  String toString() => switch (state) {
        MachineState.terminated => 'terminated (exit code $exitCode)',
        MachineState.faulted => 'faulted: $message',
        _ => state.name,
      };
}
