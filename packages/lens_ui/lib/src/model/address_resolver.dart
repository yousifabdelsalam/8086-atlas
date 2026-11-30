import 'package:emu_core/emu_core.dart';
import 'package:emu_explain/emu_explain.dart';

import 'lens_snapshot.dart';

/// A resolved "Go to" address.
final class ResolvedAddress {
  const ResolvedAddress({required this.segment, required this.offset, required this.segmentName, required this.source});

  final int segment;
  final int offset;

  /// `DS`, `ES`… or null for a literal segment.
  final String? segmentName;

  /// What the user typed, normalised.
  final String source;

  int get physical => physicalAddress(segment, offset);

  /// `0700:0122`
  String get segOff => Fmt.segOff(segment, offset);
}

/// Parses `DS:0100`, `0700:0122`, `[BX+SI]`, `ES:[DI+2]`, `arr`, `arr[1]`,
/// `07122h` (physical). Returns null with [error] set when it cannot.
final class AddressResolver {
  AddressResolver(this.registers, this.program);

  final RegisterSnapshot registers;
  final ProgramInfo program;
  String? error;

  static const _segs = {'ES': SegReg.es, 'CS': SegReg.cs, 'SS': SegReg.ss, 'DS': SegReg.ds};
  static const _regs = {
    'AX': Reg16.ax,
    'BX': Reg16.bx,
    'CX': Reg16.cx,
    'DX': Reg16.dx,
    'SP': Reg16.sp,
    'BP': Reg16.bp,
    'SI': Reg16.si,
    'DI': Reg16.di,
  };

  ResolvedAddress? resolve(String input) {
    error = null;
    final text = input.trim().toUpperCase();
    if (text.isEmpty) return _fail('Type an address');

    // Variable, optionally indexed.
    final variable = RegExp(r'^([A-Z_@?.$][\w@?.$]*)(?:\[(\d+)\])?$').firstMatch(text);
    if (variable != null && !_segs.containsKey(variable[1]) && !_regs.containsKey(variable[1])) {
      for (final v in program.variables) {
        if (v.name.toUpperCase() == variable[1]) {
          final index = int.tryParse(variable[2] ?? '0') ?? 0;
          final phys = v.physical + index * v.size;
          final seg = registers.seg(SegReg.ds);
          final off = (phys - (seg << 4)) & 0xFFFF;
          return ResolvedAddress(segment: seg, offset: off, segmentName: 'DS', source: text);
        }
      }
    }

    String? segPart;
    var offPart = text;
    final colon = text.indexOf(':');
    if (colon > 0) {
      segPart = text.substring(0, colon).trim();
      offPart = text.substring(colon + 1).trim();
    }

    if (registers.model.is64) return _resolve64(text, segPart, offPart);

    if (offPart.startsWith('[') && offPart.endsWith(']')) {
      final inner = offPart.substring(1, offPart.length - 1);
      var offset = 0;
      var usesBp = false;
      final is386 = registers.model == CpuModel.i80386;
      var hasExtended = false;
      var hasWordRegister = false;
      var hasBase = false;
      for (final term in inner.split('+')) {
        final tt = term.trim();
        final scaled = is386 ? RegExp(r'^(E[A-Z]{2})(?:\s*\*\s*([1248]))?$').firstMatch(tt) : null;
        final wide = scaled == null ? null : _regs[scaled[1]!.substring(1)];
        final r = _regs[tt];
        if (wide != null) {
          hasExtended = true;
          offset += registers.get32(wide) * (int.tryParse(scaled![2] ?? '1') ?? 1);
          if (!hasBase && scaled[2] == null) {
            hasBase = true;
            usesBp = wide == Reg16.bp || wide == Reg16.sp;
          }
        } else if (r != null) {
          hasWordRegister = true;
          offset += registers.get16(r);
          if (r == Reg16.bp) usesBp = true;
        } else {
          final n = _number(tt);
          if (n == null) return _fail("Can't read '$tt'");
          offset += n;
        }
      }
      if (hasExtended && hasWordRegister) return _fail('Use either 16-bit or 32-bit address registers.');
      if (hasExtended && (offset & 0xFFFFFFFF) > 0xFFFF) return _fail('The offset exceeds the real-mode segment limit.');
      final segName = segPart ?? (usesBp ? 'SS' : 'DS');
      final seg = _segmentValue(segName);
      if (seg == null) return _fail("Unknown segment '$segName'");
      return ResolvedAddress(segment: seg, offset: offset & 0xFFFF, segmentName: _segs.containsKey(segName) ? segName : null, source: text);
    }

    final n = _number(offPart);
    if (n == null) return _fail('Try DS:0100, [BX+SI], a variable name or 07122h');
    if (segPart == null) {
      final digits = offPart.replaceAll(RegExp(r'H$'), '').replaceFirst(RegExp('^0X'), '');
      if (digits.length >= 5 || n > 0xFFFF) {
        final phys = n & 0xFFFFF;
        return ResolvedAddress(segment: phys >> 4, offset: phys & 0xF, segmentName: null, source: text);
      }
      final ds = registers.seg(SegReg.ds);
      return ResolvedAddress(segment: ds, offset: n & 0xFFFF, segmentName: 'DS', source: text);
    }
    final seg = _segmentValue(segPart);
    if (seg == null) return _fail("Unknown segment '$segPart'");
    return ResolvedAddress(segment: seg, offset: n & 0xFFFF, segmentName: _segs.containsKey(segPart) ? segPart : null, source: text);
  }

  /// 64-bit mode: one flat address space. `0120h`, `[RBX+RSI*8+8]`, `[R12]`.
  ResolvedAddress? _resolve64(String text, String? segPart, String offPart) {
    // In 64-bit mode every segment base is 0, so DS:0100 is simply 0100.
    if (segPart != null && !_segs.containsKey(segPart)) {
      return _fail('64-bit mode has no segments: type a flat address such as 0120h or [RBX].');
    }
    final base = registers.seg(SegReg.ds);
    var address = BigInt.zero;
    if (offPart.startsWith('[') && offPart.endsWith(']')) {
      final regs = {for (final r in Reg16.values) r.quadLabel: r};
      for (final term in offPart.substring(1, offPart.length - 1).split('+')) {
        final m = RegExp(r'^([A-Z0-9]+)(?:\s*\*\s*([1248]))?$').firstMatch(term.trim());
        final r = m == null ? null : regs[m[1]];
        if (r != null) {
          address += registers.get64(r.register) * BigInt.from(int.tryParse(m![2] ?? '1') ?? 1);
        } else {
          final n = _number(term);
          if (n == null) return _fail("Can't read '${term.trim()}'");
          address += BigInt.from(n);
        }
      }
    } else {
      final n = _number(offPart);
      if (n == null) return _fail('Try a variable name, 0120h or [RBX+RSI*8]');
      address = BigInt.from(n);
    }
    address = U64.wrap(address);
    if (address > BigInt.from(0xFFFF)) return _fail('${Fmt.qword(address)}h is outside the 64 KB program space.');
    return ResolvedAddress(segment: base, offset: address.toInt(), segmentName: 'DS', source: text);
  }

  int? _segmentValue(String s) {
    final reg = _segs[s];
    if (reg != null) return registers.seg(reg);
    return _number(s);
  }

  static int? _number(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;
    if (t.startsWith('0X')) return int.tryParse(t.substring(2), radix: 16);
    if (t.endsWith('H')) t = t.substring(0, t.length - 1);
    return int.tryParse(t, radix: 16);
  }

  ResolvedAddress? _fail(String message) {
    error = message;
    return null;
  }
}
