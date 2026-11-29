import 'package:emu_core/emu_core.dart';

import 'facts.dart';
import 'format.dart';
import 'l10n/strings.dart';
import 'model.dart';

/// Builds the insight card text from a trace.
final class InsightBuilder {
  InsightBuilder(this.f, this.s);

  final Facts f;
  final ExplainStrings s;
  final List<CalcLine> _lines = [];

  StepTrace get t => f.trace;

  Insight build() {
    final title = _title();
    _calculations();
    final modrm = f.decoded.modrm?.binary;
    final sib = f.decoded.memoryOperand?.sib;
    return Insight(
      instruction: f.instruction,
      title: title,
      lines: List.unmodifiable(_lines),
      flags: _flagReasons(),
      bytes: Fmt.bytes(t.bytes),
      modrm: sib == null ? modrm : '$modrm / SIB ${sib.toRadixString(2).padLeft(8, '0')}',
      addressingMode: s('mode.${f.decoded.addressingMode.name}'),
      line: f.line,
      notes: _notes(),
    );
  }

  void _add(List<Span> spans) => _lines.add(CalcLine(spans));

  // ------------------------------------------------------------------ titles

  String _title() {
    final ops = f.decoded.operands;
    String op(int i) => i < ops.length ? f.nameOf(ops[i]) : '';
    final size = switch (f.width) {
      8 => s('word.byte'),
      32 => s('word.doubleword'),
      64 => s('word.quadword'),
      _ => s('word.word'),
    };
    switch (f.family) {
      case Family.move:
        return ops.length > 1 && ops[1] is ImmOperand
            ? s('title.mov_imm', {'value': op(1), 'dst': op(0)})
            : s('title.mov_reg', {'src': op(1), 'dst': op(0)});
      case Family.moveRead:
        if (f.mnemonic == Mnemonic.xlat) return s('title.xlat');
        return s('title.mov_read', {'size': size, 'dst': op(0), 'src': op(1)});
      case Family.moveWrite:
        return s('title.mov_write', {'size': size, 'src': op(1), 'dst': op(0)});
      case Family.alu:
        final m = f.mnemonic.name;
        return s('title.alu.$m', {'dst': op(0), 'src': op(1)});
      case Family.mulDiv:
        final key = f.isMultiply ? 'mul' : 'div';
        return s('title.$key', {
          'acc': switch (f.width) {
            8 => f.isMultiply ? 'AL' : 'AX',
            32 => f.isMultiply ? 'EAX' : 'EDX:EAX',
            64 => f.isMultiply ? 'RAX' : 'RDX:RAX',
            _ => f.isMultiply ? 'AX' : 'DX:AX',
          },
          'src': op(0),
          'signed': f.mnemonic == Mnemonic.imul || f.mnemonic == Mnemonic.idiv ? s('word.signed') : s('word.unsigned'),
        });
      case Family.push:
        return f.mnemonic == Mnemonic.pushf ? s('title.pushf') : s('title.push', {'src': op(0)});
      case Family.pop:
        return f.mnemonic == Mnemonic.popf ? s('title.popf') : s('title.pop', {'dst': op(0)});
      case Family.pushAll:
        return s('title.pusha', {'regs': f.width == 32 ? 'EAX, ECX, EDX, EBX, ESP, EBP, ESI, EDI' : 'AX, CX, DX, BX, SP, BP, SI, DI'});
      case Family.popAll:
        return s('title.popa');
      case Family.call:
        return s('title.call', {'target': _targetName()});
      case Family.ret:
        return s('title.ret');
      case Family.branch:
        final flow = t.flow!;
        return s(flow.taken ? 'title.branch_taken' : 'title.branch_not_taken', {
          'mnemonic': f.decoded.mnemonicText,
          'condition': flow.conditionText ?? '',
          'target': _targetName(),
        });
      case Family.loop:
        return s(t.flow!.taken ? 'title.loop_taken' : 'title.loop_done', {'target': _targetName()});
      case Family.setCondition:
        return s('title.set_condition', {'dst': op(0)});
      case Family.jump:
        return s('title.jmp', {'target': _targetName()});
      case Family.string:
        final key = 'title.string.${f.mnemonic.name}';
        return s(f.is64 && s.has('${key}64') ? '${key}64' : key, {'size': size});
      case Family.interrupt:
        final service = t.service;
        final vector = t.flow?.vector ?? 0;
        if (service != null) {
          return s('title.int_service', {'vector': Fmt.b(vector), 'service': _serviceText(service)});
        }
        if (t.flow?.taken == false) return s('title.into_skip');
        return s('title.int', {'vector': Fmt.b(vector)});
      case Family.iret:
        return s('title.iret');
      case Family.port:
        return f.mnemonic == Mnemonic.in_
            ? s('title.in', {'dst': op(0), 'port': _portText()})
            : s('title.out', {'src': op(1), 'port': _portText()});
      case Family.exchange:
        return s('title.xchg', {'a': op(0), 'b': op(1)});
      case Family.lea:
        return s('title.${f.mnemonic.name}', {'dst': op(0), 'src': op(1)});
      case Family.flagOp:
        return s('title.flag.${f.mnemonic.name}');
      case Family.convert:
        final key = switch (f.mnemonic) {
          Mnemonic.cbw when f.width == 16 => 'cwde',
          Mnemonic.cbw when f.width == 32 => 'cdqe',
          Mnemonic.cwd when f.width == 32 => 'cdq',
          Mnemonic.cwd when f.width == 64 => 'cqo',
          _ => f.mnemonic.name,
        };
        return s('title.convert.$key');
      case Family.halt:
        return s('title.hlt');
      case Family.other:
        return s('title.other', {'mnemonic': f.decoded.mnemonicText});
    }
  }

  String _targetName() {
    final flow = t.flow;
    if (flow == null) return '';
    return f.labelAt(flow.targetSegment, flow.targetOffset) ??
        (flow.far ? Fmt.segOff(flow.targetSegment, flow.targetOffset) : Fmt.w(flow.targetOffset));
  }

  String _portText() {
    final p = t.portAccesses.firstOrNull;
    return p == null ? '?' : '${p.port}';
  }

  String _serviceText(ServiceCall c) {
    final key = 'service.${c.name}';
    final args = <String, Object?>{
      for (final e in c.details.entries) e.key: e.key == 'char' ? _charText(e.value as int) : e.value,
      'function': c.function == null ? '' : Fmt.b(c.function!),
      'vector': Fmt.b(c.vector),
    };
    return s.has(key) ? s(key, args) : s('service.unsupported', args);
  }

  static String _charText(int c) {
    if (c == 0x0D) return 'CR';
    if (c == 0x0A) return 'LF';
    if (c < 0x20 || c > 0x7E) return Fmt.b(c);
    return "'${String.fromCharCode(c)}'";
  }

  // ------------------------------------------------------------ calculations

  void _calculations() {
    switch (f.family) {
      case Family.moveRead || Family.moveWrite || Family.exchange:
        _addressLines();
        _readLine();
        _writeLine();
        _registerLines();
      case Family.move || Family.convert || Family.flagOp:
        _registerLines();
      case Family.lea:
        _effectiveAddressLine();
        _readLine();
        _registerLines();
      case Family.alu:
        _addressLines();
        _readLine();
        _aluLine();
        _writeLine();
        _registerLines();
      case Family.mulDiv:
        _addressLines();
        _readLine();
        _mulDivLine();
        _registerLines();
      case Family.push || Family.pop || Family.pushAll || Family.popAll || Family.call || Family.ret || Family.iret:
        _addressLines();
        _readLine();
        _stackLines();
        _registerLines(skipStackPointer: true);
        _flowLine();
      case Family.branch || Family.loop || Family.jump:
        _registerLines();
        _flowLine();
      case Family.setCondition:
        _add([Span(t.testedCondition ?? '')]);
        _addressLines();
        _writeLine();
        _registerLines();
      case Family.string:
        _stringLines();
      case Family.interrupt:
        _stackLines();
        _vectorLine();
        _registerLines(skipStackPointer: true);
      case Family.port:
        _portLines();
        _registerLines();
      case Family.halt || Family.other:
        _registerLines();
    }
  }

  /// `EA = BX + SI = 0120h + 0002h = 0122h` then the physical address.
  void _addressLines() {
    final a = f.dataRead ?? f.dataWrite;
    if (a == null) return;
    _effectiveAddressLine();
    if (f.is64) {
      // 64-bit mode: flat memory, no segment is added.
      _add([Span(s('calc.flat_address')), Span(f.placeOf(a), SpanRole.physical)]);
      return;
    }
    final segName = a.segmentRegister?.label ?? Fmt.seg(a.segment);
    _add([
      Span(s('calc.physical_label')),
      Span(' = $segName×10h + ${s('calc.ea')} = '),
      Span(Fmt.phys(a.segment << 4)),
      Span(' + '),
      Span(Fmt.w(a.offset), SpanRole.address),
      Span(' = '),
      Span(f.placeOf(a), SpanRole.physical),
    ]);
  }

  void _effectiveAddressLine() {
    final mem = f.decoded.memoryOperand;
    final ea = t.effectiveAddress;
    if (mem == null || ea == null) return;
    if (mem.isDirect) {
      final name = f.context.variableAt((f.dataRead ?? f.dataWrite)?.physical ?? -1);
      _add([Span('${s('calc.ea')} = '), if (name != null) Span('$name = '), Span(Fmt.sized(ea, mem.addressWidth), SpanRole.address)]);
      return;
    }
    final names = <String>[];
    final values = <String>[];
    for (final (read: r, :scale) in f.addressTerms) {
      final width = switch (r.part) {
        RegPart.quadword => 64,
        RegPart.doubleword => 32,
        _ => 16,
      };
      names.add(Facts.addressTermName(r, scale));
      values.add('${Fmt.sized(r.wide ?? r.value, width)}${scale == 1 ? '' : '*$scale'}');
    }
    if (mem.hasDisplacement && mem.displacement != 0) {
      names.add(s('calc.displacement'));
      values.add(Fmt.sized(mem.displacement, mem.addressWidth));
    }
    _add([
      Span('${s('calc.ea')} = ${names.join(' + ')} = ${values.join(' + ')} = '),
      Span(Fmt.sized(ea, mem.addressWidth), SpanRole.address),
    ]);
  }

  void _readLine() {
    final a = f.dataRead;
    if (a == null) return;
    if (a.size > 1) {
      _add([
        Span('${s('calc.read')} ${Fmt.bytes(a.bytes)} → ${s('calc.little_endian')} → '),
        Span(Fmt.sized(a.v, a.size * 8), SpanRole.changed),
      ]);
    } else {
      _add([Span('${s('calc.read')} '), Span(Fmt.b(a.value), SpanRole.changed)]);
    }
  }

  void _writeLine() {
    final a = f.dataWrite;
    if (a == null) return;
    _add([
      Span('${s('calc.write')} '),
      Span(Fmt.bytes(a.bytes), SpanRole.changed),
      Span(' → ${f.placeOf(a)}'),
      if (a.size > 1) Span(' (${s('calc.low_byte_first')})'),
      Span(' ${s('calc.was', {'value': Fmt.bytes(a.oldBytes)})}'),
    ]);
  }

  void _registerLines({bool skipStackPointer = false}) {
    for (final w in t.regWrites) {
      if (skipStackPointer && w.register == CpuRegister.sp) continue;
      if (f.family == Family.string && (w.register == CpuRegister.si || w.register == CpuRegister.di)) {
        continue;
      }
      final width = Facts.partWidth(w);
      _add([
        Span('${Facts.partName(w)} ← '),
        Span(Fmt.sized(Facts.partValue(w), width), SpanRole.changed),
        Span(' ${s('calc.was', {'value': Fmt.sized(Facts.partValue(w, old: true), width)})}'),
      ]);
      if (Facts.clearedUpper(w)) {
        _add([
          Span(s('calc.zero_upper', {'reg': w.register.labelFor(64), 'value': '${Fmt.qword(w.newWide!)}h'})),
        ]);
      }
    }
  }

  static const _symbols = {
    Mnemonic.add: '+',
    Mnemonic.adc: '+',
    Mnemonic.inc: '+',
    Mnemonic.xadd: '+',
    Mnemonic.sub: '−',
    Mnemonic.sbb: '−',
    Mnemonic.cmp: '−',
    Mnemonic.dec: '−',
    Mnemonic.neg: '−',
    Mnemonic.and: 'AND',
    Mnemonic.or: 'OR',
    Mnemonic.xor: 'XOR',
    Mnemonic.test: 'AND',
  };

  void _aluLine() {
    final alu = t.alu;
    if (alu == null) return;
    final w = alu.width;
    if (alu.mnemonic == Mnemonic.not) {
      _add([Span('NOT ${Fmt.sized(alu.va, w)} = '), Span(Fmt.sized(alu.vr, w), SpanRole.changed)]);
      return;
    }
    final symbol = _symbols[alu.mnemonic];
    if (symbol == null) {
      // Shifts and rotates.
      _add([
        Span(
          s('calc.shift', {
            'mnemonic': alu.mnemonic.text,
            'value': Fmt.sized(alu.va, w),
            'count': alu.b,
            'bits': Fmt.bits(alu.va, w),
            'result_bits': Fmt.bits(alu.vr, w),
          }),
        ),
        Span(' = '),
        Span(Fmt.sized(alu.vr, w), SpanRole.changed),
      ]);
      return;
    }
    final carry = alu.carryIn != 0 ? ' $symbol CF(1)' : '';
    final keep = alu.mnemonic == Mnemonic.cmp || alu.mnemonic == Mnemonic.test;
    _add([
      Span('${Fmt.sized(alu.va, w)} $symbol ${Fmt.sized(alu.vb, w)}$carry = '),
      Span(Fmt.sized(alu.vr, w), keep ? SpanRole.plain : SpanRole.changed),
      if (keep) Span(' (${s('calc.flags_only')})'),
    ]);
    if (alu.mnemonic != Mnemonic.and && alu.mnemonic != Mnemonic.or && alu.mnemonic != Mnemonic.xor && alu.mnemonic != Mnemonic.test) {
      _add([
        Span(
          s('calc.decimal', {
            'a': Fmt.unsigned(alu.va, w),
            'b': Fmt.unsigned(alu.vb, w),
            'sa': Fmt.signedAny(alu.va, w),
            'sb': Fmt.signedAny(alu.vb, w),
            'sr': Fmt.signedAny(alu.vr, w),
            'op': symbol,
          }),
        ),
      ]);
    }
  }

  void _mulDivLine() {
    final alu = t.alu;
    if (alu == null) return;
    final w = alu.width;
    final signed = alu.mnemonic == Mnemonic.imul || alu.mnemonic == Mnemonic.idiv;
    Object dec(Object v) => signed ? Fmt.signedAny(v, w) : Fmt.unsigned(v, w);
    BigInt big(Object v) => (v is BigInt ? v : BigInt.from(v as int)).toUnsigned(w);
    BigInt pair(Object high, Object low) => (big(high) << w) | big(low);
    if (f.isMultiply) {
      final product = pair(alu.vu, alu.vr);
      _add([
        Span('${dec(alu.va)} × ${dec(alu.vb)} = '),
        Span('${signed ? product.toSigned(w * 2) : product}', SpanRole.changed),
        Span(' = ${Fmt.pair(alu.vu, alu.vr, w)}'),
      ]);
    } else {
      final dividend = w >= 32 ? pair(alu.vdh, alu.va) : BigInt.from(alu.a);
      _add([
        Span(s('calc.divide', {'a': signed ? dividend.toSigned(w * 2) : dividend, 'b': dec(alu.vb), 'q': dec(alu.vr), 'r': dec(alu.vu)})),
      ]);
    }
  }

  void _stackLines() {
    final stack = t.stack;
    if (stack == null) return;
    final ss = t.memAccesses.where((a) => a.purpose == AccessPurpose.stack).firstOrNull?.segment;
    for (final op in stack.ops) {
      final reason = s('stack.${op.reason.name}');
      final spName = f.is64 ? 'RSP' : 'SP';
      if (op.isPush) {
        _add([
          Span('$spName = ${f.sp(op.spBefore)} − ${op.size} = '),
          Span(f.sp(op.spAfter), SpanRole.stack),
          Span(' · ${s('calc.push_value', {'value': Fmt.sized(op.v, op.size * 8), 'reason': reason})}'),
        ]);
      } else {
        _add([
          Span(s('calc.pop_value', {'value': Fmt.sized(op.v, op.size * 8), 'reason': reason})),
          Span(' · $spName = ${f.sp(op.spBefore)} + ${op.size} = '),
          Span(f.sp(op.spAfter), SpanRole.stack),
        ]);
      }
    }
    if (ss != null && stack.ops.length == 1 && !f.is64) {
      final op = stack.ops.single;
      final at = op.isPush ? op.spAfter : op.spBefore;
      _add([
        Span('${s('calc.physical_label')} = SS×10h + SP = ${Fmt.phys(ss << 4)} + ${Fmt.w(at)} = '),
        Span(Fmt.phys(((ss << 4) + at) & 0xFFFFF), SpanRole.physical),
      ]);
    }
    if (stack.extraRelease > 0) {
      _add([
        Span(s('calc.release', {'bytes': stack.extraRelease})),
      ]);
    }
  }

  void _flowLine() {
    final flow = t.flow;
    if (flow == null) return;
    switch (flow.kind) {
      case FlowKind.branch || FlowKind.loop:
        _add([
          Span('${flow.conditionText ?? ''} → '),
          Span(
            flow.taken ? s('calc.taken', {'target': Fmt.w(flow.targetOffset)}) : s('calc.not_taken', {'next': Fmt.w(flow.fallThrough)}),
            SpanRole.code,
          ),
        ]);
      case FlowKind.jump || FlowKind.call || FlowKind.ret || FlowKind.iret:
        _add([
          Span(f.is64 ? 'RIP ← ' : 'IP ← '),
          Span(f.is64 ? '${Fmt.qword(flow.targetOffset)}h' : Fmt.w(flow.targetOffset), SpanRole.code),
          if (flow.far) Span(' · CS ← ${Fmt.seg(flow.targetSegment)}'),
        ]);
      case FlowKind.interrupt || FlowKind.halt:
        break;
    }
  }

  void _stringLines() {
    final reads = t.memAccesses.where((a) => a.purpose == AccessPurpose.string);
    for (final a in reads) {
      final via = a.segmentRegister?.label ?? Fmt.seg(a.segment);
      final index = a.segmentRegister == SegReg.es ? 'DI' : 'SI';
      _add([
        if (f.is64) ...[
          Span('${a.kind == AccessKind.read ? s('calc.read') : s('calc.write')} [R$index] = '),
          Span(f.placeOf(a), SpanRole.address),
          Span(' → '),
        ] else ...[
          Span('${a.kind == AccessKind.read ? s('calc.read') : s('calc.write')} $via:$index = '),
          Span(Fmt.segOff(a.segment, a.offset), SpanRole.address),
          Span(' = ${f.placeOf(a)} → '),
        ],
        Span(Fmt.bytes(a.bytes), SpanRole.changed),
      ]);
    }
    _aluLine();
    for (final w in t.regWrites) {
      if (w.register == CpuRegister.si || w.register == CpuRegister.di) {
        final delta = (w.newValue - w.oldValue) & 0xFFFF;
        final sign = delta > 0x7FFF ? '−' : '+';
        final amount = delta > 0x7FFF ? 0x10000 - delta : delta;
        _add([
          Span('${Facts.partName(w)} = ${Fmt.sized(Facts.partValue(w, old: true), Facts.partWidth(w))} $sign $amount = '),
          Span(Fmt.sized(Facts.partValue(w), Facts.partWidth(w)), SpanRole.changed),
        ]);
      }
    }
    final rep = t.repeat;
    if (rep != null) {
      _add([
        Span('${f.is64 ? 'RCX' : 'CX'}: ${rep.cxBefore} → '),
        Span('${rep.cxAfter}', SpanRole.changed),
        Span(' · ${rep.finished ? s('calc.repeat_done') : s('calc.repeat_again')}'),
      ]);
    }
    _registerLines();
  }

  void _vectorLine() {
    final vector = t.flow?.vector;
    if (vector == null) return;
    final v = t.memAccesses.where((a) => a.purpose == AccessPurpose.vector).toList();
    if (v.length == 2) {
      _add([
        Span(s('calc.vector', {'vector': Fmt.b(vector), 'at': Fmt.segOff(0, vector * 4)})),
        Span(' → '),
        Span(Fmt.segOff(v[1].value, v[0].value), SpanRole.code),
      ]);
    }
    final service = t.service;
    if (service != null) {
      _add([Span(_serviceText(service), SpanRole.changed)]);
    }
  }

  void _portLines() {
    for (final p in t.portAccesses) {
      _add([
        Span(
          p.kind == AccessKind.read
              ? s('calc.port_in', {'port': p.port, 'value': Fmt.sized(p.value, p.size * 8)})
              : s('calc.port_out', {'port': p.port, 'value': Fmt.sized(p.value, p.size * 8)}),
        ),
      ]);
    }
  }

  // ------------------------------------------------------------------- flags

  List<FlagReason> _flagReasons() {
    final delta = t.flags;
    final reasons = <FlagReason>[];
    for (final info in Flag.displayOrder) {
      final mask = info.mask;
      final changed = delta.changed & mask != 0;
      if (!changed) continue;
      final value = delta.isSet(mask);
      final undefined = delta.undefined & mask != 0;
      reasons.add(
        FlagReason(
          name: info.name,
          value: value,
          changed: true,
          undefined: undefined,
          reason: undefined ? s('flag.undefined') : _flagReason(info.name, value),
        ),
      );
    }
    return reasons;
  }

  String _flagReason(String name, bool value) {
    final alu = t.alu;
    final m = alu?.mnemonic;
    final bit = value ? 1 : 0;
    if (alu == null || m == null) {
      return switch (f.mnemonic) {
        Mnemonic.popf || Mnemonic.iret => s('flag.restored_stack'),
        Mnemonic.sahf => s('flag.restored_ah'),
        _ => s('flag.set_by', {'mnemonic': f.decoded.mnemonicText, 'value': bit}),
      };
    }
    final w = alu.width;
    final top = w - 1;
    final result = alu.result;
    final isSub = const {Mnemonic.sub, Mnemonic.sbb, Mnemonic.cmp, Mnemonic.neg, Mnemonic.dec, Mnemonic.cmps, Mnemonic.scas}.contains(m);
    final isLogic = const {Mnemonic.and, Mnemonic.or, Mnemonic.xor, Mnemonic.test}.contains(m);
    final isShift = const {Mnemonic.shl, Mnemonic.shr, Mnemonic.sar, Mnemonic.rol, Mnemonic.ror, Mnemonic.rcl, Mnemonic.rcr}.contains(m);
    final isMul = const {Mnemonic.mul, Mnemonic.imul}.contains(m);
    switch (name) {
      case 'ZF':
        return s('flag.zf.$bit');
      case 'SF':
        return s('flag.sf.$bit', {'top': top});
      case 'PF':
        final ones = Fmt.ones(result);
        return s('flag.pf.$bit', {'byte': Fmt.b(result), 'ones': ones});
      case 'AF':
        return s(isSub ? 'flag.af_sub.$bit' : 'flag.af.$bit');
      case 'CF':
        if (isLogic) return s('flag.logic_clear');
        if (isMul) return s('flag.mul.$bit', {'upper': w == 8 ? 'AH' : (w == 32 ? 'EDX' : 'DX')});
        if (isShift) return s('flag.cf_shift', {'bit': bit});
        return isSub
            ? s('flag.cf_sub.$bit', {'a': Fmt.sized(alu.va, w), 'b': Fmt.sized(alu.vb, w)})
            : s('flag.cf.$bit', {'max': w == 8 ? 255 : 65535, 'top': top});
      case 'OF':
        if (isLogic) return s('flag.logic_clear');
        if (isMul) return s('flag.mul.$bit', {'upper': w == 8 ? 'AH' : (w == 32 ? 'EDX' : 'DX')});
        if (isShift) return s('flag.of_shift.$bit');
        final sa = Fmt.signed(alu.a, w);
        final sb = Fmt.signed(alu.b, w);
        return s('flag.of.$bit', {
          'a': sa,
          'b': sb,
          'op': isSub ? '−' : '+',
          'size': w == 8 ? s('word.byte') : s('word.word'),
          'min': w == 8 ? -128 : -32768,
          'max': w == 8 ? 127 : 32767,
        });
      default:
        return s('flag.set_by', {'mnemonic': f.decoded.mnemonicText, 'value': bit});
    }
  }

  List<String> _notes() => [for (final n in t.notices) n.message];
}
