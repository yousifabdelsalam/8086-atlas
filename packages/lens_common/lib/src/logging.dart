import 'failure.dart';

/// Severity of a log record, lowest first.
enum LogLevel {
  trace,
  debug,
  info,
  warning,
  error,
  fatal;

  bool operator >=(LogLevel other) => index >= other.index;
}

/// One immutable log entry.
final class LogRecord {
  const LogRecord({
    required this.sequence,
    required this.time,
    required this.level,
    required this.source,
    required this.message,
    this.failureCode,
    this.category,
    this.error,
    this.stackTrace,
    this.context = const {},
  });

  /// Monotonic number, unique for one app run.
  final int sequence;
  final DateTime time;
  final LogLevel level;

  /// Dotted name of the component that logged it, e.g. `desktop.workspace`.
  final String source;
  final String message;

  /// The [Failure.code] when the record was produced from a failure.
  final String? failureCode;
  final FailureCategory? category;
  final Object? error;
  final StackTrace? stackTrace;

  /// Small key/value details (line numbers, step index, file path).
  final Map<String, Object?> context;
}

/// Where log records go. Implementations live in the apps (memory ring buffer,
/// rolling file, stdout). Pure-Dart packages only see this interface.
abstract interface class LogSink {
  void add(LogRecord record);
}

/// A sink that drops everything. Default for libraries and tests.
final class NullLogSink implements LogSink {
  const NullLogSink();

  @override
  void add(LogRecord record) {}
}

/// Fans one record out to several sinks.
final class CompositeLogSink implements LogSink {
  CompositeLogSink(this._sinks);
  final List<LogSink> _sinks;

  @override
  void add(LogRecord record) {
    for (final sink in _sinks) {
      sink.add(record);
    }
  }
}

/// Supplies the wall-clock time for log records. Injected so that tests are
/// deterministic and so the emulator core never reads the clock itself.
typedef LogClock = DateTime Function();

/// A named logger. Create children with [child] to get dotted sources.
final class Logger {
  Logger(String source, {LogSink sink = const NullLogSink(), LogClock? clock})
      : this._(source, sink, clock ?? DateTime.now, _Sequence());

  Logger._(this.source, this._sink, this._clock, this._sequence);

  final String source;
  final LogSink _sink;
  final LogClock _clock;
  final _Sequence _sequence;

  /// A logger whose source is `'$source.$name'` sharing sink and sequence.
  Logger child(String name) =>
      Logger._('$source.$name', _sink, _clock, _sequence);

  void trace(String message, [Map<String, Object?> context = const {}]) =>
      log(LogLevel.trace, message, context: context);

  void debug(String message, [Map<String, Object?> context = const {}]) =>
      log(LogLevel.debug, message, context: context);

  void info(String message, [Map<String, Object?> context = const {}]) =>
      log(LogLevel.info, message, context: context);

  void warning(String message, [Map<String, Object?> context = const {}]) =>
      log(LogLevel.warning, message, context: context);

  void error(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?> context = const {},
  }) =>
      log(
        LogLevel.error,
        message,
        error: error,
        stackTrace: stackTrace,
        context: context,
      );

  /// Logs a typed [Failure] at a level derived from its severity.
  void failure(Failure failure, {Map<String, Object?> context = const {}}) {
    final level = switch (failure.severity) {
      FailureSeverity.recoverable => LogLevel.warning,
      FailureSeverity.degraded => LogLevel.error,
      FailureSeverity.fatal => LogLevel.fatal,
    };
    log(
      level,
      failure.hint == null
          ? failure.message
          : '${failure.message}\nHint: ${failure.hint}',
      failureCode: failure.code,
      category: failure.category,
      error: failure.cause,
      stackTrace: failure.stackTrace,
      context: context,
    );
  }

  void log(
    LogLevel level,
    String message, {
    String? failureCode,
    FailureCategory? category,
    Object? error,
    StackTrace? stackTrace,
    Map<String, Object?> context = const {},
  }) {
    _sink.add(
      LogRecord(
        sequence: _sequence.next(),
        time: _clock(),
        level: level,
        source: source,
        message: message,
        failureCode: failureCode,
        category: category,
        error: error,
        stackTrace: stackTrace,
        context: context,
      ),
    );
  }
}

final class _Sequence {
  int _value = 0;
  int next() => ++_value;
}
