import 'dart:typed_data';

enum CpuModel {
  i8086,
  i80386,

  /// x86-64 (Core i9 class) in 64-bit mode: 16 registers of 64 bits, flat
  /// addresses, REX prefixes.
  x64;

  /// 32-bit registers exist (80386 and later).
  bool get hasDoubleword => this != i8086;
  bool get is64 => this == x64;
}

/// 16-bit general registers in 8086 encoding order (the `reg`/`rm` field value).
enum Reg16 {
  ax('AX'),
  cx('CX'),
  dx('DX'),
  bx('BX'),
  sp('SP'),
  bp('BP'),
  si('SI'),
  di('DI'),
  // x86-64 only (REX.R / REX.X / REX.B): the 16-bit names are R8W…R15W.
  r8('R8W'),
  r9('R9W'),
  r10('R10W'),
  r11('R11W'),
  r12('R12W'),
  r13('R13W'),
  r14('R14W'),
  r15('R15W');

  const Reg16(this.label);
  final String label;

  /// The eight registers every x86 has (AX…DI).
  static const legacy = [ax, cx, dx, bx, sp, bp, si, di];

  bool get isNew => index >= 8;
  CpuRegister get register => index < 8 ? CpuRegister.values[index] : CpuRegister.values[CpuRegister.r8.index + index - 8];
  String get extendedLabel => isNew ? 'R${index}D' : 'E$label';

  /// 64-bit name: RAX…RDI, R8…R15.
  String get quadLabel => isNew ? 'R$index' : 'R$label';

  /// Name at [width] bits.
  String labelFor(int width) => switch (width) {
    64 => quadLabel,
    32 => extendedLabel,
    _ => label,
  };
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
  bh('BH'),
  // x86-64 only (any REX prefix): low bytes of SP, BP, SI, DI and R8…R15.
  spl('SPL'),
  bpl('BPL'),
  sil('SIL'),
  dil('DIL'),
  r8b('R8B'),
  r9b('R9B'),
  r10b('R10B'),
  r11b('R11B'),
  r12b('R12B'),
  r13b('R13B'),
  r14b('R14B'),
  r15b('R15B');

  const Reg8(this.label);
  final String label;

  /// The byte register for an encoded number 0–15 when a REX prefix is
  /// present (4–7 are then SPL…DIL, not AH…BH).
  static Reg8 withRex(int code) => code < 4 ? values[code] : values[code + 4];

  /// The register number used in a ModRM/REX encoding.
  int get code => index < 8 ? index : index - 4;

  /// Needs a REX prefix (cannot be encoded together with AH…BH).
  bool get needsRex => index >= 8;

  /// The 16-bit register that contains this byte register.
  Reg16 get parent => index < 8 ? Reg16.values[index & 3] : Reg16.values[index - 4];

  /// Whether this is the high byte (AH, CH, DH, BH).
  bool get isHigh => index >= 4 && index < 8;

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
  flags('FLAGS'),
  r8('R8'),
  r9('R9'),
  r10('R10'),
  r11('R11'),
  r12('R12'),
  r13('R13'),
  r14('R14'),
  r15('R15');

  const CpuRegister(this.label);
  final String label;

  bool get isGeneral => index < 4;
  bool get isPointerOrIndex => index >= 4 && index < 8;
  bool get isSegment => index >= 8 && index < 12;

  /// R8…R15 (x86-64 only).
  bool get isNew => index >= r8.index;

  /// Every general-purpose register (AX…DI and, in 64-bit mode, R8…R15).
  bool get isGpr => index < 8 || isNew;

  /// The general register as a [Reg16], or null.
  Reg16? get gpr => index < 8 ? Reg16.values[index] : (isNew ? Reg16.values[8 + index - r8.index] : null);

  /// Name at [width] bits (`RAX`, `EAX`, `AX`; `R8`, `R8D`, `R8W`).
  String labelFor(int width) => gpr?.labelFor(width) ?? label;
}

/// Which part of a register an access touched.
enum RegPart { full, low, high, doubleword, quadword }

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

  static String nameOf(int mask) => displayOrder.firstWhere((f) => f.mask == mask).name;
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
  CpuRegisters({this.model = CpuModel.i8086})
    : _values = model.hasDoubleword ? Uint32List(CpuRegister.values.length) : Uint16List(CpuRegister.values.length),
      _high = Uint32List(model.is64 ? CpuRegister.values.length : 0) {
    flags = 0;
  }

  final CpuModel model;
  final List<int> _values;

  /// Upper 32 bits of each register in 64-bit mode. Kept apart so that
  /// every value stays exact in JavaScript too (no 64-bit ints there).
  final Uint32List _high;

  int operator [](CpuRegister r) => _values[r.index] & 0xFFFF;
  void operator []=(CpuRegister r, int value) {
    if (r == CpuRegister.flags) {
      flags = value;
    } else if (r.index < 8) {
      set16(Reg16.values[r.index], value);
    } else {
      _values[r.index] = value & 0xFFFF;
    }
  }

  int get16(Reg16 r) => _values[r.register.index] & 0xFFFF;
  void set16(Reg16 r, int value) {
    final i = r.register.index;
    _values[i] = (_values[i] & 0xFFFF0000) | (value & 0xFFFF);
  }

  int get32(Reg16 r) => _values[r.register.index];

  /// In 64-bit mode a 32-bit write also clears the upper half (as on the CPU).
  void set32(Reg16 r, int value) {
    _values[r.register.index] = value & 0xFFFFFFFF;
    if (model.is64) _high[r.register.index] = 0;
  }

  /// Upper 32 bits (64-bit mode; 0 otherwise).
  int high32(Reg16 r) => model.is64 ? _high[r.register.index] : 0;

  BigInt get64(Reg16 r) => U64.of(high32(r), get32(r));
  void set64(Reg16 r, BigInt value) {
    _values[r.register.index] = U64.low(value);
    _high[r.register.index] = U64.high(value);
  }

  int get8(Reg8 r) {
    final v = get16(r.parent);
    return r.isHigh ? v >> 8 : v & 0xFF;
  }

  void set8(Reg8 r, int value) {
    final i = r.parent.register.index;
    final v = _values[i];
    _values[i] = r.isHigh ? (v & 0xFFFF00FF) | ((value & 0xFF) << 8) : (v & 0xFFFFFF00) | (value & 0xFF);
  }

  int seg(SegReg s) => _values[8 + s.index];
  void setSeg(SegReg s, int value) => _values[8 + s.index] = value & 0xFFFF;

  int get ip => _values[CpuRegister.ip.index];
  set ip(int value) => _values[CpuRegister.ip.index] = value & 0xFFFF;

  int get flags => _values[CpuRegister.flags.index];
  set flags(int value) => _values[CpuRegister.flags.index] = model.hasDoubleword ? (value & 0x7FD5) | 2 : Flag.normalize(value);

  bool flag(int mask) => (flags & mask) != 0;
  void setFlag(int mask, bool on) => flags = on ? flags | mask : flags & ~mask;

  RegisterSnapshot snapshot() => RegisterSnapshot._(
    model,
    model.hasDoubleword ? Uint32List.fromList(_values) : Uint16List.fromList(_values),
    Uint32List.fromList(_high),
  );

  void restore(RegisterSnapshot snapshot) {
    _values.setAll(0, snapshot._values);
    _high.setAll(0, snapshot._high);
  }

  /// A deep copy, used by tests.
  CpuRegisters copy() => CpuRegisters(model: model)..restore(snapshot());
}

/// Immutable copy of all registers.
final class RegisterSnapshot {
  RegisterSnapshot._(this.model, this._values, this._high);

  /// Builds a snapshot from explicit values (tests, sync).
  factory RegisterSnapshot.fromMap(Map<CpuRegister, int> values, {CpuModel model = CpuModel.i8086}) {
    final regs = CpuRegisters(model: model);
    values.forEach((r, v) {
      if (model.hasDoubleword && r.isGpr) {
        regs.set32(r.gpr!, v);
      } else {
        regs[r] = v;
      }
    });
    return regs.snapshot();
  }

  final CpuModel model;
  final List<int> _values;
  final Uint32List _high;

  int operator [](CpuRegister r) => _values[r.index] & 0xFFFF;
  int get16(Reg16 r) => _values[r.register.index] & 0xFFFF;
  int get32(Reg16 r) => _values[r.register.index];

  /// Low 32 bits of any register (the whole value below 64-bit mode).
  int low32(CpuRegister r) => _values[r.index];

  /// Upper 32 bits of a register in 64-bit mode, else 0.
  int high32(CpuRegister r) => _high.isEmpty ? 0 : _high[r.index];
  BigInt get64(CpuRegister r) => U64.of(high32(r), low32(r));
  int get8(Reg8 r) {
    final v = get16(r.parent);
    return r.isHigh ? v >> 8 : v & 0xFF;
  }

  int seg(SegReg s) => _values[8 + s.index];
  int get ip => _values[CpuRegister.ip.index];
  int get flags => _values[CpuRegister.flags.index];
  bool flag(int mask) => (flags & mask) != 0;

  List<int> toList() => List.unmodifiable(_values);
  List<int> highList() => List.unmodifiable(_high);

  Map<String, int> toJson() => {
    for (final r in CpuRegister.values) r.label: _values[r.index],
    if (_high.isNotEmpty)
      for (final r in CpuRegister.values) '${r.label}.high': _high[r.index],
  };
}

/// Exact 64-bit values as [BigInt] (JavaScript has no 64-bit ints) and
/// helpers to split them into the two 32-bit halves the registers store.
abstract final class U64 {
  static final BigInt mask = (BigInt.one << 64) - BigInt.one;
  static final BigInt _m32 = BigInt.from(0xFFFFFFFF);

  static BigInt of(int high, int low) => (BigInt.from(high & 0xFFFFFFFF) << 32) | BigInt.from(low & 0xFFFFFFFF);
  static int low(BigInt v) => (v & _m32).toInt();
  static int high(BigInt v) => ((v >> 32) & _m32).toInt();
  static BigInt wrap(BigInt v) => v & mask;

  /// Two's-complement value of the low [width] bits.
  static BigInt signed(BigInt v, int width) => v.toUnsigned(width).toSigned(width);

  /// Sign-extends the low [width] bits of an int to 64 bits.
  static BigInt extend(int value, int width) => wrap(BigInt.from(value).toUnsigned(width).toSigned(width));

  /// `FFFFFFFFFFFFFFFF` (16 digits, no suffix).
  static String hex(BigInt v) => wrap(v).toRadixString(16).toUpperCase().padLeft(16, '0');
}
