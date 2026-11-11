import 'dart:math' as math;
import 'dart:ui';

import 'package:emu_explain/emu_explain.dart';

/// Fixed geometry of the Chip View diagram in design pixels (1872 × 800).
/// Everything (boxes, buses, routes) is defined here once so painters and
/// widgets agree to the pixel.
abstract final class ChipLayout {
  static const size = Size(1872, 800);

  static const processor = Rect.fromLTWH(0, 0, 1250, 800);
  static const memory = Rect.fromLTWH(1290, 0, 582, 800);

  static const control = Rect.fromLTWH(60, 56, 1130, 84);

  /// Internal data bus (centre line y = 380).
  static const busY = 380.0;
  static const busLeft = 60.0;
  static const busRight = 1290.0;

  static const addressBusY = 685.0;

  static const _regTop = 200.0;
  static const _regSize = Size(210, 110);
  static const _lowTop = 460.0;
  static const _segTop = 630.0;

  static final Map<DataNode, Rect> boxes = {
    DataNode.ax: Rect.fromLTWH(60, _regTop, _regSize.width, _regSize.height),
    DataNode.bx: Rect.fromLTWH(310, _regTop, _regSize.width, _regSize.height),
    DataNode.cx: Rect.fromLTWH(560, _regTop, _regSize.width, _regSize.height),
    DataNode.dx: Rect.fromLTWH(810, _regTop, _regSize.width, _regSize.height),
    DataNode.alu: const Rect.fromLTWH(60, _lowTop, 300, 110),
    DataNode.sp: const Rect.fromLTWH(390, _lowTop, 160, 110),
    DataNode.bp: const Rect.fromLTWH(570, _lowTop, 160, 110),
    DataNode.si: const Rect.fromLTWH(750, _lowTop, 160, 110),
    DataNode.di: const Rect.fromLTWH(930, _lowTop, 160, 110),
    DataNode.flags: const Rect.fromLTWH(1110, _lowTop, 120, 110),
    DataNode.cs: const Rect.fromLTWH(60, _segTop, 122, 104),
    DataNode.ds: const Rect.fromLTWH(192, _segTop, 122, 104),
    DataNode.ss: const Rect.fromLTWH(324, _segTop, 122, 104),
    DataNode.es: const Rect.fromLTWH(456, _segTop, 122, 104),
    DataNode.ip: const Rect.fromLTWH(588, _segTop, 122, 104),
    DataNode.adder: const Rect.fromLTWH(720, _segTop, 500, 110),
    DataNode.instruction: control,
    DataNode.code: const Rect.fromLTWH(1310, 56, 540, 90),
    DataNode.data: const Rect.fromLTWH(1310, 160, 540, 90),
    DataNode.stack: const Rect.fromLTWH(1310, 300, 540, 200),
    DataNode.ports: const Rect.fromLTWH(1310, 536, 540, 60),
  };

  static const decoder = Rect.fromLTWH(1310, 630, 540, 110);

  /// Stack rows inside the stack block (top to bottom).
  static Rect stackRow(int i) => Rect.fromLTWH(1310, 300 + i * 68.0, 540, 60);

  static Offset _c(DataNode n) => boxes[n]!.center;

  /// From a block to the data bus (last point lies on the bus line).
  static List<Offset> entry(DataNode n, {double? rowY}) {
    final r = boxes[n]!;
    switch (n) {
      case DataNode.ax || DataNode.bx || DataNode.cx || DataNode.dx:
        return [Offset(r.center.dx, r.bottom), Offset(r.center.dx, busY)];
      case DataNode.alu ||
          DataNode.sp ||
          DataNode.bp ||
          DataNode.si ||
          DataNode.di ||
          DataNode.flags:
        return [Offset(r.center.dx, r.top), Offset(r.center.dx, busY)];
      case DataNode.cs ||
          DataNode.ds ||
          DataNode.ss ||
          DataNode.es ||
          DataNode.ip:
        return [
          Offset(r.center.dx, r.top),
          Offset(r.center.dx, 606),
          const Offset(372, 606),
          const Offset(372, busY),
        ];
      case DataNode.instruction:
        return [Offset(1150, r.bottom), const Offset(1150, busY)];
      case DataNode.adder:
        return [
          Offset(r.center.dx, r.top),
          Offset(r.center.dx, 596),
          const Offset(1240, 596),
          const Offset(1240, busY),
        ];
      case DataNode.code || DataNode.data || DataNode.ports:
        final y = r.center.dy;
        return [Offset(r.left, y), Offset(1270, y), const Offset(1270, busY)];
      case DataNode.stack:
        final y = rowY ?? r.center.dy;
        return [Offset(r.left, y), Offset(1270, y), const Offset(1270, busY)];
    }
  }

  /// Route of a data flow: block → bus → block.
  static Path dataRoute(
    DataNode from,
    DataNode to, {
    double? fromRowY,
    double? toRowY,
  }) {
    final points = dataPoints(from, to, fromRowY: fromRowY, toRowY: toRowY);
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    return path;
  }

  /// Corner points of a data flow: block → bus → block.
  static List<Offset> dataPoints(
    DataNode from,
    DataNode to, {
    double? fromRowY,
    double? toRowY,
  }) => [
    ...entry(from, rowY: fromRowY),
    ...entry(to, rowY: toRowY).reversed,
  ];

  /// How far along a flow's route the value chip travels: it stops where
  /// the route leaves the bus for the destination block, so it never covers
  /// the block's contents.
  static double chipStop(PathFlow f, double length, double? stackRowY) {
    if (f.kind != StreamKind.data) return length;
    final points = dataPoints(
      f.from,
      f.to,
      fromRowY: f.from == DataNode.stack ? stackRowY : null,
      toRowY: f.to == DataNode.stack ? stackRowY : null,
    );
    if (points.length < 2) return length;
    final last = (points[points.length - 1] - points[points.length - 2]).distance;
    return math.max(0, length - last);
  }

  /// Amber line from a register to the address adder (offsets enter the top,
  /// segments the bottom).
  static Path feedRoute(DataNode from) {
    final r = boxes[from]!;
    final adder = boxes[DataNode.adder]!;
    final path = Path();
    if (from.isSegment) {
      path
        ..moveTo(r.center.dx, r.bottom)
        ..lineTo(r.center.dx, 760)
        ..lineTo(adder.left + 60, 760)
        ..lineTo(adder.left + 60, adder.bottom);
      return path;
    }
    if (const {
      DataNode.ax,
      DataNode.bx,
      DataNode.cx,
      DataNode.dx,
    }.contains(from)) {
      path
        ..moveTo(r.center.dx, r.bottom)
        ..lineTo(r.center.dx, 342)
        ..lineTo(1236, 342)
        ..lineTo(1236, 612)
        ..lineTo(adder.right - 80, 612)
        ..lineTo(adder.right - 80, adder.top);
      return path;
    }
    path
      ..moveTo(r.center.dx, r.bottom)
      ..lineTo(r.center.dx, 612)
      ..lineTo(_c(DataNode.adder).dx, 612)
      ..lineTo(_c(DataNode.adder).dx, adder.top);
    return path;
  }

  /// Cyan stream from the adder along the address bus to the decoder.
  static Path addressRoute() {
    final a = boxes[DataNode.adder]!;
    return Path()
      ..moveTo(a.right, addressBusY)
      ..lineTo(decoder.left, addressBusY);
  }
}
