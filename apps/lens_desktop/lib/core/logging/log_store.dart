import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:lens_common/lens_common.dart';

import 'log_format.dart';

/// In-memory ring buffer of every log record, shown live by the diagnostics
/// terminal. Notifications are coalesced to one per frame so a burst of logs
/// (for example during Run) cannot flood the UI.
final class LogStore extends ChangeNotifier implements LogSink {
  LogStore({this.capacity = 5000});

  final int capacity;
  final Queue<LogRecord> _records = Queue();
  final Map<LogLevel, int> _counts = {for (final l in LogLevel.values) l: 0};
  bool _scheduled = false;
  bool _disposed = false;

  /// Errors and fatals since the user last opened the terminal.
  int unseenProblems = 0;

  List<LogRecord> get records => List.unmodifiable(_records);
  int count(LogLevel level) => _counts[level] ?? 0;
  int get total => _records.length;

  @override
  void add(LogRecord record) {
    if (_disposed) return;
    _records.addLast(record);
    _counts[record.level] = (_counts[record.level] ?? 0) + 1;
    if (record.level >= LogLevel.error) unseenProblems++;
    while (_records.length > capacity) {
      final dropped = _records.removeFirst();
      _counts[dropped.level] = (_counts[dropped.level] ?? 1) - 1;
    }
    _schedule();
  }

  void markSeen() {
    if (unseenProblems == 0) return;
    unseenProblems = 0;
    _schedule();
  }

  void clear() {
    _records.clear();
    _counts.updateAll((_, _) => 0);
    unseenProblems = 0;
    _schedule();
  }

  /// Plain-text export of the visible records.
  String export(Iterable<LogRecord> records) => records.map(LogFormat.line).join('\n');

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
