import '../memory/memory.dart';
import 'services.dart';

/// One character cell.
final class TextCell {
  const TextCell(this.char, this.attribute);
  final int char;
  final int attribute;

  int get foreground => attribute & 0x0F;
  int get background => (attribute >> 4) & 0x07;
}

/// Read-only view of the 80×25 colour text screen at B800:0000.
final class TextScreen {
  TextScreen._(this.cells, this.cursorRow, this.cursorColumn);

  factory TextScreen.read(MemoryView memory) {
    const base = BiosLayout.videoSegment << 4;
    final cells = List.generate(
      BiosLayout.rows,
      (row) => List.generate(BiosLayout.columns, (col) {
        final p = base + (row * BiosLayout.columns + col) * 2;
        return TextCell(memory.read8(p), memory.read8(p + 1));
      }, growable: false),
      growable: false,
    );
    final cursor =
        physicalAddress(BiosLayout.bdaSegment, BiosLayout.bdaCursorPos);
    return TextScreen._(cells, memory.read8(cursor + 1), memory.read8(cursor));
  }

  final List<List<TextCell>> cells;
  final int cursorRow;
  final int cursorColumn;

  /// The characters of [row] as text (control bytes shown as spaces).
  String rowText(int row) => String.fromCharCodes(
        cells[row].map((c) => c.char < 0x20 ? 0x20 : c.char),
      );

  /// Whole screen as text with trailing spaces trimmed.
  String get text => [
        for (var r = 0; r < BiosLayout.rows; r++) rowText(r).trimRight(),
      ].join('\n').trimRight();
}
