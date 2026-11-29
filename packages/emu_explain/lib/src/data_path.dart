import 'package:emu_core/emu_core.dart';

import 'context.dart';
import 'facts.dart';
import 'format.dart';
import 'l10n/strings.dart';

/// Blocks of the simplified 8086 data-path diagram (Chip View).
enum DataNode {
  ax,
  bx,
  cx,
  dx,
  sp,
  bp,
  si,
  di, //
  cs,
  ds,
  ss,
  es,
  ip,
  flags,
  alu,
  adder,

  /// The control unit / instruction decoder (immediates come from here).
  instruction,

  /// Memory rows of the diagram.
  code,
  data,
  stack,

  /// I/O ports (devices).
  ports;

  static DataNode ofRegister(CpuRegister r) => switch (r) {
    CpuRegister.ax => ax,
    CpuRegister.bx => bx,
    CpuRegister.cx => cx,
    CpuRegister.dx => dx,
    CpuRegister.sp => sp,
    CpuRegister.bp => bp,
    CpuRegister.si => si,
    CpuRegister.di => di,
    CpuRegister.cs => cs,
    CpuRegister.ds => ds,
    CpuRegister.ss => ss,
    CpuRegister.es => es,
    CpuRegister.ip => ip,
    CpuRegister.flags => flags,
  };

  bool get isMemory => this == code || this == data || this == stack;
  bool get isSegment => this == cs || this == ds || this == ss || this == es;
}

/// What travels: data (green stream), an address (cyan), or a register
/// feeding the address adder (amber line).
enum StreamKind { data, address, feed }

/// One movement on the diagram.
final class PathFlow {
  const PathFlow({
    required this.from,
    required this.to,
    required this.kind,
    required this.value,
    this.physical,
  });

  final DataNode from;
  final DataNode to;
  final StreamKind kind;

  /// Text on the travelling chip, e.g. `1333`.
  final String value;

  /// The memory cell involved, when [from] or [to] is a memory node.
  final int? physical;

  @override
  String toString() => '${from.name}→${to.name}($value)';
}

/// One beat of Chip View: one movement at a time.
final class PathStep {
  const PathStep({
    required this.label,
    this.flows = const [],
    this.highlight = const {},
    this.adderText,
    this.decoderText,
  });

  /// e.g. "SS:SP to address bus".
  final String label;
  final List<PathFlow> flows;

  /// Blocks to light up without a flow (SP − 2…).
  final Set<DataNode> highlight;

  /// "SS×10h + SP = 07000h + FFFCh = 16FFCh"
  final String? adderText;

  /// "opens cell 16FFCh for writing"
  final String? decoderText;
}

/// The Chip View story of one instruction.
final class DataPathPlan {
  const DataPathPlan(this.instruction, this.steps);
  final String instruction;
  final List<PathStep> steps;

  List<String> get labels => [for (final s in steps) s.label];

  /// Every flow of every step, in order.
  Iterable<PathFlow> get flows => steps.expand((s) => s.flows);
}

/// One card of the data journey strip.
final class JourneyEntry {
  const JourneyEntry({
    required this.step,
    required this.instruction,
    required this.summary,
  });
  final int step;
  final String instruction;

  /// e.g. "memory 07122h → CX".
  final String summary;
}

/// Builds [DataPathPlan]s and journey cards from traces. Pure, like the rest
/// of emu_explain: every flow comes from what the CPU recorded.
final class DataPathPlanner {
  const DataPathPlanner({
    this.strings = ExplainStrings.en,
    this.context = const NoExplainContext(),
  });

  final ExplainStrings strings;
  final ExplainContext context;

  DataPathPlan plan(StepTrace trace) =>
      _Planner(Facts(trace, context), strings).build();

  /// A journey card, or null when the step moved no data (jumps, flag ops).
  JourneyEntry? journey(StepTrace trace) {
    final f = Facts(trace, context);
    final summary = _Planner(f, strings).summary();
    return summary == null
        ? null
        : JourneyEntry(
            step: trace.stepIndex,
            instruction: trace.decoded.text,
            summary: summary,
          );
  }
}

final class _Planner {
  _Planner(this.f, this.s);

  final Facts f;
  final ExplainStrings s;
  final List<PathStep> _steps = [];

  StepTrace get t => f.trace;

  void _step(
    String key, {
    List<PathFlow> flows = const [],
    Set<DataNode> highlight = const {},
    Map<String, Object?> args = const {},
    String? adder,
    String? decoder,
  }) {
    _steps.add(
      PathStep(
        label: s('chip.$key', args),
        flows: flows,
        highlight: highlight,
        adderText: adder,
        decoderText: decoder,
      ),
    );
  }

  static String _hex(int v, int width) => Fmt.sized(v, width).replaceAll('h', '');

  /// The diagram node of an operand.
  DataNode? _node(Operand o) => switch (o) {
    Reg8Operand(:final reg) => DataNode.ofRegister(reg.parent.register),
    Reg16Operand(:final reg) => DataNode.ofRegister(reg.register),
    SegOperand(:final seg) => DataNode.ofRegister(seg.register),
    MemOperand() => _memoryNode(f.dataRead ?? f.dataWrite),
    ImmOperand() => DataNode.instruction,
    _ => null,
  };

  DataNode _memoryNode(MemAccess? a) {
    if (a == null) return DataNode.data;
    return switch (a.purpose) {
      AccessPurpose.stack => DataNode.stack,
      _ => a.segmentRegister == SegReg.ss ? DataNode.stack : DataNode.data,
    };
  }

  String _name(DataNode n) {
    final label = s('chip.node.${n.name}');
    final wideOperand = f.decoded.operands.whereType<Reg16Operand>().any((o) => o.width == 32 && DataNode.ofRegister(o.reg.register) == n);
    final wideAddress = f.addressRegs.any((r) => r.part == RegPart.doubleword && DataNode.ofRegister(r.register) == n);
    return wideOperand || wideAddress ? 'E$label' : label;
  }

  DataPathPlan build() {
    switch (f.family) {
      case Family.move:
        _move();
      case Family.moveRead:
        _address(f.dataRead!);
        _fromMemory(f.dataRead!);
      case Family.moveWrite:
        _address(f.dataWrite!);
        _toMemory(f.dataWrite!);
      case Family.exchange:
        _exchange();
      case Family.lea:
        _lea();
      case Family.alu || Family.mulDiv:
        _alu();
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
      case Family.ret || Family.iret:
        _ret();
      case Family.branch || Family.loop || Family.jump:
        _jump();
      case Family.setCondition:
        _setCondition();
      case Family.string:
        _string();
      case Family.interrupt:
        _interrupt();
      case Family.port:
        _port();
      case Family.flagOp || Family.convert || Family.halt || Family.other:
        _registersOnly();
    }
    if (_steps.isEmpty) _step('nothing');
    return DataPathPlan(f.instruction, List.unmodifiable(_steps));
  }

  // ------------------------------------------------------------- transfers

  void _move() {
    final ops = f.decoded.operands;
    final dst = _node(ops[0]);
    final src = _node(ops[1]);
    final value = f.valueBefore(ops[1]);
    if (dst == null || src == null || value == null) return _registersOnly();
    final text = _hex(value, f.width);
    _step(
      src == DataNode.instruction ? 'imm_to_reg' : 'reg_to_reg',
      args: {'src': _name(src), 'dst': _name(dst)},
      flows: [PathFlow(from: src, to: dst, kind: StreamKind.data, value: text)],
    );
  }

  /// Registers → adder (amber), adder → address bus → memory (cyan).
  void _address(MemAccess a) {
    final seg = a.segmentRegister;
    final terms = [
      for (final term in f.addressTerms)
        if (a.purpose != AccessPurpose.string || term.read.register == _stringIndex(a)) term,
    ];
    final feeds = <PathFlow>[
      if (seg != null)
        PathFlow(
          from: DataNode.ofRegister(seg.register),
          to: DataNode.adder,
          kind: StreamKind.feed,
          value: Fmt.seg(a.segment),
        ),
      for (final (read: r, :scale) in terms)
        PathFlow(
          from: DataNode.ofRegister(r.register),
          to: DataNode.adder,
          kind: StreamKind.feed,
          value: '${r.part == RegPart.doubleword ? Fmt.dword(r.value) : Fmt.seg(r.value)}${scale == 1 ? '' : '×$scale'}',
        ),
      for (final r in t.readsWithRole(RegRole.stack))
        if (r.register == CpuRegister.sp)
          PathFlow(
            from: DataNode.sp,
            to: DataNode.adder,
            kind: StreamKind.feed,
            value: Fmt.seg(a.offset),
          ),
    ];
    final segName = seg?.label ?? Fmt.seg(a.segment);
    final adder = s('chip.adder', {
      'seg': segName,
      'offset': _offsetName(a),
      'base': Fmt.phys(a.segment << 4),
      'off': Fmt.sized(a.offset, a.purpose == AccessPurpose.stack ? 16 : (f.decoded.memoryOperand?.addressWidth ?? 16)),
      'physical': Fmt.phys(a.physical),
    });
    final write = a.kind == AccessKind.write;
    _step(
      'address',
      args: {'seg': segName, 'offset': _offsetName(a)},
      flows: [
        ...feeds,
        PathFlow(
          from: DataNode.adder,
          to: _memoryNode(a),
          kind: StreamKind.address,
          value: Fmt.phys(a.physical).replaceAll('h', ''),
          physical: a.physical,
        ),
      ],
      adder: adder,
      decoder: s(write ? 'chip.decoder_write' : 'chip.decoder_read', {
        'physical': Fmt.phys(a.physical),
      }),
    );
  }

  /// The index register of one string access: DI for ES:DI, SI otherwise.
  static CpuRegister _stringIndex(MemAccess a) => a.segmentRegister == SegReg.es ? CpuRegister.di : CpuRegister.si;

  String _offsetName(MemAccess a) {
    if (a.purpose == AccessPurpose.stack) return 'SP';
    if (a.purpose == AccessPurpose.string) return _stringIndex(a).label;
    final regs = f.addressTerms.map((term) => Facts.addressTermName(term.read, term.scale)).toList();
    return regs.isEmpty ? 'EA' : regs.join('+');
  }

  void _fromMemory(MemAccess a) {
    final w = f.mainWrite;
    final dst = w == null ? DataNode.ax : DataNode.ofRegister(w.register);
    _step(
      'mem_to_reg',
      args: {'dst': _name(dst), 'physical': Fmt.phys(a.physical)},
      flows: [
        PathFlow(
          from: _memoryNode(a),
          to: dst,
          kind: StreamKind.data,
          value: _hex(a.value, a.size * 8),
          physical: a.physical,
        ),
      ],
    );
  }

  void _toMemory(MemAccess a) {
    final src = f.decoded.operands.length > 1
        ? _node(f.decoded.operands[1])
        : null;
    _step(
      'reg_to_mem',
      args: {
        'src': _name(src ?? DataNode.ax),
        'physical': Fmt.phys(a.physical),
      },
      flows: [
        PathFlow(
          from: src ?? DataNode.ax,
          to: _memoryNode(a),
          kind: StreamKind.data,
          value: _hex(a.value, a.size * 8),
          physical: a.physical,
        ),
      ],
    );
  }

  void _exchange() {
    final ops = f.decoded.operands;
    final a = _node(ops[0]);
    final b = _node(ops[1]);
    final va = f.valueBefore(ops[0]);
    final vb = f.valueBefore(ops[1]);
    if (a == null || b == null || va == null || vb == null) {
      return _registersOnly();
    }
    final mem = f.dataRead ?? f.dataWrite;
    if (mem != null) _address(mem);
    _step(
      'swap',
      args: {'a': _name(a), 'b': _name(b)},
      flows: [
        PathFlow(
          from: a,
          to: b,
          kind: StreamKind.data,
          value: _hex(va, f.width),
        ),
        PathFlow(
          from: b,
          to: a,
          kind: StreamKind.data,
          value: _hex(vb, f.width),
        ),
      ],
    );
  }

  void _lea() {
    final w = f.mainWrite;
    final ea = t.effectiveAddress;
    final feeds = [
      for (final (read: r, :scale) in f.addressTerms)
        PathFlow(
          from: DataNode.ofRegister(r.register),
          to: DataNode.adder,
          kind: StreamKind.feed,
          value: '${r.part == RegPart.doubleword ? Fmt.dword(r.value) : Fmt.seg(r.value)}${scale == 1 ? '' : '×$scale'}',
        ),
    ];
    if (f.mnemonic != Mnemonic.lea && f.dataRead != null) {
      _address(f.dataRead!);
      _fromMemory(f.dataRead!);
      return;
    }
    _step(
      'lea',
      args: {'dst': w == null ? '' : _name(DataNode.ofRegister(w.register))},
      flows: [
        ...feeds,
        if (w != null && ea != null)
          PathFlow(
            from: DataNode.adder,
            to: DataNode.ofRegister(w.register),
            kind: StreamKind.data,
            value: Fmt.seg(ea),
          ),
      ],
    );
  }

  // ------------------------------------------------------------------- ALU

  void _alu() {
    final alu = t.alu;
    if (alu == null) return _registersOnly();
    final ops = f.decoded.operands;
    final mem = f.dataRead;
    if (mem != null) _address(mem);
    final inputs = <PathFlow>[];
    final isMulDiv = f.family == Family.mulDiv;
    if (isMulDiv) {
      inputs.add(
        PathFlow(
          from: DataNode.ax,
          to: DataNode.alu,
          kind: StreamKind.data,
          value: _hex(
            alu.a,
            !f.isMultiply && alu.width == 8 ? 16 : alu.width,
          ),
        ),
      );
      if (!f.isMultiply && alu.width > 8) {
        inputs.add(PathFlow(
          from: DataNode.dx,
          to: DataNode.alu,
          kind: StreamKind.data,
          value: _hex(alu.dividendHigh ?? (alu.a >> 16), alu.width),
        ));
      }
      if (ops.isNotEmpty) {
        inputs.add(
          PathFlow(
            from: _node(ops[0]) ?? DataNode.instruction,
            to: DataNode.alu,
            kind: StreamKind.data,
            value: _hex(alu.b, alu.width),
            physical: mem?.physical,
          ),
        );
      }
    } else {
      if (ops.isNotEmpty) {
        inputs.add(
          PathFlow(
            from: _node(ops[0]) ?? DataNode.ax,
            to: DataNode.alu,
            kind: StreamKind.data,
            value: _hex(alu.a, alu.width),
            physical: mem?.physical,
          ),
        );
      }
      if (ops.length > 1) {
        final src = _node(ops[1]);
        if (src != null) {
          inputs.add(
            PathFlow(
              from: src,
              to: DataNode.alu,
              kind: StreamKind.data,
              value: _hex(alu.b, alu.width),
              physical: mem?.physical,
            ),
          );
        }
      }
    }
    if (f.usesCarryInput) {
      inputs.add(PathFlow(
        from: DataNode.flags,
        to: DataNode.alu,
        kind: StreamKind.data,
        value: t.flags.before & Flag.cf == 0 ? 'CF 0' : 'CF 1',
      ));
    }
    _step('operands', args: {'op': alu.mnemonic.text}, flows: inputs);
    final keepsResult = !const {
      Mnemonic.cmp,
      Mnemonic.test,
    }.contains(alu.mnemonic);
    if (!keepsResult) {
      _step(
        'alu_to_flags',
        flows: [
          PathFlow(
            from: DataNode.alu,
            to: DataNode.flags,
            kind: StreamKind.data,
            value: Fmt.seg(t.flags.after),
          ),
        ],
      );
      return;
    }
    final writes = t.regWrites
        .where((w) => w.register != CpuRegister.sp)
        .toList();
    final memWrite = f.dataWrite;
    _step(
      'alu_to_dst',
      args: {
        'dst': memWrite != null
            ? s('chip.node.data')
            : (writes.isEmpty
                  ? ''
                  : _name(DataNode.ofRegister(writes.first.register))),
      },
      flows: [
        if (memWrite != null)
          PathFlow(
            from: DataNode.alu,
            to: _memoryNode(memWrite),
            kind: StreamKind.data,
            value: _hex(memWrite.value, memWrite.size * 8),
            physical: memWrite.physical,
          )
        else
          for (final w in writes)
            PathFlow(
              from: DataNode.alu,
              to: DataNode.ofRegister(w.register),
              kind: StreamKind.data,
              value: isMulDiv ? _hex(Facts.partValue(w), Facts.partWidth(w)) : Fmt.seg(w.newValue),
            ),
      ],
      highlight: {if (t.flags.changed != 0) DataNode.flags},
    );
  }

  // ----------------------------------------------------------------- stack

  void _spMinus(StackOp op) => _step(
    op.size == 4 ? 'sp_minus_dword' : 'sp_minus',
    highlight: {DataNode.sp},
    args: {'before': Fmt.seg(op.spBefore), 'after': Fmt.seg(op.spAfter)},
  );

  void _spPlus(StackOp op) => _step(
    op.size == 4 ? 'sp_plus_dword' : 'sp_plus',
    highlight: {DataNode.sp},
    args: {'before': Fmt.seg(op.spBefore), 'after': Fmt.seg(op.spAfter)},
  );

  MemAccess? _stackAccess(int index) {
    final list = t.memAccesses
        .where((a) => a.purpose == AccessPurpose.stack)
        .toList();
    return index < list.length ? list[index] : null;
  }

  void _push() {
    final op = t.stack?.ops.firstOrNull;
    final a = _stackAccess(0);
    if (op == null || a == null) return _registersOnly();
    _spMinus(op);
    _address(a);
    final src = f.decoded.operands.isEmpty
        ? DataNode.flags
        : (_node(f.decoded.operands.first) ?? DataNode.ax);
    _step(
      'to_stack',
      args: {'src': _name(src)},
      flows: [
        PathFlow(
          from: src,
          to: DataNode.stack,
          kind: StreamKind.data,
          value: _hex(op.value, op.size * 8),
          physical: a.physical,
        ),
      ],
    );
  }

  void _pop() {
    final op = t.stack?.ops.firstOrNull;
    final a = _stackAccess(0);
    if (op == null || a == null) return _registersOnly();
    _address(a);
    final dst = f.decoded.operands.isEmpty
        ? DataNode.flags
        : (_node(f.decoded.operands.first) ?? DataNode.ax);
    _step(
      'from_stack',
      args: {'dst': _name(dst)},
      flows: [
        PathFlow(
          from: DataNode.stack,
          to: dst,
          kind: StreamKind.data,
          value: _hex(op.value, op.size * 8),
          physical: a.physical,
        ),
      ],
    );
    _spPlus(op);
  }

  static const _allNodes = [
    DataNode.ax, DataNode.cx, DataNode.dx, DataNode.bx, //
    DataNode.sp, DataNode.bp, DataNode.si, DataNode.di,
  ];

  /// PUSHA: SP − 16 (or 32), then the eight registers to the stack.
  void _pushAll() {
    final ops = t.stack?.ops ?? const <StackOp>[];
    if (ops.isEmpty) return _registersOnly();
    _step('sp_minus_all', highlight: {DataNode.sp}, args: {
      'before': Fmt.seg(ops.first.spBefore),
      'after': Fmt.seg(ops.last.spAfter),
      'bytes': ops.length * ops.first.size,
    });
    final first = _stackAccess(0);
    if (first != null) _address(first);
    _step('push_all', args: {'count': ops.length}, flows: [
      for (var i = 0; i < ops.length && i < _allNodes.length; i++)
        PathFlow(
          from: _allNodes[i],
          to: DataNode.stack,
          kind: StreamKind.data,
          value: _hex(ops[i].value, ops[i].size * 8),
          physical: _stackAccess(i)?.physical,
        ),
    ]);
  }

  /// POPA: the stack back into the registers (the saved SP is skipped).
  void _popAll() {
    final ops = t.stack?.ops ?? const <StackOp>[];
    if (ops.isEmpty) return _registersOnly();
    final first = _stackAccess(0);
    if (first != null) _address(first);
    final nodes = _allNodes.reversed.toList();
    _step('pop_all', args: {'count': ops.length}, flows: [
      for (var i = 0; i < ops.length && i < nodes.length; i++)
        if (nodes[i] != DataNode.sp)
          PathFlow(
            from: DataNode.stack,
            to: nodes[i],
            kind: StreamKind.data,
            value: _hex(ops[i].value, ops[i].size * 8),
            physical: _stackAccess(i)?.physical,
          ),
    ]);
    _step('sp_plus_all', highlight: {DataNode.sp}, args: {
      'before': Fmt.seg(ops.first.spBefore),
      'after': Fmt.seg(ops.last.spAfter),
      'bytes': ops.length * ops.first.size,
    });
  }

  void _call() {
    final ops = t.stack?.ops ?? const [];
    for (var i = 0; i < ops.length; i++) {
      final op = ops[i];
      final a = _stackAccess(i);
      _spMinus(op);
      if (a != null) _address(a);
      final from = op.reason == StackReason.returnSegment
          ? DataNode.cs
          : DataNode.ip;
      _step(
        'return_to_stack',
        args: {'value': _hex(op.value, op.size * 8)},
        flows: [
          PathFlow(
            from: from,
            to: DataNode.stack,
            kind: StreamKind.data,
            value: _hex(op.value, op.size * 8),
            physical: a?.physical,
          ),
        ],
      );
    }
    _jump();
  }

  void _ret() {
    final ops = t.stack?.ops ?? const [];
    for (var i = 0; i < ops.length; i++) {
      final op = ops[i];
      final a = _stackAccess(i);
      if (a != null) _address(a);
      final to = switch (op.reason) {
        StackReason.returnSegment ||
        StackReason.interruptReturnSegment => DataNode.cs,
        StackReason.flags => DataNode.flags,
        _ => DataNode.ip,
      };
      _step(
        'stack_to',
        args: {'dst': _name(to)},
        flows: [
          PathFlow(
            from: DataNode.stack,
            to: to,
            kind: StreamKind.data,
            value: _hex(op.value, op.size * 8),
            physical: a?.physical,
          ),
        ],
      );
      _spPlus(op);
    }
  }

  void _jump() {
    final flow = t.flow;
    if (flow == null) return;
    if (f.family == Family.loop) {
      final w = t.writeOf(CpuRegister.cx);
      if (w != null) {
        _step(
          'count_down',
          flows: [
            PathFlow(
              from: DataNode.cx,
              to: DataNode.alu,
              kind: StreamKind.data,
              value: Fmt.seg(w.oldValue),
            ),
            PathFlow(
              from: DataNode.alu,
              to: DataNode.cx,
              kind: StreamKind.data,
              value: Fmt.seg(w.newValue),
            ),
          ],
        );
      }
    }
    if (f.family == Family.branch || f.family == Family.loop) {
      _step(
        'test_condition',
        highlight: {f.mnemonic == Mnemonic.jcxz ? DataNode.cx : DataNode.flags},
        args: {'condition': flow.conditionText ?? ''},
      );
    }
    if (!flow.taken) {
      _step(
        'fall_through',
        highlight: {DataNode.ip},
        args: {'ip': Fmt.seg(flow.fallThrough)},
      );
      return;
    }
    _step(
      'target_to_ip',
      args: {'ip': Fmt.seg(flow.targetOffset)},
      flows: [
        PathFlow(
          from: DataNode.instruction,
          to: DataNode.ip,
          kind: StreamKind.data,
          value: Fmt.seg(flow.targetOffset),
        ),
        if (flow.far)
          PathFlow(
            from: DataNode.instruction,
            to: DataNode.cs,
            kind: StreamKind.data,
            value: Fmt.seg(flow.targetSegment),
          ),
      ],
    );
  }

  // --------------------------------------------------------------- strings

  void _string() {
    final accesses = t.memAccesses
        .where((a) => a.purpose == AccessPurpose.string)
        .toList();
    if (accesses.isEmpty) return _step('repeat_zero', highlight: {DataNode.cx});
    final acc = f.width == 8 ? DataNode.ax : DataNode.ax;
    for (final a in accesses) {
      _address(a);
      if (a.kind == AccessKind.read) {
        final to = f.mnemonic == Mnemonic.lods ? acc : DataNode.alu;
        _step(
          f.mnemonic == Mnemonic.movs ? 'string_read' : 'mem_to_reg',
          args: {
            'dst': _name(to),
            'physical': Fmt.phys(a.physical),
            'size': switch (a.size) { 1 => s('word.byte'), 4 => s('word.doubleword'), _ => s('word.word') },
          },
          flows: [
            PathFlow(
              from: DataNode.data,
              to: to,
              kind: StreamKind.data,
              value: _hex(a.value, a.size * 8),
              physical: a.physical,
            ),
          ],
        );
      } else {
        _step(
          'reg_to_mem',
          args: {
            'src': _name(f.mnemonic == Mnemonic.stos ? acc : DataNode.alu),
            'physical': Fmt.phys(a.physical),
          },
          flows: [
            PathFlow(
              from: f.mnemonic == Mnemonic.stos ? acc : DataNode.alu,
              to: DataNode.data,
              kind: StreamKind.data,
              value: _hex(a.value, a.size * 8),
              physical: a.physical,
            ),
          ],
        );
      }
    }
    _step(
      'advance',
      highlight: {DataNode.si, DataNode.di, if (t.repeat != null) DataNode.cx},
    );
  }

  // ------------------------------------------------------------ interrupts

  void _interrupt() {
    final flow = t.flow;
    if (flow?.vector == null) return _step('nothing');
    final pushes = (t.stack?.ops ?? const <StackOp>[])
        .where((o) => o.isPush)
        .toList();
    _step(
      'int_push',
      flows: [
        for (final p in pushes)
          PathFlow(
            from: switch (p.reason) {
              StackReason.flags => DataNode.flags,
              StackReason.interruptReturnSegment => DataNode.cs,
              _ => DataNode.ip,
            },
            to: DataNode.stack,
            kind: StreamKind.data,
            value: Fmt.seg(p.value),
          ),
      ],
    );
    final vector = t.memAccesses
        .where((a) => a.purpose == AccessPurpose.vector)
        .toList();
    if (vector.length == 2) {
      _step(
        'vector',
        args: {'vector': Fmt.b(flow!.vector!)},
        flows: [
          PathFlow(
            from: DataNode.data,
            to: DataNode.ip,
            kind: StreamKind.data,
            value: Fmt.seg(vector[0].value),
            physical: vector[0].physical,
          ),
          PathFlow(
            from: DataNode.data,
            to: DataNode.cs,
            kind: StreamKind.data,
            value: Fmt.seg(vector[1].value),
            physical: vector[1].physical,
          ),
        ],
      );
    }
    if (t.service != null) {
      _step(
        'service',
        highlight: {DataNode.ax},
        args: {'vector': Fmt.b(flow!.vector!)},
      );
    }
  }

  void _port() {
    final p = t.portAccesses.firstOrNull;
    if (p == null) return _registersOnly();
    final value = _hex(p.value, p.size * 8);
    final into = p.kind == AccessKind.read;
    _step(
      into ? 'port_in' : 'port_out',
      args: {'port': p.port},
      flows: [
        PathFlow(
          from: into ? DataNode.ports : DataNode.ax,
          to: into ? DataNode.ax : DataNode.ports,
          kind: StreamKind.data,
          value: value,
        ),
      ],
    );
  }

  void _setCondition() {
    final mem = f.dataWrite;
    final write = f.mainWrite;
    if (mem == null && write == null) return;
    if (mem != null) _address(mem);
    _step('test_condition', highlight: {DataNode.flags}, args: {'condition': t.testedCondition ?? ''});
    _step('set_condition', flows: [
      PathFlow(
        from: DataNode.flags,
        to: mem == null ? DataNode.ofRegister(write!.register) : _memoryNode(mem),
        kind: StreamKind.data,
        value: Fmt.byte(mem?.value ?? Facts.partValue(write!)),
        physical: mem?.physical,
      ),
    ]);
  }

  void _registersOnly() {
    final writes = t.regWrites;
    if (writes.isEmpty && t.flags.changed == 0) return;
    _step(
      'registers',
      highlight: {
        for (final w in writes) DataNode.ofRegister(w.register),
        if (t.flags.changed != 0) DataNode.flags,
      },
    );
  }

  // ---------------------------------------------------------------- journey

  String? summary() {
    final plan = build();
    final dataFlows = plan.flows
        .where((x) => x.kind == StreamKind.data)
        .toList();
    if (dataFlows.isEmpty) return null;
    if (const {
      Family.branch,
      Family.loop,
      Family.jump,
      Family.call,
      Family.ret,
      Family.iret,
      Family.flagOp,
      Family.halt,
    }.contains(f.family)) {
      return null;
    }
    String place(PathFlow x, DataNode n) => switch (n) {
      DataNode.instruction => s('chip.journey.instruction'),
      DataNode.data || DataNode.code =>
        '${s('chip.journey.memory')} ${x.physical == null ? '' : Fmt.phys(x.physical!)}'
            .trim(),
      DataNode.stack =>
        '${s('chip.journey.stack')} ${x.physical == null ? '' : Fmt.phys(x.physical!)}'
            .trim(),
      _ => _name(n),
    };
    if (f.family == Family.interrupt && t.flow?.vector != null) {
      return s('chip.journey.interrupt', {'vector': Fmt.b(t.flow!.vector!)});
    }
    final toAlu = dataFlows.where((x) => x.to == DataNode.alu).toList();
    final fromAlu = dataFlows.where((x) => x.from == DataNode.alu).toList();
    if (toAlu.isNotEmpty && fromAlu.isNotEmpty) {
      final sources = toAlu
          .map((x) => place(x, x.from))
          .toSet()
          .join(s('chip.journey.and'));
      return '$sources → ALU → ${place(fromAlu.last, fromAlu.last.to)}';
    }
    final main = dataFlows.last;
    return '${place(main, main.from)} → ${place(main, main.to)}';
  }
}
