import 'failure.dart';

/// The outcome of an operation that can fail in an expected way.
///
/// Use pattern matching:
/// ```dart
/// switch (result) {
///   case Ok(:final value): ...
///   case Err(:final failure): ...
/// }
/// ```
sealed class Result<T> {
  const Result();

  /// Runs [body] and turns any thrown object into an [Err] with an
  /// [UnexpectedFailure]. Use at boundaries where third-party code may throw.
  static Result<T> guard<T>(
    T Function() body, {
    FailureCategory category = FailureCategory.unexpected,
    String? context,
  }) {
    try {
      return Ok(body());
    } catch (error, stackTrace) {
      return Err(
        UnexpectedFailure.from(
          error,
          stackTrace,
          category: category,
          context: context,
        ),
      );
    }
  }

  /// Async version of [guard].
  static Future<Result<T>> guardAsync<T>(
    Future<T> Function() body, {
    FailureCategory category = FailureCategory.unexpected,
    String? context,
  }) async {
    try {
      return Ok(await body());
    } catch (error, stackTrace) {
      return Err(
        UnexpectedFailure.from(
          error,
          stackTrace,
          category: category,
          context: context,
        ),
      );
    }
  }

  bool get isOk => this is Ok<T>;
  bool get isErr => this is Err<T>;

  /// The value, or `null` when this is an [Err].
  T? get valueOrNull => switch (this) {
        Ok(:final value) => value,
        Err() => null,
      };

  /// The failure, or `null` when this is an [Ok].
  Failure? get failureOrNull => switch (this) {
        Ok() => null,
        Err(:final failure) => failure,
      };

  /// Transforms the success value.
  Result<R> map<R>(R Function(T value) transform) => switch (this) {
        Ok(:final value) => Ok(transform(value)),
        Err(:final failure) => Err(failure),
      };

  /// Chains another fallible step.
  Result<R> flatMap<R>(Result<R> Function(T value) next) => switch (this) {
        Ok(:final value) => next(value),
        Err(:final failure) => Err(failure),
      };

  /// Collapses both cases into one value.
  R fold<R>(R Function(T value) onOk, R Function(Failure failure) onErr) =>
      switch (this) {
        Ok(:final value) => onOk(value),
        Err(:final failure) => onErr(failure),
      };
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);
  final T value;

  @override
  String toString() => 'Ok($value)';
}

final class Err<T> extends Result<T> {
  const Err(this.failure);
  final Failure failure;

  @override
  String toString() => 'Err($failure)';
}
