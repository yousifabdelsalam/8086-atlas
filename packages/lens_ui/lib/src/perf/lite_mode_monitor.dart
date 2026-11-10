import 'package:flutter/scheduler.dart';

/// Switches Lite mode on when frames stay slower than [budget] for [window]
/// (brief: 20 ms for 2 s). Only watches while [start]ed.
final class LiteModeMonitor {
  LiteModeMonitor({
    required this.onSlow,
    this.budget = const Duration(milliseconds: 20),
    this.window = const Duration(seconds: 2),
  });

  final void Function(Duration averageFrame) onSlow;
  final Duration budget;
  final Duration window;

  bool _running = false;
  Duration _slowFor = Duration.zero;
  final List<Duration> _recent = [];

  void start() {
    if (_running) return;
    _running = true;
    _slowFor = Duration.zero;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_running) return;
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final total = t.totalSpan;
      _recent.add(total);
      if (_recent.length > 120) _recent.removeAt(0);
      if (total > budget) {
        _slowFor += total;
      } else {
        _slowFor = Duration.zero;
      }
    }
    if (_slowFor >= window) {
      final avg = _recent.fold(Duration.zero, (a, b) => a + b) ~/ _recent.length;
      _slowFor = Duration.zero;
      stop();
      onSlow(avg);
    }
  }
}
