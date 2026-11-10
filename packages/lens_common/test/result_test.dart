import 'package:lens_common/lens_common.dart';
import 'package:test/test.dart';

final class _TestFailure extends Failure {
  const _TestFailure() : super(code: 'test.fail', message: 'nope');
}

void main() {
  group('Result', () {
    test('map and flatMap pass values through Ok', () {
      const Result<int> start = Ok(2);
      final result = start.map((v) => v * 10).flatMap((v) => Ok('$v'));
      expect(result.valueOrNull, '20');
    });

    test('Err short-circuits', () {
      const Result<int> start = Err(_TestFailure());
      final result = start.map((v) => v + 1);
      expect(result.isErr, isTrue);
      expect(result.failureOrNull?.code, 'test.fail');
    });

    test('guard converts throws into UnexpectedFailure', () {
      final result = Result.guard<int>(
        () => throw StateError('boom'),
        context: 'unit',
      );
      final failure = result.failureOrNull;
      expect(failure, isA<UnexpectedFailure>());
      expect(failure!.message, contains('unit: StateError'));
      expect(failure.stackTrace, isNotNull);
    });
  });

  group('Logger', () {
    test('children share sequence and sink', () {
      final records = <LogRecord>[];
      final sink = _ListSink(records);
      final root = Logger('app', sink: sink, clock: () => DateTime(2026));
      root.info('a');
      root.child('asm').failure(const _TestFailure());
      expect(records.map((r) => r.sequence), [1, 2]);
      expect(records.last.source, 'app.asm');
      expect(records.last.failureCode, 'test.fail');
      expect(records.last.level, LogLevel.warning);
    });
  });
}

final class _ListSink implements LogSink {
  _ListSink(this.records);
  final List<LogRecord> records;
  @override
  void add(LogRecord record) => records.add(record);
}
