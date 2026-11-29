import 'package:emu_core/emu_core.dart';

import 'anchors.dart';
import 'facts.dart';
import 'format.dart';
import 'l10n/strings.dart';
import 'model.dart';

/// Builds the Stage Mode beats from a trace, one template per family.
final class BeatBuilder {
  BeatBuilder(this.f, this.s);

  final Facts f;
  final ExplainStrings s;
  final List<Beat> _beats = [];

  StepTrace get t => f.trace;

  BeatPlan build() {
    _fetch();
    if (f.mnemonic == Mnemonic.movsx || f.mnemonic == Mnemonic.movzx) {
      _address();
      _read();
      _extendedMove();
      return BeatPlan(f.instruction, List.unmodifiable(_beats));
    }
    switch (f.family) {
      case Family.move || Family.convert || Family.flagOp || Family.halt || Family.other:
        _simple();
      case Family.moveRead:
        _address();
        _read();
        _moveFromMemory();
        _result();
      case Family.moveWrite:
        _address();
        _moveToMemory();
        _write();
        _result();
      case Family.exchange:
        _address();
        _exchange();
        _result();
      case Family.lea:
        _address();
        if (f.dataRead != null) _read();
        _result(flyFrom: f.dataRead != null ? Anchors.mem(f.dataRead!.physical) : Anchors.pairData);
      case Family.alu:
        _address();
        _operands();
        _compute();
        if (f.mnemonic != Mnemonic.cmp && f.mnemonic != Mnemonic.test) _aluResult();
        _flags();
      case Family.mulDiv:
        _address();
        _operands();
        _compute();
        _mulDivResult();
        _flags();
      case Family.push:
        _push();
      case Family.pop:
        _pop();
      case Family.pushAll:
        _pushAll();
      case Family.popAll:
        _popAll();
      case Family.call:
        _call();
      case Family.ret:
        _ret();
      case Family.branch || Family.loop:
        _test();
        _jumpOrFallThrough();
      case Family.setCondition:
        _address();
        _setCondition();
      case Family.jump:
        _jump();
      case Family.string:
        _string();
      case Family.interrupt:
        _interrupt();
      case Family.iret:
        _iret();
      case Family.port:
        _port();
    }
    return BeatPlan(f.instruction, List.unmodifiable(_beats));
  }

  void _beat(BeatKind kind, String key, String focus, {Map<String, Object?> args = const {}, List<Flight> flights = const []}) {
    // 64-bit mode has its own wording where real-mode text would be wrong
    // (segments, SP, 2-byte stack slots).
    if (f.is64 && s.has('beat.${key}64')) key = '${key}64';
    _beats.add(
      Beat(
        kind: kind,
        name: s('beat.$key'),
        headline: s('beat.$key.headline', args),
        body: s('beat.$key.body', args),
        focus: focus,
        flights: flights,
      ),
    );
  }

  String get _ins => f.instruction;
  String _codeOf(int cs, int ip) {
    final line = f.context.lineFor(cs, ip);
    return line == null ? Anchors.codeNext : Anchors.codeLine(line);
  }

  // ------------------------------------------------------------------ common

  void _fetch() => _beat(
    BeatKind.fetch,
    'fetch',
    f.codeAnchor,
    args: {
      'ins': _ins,
      'count': t.bytes.length,
      'bytes': Fmt.bytes(t.bytes),
      'at': f.is64 ? '${Fmt.qword(t.ipBefore)}h' : Fmt.segOff(t.csBefore, t.ipBefore),
    },
  );

  void _address() {
    final a = f.dataRead ?? f.dataWrite;
    final ea = t.effectiveAddress;
    if (a == null && ea == null) return;
    final regs = f.addressTerms.map((term) => Facts.addressTermName(term.read, term.scale)).join(' + ');
    _beat(
      BeatKind.address,
      'address',
      Anchors.pairData,
      args: {
        'regs': regs.isEmpty ? s('word.the_address') : regs,
        'ea': Fmt.sized(ea ?? a!.offset, f.decoded.memoryOperand?.addressWidth ?? 16),
        'physical': a == null ? '' : f.placeOf(a),
        'segment': a?.segmentRegister?.label ?? 'DS',
      },
      flights: [
        for (final (read: r, :scale) in f.addressTerms)
          Flight(
            value: '${Facts.readText(r)}${scale == 1 ? '' : '×$scale'}',
            from: Anchors.reg(r.register),
            to: Anchors.pairData,
            kind: FlightKind.address,
          ),
      ],
    );
  }

  void _read() {
    final a = f.dataRead;
    if (a == null) return;
    _beat(BeatKind.read, 'read', Anchors.mem(a.physical), args: {'bytes': Fmt.bytes(a.bytes), 'physical': f.placeOf(a), 'count': a.size});
  }

  void _write() {
    final a = f.dataWrite;
    if (a == null) return;
    _beat(
      BeatKind.write,
      'write',
      Anchors.mem(a.physical),
      args: {'bytes': Fmt.bytes(a.bytes), 'physical': f.placeOf(a), 'old': Fmt.bytes(a.oldBytes)},
    );
  }

  /// Bytes from memory into a register; a word flies as two crossing bytes.
  void _moveFromMemory() {
    final a = f.dataRead;
    final w = f.mainWrite;
    if (a == null || w == null) return;
    if (a.size >= 4) {
      final value = a.size == 8 ? Fmt.qword(a.v) : Fmt.dword(a.value);
      _beat(
        BeatKind.move,
        a.size == 8 ? 'move_qword' : 'move_dword',
        Anchors.reg(w.register),
        args: {'reg': Facts.partName(w), 'bytes': Fmt.bytes(a.bytes), 'value': value},
        flights: [Flight(value: value, from: Anchors.mem(a.physical), to: Anchors.reg(w.register))],
      );
      return;
    }
    final flights = <Flight>[];
    if (a.size == 2) {
      flights
        ..add(
          Flight(
            value: Fmt.byte(a.bytes[0]),
            from: Anchors.mem(a.physical),
            to: Anchors.regPart(w.register, RegPart.low),
            label: s('flight.low', {'reg': '${w.register.label[0]}L'}),
          ),
        )
        ..add(
          Flight(
            value: Fmt.byte(a.bytes[1]),
            from: Anchors.mem(a.physical + 1),
            to: Anchors.regPart(w.register, RegPart.high),
            label: s('flight.high', {'reg': '${w.register.label[0]}H'}),
          ),
        );
    } else {
      flights.add(Flight(value: Fmt.byte(a.bytes[0]), from: Anchors.mem(a.physical), to: Anchors.regPart(w.register, w.part)));
    }
    final word = a.size == 2;
    _beat(
      BeatKind.move,
      word ? 'move_word' : 'move_byte',
      Anchors.reg(w.register),
      args: {
        'reg': Facts.partName(w),
        'lo': Fmt.byte(a.bytes[0]),
        'hi': word ? Fmt.byte(a.bytes[1]) : '',
        'low': '${w.register.label[0]}L',
        'high': '${w.register.label[0]}H',
      },
      flights: flights,
    );
  }

  void _moveToMemory() {
    final a = f.dataWrite;
    if (a == null) return;
    final src = f.decoded.operands.length > 1 ? f.decoded.operands[1] : null;
    final from = src == null ? f.codeAnchor : f.anchorOf(src);
    final flights = <Flight>[
      for (var i = 0; i < a.size; i++)
        Flight(
          value: Fmt.byte(a.bytes[i]),
          from: src is Reg16Operand && src.width == 16 ? Anchors.regPart(src.reg.register, i == 0 ? RegPart.low : RegPart.high) : from,
          to: Anchors.mem(a.physical + i),
          label: a.size == 2 ? s(i == 0 ? 'flight.low_first' : 'flight.high_next') : null,
        ),
    ];
    _beat(
      BeatKind.move,
      'move_to_memory',
      Anchors.mem(a.physical),
      args: {'src': src == null ? '' : f.nameOf(src), 'bytes': Fmt.bytes(a.bytes)},
      flights: flights,
    );
  }

  void _extendedMove() {
    final write = f.mainWrite;
    if (write == null) return;
    final source = f.decoded.operands[1];
    final value = Fmt.sized(Facts.partValue(write), Facts.partWidth(write));
    _beat(
      BeatKind.move,
      f.mnemonic == Mnemonic.movsx ? 'sign_extend' : 'zero_extend',
      Anchors.reg(write.register),
      args: {'src': f.nameOf(source), 'dst': Facts.partName(write), 'value': value},
      flights: [Flight(value: value.replaceAll('h', ''), from: f.anchorOf(source), to: Anchors.reg(write.register))],
    );
  }

  void _exchange() {
    final ops = f.decoded.operands;
    if (ops.length != 2) return;
    final a = f.valueBefore(ops[0]);
    final b = f.valueBefore(ops[1]);
    _beat(
      BeatKind.move,
      'exchange',
      f.anchorOf(ops[0]),
      args: {'a': f.nameOf(ops[0]), 'b': f.nameOf(ops[1])},
      flights: [
        if (a != null) Flight(value: Fmt.sized(a, f.width).replaceAll('h', ''), from: f.anchorOf(ops[0]), to: f.anchorOf(ops[1])),
        if (b != null) Flight(value: Fmt.sized(b, f.width).replaceAll('h', ''), from: f.anchorOf(ops[1]), to: f.anchorOf(ops[0])),
      ],
    );
  }

  void _result({String? flyFrom}) {
    final w = f.mainWrite;
    final a = f.dataWrite;
    if (w != null) {
      final value = Fmt.sized(Facts.partValue(w), Facts.partWidth(w));
      _beat(
        BeatKind.result,
        'result',
        Anchors.reg(w.register),
        args: {'reg': Facts.partName(w), 'value': value, 'old': Fmt.sized(Facts.partValue(w, old: true), Facts.partWidth(w))},
        flights: [if (flyFrom != null) Flight(value: value.replaceAll('h', ''), from: flyFrom, to: Anchors.regPart(w.register, w.part))],
      );
    } else if (a != null) {
      _beat(
        BeatKind.result,
        'result_memory',
        Anchors.mem(a.physical),
        args: {'physical': f.placeOf(a), 'bytes': Fmt.bytes(a.bytes), 'name': f.context.variableAt(a.physical) ?? f.placeOf(a)},
      );
    }
  }

  /// MOV reg, reg / MOV reg, imm and other one-shot instructions.
  void _simple() {
    final ops = f.decoded.operands;
    final w = f.mainWrite;
    if (f.family == Family.move && ops.length == 2 && w != null) {
      final src = ops[1];
      final value = f.valueBefore(src);
      _beat(
        BeatKind.move,
        src is ImmOperand ? 'move_imm' : 'move_reg',
        f.anchorOf(ops[0]),
        args: {'src': f.nameOf(src), 'dst': f.nameOf(ops[0])},
        flights: [
          if (value != null) Flight(value: Fmt.sized(value, f.width).replaceAll('h', ''), from: f.anchorOf(src), to: f.anchorOf(ops[0])),
        ],
      );
    }
    if (w != null) {
      _result(flyFrom: f.family == Family.move ? null : Anchors.alu);
    } else if (t.flags.changed != 0) {
      _flags();
    } else if (f.family == Family.halt) {
      _beat(BeatKind.result, 'halt', f.codeAnchor);
    } else {
      _beat(BeatKind.result, 'nothing', f.codeAnchor, args: {'ins': _ins});
    }
  }

  // --------------------------------------------------------------------- ALU

  void _operands() {
    final ops = f.decoded.operands;
    final alu = t.alu;
    if (alu == null) return;
    final flights = <Flight>[];
    final isDivide = f.family == Family.mulDiv && !f.isMultiply;
    if (f.family == Family.mulDiv) {
      final byteMultiply = f.width == 8 && f.isMultiply;
      flights.add(
        Flight(
          value: Fmt.sized(alu.va, isDivide && alu.width == 8 ? 16 : alu.width).replaceAll('h', ''),
          from: byteMultiply ? Anchors.reg8(Reg8.al) : Anchors.reg(CpuRegister.ax),
          to: Anchors.alu,
        ),
      );
      if (isDivide && f.width > 8) {
        final high = alu.width >= 32 ? alu.vdh : (alu.a >> 16);
        flights.add(Flight(value: Fmt.sized(high, alu.width).replaceAll('h', ''), from: Anchors.reg(CpuRegister.dx), to: Anchors.alu));
      }
      if (ops.isNotEmpty) {
        flights.add(Flight(value: Fmt.sized(alu.vb, alu.width).replaceAll('h', ''), from: f.anchorOf(ops[0]), to: Anchors.alu));
      }
    } else {
      if (ops.isNotEmpty) {
        flights.add(Flight(value: Fmt.sized(alu.va, alu.width).replaceAll('h', ''), from: f.anchorOf(ops[0]), to: Anchors.alu));
      }
      if (ops.length > 1) {
        flights.add(Flight(value: Fmt.sized(alu.vb, alu.width).replaceAll('h', ''), from: f.anchorOf(ops[1]), to: Anchors.alu));
      }
    }
    final carry = t.flags.before & Flag.cf == 0 ? 0 : 1;
    if (f.usesCarryInput) flights.add(Flight(value: 'CF $carry', from: Anchors.flag('CF'), to: Anchors.alu));
    _beat(
      BeatKind.operands,
      f.usesCarryInput ? 'operands_carry' : 'operands',
      Anchors.alu,
      args: {'a': isDivide ? f.dividendHex(alu) : Fmt.sized(alu.va, alu.width), 'b': Fmt.sized(alu.vb, alu.width), 'carry': carry},
      flights: flights,
    );
  }

  void _compute() {
    final alu = t.alu;
    if (alu == null) return;
    if (f.family == Family.mulDiv && !f.isMultiply) {
      _beat(
        BeatKind.compute,
        'compute_divide',
        Anchors.alu,
        args: {
          'op': alu.mnemonic.text,
          'a': f.dividendHex(alu),
          'b': Fmt.sized(alu.vb, alu.width),
          'quotient': Fmt.sized(alu.vr, alu.width),
          'remainder': Fmt.sized(alu.vu, alu.width),
        },
      );
      return;
    }
    final result = f.isMultiply ? Fmt.pair(alu.vu, alu.vr, alu.width) : Fmt.sized(alu.vr, alu.width);
    _beat(
      BeatKind.compute,
      'compute',
      Anchors.alu,
      args: {'op': alu.mnemonic.text, 'a': Fmt.sized(alu.va, alu.width), 'b': Fmt.sized(alu.vb, alu.width), 'result': result},
    );
  }

  void _mulDivResult() {
    final alu = t.alu;
    final upper = alu?.upper == null ? null : alu!.vu;
    if (alu == null || upper == null) return;
    if (f.isMultiply && alu.width == 8) {
      _result(flyFrom: Anchors.alu);
      return;
    }

    final byteDivision = alu.width == 8;
    final lowRegister = byteDivision ? 'AL' : CpuRegister.ax.labelFor(alu.width);
    final highRegister = byteDivision ? 'AH' : CpuRegister.dx.labelFor(alu.width);
    final lowAnchor = byteDivision ? Anchors.reg8(Reg8.al) : Anchors.reg(CpuRegister.ax);
    final highAnchor = byteDivision ? Anchors.reg8(Reg8.ah) : Anchors.reg(CpuRegister.dx);
    final low = Fmt.sized(alu.vr, alu.width);
    final high = Fmt.sized(upper, alu.width);
    _beat(
      BeatKind.result,
      f.isMultiply ? 'result_product' : 'result_divide',
      lowAnchor,
      args: {'lowReg': lowRegister, 'highReg': highRegister, 'low': low, 'high': high},
      flights: [
        Flight(value: low.replaceAll('h', ''), from: Anchors.alu, to: lowAnchor),
        Flight(value: high.replaceAll('h', ''), from: Anchors.alu, to: highAnchor),
      ],
    );
  }

  void _aluResult() {
    final alu = t.alu;
    final ops = f.decoded.operands;
    if (alu == null || ops.isEmpty) return;
    final dst = ops[0];
    final xadd = f.mnemonic == Mnemonic.xadd && ops.length > 1;
    _beat(
      BeatKind.result,
      xadd ? 'xadd_result' : 'alu_result',
      f.anchorOf(dst),
      args: {
        'dst': f.nameOf(dst),
        'value': Fmt.sized(alu.vr, alu.width),
        if (xadd) 'src': f.nameOf(ops[1]),
        if (xadd) 'old': Fmt.sized(alu.va, alu.width),
      },
      flights: [
        Flight(value: Fmt.sized(alu.vr, alu.width).replaceAll('h', ''), from: Anchors.alu, to: f.anchorOf(dst)),
        // XADD: the old destination goes into the source register.
        if (xadd) Flight(value: Fmt.sized(alu.va, alu.width).replaceAll('h', ''), from: f.anchorOf(dst), to: f.anchorOf(ops[1])),
      ],
    );
  }

  void _flags() {
    final changed = t.flags.changed;
    final names = [
      for (final info in Flag.displayOrder)
        if (changed & info.mask != 0) '${info.name} = ${t.flags.isSet(info.mask) ? 1 : 0}',
    ];
    _beat(
      BeatKind.flags,
      'flags',
      Anchors.flagsStrip,
      args: {'changes': names.isEmpty ? s('word.no_flag_changes') : names.join(', ')},
      flights: [
        for (final info in Flag.displayOrder)
          if (changed & info.mask != 0)
            Flight(value: '${info.name} ${t.flags.isSet(info.mask) ? 1 : 0}', from: Anchors.alu, to: Anchors.flag(info.name)),
      ],
    );
  }

  // ------------------------------------------------------------------- stack

  void _push() {
    final op = t.stack?.ops.firstOrNull;
    if (op == null) return;
    _beat(
      BeatKind.stack,
      switch (op.size) {
        8 => 'sp_minus_qword',
        4 => 'sp_minus_dword',
        _ => 'sp_minus',
      },
      Anchors.reg(CpuRegister.sp),
      args: {'before': f.sp(op.spBefore), 'after': f.sp(op.spAfter)},
    );
    final write = t.memAccesses.where((a) => a.purpose == AccessPurpose.stack && a.kind == AccessKind.write).firstOrNull;
    _beat(
      BeatKind.address,
      'stack_address',
      Anchors.pairStack,
      args: {'sp': f.sp(op.spAfter), 'physical': write == null ? '' : f.placeOf(write)},
    );
    final src = f.decoded.operands.firstOrNull;
    final from = src == null ? Anchors.flagsStrip : f.anchorOf(src);
    _beat(
      BeatKind.write,
      'stack_write',
      Anchors.stack(op.spAfter),
      args: {'value': Fmt.sized(op.v, op.size * 8), 'src': src == null ? 'FLAGS' : f.nameOf(src)},
      flights: [Flight(value: Fmt.sized(op.v, op.size * 8).replaceAll('h', ''), from: from, to: Anchors.stack(op.spAfter))],
    );
  }

  void _pop() {
    final op = t.stack?.ops.firstOrNull;
    if (op == null) return;
    final read = t.memAccesses.where((a) => a.purpose == AccessPurpose.stack).firstOrNull;
    _beat(
      BeatKind.address,
      'stack_address',
      Anchors.pairStack,
      args: {'sp': f.sp(op.spBefore), 'physical': read == null ? '' : f.placeOf(read)},
    );
    _beat(
      BeatKind.read,
      switch (op.size) {
        8 => 'stack_read_qword',
        4 => 'stack_read_dword',
        _ => 'stack_read',
      },
      Anchors.stack(op.spBefore),
      args: {'value': Fmt.sized(op.v, op.size * 8)},
    );
    _beat(
      BeatKind.stack,
      switch (op.size) {
        8 => 'sp_plus_qword',
        4 => 'sp_plus_dword',
        _ => 'sp_plus',
      },
      Anchors.reg(CpuRegister.sp),
      args: {'before': f.sp(op.spBefore), 'after': f.sp(op.spAfter)},
    );
    final dst = f.decoded.operands.firstOrNull;
    final to = dst == null ? Anchors.flagsStrip : f.anchorOf(dst);
    _beat(
      BeatKind.result,
      'stack_result',
      to,
      args: {'value': Fmt.sized(op.v, op.size * 8), 'dst': dst == null ? 'FLAGS' : f.nameOf(dst)},
      flights: [Flight(value: Fmt.sized(op.v, op.size * 8).replaceAll('h', ''), from: Anchors.stack(op.spBefore), to: to)],
    );
  }

  /// The registers of PUSHA / POPA, in the order PUSHA stores them.
  static const _allRegisters = [
    CpuRegister.ax, CpuRegister.cx, CpuRegister.dx, CpuRegister.bx, //
    CpuRegister.sp, CpuRegister.bp, CpuRegister.si, CpuRegister.di,
  ];

  /// PUSHA: SP moves down by 8 slots, then all eight registers fly to
  /// their slots together (AX highest, DI at the new top).
  void _pushAll() {
    final ops = t.stack?.ops ?? const <StackOp>[];
    if (ops.isEmpty) return;
    final size = ops.first.size;
    _beat(
      BeatKind.stack,
      'sp_minus_all',
      Anchors.reg(CpuRegister.sp),
      args: {'before': Fmt.w(ops.first.spBefore), 'after': Fmt.w(ops.last.spAfter), 'bytes': ops.length * size},
    );
    _beat(
      BeatKind.write,
      'push_all',
      Anchors.pairStack,
      args: {'count': ops.length, 'sp': Fmt.w(ops.first.spBefore)},
      flights: [
        for (var i = 0; i < ops.length && i < _allRegisters.length; i++)
          Flight(
            value: Fmt.sized(ops[i].v, size * 8).replaceAll('h', ''),
            from: Anchors.reg(_allRegisters[i]),
            to: Anchors.stack(ops[i].spAfter),
            label: _allRegisters[i].label,
          ),
      ],
    );
  }

  /// POPA: the words come back in reverse order; the saved SP is skipped,
  /// then SP moves up by 8 slots.
  void _popAll() {
    final ops = t.stack?.ops ?? const <StackOp>[];
    if (ops.isEmpty) return;
    final size = ops.first.size;
    final reversed = _allRegisters.reversed.toList();
    _beat(
      BeatKind.read,
      'pop_all',
      Anchors.pairStack,
      args: {'count': ops.length},
      flights: [
        for (var i = 0; i < ops.length && i < reversed.length; i++)
          if (reversed[i] != CpuRegister.sp)
            Flight(
              value: Fmt.sized(ops[i].v, size * 8).replaceAll('h', ''),
              from: Anchors.stack(ops[i].spBefore),
              to: Anchors.reg(reversed[i]),
              label: reversed[i].label,
            ),
      ],
    );
    _beat(
      BeatKind.stack,
      'sp_plus_all',
      Anchors.reg(CpuRegister.sp),
      args: {'before': Fmt.w(ops.first.spBefore), 'after': Fmt.w(ops.last.spAfter), 'bytes': ops.length * size},
    );
  }

  // ---------------------------------------------------------------- control

  void _call() {
    final ops = t.stack?.ops ?? const [];
    final ret = ops.where((o) => o.reason == StackReason.returnAddress).firstOrNull;
    final cs = ops.where((o) => o.reason == StackReason.returnSegment).firstOrNull;
    if (ret != null) {
      _beat(
        BeatKind.stack,
        cs == null ? 'push_return' : 'push_far_return',
        Anchors.stack(ret.spAfter),
        args: {'value': f.is64 ? '${Fmt.qword(ret.v)}h' : Fmt.w(ret.value), 'sp': f.sp(ret.spAfter), if (cs != null) 'cs': Fmt.w(cs.value)},
        flights: [
          if (cs != null) Flight(value: Fmt.seg(cs.value), from: Anchors.reg(CpuRegister.cs), to: Anchors.stack(cs.spAfter)),
          Flight(value: Fmt.seg(ret.value), from: Anchors.pairCode, to: Anchors.stack(ret.spAfter)),
        ],
      );
    }
    _jump();
  }

  void _ret() {
    final ops = t.stack?.ops ?? const [];
    final ret = ops.where((o) => o.reason == StackReason.returnAddress).firstOrNull;
    final cs = ops.where((o) => o.reason == StackReason.returnSegment).firstOrNull;
    if (ret != null) {
      _beat(
        BeatKind.stack,
        cs == null ? 'pop_return' : 'pop_far_return',
        Anchors.stack(ret.spBefore),
        args: {'value': f.is64 ? '${Fmt.qword(ret.v)}h' : Fmt.w(ret.value), if (cs != null) 'cs': Fmt.w(cs.value)},
        flights: [
          Flight(value: Fmt.seg(ret.value), from: Anchors.stack(ret.spBefore), to: Anchors.pairCode),
          if (cs != null) Flight(value: Fmt.seg(cs.value), from: Anchors.stack(cs.spBefore), to: Anchors.reg(CpuRegister.cs)),
        ],
      );
    }
    _jump();
  }

  void _iret() {
    _beat(BeatKind.stack, 'iret_pop', Anchors.pairStack);
    _jump();
  }

  void _jump() {
    final flow = t.flow;
    if (flow == null) return;
    final target =
        f.labelAt(flow.targetSegment, flow.targetOffset) ??
        (flow.far ? Fmt.segOff(flow.targetSegment, flow.targetOffset) : Fmt.w(flow.targetOffset));
    _beat(
      BeatKind.jump,
      flow.far ? 'far_jump' : 'jump',
      _codeOf(flow.targetSegment, flow.targetOffset),
      args: {'target': target, 'ip': Fmt.w(flow.targetOffset), 'cs': Fmt.w(flow.targetSegment)},
      flights: [
        if (flow.far && (flow.kind == FlowKind.jump || flow.kind == FlowKind.call))
          Flight(value: Fmt.seg(flow.targetSegment), from: f.codeAnchor, to: Anchors.reg(CpuRegister.cs), kind: FlightKind.address),
        if (!flow.far || flow.kind == FlowKind.jump || flow.kind == FlowKind.call)
          Flight(value: Fmt.seg(flow.targetOffset), from: f.codeAnchor, to: Anchors.pairCode, kind: FlightKind.address),
      ],
    );
  }

  void _test() {
    final flow = t.flow;
    if (flow == null) return;
    final isLoop = f.family == Family.loop || f.mnemonic == Mnemonic.jcxz;
    final cond = flow.conditionText ?? '';
    final firstFlag = RegExp(r'^([A-Z]F)').firstMatch(cond)?.group(1);
    _beat(
      BeatKind.test,
      isLoop ? 'test_count' : 'test_flags',
      isLoop ? Anchors.reg(CpuRegister.cx) : (firstFlag == null ? Anchors.flagsStrip : Anchors.flag(firstFlag)),
      args: {'condition': cond, 'mnemonic': f.decoded.mnemonicText, 'counter': f.width == 32 ? 'ECX' : 'CX'},
    );
  }

  void _setCondition() {
    final operand = f.decoded.operands.single;
    final anchor = f.anchorOf(operand);
    final condition = t.testedCondition ?? '';
    final write = f.mainWrite;
    final value = f.dataWrite?.value ?? (write == null ? null : Facts.partValue(write));
    if (value == null) return;
    _beat(BeatKind.test, 'test_flags', Anchors.flagsStrip, args: {'mnemonic': f.decoded.mnemonicText, 'condition': condition});
    _beat(
      BeatKind.result,
      'set_condition',
      anchor,
      args: {'dst': f.nameOf(operand), 'value': Fmt.b(value)},
      flights: [Flight(value: Fmt.byte(value), from: Anchors.flagsStrip, to: anchor)],
    );
  }

  void _jumpOrFallThrough() {
    final flow = t.flow;
    if (flow == null) return;
    if (flow.taken) {
      _jump();
    } else {
      _beat(BeatKind.jump, 'fall_through', _codeOf(t.csAfter, flow.fallThrough), args: {'ip': Fmt.w(flow.fallThrough)});
    }
  }

  // ---------------------------------------------------------------- strings

  void _string() {
    final rep = t.repeat;
    if (rep != null && t.memAccesses.isEmpty) {
      _beat(BeatKind.test, 'repeat_zero', Anchors.reg(CpuRegister.cx));
      return;
    }
    final accesses = t.memAccesses.where((a) => a.purpose == AccessPurpose.string).toList();
    final source = accesses.where((a) => a.segmentRegister != SegReg.es || f.mnemonic == Mnemonic.scas).firstOrNull;
    final dest = accesses.where((a) => a.segmentRegister == SegReg.es).firstOrNull;
    if (source != null && source.segmentRegister != SegReg.es) {
      _beat(
        BeatKind.address,
        'address_si',
        Anchors.reg(CpuRegister.si),
        args: {
          'at': f.is64 ? '${Fmt.qword(source.offset)}h' : Fmt.segOff(source.segment, source.offset),
          'segment': source.segmentRegister?.label ?? 'DS',
        },
      );
      _beat(
        BeatKind.read,
        'read',
        Anchors.mem(source.physical),
        args: {'bytes': Fmt.bytes(source.bytes), 'physical': f.placeOf(source), 'count': source.size},
      );
    }
    if (dest != null) {
      _beat(
        BeatKind.address,
        'address_di',
        Anchors.reg(CpuRegister.di),
        args: {'at': f.is64 ? '${Fmt.qword(dest.offset)}h' : Fmt.segOff(dest.segment, dest.offset)},
      );
      final isWrite = dest.kind == AccessKind.write;
      final fromAnchor = source != null && source.segmentRegister != SegReg.es ? Anchors.mem(source.physical) : Anchors.reg(CpuRegister.ax);
      _beat(
        isWrite ? BeatKind.write : BeatKind.read,
        isWrite ? 'write' : 'read',
        Anchors.mem(dest.physical),
        args: {'bytes': Fmt.bytes(dest.bytes), 'physical': f.placeOf(dest), 'old': Fmt.bytes(dest.oldBytes), 'count': dest.size},
        flights: isWrite
            ? [Flight(value: Fmt.bytes(dest.bytes).replaceAll(' ', ''), from: fromAnchor, to: Anchors.mem(dest.physical))]
            : const [],
      );
    }
    if (f.mnemonic == Mnemonic.lods) _result();
    if (f.mnemonic == Mnemonic.cmps || f.mnemonic == Mnemonic.scas) _flags();
    final step = f.width ~/ 8;
    _beat(
      BeatKind.advance,
      'advance',
      Anchors.reg(CpuRegister.si),
      args: {
        'direction': t.flags.isSet(Flag.df) ? '−' : '+',
        'step': step,
        'repeat': rep == null ? '' : s('beat.advance.repeat_${rep.finished ? 'done' : 'more'}${f.is64 ? '64' : ''}', {'cx': rep.cxAfter}),
      },
    );
  }

  // ------------------------------------------------------------ interrupts

  void _interrupt() {
    final flow = t.flow;
    if (flow == null || flow.vector == null) {
      _beat(BeatKind.test, 'into_skip', Anchors.flag('OF'));
      return;
    }
    final pushes = t.stack?.ops.where((o) => o.isPush).toList() ?? const [];
    _beat(
      BeatKind.stack,
      'int_push',
      Anchors.pairStack,
      flights: [
        for (final p in pushes)
          Flight(
            value: Fmt.seg(p.value),
            from: switch (p.reason) {
              StackReason.flags => Anchors.flagsStrip,
              StackReason.interruptReturnSegment => Anchors.reg(CpuRegister.cs),
              _ => Anchors.pairCode,
            },
            to: Anchors.stack(p.spAfter),
          ),
      ],
    );
    final vector = flow.vector!;
    _beat(
      BeatKind.lookup,
      'vector',
      Anchors.mem(vector * 4),
      args: {'vector': Fmt.b(vector), 'at': Fmt.segOff(0, vector * 4), 'target': Fmt.segOff(flow.targetSegment, flow.targetOffset)},
    );
    final service = t.service;
    if (service != null) {
      final screenChanged = t.screen?.cells.isNotEmpty ?? false;
      final insight = _serviceSentence(service);
      final char = service.details['char'];
      final fromDl = service.name.startsWith('int21.');
      _beat(
        BeatKind.service,
        'service',
        screenChanged ? Anchors.screen : Anchors.reg(CpuRegister.ax),
        args: {'service': insight, 'vector': Fmt.b(vector)},
        flights: [
          if (screenChanged && char is int)
            Flight(
              value: char >= 0x20 && char < 0x7F ? "'${String.fromCharCode(char)}'" : Fmt.byte(char),
              from: fromDl ? Anchors.reg8(Reg8.dl) : Anchors.reg8(Reg8.al),
              to: Anchors.screen,
            ),
        ],
      );
    } else {
      _beat(
        BeatKind.jump,
        'jump',
        Anchors.codeNext,
        args: {'target': Fmt.segOff(flow.targetSegment, flow.targetOffset), 'ip': Fmt.w(flow.targetOffset)},
      );
    }
  }

  String _serviceSentence(ServiceCall c) {
    final key = 'service.${c.name}';
    final args = <String, Object?>{
      for (final e in c.details.entries) e.key: e.key == 'char' ? _char(e.value as int) : e.value,
      'function': c.function == null ? '' : Fmt.b(c.function!),
      'vector': Fmt.b(c.vector),
    };
    return s.has(key) ? s(key, args) : s('service.unsupported', args);
  }

  static String _char(int c) => c >= 0x20 && c < 0x7F ? "'${String.fromCharCode(c)}'" : Fmt.b(c);

  // ------------------------------------------------------------------ ports

  void _port() {
    final p = t.portAccesses.firstOrNull;
    if (p == null) return;
    final acc = p.size == 1 ? Anchors.reg8(Reg8.al) : Anchors.reg(CpuRegister.ax);
    _beat(BeatKind.port, 'port', Anchors.port(p.port), args: {'port': Fmt.w(p.port)});
    final isIn = p.kind == AccessKind.read;
    _beat(
      BeatKind.result,
      isIn ? 'port_in' : 'port_out',
      isIn ? acc : Anchors.port(p.port),
      args: {'port': Fmt.w(p.port), 'value': Fmt.sized(p.value, p.size * 8)},
      flights: [
        Flight(
          value: Fmt.sized(p.value, p.size * 8).replaceAll('h', ''),
          from: isIn ? Anchors.port(p.port) : acc,
          to: isIn ? acc : Anchors.port(p.port),
        ),
      ],
    );
  }
}
