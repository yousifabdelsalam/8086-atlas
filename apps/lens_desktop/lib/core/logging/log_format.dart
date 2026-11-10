import 'package:lens_common/lens_common.dart';

/// One formatting for log lines everywhere (file, export, copy).
abstract final class LogFormat {
  static String time(DateTime t) =>
      '${twoDigits(t.hour)}:${twoDigits(t.minute)}:${twoDigits(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';

  static String twoDigits(int v) => v.toString().padLeft(2, '0');

  static String level(LogLevel l) => l.name.toUpperCase().padRight(7);

  static String line(LogRecord r) {
    final buffer = StringBuffer()
      ..write('${r.time.toIso8601String()} ${level(r.level)} [${r.source}]');
    if (r.failureCode != null) buffer.write(' ${r.failureCode}');
    if (r.category != null) buffer.write(' (${r.category!.name})');
    buffer.write(' ${r.message}');
    if (r.context.isNotEmpty) {
      buffer.write(' {${r.context.entries.map((e) => '${e.key}: ${e.value}').join(', ')}}');
    }
    if (r.error != null) buffer.write('\n  error: ${r.error}');
    if (r.stackTrace != null) {
      buffer.write('\n  ${r.stackTrace.toString().trimRight().replaceAll('\n', '\n  ')}');
    }
    return buffer.toString();
  }
}
