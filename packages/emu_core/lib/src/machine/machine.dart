import 'dart:typed_data';

import 'package:lens_common/lens_common.dart';

import '../bios/clock.dart';
import '../bios/keyboard.dart';
import '../bios/pc_bios.dart';
import '../bios/services.dart';
import '../cpu/cpu.dart';
import '../cpu/cpu_core.dart';
import '../cpu/decoder.dart';
import '../cpu/instruction.dart';
import '../cpu/registers.dart';
import '../io/io.dart';
import '../loader/program_image.dart';
import '../memory/memory.dart';
import '../trace/step_trace.dart';
import '../trace/trace_recorder.dart';
import 'state_hash.dart';
import 'status.dart';

/// Tunables for history and seeking.
final class MachineConfig {
  const MachineConfig({this.snapshotInterval = 1000, this.traceRetention = 200000});

  /// A full (copy-on-write) snapshot is kept every this many steps.
  final int snapshotInterval;

  /// Traces older than this many steps are dropped (their undo data stays).
  final int traceRetention;
}

/// Result of [Machine.step].
sealed class StepOutcome {
  const StepOutcome();
}

/// One instruction ran.
final class StepExecuted extends StepOutcome {
  const StepExecuted(this.trace);
  final StepTrace trace;
}

/// The instruction needs a key; nothing changed. Push a key and step again.
final class StepWaiting extends StepOutcome {
  const StepWaiting(this.call);
  final ServiceCall call;
}

/// The machine is halted, terminated or faulted.
final class StepStopped extends StepOutcome {
  const StepStopped(this.status);
  final MachineStatus status;
}

/// An internal emulator bug. The step was rolled back.
final class StepFailed extends StepOutcome {
  const StepFailed(this.failure);
  final Failure failure;
}

/// Failure raised by the emulator itself (never by the guest program).
final class EmulatorFailure extends Failure {
  const EmulatorFailure({
    required super.code,
    required super.message,
    super.cause,
    super.stackTrace,
    super.severity = FailureSeverity.degraded,
  }) : super(category: FailureCategory.emulator);
}

/// The emulated PC: CPU, 1 MB memory, ports, keyboard and BIOS services,
/// with unlimited step-back and seeking.
final class Machine {
  Machine({
    InterruptServices services = const PcBios(),
    EmuClock clock = const FixedClock(),
    List<IoDevice> devices = const [],
    this.config = const MachineConfig(),
    this.model = CpuModel.i8086,
    Logger? logger,
  }) : _ports = PortBus(devices),
       _logger = logger ?? Logger('emu_core') {
    _cpu = Cpu(regs: _regs, memory: _memory, ports: _ports, services: services, keyboard: keyboard, clock: clock, portReader: _readPort);
    reset();
  }

  final MachineConfig config;
  final CpuModel model;
  final Logger _logger;
  late final CpuRegisters _regs = CpuRegisters(model: model);
  final Memory _memory = Memory();
  final PortBus _ports;
  final KeyboardQueue keyboard = KeyboardQueue();
  late final Decoder _decoder = Decoder(model: model);
  late final Cpu _cpu;

  MachineStatus _status = MachineStatus.ready;
  int _stepIndex = 0;
  LoadedProgram? _program;

  final List<_HistoryEntry> _history = [];
  final Map<int, _Snapshot> _snapshots = {};
  final Map<int, List<int>> _portInputLog = {};
  List<int>? _replayPorts;
  int _replayCursor = 0;
  final List<int> _currentPortReads = [];

  // --------------------------------------------------------------- queries

  RegisterSnapshot get registers => _regs.snapshot();
  MemoryView get memory => _memory;
  PortBus get ports => _ports;
  MachineStatus get status => _status;
  LoadedProgram? get program => _program;

  /// Number of steps executed so far (0 after load).
  int get stepIndex => _stepIndex;

  /// The most recent trace, if it is still retained.
  StepTrace? get lastTrace => _history.isEmpty ? null : _history.last.trace;

  /// Trace of step [index] (1-based), if retained.
  StepTrace? traceAt(int index) => index < 1 || index > _history.length ? null : _history[index - 1].trace;

  /// All retained traces, oldest first.
  Iterable<StepTrace> get traces => _history.map((e) => e.trace).whereType<StepTrace>();

  /// Decodes the instruction at CS:IP without executing it.
  DecodedInstruction peekNext() => _decoder.decode(_memory, _regs.seg(SegReg.cs), _regs.ip);

  /// Decodes any address (disassembly views).
  DecodedInstruction decodeAt(int segment, int offset) => _decoder.decode(_memory, segment, offset);

  String stateHash() => computeStateHash(
    registers: _regs.snapshot(),
    memory: _memory,
    ports: _ports.snapshot(),
    keyboardIndex: keyboard.readIndex,
    status: _status,
  );

  // ---------------------------------------------------------------- setup

  /// Power-on state: empty RAM, IVT pointing at the BIOS stubs, text mode 3.
  void reset() {
    _memory.clear();
    _regs.restore(CpuRegisters(model: model).snapshot());
    _ports.reset();
    keyboard.reset();
    _history.clear();
    _snapshots.clear();
    _portInputLog.clear();
    _status = MachineStatus.ready;
    _stepIndex = 0;
    _program = null;

    for (var v = 0; v < 256; v++) {
      final off = BiosLayout.stubOffset + v;
      _memory
        ..write8(v * 4, off & 0xFF)
        ..write8(v * 4 + 1, off >> 8)
        ..write8(v * 4 + 2, BiosLayout.stubSegment & 0xFF)
        ..write8(v * 4 + 3, BiosLayout.stubSegment >> 8)
        ..write8(physicalAddress(BiosLayout.stubSegment, off), BiosLayout.iretOpcode);
    }
    void bda(int offset, int value) => _memory.write8(physicalAddress(BiosLayout.bdaSegment, offset), value);
    bda(BiosLayout.bdaVideoMode, 0x03);
    bda(BiosLayout.bdaColumns, BiosLayout.columns);
    bda(BiosLayout.bdaCursorShape, 0x07);
    bda(BiosLayout.bdaCursorShape + 1, 0x06);
    for (var i = 0; i < BiosLayout.columns * BiosLayout.rows; i++) {
      final p = physicalAddress(BiosLayout.videoSegment, i * 2);
      _memory
        ..write8(p, 0x20)
        ..write8(p + 1, BiosLayout.defaultAttribute);
    }
    _regs.flags = 0;
    _snapshots[0] = _takeSnapshot();
  }

  /// Resets the machine and loads [image].
  Result<LoadedProgram> load(ProgramImage image) {
    reset();
    final result = switch (image) {
      ComImage() => _loadCom(image),
      ExeImage() => _loadExe(image),
      BinImage() => _loadBin(image),
      BootImage() => _loadBoot(image),
    };
    if (result case Ok(:final value)) {
      _program = value;
      _snapshots[0] = _takeSnapshot();
      _logger.info('Loaded ${value.format.name.toUpperCase()} program', {
        'size': value.size,
        'entry':
            '${hexText(value.entrySegment, pad: 4)}:'
            '${hexText(value.entryOffset, pad: 4)}',
      });
    }
    return result;
  }

  void _setSegments(int seg) {
    for (final s in SegReg.values) {
      _regs.setSeg(s, seg);
    }
  }

  void _writePsp(int seg) {
    final psp = physicalAddress(seg, 0);
    _memory
      ..write8(psp, 0xCD) // INT 20h
      ..write8(psp + 1, 0x20)
      ..write8(psp + 2, 0x00) // top of memory: A000h
      ..write8(psp + 3, 0xA0)
      ..write8(psp + 0x80, 0x00) // empty command tail
      ..write8(psp + 0x81, 0x0D);
  }

  Result<LoadedProgram> _loadCom(ComImage image) {
    if (image.bytes.length > ComImage.maxSize) {
      return Err(
        LoadFailure(
          code: 'loader.com_too_large',
          message:
              'A COM program must fit in one 64 KB segment '
              '(${image.bytes.length} bytes is too many).',
          hint: 'Use #make_EXE# for bigger programs.',
        ),
      );
    }
    final seg = image.loadSegment;
    _writePsp(seg);
    _memory.writeRange(physicalAddress(seg, 0x100), image.bytes);
    _setSegments(seg);
    _regs
      ..ip = 0x100
      ..set16(Reg16.sp, 0xFFFE)
      ..flags = Flag.ifl;
    if (model.is64) {
      // 64-bit mode: a flat program space; RSP 8-aligned with a qword 0 on
      // top, so a final RET returns to 0 (INT 20h) like a COM program.
      _regs.set64(Reg16.sp, BigInt.from(0xFFF8));
    }
    // A word 0000h on the stack: a final RET jumps to PSP:0000 (INT 20h).
    _memory
      ..write8(physicalAddress(seg, 0xFFFE), 0)
      ..write8(physicalAddress(seg, 0xFFFF), 0);
    return Ok(
      LoadedProgram(
        format: ProgramFormat.com,
        entrySegment: seg,
        entryOffset: 0x100,
        loadSegment: seg,
        loadOffset: 0x100,
        size: image.bytes.length,
        pspSegment: seg,
      ),
    );
  }

  Result<LoadedProgram> _loadExe(ExeImage image) {
    if (model.is64) {
      return Err(
        LoadFailure(
          code: 'loader.x64_flat',
          message: '64-bit mode uses one flat address space: build the program as a flat (COM-style) program, without segments.',
          hint: 'Remove #make_EXE#, .MODEL and SEGMENT, and start with ORG 100h.',
        ),
      );
    }
    return MzHeader.parse(image.bytes).map((header) {
      final psp = image.pspSegment;
      final start = (psp + 0x10) & 0xFFFF;
      _writePsp(psp);
      final module = Uint8List.sublistView(image.bytes, header.headerBytes, header.headerBytes + header.moduleSize);
      _memory.writeRange(physicalAddress(start, 0), module);
      for (final (off, seg) in header.relocations) {
        final at = (start + seg) & 0xFFFF;
        final value = _memory.read16(at, off);
        final fixed = (value + start) & 0xFFFF;
        _memory
          ..write8(physicalAddress(at, off), fixed & 0xFF)
          ..write8(physicalAddress(at, off + 1), fixed >> 8);
      }
      _regs
        ..setSeg(SegReg.cs, header.initialCs + start)
        ..ip = header.initialIp
        ..setSeg(SegReg.ss, header.initialSs + start)
        ..set16(Reg16.sp, header.initialSp)
        ..setSeg(SegReg.ds, psp)
        ..setSeg(SegReg.es, psp)
        ..flags = Flag.ifl;
      return LoadedProgram(
        format: ProgramFormat.exe,
        entrySegment: (header.initialCs + start) & 0xFFFF,
        entryOffset: header.initialIp,
        loadSegment: start,
        loadOffset: 0,
        size: header.moduleSize,
        pspSegment: psp,
      );
    });
  }

  Result<LoadedProgram> _loadBin(BinImage image) {
    _memory.writeRange(physicalAddress(image.loadSegment, image.loadOffset), image.bytes);
    _setSegments(image.loadSegment);
    _regs
      ..ip = image.loadOffset
      ..set16(Reg16.sp, 0xFFFE)
      ..flags = Flag.ifl;
    image.registers.forEach((r, v) => _regs[r] = v);
    return Ok(
      LoadedProgram(
        format: ProgramFormat.bin,
        entrySegment: _regs.seg(SegReg.cs),
        entryOffset: _regs.ip,
        loadSegment: image.loadSegment,
        loadOffset: image.loadOffset,
        size: image.bytes.length,
      ),
    );
  }

  Result<LoadedProgram> _loadBoot(BootImage image) {
    if (image.bytes.length > BootImage.size) {
      return Err(
        LoadFailure(
          code: 'loader.boot_too_large',
          message:
              'A boot sector is 512 bytes; this one has '
              '${image.bytes.length}.',
        ),
      );
    }
    _memory.writeRange(0x7C00, image.bytes);
    _setSegments(0);
    _regs
      ..ip = 0x7C00
      ..set16(Reg16.sp, 0x7C00)
      ..set8(Reg8.dl, 0)
      ..flags = 0;
    return Ok(
      LoadedProgram(
        format: ProgramFormat.boot,
        entrySegment: 0,
        entryOffset: 0x7C00,
        loadSegment: 0,
        loadOffset: 0x7C00,
        size: image.bytes.length,
      ),
    );
  }

  // ---------------------------------------------------------------- editing

  /// Sets a register directly (UI editing, test setup). Editing starts a new
  /// timeline: history and snapshots are cleared and this state becomes
  /// step 0.
  void editRegister(CpuRegister register, int value) {
    _regs[register] = value;
    _restartTimeline();
  }

  /// Writes bytes directly into memory. Starts a new timeline like
  /// [editRegister].
  void editMemory(int physical, List<int> bytes) {
    _memory.writeRange(physical, bytes);
    _restartTimeline();
  }

  void _restartTimeline() {
    _history.clear();
    _snapshots.clear();
    _portInputLog.clear();
    _stepIndex = 0;
    if (_status.state != MachineState.terminated) {
      _status = MachineStatus.ready;
    }
    _snapshots[0] = _takeSnapshot();
  }

  // ------------------------------------------------------------------ input

  /// Adds a key to the keyboard log. If the machine was waiting, the next
  /// [step] will consume it.
  void pushKey(KeyStroke key) {
    keyboard.push(key);
    if (_status.state == MachineState.waitingForKey) {
      _status = MachineStatus.ready;
    }
  }

  int _readPort(int port) {
    final replay = _replayPorts;
    if (replay != null && _replayCursor < replay.length) {
      final v = replay[_replayCursor++];
      _currentPortReads.add(v);
      return v;
    }
    final v = _ports.readByte(port);
    _currentPortReads.add(v);
    return v;
  }

  // ------------------------------------------------------------------ steps

  /// Executes one instruction.
  StepOutcome step() {
    if (_status.isFinal) return StepStopped(_status);

    final stepNumber = _stepIndex + 1;
    final regsBefore = _regs.snapshot();
    final keyboardBefore = keyboard.readIndex;
    final statusBefore = MachineStatus.ready;
    final rec = TraceRecorder();
    _replayPorts = _portInputLog[stepNumber];
    _replayCursor = 0;
    _currentPortReads.clear();

    late final DecodedInstruction ins;
    try {
      ins = _decoder.decode(_memory, _regs.seg(SegReg.cs), _regs.ip);
      _cpu
        ..begin(ins, rec)
        ..execute();
    } on StepBlockedSignal catch (signal) {
      _rollback(rec, regsBefore, keyboardBefore);
      _status = MachineStatus.waitingForKey;
      return StepWaiting(signal.call);
    } on SegmentLimitSignal catch (signal) {
      _rollback(rec, regsBefore, keyboardBefore);
      final offset = hexText(signal.offset, pad: 8);
      _status = MachineStatus.faulted(
        signal.flat
            ? 'Address $offset is outside the 64 KB program space of this 64-bit program.'
            : '${signal.segment.label}:$offset exceeds the real-mode segment limit.',
      );
      return StepStopped(_status);
    } catch (error, stackTrace) {
      _rollback(rec, regsBefore, keyboardBefore);
      final failure = EmulatorFailure(
        code: 'emu.internal_error',
        message:
            'The emulator hit an internal error at '
            '${hexText(regsBefore.seg(SegReg.cs), pad: 4)}:'
            '${hexText(regsBefore.ip, pad: 4)}. The step was undone.',
        cause: error,
        stackTrace: stackTrace,
      );
      _logger.failure(failure, context: {'step': stepNumber});
      return StepFailed(failure);
    }

    _regs.ip = _cpu.nextIp;
    if (_currentPortReads.isNotEmpty) {
      _portInputLog[stepNumber] = List.unmodifiable(_currentPortReads);
    }
    final trace = rec.build(
      stepIndex: stepNumber,
      decoded: ins,
      csAfter: _regs.seg(SegReg.cs),
      ipAfter: _regs.ip,
      flagsBefore: regsBefore.flags,
      flagsAfter: _regs.flags,
      screen: _screenDelta(rec),
    );
    for (final notice in trace.notices) {
      _logger.log(
        switch (notice.level) {
          NoticeLevel.info => LogLevel.info,
          NoticeLevel.warning => LogLevel.warning,
          NoticeLevel.error => LogLevel.error,
        },
        notice.message,
        failureCode: notice.code,
        category: FailureCategory.emulator,
        context: {'step': stepNumber, 'instruction': ins.text},
      );
    }

    _history.add(
      _HistoryEntry(
        trace,
        _StepDelta(
          registers: regsBefore,
          memoryUndo: Int32List.fromList(rec.memoryUndo),
          portUndo: Int32List.fromList(rec.portUndo),
          keyboardIndex: keyboardBefore,
          status: statusBefore,
        ),
      ),
    );
    _stepIndex = stepNumber;
    _status = rec.statusChange ?? MachineStatus.ready;

    if (_stepIndex % config.snapshotInterval == 0) {
      _snapshots[_stepIndex] = _takeSnapshot();
    }
    final drop = _history.length - config.traceRetention;
    if (drop > 0 && _history[drop - 1].trace != null) {
      _history[drop - 1] = _HistoryEntry(null, _history[drop - 1].delta);
    }
    return StepExecuted(trace);
  }

  void _rollback(TraceRecorder rec, RegisterSnapshot regs, int keyboardIndex) {
    _undoBytes(Int32List.fromList(rec.memoryUndo), Int32List.fromList(rec.portUndo));
    _regs.restore(regs);
    keyboard.readIndex = keyboardIndex;
  }

  void _undoBytes(Int32List memoryUndo, Int32List portUndo) {
    for (var i = memoryUndo.length - 2; i >= 0; i -= 2) {
      _memory.write8(memoryUndo[i], memoryUndo[i + 1]);
    }
    for (var i = portUndo.length - 2; i >= 0; i -= 2) {
      _ports.restoreLatch(portUndo[i], portUndo[i + 1]);
    }
  }

  /// Undoes the last step. Returns false at step 0.
  bool stepBack() {
    if (_history.isEmpty) return false;
    final entry = _history.removeLast();
    final d = entry.delta;
    _undoBytes(d.memoryUndo, d.portUndo);
    _regs.restore(d.registers);
    keyboard.readIndex = d.keyboardIndex;
    _status = d.status;
    _snapshots.remove(_stepIndex);
    _stepIndex--;
    return true;
  }

  /// Moves to step [target], backwards (undo or snapshot + replay) or
  /// forwards (execution). Returns the step actually reached, which is less
  /// than [target] when the program stops or waits for a key first.
  int seek(int target) {
    if (target < 0) target = 0;
    if (target < _stepIndex) {
      final distance = _stepIndex - target;
      final snapAt = _nearestSnapshot(target);
      if (snapAt != null && target - snapAt < distance) {
        _restoreSnapshot(snapAt);
      } else {
        while (_stepIndex > target && stepBack()) {}
      }
    }
    while (_stepIndex < target) {
      if (step() is! StepExecuted) break;
    }
    return _stepIndex;
  }

  int? _nearestSnapshot(int target) {
    int? best;
    for (final at in _snapshots.keys) {
      if (at <= target && (best == null || at > best)) best = at;
    }
    return best;
  }

  void _restoreSnapshot(int at) {
    final snap = _snapshots[at]!;
    _memory.restore(snap.memory);
    _regs.restore(snap.registers);
    _ports.restore(snap.ports);
    keyboard.readIndex = snap.keyboardIndex;
    _status = snap.status;
    _history.removeRange(at, _history.length);
    _snapshots.removeWhere((k, _) => k > at);
    _stepIndex = at;
  }

  _Snapshot _takeSnapshot() => _Snapshot(
    registers: _regs.snapshot(),
    memory: _memory.snapshot(),
    ports: _ports.snapshot(),
    keyboardIndex: keyboard.readIndex,
    status: _status,
  );

  // ----------------------------------------------------------------- screen

  ScreenDelta? _screenDelta(TraceRecorder rec) {
    const videoBase = BiosLayout.videoSegment << 4;
    const videoEnd = videoBase + BiosLayout.columns * BiosLayout.rows * 2;
    final cursorPhys = physicalAddress(BiosLayout.bdaSegment, BiosLayout.bdaCursorPos);
    final firstOld = <int, int>{};
    for (var i = 0; i < rec.memoryUndo.length; i += 2) {
      firstOld.putIfAbsent(rec.memoryUndo[i], () => rec.memoryUndo[i + 1]);
    }
    final cells = <int>{};
    var cursorTouched = false;
    for (final phys in firstOld.keys) {
      if (phys >= videoBase && phys < videoEnd) cells.add((phys - videoBase) >> 1);
      if (phys == cursorPhys || phys == cursorPhys + 1) cursorTouched = true;
    }
    if (cells.isEmpty && !cursorTouched) return null;
    int now(int p) => _memory.read8(p);
    int before(int p) => firstOld[p] ?? now(p);
    final changes = <ScreenCellChange>[];
    for (final cell in cells.toList()..sort()) {
      final p = videoBase + cell * 2;
      final change = ScreenCellChange(
        row: cell ~/ BiosLayout.columns,
        column: cell % BiosLayout.columns,
        oldChar: before(p),
        oldAttribute: before(p + 1),
        newChar: now(p),
        newAttribute: now(p + 1),
      );
      if (change.oldChar != change.newChar || change.oldAttribute != change.newAttribute) {
        changes.add(change);
      }
    }
    return ScreenDelta(
      cells: List.unmodifiable(changes),
      cursorBefore: (before(cursorPhys + 1), before(cursorPhys)),
      cursorAfter: (now(cursorPhys + 1), now(cursorPhys)),
    );
  }
}

final class _HistoryEntry {
  const _HistoryEntry(this.trace, this.delta);
  final StepTrace? trace;
  final _StepDelta delta;
}

/// Compact reverse delta of one step.
final class _StepDelta {
  const _StepDelta({
    required this.registers,
    required this.memoryUndo,
    required this.portUndo,
    required this.keyboardIndex,
    required this.status,
  });

  /// All 14 registers before the step (28 bytes).
  final RegisterSnapshot registers;

  /// physical, oldByte pairs in write order.
  final Int32List memoryUndo;
  final Int32List portUndo;
  final int keyboardIndex;
  final MachineStatus status;
}

final class _Snapshot {
  const _Snapshot({required this.registers, required this.memory, required this.ports, required this.keyboardIndex, required this.status});

  final RegisterSnapshot registers;
  final MemorySnapshot memory;
  final Map<int, int> ports;
  final int keyboardIndex;
  final MachineStatus status;
}
