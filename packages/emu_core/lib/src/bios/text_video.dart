import 'services.dart';

/// Text-mode video helpers shared by INT 10h and the DOS output functions.
/// All state lives in emulated memory (B800h and the BIOS data area), so
/// programs that write video memory directly see the same screen.
final class TextVideo {
  const TextVideo(this._host);
  final ServiceHost _host;

  static const _seg = BiosLayout.videoSegment;
  static const _bda = BiosLayout.bdaSegment;
  static const cols = BiosLayout.columns;
  static const rows = BiosLayout.rows;

  (int row, int col) get cursor => (
        _host.read8(_bda, BiosLayout.bdaCursorPos + 1),
        _host.read8(_bda, BiosLayout.bdaCursorPos),
      );

  void setCursor(int row, int col) {
    _host.write8(_bda, BiosLayout.bdaCursorPos, col.clamp(0, cols - 1));
    _host.write8(_bda, BiosLayout.bdaCursorPos + 1, row.clamp(0, rows - 1));
  }

  int _cell(int row, int col) => (row * cols + col) * 2;

  int charAt(int row, int col) => _host.read8(_seg, _cell(row, col));
  int attrAt(int row, int col) => _host.read8(_seg, _cell(row, col) + 1);

  void put(int row, int col, int char, [int? attr]) {
    _host.write8(_seg, _cell(row, col), char);
    if (attr != null) _host.write8(_seg, _cell(row, col) + 1, attr);
  }

  /// Teletype output: handles BEL, BS, LF and CR, wraps and scrolls.
  /// [attr] is written with the character when given (INT 10h/13h).
  void teletype(int char, {int? attr}) {
    var (row, col) = cursor;
    switch (char) {
      case 0x07:
        return;
      case 0x08:
        if (col > 0) col--;
      case 0x0A:
        row++;
      case 0x0D:
        col = 0;
      default:
        put(row, col, char, attr);
        col++;
        if (col >= cols) {
          col = 0;
          row++;
        }
    }
    if (row >= rows) {
      scroll(up: true, lines: 1, top: 0, left: 0, bottom: rows - 1, right: cols - 1,
          attr: BiosLayout.defaultAttribute);
      row = rows - 1;
    }
    setCursor(row, col);
  }

  /// Scrolls a window. `lines == 0` clears it.
  void scroll({
    required bool up,
    required int lines,
    required int top,
    required int left,
    required int bottom,
    required int right,
    required int attr,
  }) {
    final t = top.clamp(0, rows - 1);
    final b = bottom.clamp(0, rows - 1);
    final l = left.clamp(0, cols - 1);
    final r = right.clamp(0, cols - 1);
    if (t > b || l > r) return;
    final height = b - t + 1;
    final n = lines == 0 || lines >= height ? height : lines;
    for (var i = 0; i < height; i++) {
      final row = up ? t + i : b - i;
      final from = up ? row + n : row - n;
      final inside = up ? from <= b : from >= t;
      for (var col = l; col <= r; col++) {
        if (inside) {
          put(row, col, charAt(from, col), attrAt(from, col));
        } else {
          put(row, col, 0x20, attr);
        }
      }
    }
  }

  void clear() => scroll(
        up: true,
        lines: 0,
        top: 0,
        left: 0,
        bottom: rows - 1,
        right: cols - 1,
        attr: BiosLayout.defaultAttribute,
      );
}
