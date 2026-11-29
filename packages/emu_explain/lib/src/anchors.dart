import 'package:emu_core/emu_core.dart';

/// Anchor ids shared by emu_explain (which names them) and lens_ui (which
/// registers widgets under them). Keep the two in sync through this file only.
abstract final class Anchors {
  static String reg(CpuRegister r) => 'reg.${r.label}';

  /// `reg.AX.hi` / `reg.AX.lo` for byte parts; `reg.AX` for the whole word.
  static String regPart(CpuRegister r, RegPart part) => switch (part) {
        RegPart.full || RegPart.doubleword => reg(r),
        RegPart.high => '${reg(r)}.hi',
        RegPart.low => '${reg(r)}.lo',
      };

  static String reg8(Reg8 r) => regPart(r.parent.register, r.part);

  static String seg(SegReg s) => 'seg.${s.label}';

  /// The segment:offset tiles of the projector view.
  static const pairCode = 'pair.CS:IP';
  static const pairData = 'pair.DS:EA';
  static const pairStack = 'pair.SS:SP';

  /// One memory byte (physical address).
  static String mem(int physical) =>
      'mem.${physical.toRadixString(16).toUpperCase().padLeft(5, '0')}';

  /// One stack row (offset inside SS).
  static String stack(int offset) =>
      'stack.${offset.toRadixString(16).toUpperCase().padLeft(4, '0')}';

  static String codeLine(int line) => 'code.line.$line';
  static const codeNext = 'code.next';

  static const alu = 'alu';

  /// The whole instruction insight card (last-resort flight target).
  static const insight = 'insight';
  static const flagsStrip = 'flags';
  static String flag(String name) => 'flags.$name';
  static const adder = 'adder';
  static const dataBus = 'bus.data';
  static const addressBus = 'bus.address';
  static const screen = 'screen';
  static String port(int port) => 'port.$port';
  static String device(String id) => 'device.$id';
}
