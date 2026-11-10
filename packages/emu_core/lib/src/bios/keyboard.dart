/// One key press as BIOS reports it.
final class KeyStroke {
  const KeyStroke(this.ascii, [this.scanCode = 0]);

  /// Builds a stroke from a printable character or control code.
  factory KeyStroke.char(String char) => KeyStroke(char.codeUnitAt(0) & 0xFF);

  static const enter = KeyStroke(0x0D, 0x1C);
  static const backspace = KeyStroke(0x08, 0x0E);
  static const escape = KeyStroke(0x1B, 0x01);

  final int ascii;
  final int scanCode;

  /// AX value as INT 16h returns it.
  int get word => ((scanCode & 0xFF) << 8) | (ascii & 0xFF);

  @override
  bool operator ==(Object other) =>
      other is KeyStroke && other.ascii == ascii && other.scanCode == scanCode;

  @override
  int get hashCode => Object.hash(ascii, scanCode);
}

/// The keyboard as an append-only input log plus a read position.
///
/// Keys are never removed, only consumed by moving [readIndex]. Undo restores
/// the index, so stepping back "un-reads" a key and stepping forward again
/// reads the same key: execution stays deterministic.
final class KeyboardQueue {
  final List<KeyStroke> _keys = [];
  int _readIndex = 0;

  int get readIndex => _readIndex;
  set readIndex(int value) => _readIndex = value.clamp(0, _keys.length);

  int get pending => _keys.length - _readIndex;
  bool get hasKey => pending > 0;

  /// True when a carriage return is waiting (needed by INT 21h/0Ah).
  bool get hasLine {
    for (var i = _readIndex; i < _keys.length; i++) {
      if (_keys[i].ascii == 0x0D) return true;
    }
    return false;
  }

  void push(KeyStroke key) => _keys.add(key);

  void pushText(String text) {
    for (final unit in text.codeUnits) {
      push(unit == 0x0A ? KeyStroke.enter : KeyStroke(unit & 0xFF));
    }
  }

  KeyStroke? peek() => hasKey ? _keys[_readIndex] : null;

  KeyStroke take() => _keys[_readIndex++];

  /// Drops keys that were typed but not consumed.
  void clearPending() => _keys.removeRange(_readIndex, _keys.length);

  void reset() {
    _keys.clear();
    _readIndex = 0;
  }
}
