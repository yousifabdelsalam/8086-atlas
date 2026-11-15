import 'package:emu_asm/emu_asm.dart';
import 'package:emu_core/emu_core.dart';
import 'package:emu_devices/emu_devices.dart';
import 'package:emu_explain/emu_explain.dart';
import 'package:lens_common/lens_common.dart';
import 'package:lens_ui/lens_ui.dart';

import '../domain/emulator_session.dart';
import 'program_info_mapper.dart';

/// [EmulatorSession] on top of `emu_core`'s [Machine] and `emu_explain`.
final class MachineSession implements EmulatorSession {
  MachineSession({required Logger logger, this.dryRunLimit = 20000}) : _logger = logger {
    _machine = Machine(logger: logger.child('emu'), config: _config);
  }

  final Logger _logger;

  /// Explanations are kept for the last 20 000 steps (undo data is kept for
  /// all of them): enough for any lecture and light on a 2 GB machine.
  static const _config = MachineConfig(traceRetention: 20000);

  /// How far back the stack notes look for the push that wrote a word.
  static const _noteScan = 3000;

  /// Steps run ahead at load time to know the program's total ("step 4 / 11").
  final int dryRunLimit;

  late Machine _machine;
  ProgramInfo _program = ProgramInfo.empty;
  Explainer _explainer = const Explainer();
  int? _total;
  bool _loaded = false;
  LoadedProgram? _image;
  final Set<int> _breakpoints = {};
  LensSnapshot? _cache;
  int _revision = 0;
  StepTrace? _explainedTrace;
  (Insight, BeatPlan)? _explained;
  DataPathPlanner _planner = const DataPathPlanner();
  StepTrace? _plannedTrace;
  DataPathPlan? _plan;

  /// Journey cards of the whole program from the load-time dry run.
  List<JourneyEntry> _plannedJourney = const [];
  final Map<int, JourneyEntry?> _pastJourney = {};

  /// Journey cards kept from the dry run (enough for any lecture program).
  static const journeyLimit = 500;

  @override
  bool get loaded => _loaded;

  @override
  Set<int> get breakpoints => Set.unmodifiable(_breakpoints);

  @override
  Result<LoadedProgram> load(Assembly assembly, {required String fileName, required String source}) {
    final devices = [for (final name in assembly.options.devices) ?DeviceCatalog.create(name)];
    _machine = Machine(logger: _logger.child('emu'), devices: devices, config: _config);
    final result = _machine.load(assembly.toProgramImage());
    switch (result) {
      case Err(:final failure):
        _logger.failure(failure);
        _loaded = false;
      case Ok(:final value):
        _image = value;
        _program = ProgramInfoMapper.map(
          assembly: assembly,
          loaded: value,
          fileName: fileName,
          sourceText: source,
          initialSp: _machine.registers.get16(Reg16.sp),
        );
        _explainer = Explainer(context: ProgramExplainContext(_program));
        _planner = DataPathPlanner(context: ProgramExplainContext(_program));
        _pastJourney.clear();
        _breakpoints.removeWhere((l) => !_program.rows.any((r) => r.line == l && r.offset != null));
        _loaded = true;
        _endLogged = false;
        _total = _dryRun(assembly);
    }
    _invalidate();
    return result;
  }

  /// Runs a copy of the program without input to count its steps and to
  /// collect the journey cards of steps not yet run ("LATER").
  int? _dryRun(Assembly assembly) {
    final probe = Machine(config: const MachineConfig(traceRetention: 1));
    final cards = <JourneyEntry>[];
    _plannedJourney = cards;
    if (probe.load(assembly.toProgramImage()).isErr) return null;
    for (var i = 0; i < dryRunLimit; i++) {
      final r = probe.registers;
      if (!_canExecuteAt(r.seg(SegReg.cs), r.ip)) return probe.stepIndex;
      final o = probe.step();
      if (o is StepStopped) return probe.stepIndex;
      if (o is! StepExecuted) return null;
      if (cards.length < journeyLimit) {
        final card = Result.guard(() => _planner.journey(o.trace), category: FailureCategory.explain).valueOrNull;
        if (card != null) cards.add(card);
      }
      if (probe.status.isFinal) return probe.stepIndex;
    }
    return null;
  }

  @override
  DataPathPlan? get pathPlan {
    final trace = _machine.lastTrace;
    if (trace == null) return null;
    if (!identical(trace, _plannedTrace)) {
      _plannedTrace = trace;
      final r = Result.guard(
        () => _planner.plan(trace),
        category: FailureCategory.explain,
        context: 'Chip View plan for ${trace.decoded.text}',
      );
      if (r case Err(:final failure)) _logger.failure(failure);
      _plan = r.valueOrNull;
    }
    return _plan;
  }

  @override
  List<JourneyEntry> get journey {
    final now = _machine.stepIndex;
    final past = <JourneyEntry>[];
    for (final trace in _machine.traces) {
      final card = _pastJourney.putIfAbsent(trace.stepIndex, () => Result.guard(() => _planner.journey(trace)).valueOrNull);
      if (card != null) past.add(card);
    }
    return [...past, ..._plannedJourney.where((c) => c.step > now)];
  }

  @override
  void showFailed({required String fileName, required String source, required int errors}) {
    _machine = Machine(logger: _logger.child('emu'), config: _config);
    _program = ProgramInfoMapper.failed(fileName, source, errors);
    _explainer = const Explainer();
    _planner = const DataPathPlanner();
    _plannedJourney = const [];
    _pastJourney.clear();
    _loaded = false;
    _total = null;
    _invalidate();
  }

  /// The end-of-program note was logged for the loaded program.
  bool _endLogged = false;

  /// True when CS:IP is inside the program's code, its PSP (where a final
  /// RET lands on INT 20h), or a BIOS stub. Anything else means the CPU ran
  /// past the last instruction into data or empty memory.
  bool _canExecuteAt(int cs, int ip) {
    final phys = physicalAddress(cs, ip);
    for (final r in _program.regions) {
      if (r.isCode && r.contains(phys)) return true;
    }
    final psp = _image?.pspSegment;
    if (psp != null && phys >= psp << 4 && phys < (psp << 4) + 0x100) return true;
    return cs == BiosLayout.stubSegment;
  }

  @override
  StepOutcome step() {
    if (!_loaded) return StepStopped(_machine.status);
    final r = _machine.registers;
    if (_machine.status.state == MachineState.ready && !_canExecuteAt(r.seg(SegReg.cs), r.ip)) {
      final next = _machine.peekNext().text;
      final message =
          'End of program: the last instruction has run. There is no RET, so the CPU would carry on into '
          '${Fmt.segOff(r.seg(SegReg.cs), r.ip)} and run whatever is there ($next). End programs with RET (COM) '
          'or MOV AH, 4Ch then INT 21h.';
      // A teaching moment, not an error: logged once per program.
      if (!_endLogged) {
        _endLogged = true;
        _logger.log(
          LogLevel.info,
          message,
          failureCode: 'emu.ran_off_end',
          category: FailureCategory.emulator,
          context: {'step': _machine.stepIndex},
        );
      }
      return StepStopped(MachineStatus.faulted(message));
    }
    final o = _machine.step();
    _invalidate();
    return o;
  }

  @override
  bool stepBack() {
    final ok = _machine.stepBack();
    if (ok) _invalidate();
    return ok;
  }

  @override
  int seek(int step) {
    final reached = _machine.seek(step);
    _invalidate();
    return reached;
  }

  @override
  void reset() {
    _machine.seek(0);
    _invalidate();
  }

  @override
  void pushKey(KeyStroke key) {
    _machine.pushKey(key);
    _invalidate();
  }

  @override
  void toggleBreakpoint(int line) {
    if (!_breakpoints.remove(line)) _breakpoints.add(line);
    _invalidate();
  }

  @override
  int get nextLength => _loaded ? _machine.peekNext().length : 1;

  @override
  Mnemonic? get nextMnemonic => _loaded ? _machine.peekNext().mnemonic : null;

  @override
  int? get nextLine {
    final r = _machine.registers;
    return _program.lineOf?.call(r.seg(SegReg.cs), r.ip);
  }

  void _invalidate() {
    _cache = null;
    _revision++;
  }

  @override
  LensSnapshot get snapshot => _cache ??= _build();

  LensSnapshot _build() {
    final trace = _machine.lastTrace;
    if (!identical(trace, _explainedTrace)) {
      _explainedTrace = trace;
      _explained = trace == null ? null : _explain(trace);
    }
    final regs = _machine.registers;
    return LensSnapshot(
      program: _program,
      registers: regs,
      memory: _machine.memory,
      status: _machine.status,
      stepIndex: _machine.stepIndex,
      totalSteps: _total,
      trace: trace,
      insight: _explained?.$1,
      plan: _explained?.$2,
      nextInstruction: _loaded && !_machine.status.isFinal ? _machine.peekNext().text : null,
      ranLine: trace == null ? null : _program.lineOf?.call(trace.csBefore, trace.ipBefore),
      nextLine: _loaded && !_machine.status.isFinal ? nextLine : null,
      breakpoints: Set.unmodifiable(_breakpoints),
      revision: _revision,
      stackNotes: _stackNotes(regs),
    );
  }

  /// What each word in use on the stack is: the latest push that wrote it,
  /// found by walking back through the recent steps.
  Map<int, StackNote> _stackNotes(RegisterSnapshot regs) {
    final sp = regs.get16(Reg16.sp);
    final bottom = _program.stackBottom;
    if (!_loaded || sp > bottom || (bottom - sp) ~/ 2 > 256) return const {};
    final wanted = <int>{for (var o = sp; o <= bottom; o += 2) o};
    // A COM program's oldest word (0000, return to DOS) is put there by the
    // loader, not by an instruction.
    if (_image?.format == ProgramFormat.com) wanted.remove(bottom);
    final notes = <int, StackNote>{};
    final last = _machine.stepIndex;
    for (var i = last; i >= 1 && i > last - _noteScan && wanted.isNotEmpty; i--) {
      final trace = _machine.traceAt(i);
      final ops = trace?.stack?.ops;
      if (trace == null || ops == null) continue;
      for (final op in ops.reversed) {
        if (op.isPush && wanted.remove(op.spAfter)) {
          notes[op.spAfter] = StackNote(instruction: trace.decoded.text, reason: op.reason, step: i);
        }
      }
    }
    return notes;
  }

  /// Explanations never break the session: a bug there is logged and the
  /// step is shown without them.
  (Insight, BeatPlan)? _explain(StepTrace trace) {
    final r = Result.guard(() => _explainer.explain(trace), category: FailureCategory.explain, context: 'Explaining ${trace.decoded.text}');
    switch (r) {
      case Ok(:final value):
        return value;
      case Err(:final failure):
        _logger.failure(failure, context: {'step': trace.stepIndex});
        return null;
    }
  }
}
