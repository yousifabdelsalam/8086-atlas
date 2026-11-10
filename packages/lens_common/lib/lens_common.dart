/// Shared, dependency-free building blocks used by every Lens86 package.
///
/// * [Result] — explicit success/failure values instead of exceptions that
///   cross layer boundaries.
/// * [Failure] — the base of every typed error, carrying a stable [Failure.code]
///   and a [FailureCategory] so the diagnostics terminal can group and filter.
/// * [Logger] / [LogSink] — a logging contract that pure-Dart packages use
///   without knowing where the records end up (console, file, in-app terminal).
library;

export 'src/failure.dart';
export 'src/logging.dart';
export 'src/result.dart';
