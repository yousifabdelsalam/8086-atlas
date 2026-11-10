import 'dart:async';

import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart';
import 'package:lens_ui/lens_ui.dart';

import '../session/presentation/session_controller.dart';

/// Drives Stage Mode: which beat is lit, the motion level, Auto pacing.
/// The doctor controls the pace; one movement at a time.
final class StageController extends ChangeNotifier {
  StageController(this._session) {
    _session.addListener(sessionChanged);
  }

  final SessionController _session;

  bool _active = false;
  int _beat = 0;
  int _replay = 0;
  MotionLevel _motion = MotionLevel.full;
  bool _auto = false;
  Timer? _timer;

  /// Stage Mode turns itself off above this Run speed.
  static const maxStepsPerSecond = 4.0;

  bool get active => _active;
  int get beatIndex => _beat;
  int get replayToken => _replay;
  MotionLevel get motion => _motion;
  bool get auto => _auto;

  /// Beats for the current step at the current motion level.
  List<Beat> get beats {
    final plan = _session.snapshot.plan;
    if (plan == null) return const [];
    return _motion == MotionLevel.quick ? plan.quick : plan.beats;
  }

  /// [reducedMotion] follows the OS setting: Quick with no flights.
  void enter({bool reducedMotion = false}) {
    if (_session.running) _session.pause();
    if (_session.snapshot.plan == null && !_session.step()) return;
    _active = true;
    _beat = 0;
    if (reducedMotion) _motion = MotionLevel.quick;
    notifyListeners();
  }

  void exit() {
    _active = false;
    _setAuto(false);
    notifyListeners();
  }

  void toggle({bool reducedMotion = false}) => _active ? exit() : enter(reducedMotion: reducedMotion);

  /// Space / F8: next beat, or the next instruction after the last beat.
  void next() {
    if (!_active) return;
    if (_beat < beats.length - 1) {
      _beat++;
    } else if (_session.step()) {
      _beat = 0;
    } else {
      _setAuto(false);
    }
    notifyListeners();
  }

  void previous() {
    if (!_active) return;
    if (_beat > 0) {
      _beat--;
    } else {
      _session.stepBack();
      _beat = (beats.length - 1).clamp(0, 99);
    }
    notifyListeners();
  }

  void replay() {
    _replay++;
    notifyListeners();
  }

  void setMotion(MotionLevel m) {
    _motion = m;
    _beat = 0;
    notifyListeners();
  }

  void toggleAuto() => _setAuto(!_auto);

  void _setAuto(bool on) {
    _auto = on;
    _timer?.cancel();
    _timer = on
        ? Timer.periodic(Duration(milliseconds: (1800 / _session.stepsPerSecond.clamp(0.5, 4)).round()), (_) => next())
        : null;
    notifyListeners();
  }

  /// Called when the session changes (Run, speed): Stage Mode stops in Run
  /// mode and above 4 steps/s.
  void sessionChanged() {
    if (_active && _session.running && !_auto) exit();
  }

  /// Run speed allows Stage Mode (Auto pacing included).
  bool get speedAllowsStage => _session.stepsPerSecond <= maxStepsPerSecond;

  @override
  void dispose() {
    _timer?.cancel();
    _session.removeListener(sessionChanged);
    super.dispose();
  }
}
