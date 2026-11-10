/// Broad area a failure belongs to. The diagnostics terminal filters on this.
enum FailureCategory {
  /// Assembling source code (syntax, operands, ranges).
  assembler,

  /// Loading a program image into the machine (COM/EXE/BIN/BOOT).
  loader,

  /// The emulated machine itself (invalid state, unsupported service).
  emulator,

  /// Building explanations or beat plans.
  explain,

  /// Reading or writing files, settings and logs.
  storage,

  /// Rendering, layout or animation problems.
  ui,

  /// Live session / network problems.
  sync,

  /// Anything not caught by a more specific handler.
  unexpected,
}

/// How bad a failure is for the user.
enum FailureSeverity {
  /// The user can fix it (bad source line, missing file).
  recoverable,

  /// A feature stopped working, the app keeps running.
  degraded,

  /// The app cannot continue in its current state.
  fatal,
}

/// Base type of every typed error in Lens86.
///
/// Failures are values: they are returned inside a `Result`, logged, and shown
/// in the diagnostics terminal. [code] is stable and greppable
/// (for example `asm.size_unknown`), [message] is written for a person.
abstract class Failure {
  const Failure({
    required this.code,
    required this.message,
    this.category = FailureCategory.unexpected,
    this.severity = FailureSeverity.recoverable,
    this.cause,
    this.stackTrace,
    this.hint,
  });

  /// Stable machine-readable identifier, `area.reason`.
  final String code;

  /// Plain-words description for the user.
  final String message;

  /// Optional suggestion on how to fix it.
  final String? hint;

  final FailureCategory category;
  final FailureSeverity severity;

  /// The underlying exception or error, when one exists.
  final Object? cause;
  final StackTrace? stackTrace;

  @override
  String toString() {
    final buffer = StringBuffer('[$code] $message');
    if (hint != null) buffer.write(' — $hint');
    if (cause != null) buffer.write(' (cause: $cause)');
    return buffer.toString();
  }
}

/// A failure that wraps an exception nobody anticipated.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure({
    required super.message,
    super.cause,
    super.stackTrace,
    super.category,
    super.severity = FailureSeverity.degraded,
    super.code = 'unexpected.exception',
  });

  /// Wraps any thrown object.
  factory UnexpectedFailure.from(
    Object error,
    StackTrace stackTrace, {
    FailureCategory category = FailureCategory.unexpected,
    String? context,
  }) {
    final prefix = context == null ? '' : '$context: ';
    return UnexpectedFailure(
      message: '$prefix${error.runtimeType}: $error',
      cause: error,
      stackTrace: stackTrace,
      category: category,
    );
  }
}
