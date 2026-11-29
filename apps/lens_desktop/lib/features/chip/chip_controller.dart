import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart';

import '../session/presentation/session_controller.dart';

/// Drives Chip View (key C): which path step of the current instruction is
/// flowing, replays, and seeking from the data journey strip.
final class ChipController extends ChangeNotifier {
  ChipController(this._session) {
    _session.addListener(_sessionChanged);
  }

  final SessionController _session;

  bool _active = false;
  int _step = 0;
  int _replay = 0;
  double _stepsPerSecond = 0.5;

  bool get active => _active;
  int get stepIndex => _step;
  int get replayToken => _replay;
  double get stepsPerSecond => _stepsPerSecond;

  set stepsPerSecond(double value) {
    _stepsPerSecond = value.clamp(0.1, 4);
    notifyListeners();
  }
  DataPathPlan? get plan => _session.pathPlan;
  List<JourneyEntry> get journey => _session.journey;

  void enter() {
    if (_session.running) _session.pause();
    if (plan == null && !_session.step()) return;
    _active = true;
    _step = 0;
    notifyListeners();
  }

  void exit() {
    if (!_active) return;
    _active = false;
    notifyListeners();
  }

  void toggle() => _active ? exit() : enter();

  /// Space / F8: next path step, then the next instruction.
  void next() {
    final steps = plan?.steps.length ?? 0;
    if (_step < steps - 1) {
      _step++;
      notifyListeners();
      return;
    }
    if (_session.step()) {
      _step = 0;
      _replay++;
      notifyListeners();
    }
  }

  void previous() {
    if (_step > 0) {
      _step--;
    } else {
      _session.stepBack();
      _step = ((plan?.steps.length ?? 1) - 1).clamp(0, 99);
    }
    notifyListeners();
  }

  /// Back to the start of the program; Chip View stays open.
  void reset() {
    _session.reset();
    _step = 0;
    _replay++;
    notifyListeners();
  }

  void replay() {
    _step = 0;
    _replay++;
    notifyListeners();
  }

  /// A journey card was clicked: go to that step and replay its flow.
  void select(int step) {
    _session.seek(step);
    _step = 0;
    _replay++;
    notifyListeners();
  }

  void _sessionChanged() {
    // Run mode is too fast to follow on the data path.
    if (_active && _session.running) exit();
    final steps = plan?.steps.length ?? 0;
    if (_step >= steps && steps > 0) _step = steps - 1;
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    super.dispose();
  }
}
