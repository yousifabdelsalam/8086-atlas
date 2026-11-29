import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../domain/emulator_session.dart';

/// Step, back, over, run/pause, reset, breakpoints and keyboard input.
/// Owns the Run loop (a [Ticker], so it pauses when the window is hidden).
final class SessionController extends ChangeNotifier {
  SessionController({required this._session, required this._logger}) {
    _ticker = Ticker(_onTick, debugLabel: 'run');
  }

  final EmulatorSession _session;
  final Logger _logger;
  late final Ticker _ticker;

  bool _running = false;
  double _stepsPerSecond = 2;
  Duration _last = Duration.zero;
  double _budget = 0;
  String? _message;
  static const _sourceCompleted = 'End of program. The last source instruction completed.';

  /// Safety cap for Step Over and Run bursts in one frame.
  static const _maxStepsPerFrame = 5000;

  bool get running => _running;
  bool get loaded => _session.loaded;
  double get stepsPerSecond => _stepsPerSecond;
  String? get message => snapshot.status.state == MachineState.completed ? _sourceCompleted : _message;

  /// The message is a stop or warning (shown in amber), not a success.
  bool get messageIsNotice => snapshot.status.state != MachineState.completed && _notice;
  bool _notice = false;
  LensSnapshot get snapshot => _session.snapshot;
  DataPathPlan? get pathPlan => _session.pathPlan;
  List<JourneyEntry> get journey => _session.journey;
  int get nextLength => _session.nextLength;

  set stepsPerSecond(double v) {
    _stepsPerSecond = v.clamp(0.1, 1000);
    notifyListeners();
  }

  Result<LoadedProgram> load(Assembly assembly, {required String fileName, required String source}) {
    pause();
    final r = _session.load(assembly, fileName: fileName, source: source);
    _message = r.isOk ? null : r.failureOrNull!.message;
    notifyListeners();
    return r;
  }

  void showFailed({required String fileName, required String source, required int errors, CpuModel model = CpuModel.i8086}) {
    pause();
    _session.showFailed(fileName: fileName, source: source, errors: errors, model: model);
    _message = '$errors error${errors == 1 ? '' : 's'}: fix them in the editor (Ctrl+E to retry)';
    notifyListeners();
  }

  /// One instruction. Returns true if something ran.
  bool step() {
    if (!_session.loaded) return false;
    final ok = _apply(_session.step());
    notifyListeners();
    return ok;
  }

  bool _apply(StepOutcome outcome) {
    _notice = false;
    switch (outcome) {
      case StepExecuted():
        final status = _session.snapshot.status;
        _notice = status.state == MachineState.faulted;
        _message = switch (status.state) {
          MachineState.terminated => 'Program ended (exit code ${status.exitCode})',
          MachineState.halted => 'HLT: the CPU stopped',
          MachineState.faulted => _session.snapshot.status.message,
          _ => null,
        };
        return true;
      case StepWaiting():
        _message = 'Waiting for a key: type it now';
        return false;
      case StepStopped(:final status):
        if (status.state == MachineState.completed) {
          _message = null;
          return false;
        }
        _notice = true;
        _message = status.state == MachineState.faulted && status.message != null
            ? status.message
            : 'The program has stopped ($status). Reset to run again.';
        return false;
      case StepFailed(:final failure):
        _message = '${failure.message} (details in Settings → Diagnostics)';
        return false;
    }
  }

  void stepBack() {
    pause();
    if (_session.stepBack()) _message = null;
    notifyListeners();
  }

  /// Runs a CALL / INT / LOOP / REP to completion; otherwise one step.
  void stepOver() {
    pause();
    final mnemonic = _session.nextMnemonic;
    final s = _session.snapshot;
    final overs = {Mnemonic.call, Mnemonic.callFar, Mnemonic.int_, Mnemonic.into};
    if (mnemonic == null || !overs.contains(mnemonic)) {
      step();
      return;
    }
    final targetCs = s.registers.seg(SegReg.cs);
    final targetIp = (s.registers.ip + _session.nextLength) & 0xFFFF;
    final sp = s.registers.get16(Reg16.sp);
    for (var i = 0; i < 1000000; i++) {
      if (!_apply(_session.step())) break;
      final r = _session.snapshot.registers;
      if (r.seg(SegReg.cs) == targetCs && r.ip == targetIp && r.get16(Reg16.sp) >= sp) break;
      if (_session.snapshot.status.isFinal) break;
    }
    notifyListeners();
  }

  void toggleRun() => _running ? pause() : run();

  void run() {
    if (!_session.loaded || _session.snapshot.status.isFinal) return;
    _running = true;
    _last = Duration.zero;
    _budget = 1; // first step immediately
    if (!_ticker.isActive) _ticker.start();
    _logger.debug('Run started', {'stepsPerSecond': _stepsPerSecond});
    notifyListeners();
  }

  void pause() {
    if (!_running) return;
    _running = false;
    if (_ticker.isActive) _ticker.stop();
    notifyListeners();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _budget += dt * _stepsPerSecond;
    var steps = _budget.floor();
    if (steps <= 0) return;
    _budget -= steps;
    steps = steps.clamp(1, _maxStepsPerFrame);
    for (var i = 0; i < steps; i++) {
      if (!_apply(_session.step())) {
        pause();
        break;
      }
      final next = _session.nextLine;
      if (next != null && _session.breakpoints.contains(next)) {
        _message = 'Breakpoint at line $next';
        pause();
        break;
      }
      if (_session.snapshot.status.isFinal) {
        pause();
        break;
      }
    }
    notifyListeners();
  }

  void reset() {
    pause();
    _session.reset();
    _message = null;
    notifyListeners();
  }

  void seek(int step) {
    pause();
    _session.seek(step);
    notifyListeners();
  }

  void toggleBreakpoint(int line) {
    _session.toggleBreakpoint(line);
    notifyListeners();
  }

  /// Keyboard input for the program. If it was waiting, the input
  /// instruction completes right away.
  void pushKey(KeyStroke key) {
    final wasWaiting = _session.snapshot.waitingForKey;
    _session.pushKey(key);
    if (wasWaiting && !_running) {
      step();
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
