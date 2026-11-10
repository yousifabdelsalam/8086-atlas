import 'dart:io';

import 'package:lens_common/lens_common.dart';

import 'log_format.dart';

/// Appends log records to a daily file in the app's log folder and keeps the
/// newest [keepFiles] files. Writing failures never throw into the app; they
/// disable the sink and are reported once through [onBroken].
final class FileLogSink implements LogSink {
  FileLogSink._(this.file, this._sink, this.onBroken);

  final File file;
  IOSink? _sink;
  final void Function(Object error)? onBroken;

  static const keepFiles = 7;

  /// Opens (or creates) today's file in [directory].
  static Result<FileLogSink> open(
    Directory directory, {
    DateTime? now,
    void Function(Object error)? onBroken,
  }) {
    return Result.guard(() {
      directory.createSync(recursive: true);
      final day = now ?? DateTime.now();
      final name = 'lens86-${day.year}${twoDigits(day.month)}${twoDigits(day.day)}.log';
      final file = File('${directory.path}${Platform.pathSeparator}$name');
      _prune(directory, keep: keepFiles);
      return FileLogSink._(file, file.openWrite(mode: FileMode.append), onBroken);
    }, category: FailureCategory.storage, context: 'Opening the log file');
  }

  static String twoDigits(int v) => v.toString().padLeft(2, '0');

  static void _prune(Directory dir, {required int keep}) {
    final logs = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.log'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in logs.skip(keep)) {
      try {
        old.deleteSync();
      } on FileSystemException {
        // A locked old log is not worth failing over.
      }
    }
  }

  @override
  void add(LogRecord record) {
    final sink = _sink;
    if (sink == null || record.level == LogLevel.trace) return;
    try {
      sink.writeln(LogFormat.line(record));
    } catch (error) {
      _sink = null;
      onBroken?.call(error);
    }
  }

  Future<void> close() async {
    final sink = _sink;
    _sink = null;
    await sink?.flush();
    await sink?.close();
  }
}
