import 'dart:typed_data';

/// Builds an MZ executable around a load module.
abstract final class MzWriter {
  /// [relocations] are image offsets of 16-bit words holding segment
  /// paragraphs relative to the load module start.
  static Uint8List build({
    required Uint8List module,
    required List<int> relocations,
    required int cs,
    required int ip,
    required int ss,
    required int sp,
    int minAlloc = 0,
  }) {
    final headerSize = ((0x1C + relocations.length * 4) + 15) & ~15;
    final fileSize = headerSize + module.length;
    final out = Uint8List(fileSize);
    void w(int at, int v) {
      out[at] = v & 0xFF;
      out[at + 1] = (v >> 8) & 0xFF;
    }

    out[0] = 0x4D; // M
    out[1] = 0x5A; // Z
    w(0x02, fileSize % 512);
    w(0x04, (fileSize + 511) ~/ 512);
    w(0x06, relocations.length);
    w(0x08, headerSize ~/ 16);
    w(0x0A, minAlloc);
    w(0x0C, 0xFFFF);
    w(0x0E, ss);
    w(0x10, sp);
    w(0x14, ip);
    w(0x16, cs);
    w(0x18, 0x1C);
    for (var i = 0; i < relocations.length; i++) {
      final at = relocations[i];
      w(0x1C + i * 4, at & 0x0F);
      w(0x1E + i * 4, at >> 4);
    }
    out.setRange(headerSize, fileSize, module);
    return out;
  }
}
