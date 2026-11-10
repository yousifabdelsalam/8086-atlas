import 'dart:typed_data';

/// 16-bit general registers in 8086 encoding order (the `reg`/`rm` field value).
enum Reg16 {
  ax('AX'),
  cx('CX'),
  dx('DX'),
  bx('BX'),
  sp('SP'),
  bp('BP'),
  si('SI'),
  di('DI');

  const Reg16(this.label);
  final String label;

  CpuRegister get register => CpuRegister.values[index];
}

/// 8-bit registers in 8086 encoding order.
enum Reg8 {
  al('AL'),
  cl('CL'),
  dl('DL'),
  bl('BL'),
  ah('AH'),
  ch('CH'),
  dh('DH'),
  bh('BH');

  const Reg8(this.label);
  final String label;

  /// The 16-bit register that contains this byte register.
  Reg16 get parent => Reg16.values[index & 3];

  /// Whether this is the high byte (AH, CH, DH, BH).
  bool get isHigh => index >= 4;

  RegPart get part => isHigh ? RegPart.high : RegPart.low;
}

/// Segment registers in 8086 encoding order.
enum SegReg {
  es('ES'),
  cs('CS'),
  ss('SS'),
  ds('DS');

  const SegReg(this.label);
  final String label;

  CpuRegister get register => CpuRegister.values[8 + index];
}

/// Every architectural register, used by traces, snapshots and the UI.
enum CpuRegister {
  ax('AX'),
  cx('CX'),
  dx('DX'),
  bx('BX'),
  sp('SP'),
  bp('BP'),
  si('SI'),
  di('DI'),
  es('ES'),
  cs('CS'),
  ss('SS'),
  ds('DS'),
  ip('IP'),
  flags('FLAGS');

  const CpuRegister(this.label);
  final String label;

  bool get isGeneral => index < 4;
  bool get isPointerOrIndex => index >= 4 && index < 8;
  bool get isSegment => index >= 8 && index < 12;
}

/// Which part of a 16-bit register an access touched.
enum RegPart { full, low, high }

/// Bit masks of the 8086 FLAGS register.
abstract final class Flag {
  static const cf = 0x0001;
  static const pf = 0x0004;
  static const af = 0x0010;
  static const zf = 0x0040;
  static const sf = 0x0080;
  static const tf = 0x0100;
  static const ifl = 0x0200;
  static const df = 0x0400;
  static const of = 0x0800;

  /// Status flags written by arithmetic.
  static const arithmetic = cf | pf | af | zf | sf | of;

  /// Bits that exist in the register.
  static const writable = arithmetic | tf | ifl | df;

  /// Bits that always read as 1 on an 8086 (bit 1 and bits 12–15).
  static const alwaysOne = 0xF002;

  /// Normalizes a raw value the way the 8086 stores it.
  static int normalize(int value) => (value & writable) | alwaysOne;

  /// Display order used by the UI (left to right).
  static const displayOrder = <FlagInfo>[
    FlagInfo('OF', of),
    FlagInfo('DF', df),
    FlagInfo('IF', ifl),
    FlagInfo('TF', tf),
    FlagInfo('SF', sf),
    FlagInfo('ZF', zf),
    FlagInfo('AF', af),
    FlagInfo('PF', pf),
    FlagInfo('CF', cf),
  ];

  static String nameOf(int mask) =>
      displayOrder.firstWhere((f) => f.mask == mask).name;
}

/// Name and mask of one flag.
final class FlagInfo {
  const FlagInfo(this.name, this.mask);
  final String name;
  final int mask;
}

/// Mutable register file. Only the CPU executor and the machine mutate it;
/// everyone else receives a [RegisterSnapshot].
final class CpuRegisters {
  CpuRegisters() : _values = Uint16List(CpuRegister.values.length) {
    _values[CpuRegister.flags.index] = Flag.alwaysOne;
  }

  CpuRegisters._(this._values);

  final Uint16List _values;

  int operator [](CpuRegister r) => _values[r.index];
  void operator []=(CpuRegister r, int value) {
    _values[r.index] =
        r == CpuRegister.flags ? Flag.normalize(value) : value & 0xFFFF;
  }

  int get16(Reg16 r) => _values[r.index];
  void set16(Reg16 r, int value) => _values[r.index] = value & 0xFFFF;

  int get8(Reg8 r) {
    final v = _values[r.parent.index];
    return r.isHigh ? v >> 8 : v & 0xFF;
  }

  void set8(Reg8 r, int value) {
    final i = r.parent.index;
    final v = _values[i];
    _values[i] = r.isHigh
        ? (v & 0x00FF) | ((value & 0xFF) << 8)
        : (v & 0xFF00) | (value & 0xFF);
  }

  int seg(SegReg s) => _values[8 + s.index];
  void setSeg(SegReg s, int value) => _values[8 + s.index] = value & 0xFFFF;

  int get ip => _values[CpuRegister.ip.index];
  set ip(int value) => _values[CpuRegister.ip.index] = value & 0xFFFF;

  int get flags => _values[CpuRegister.flags.index];
  set flags(int value) =>
      _values[CpuRegister.flags.index] = Flag.normalize(value);

  bool flag(int mask) => (flags & mask) != 0;
  void setFlag(int mask, bool on) =>
      flags = on ? flags | mask : flags & ~mask;

  RegisterSnapshot snapshot() =>
      RegisterSnapshot._(Uint16List.fromList(_values));

  void restore(RegisterSnapshot snapshot) =>
      _values.setAll(0, snapshot._values);

  /// A deep copy, used by tests.
  CpuRegisters copy() => CpuRegisters._(Uint16List.fromList(_values));
}

/// Immutable copy of all registers.
final class RegisterSnapshot {
  RegisterSnapshot._(this._values);

  /// Builds a snapshot from explicit values (tests, sync).
  factory RegisterSnapshot.fromMap(Map<CpuRegister, int> values) {
    final regs = CpuRegisters();
    values.forEach((r, v) => regs[r] = v);
    return regs.snapshot();
  }

  final Uint16List _values;

  int operator [](CpuRegister r) => _values[r.index];
  int get16(Reg16 r) => _values[r.index];
  int get8(Reg8 r) {
    final v = _values[r.parent.index];
    return r.isHigh ? v >> 8 : v & 0xFF;
  }

  int seg(SegReg s) => _values[8 + s.index];
  int get ip => _values[CpuRegister.ip.index];
  int get flags => _values[CpuRegister.flags.index];
  bool flag(int mask) => (flags & mask) != 0;

  List<int> toList() => List.unmodifiable(_values);

  Map<String, int> toJson() => {
        for (final r in CpuRegister.values) r.label: _values[r.index],
      };
}
