import 'dart:typed_data';

/// Read-only view of the 1 MB address space.
abstract interface class MemoryView {
  int read8(int physical);
  int read16(int segment, int offset);
  Uint8List readRange(int physical, int length);
}

/// Computes the 20-bit physical address `segment × 16 + offset`, wrapping at
/// 1 MB the way an 8086 does (no A20 line).
int physicalAddress(int segment, int offset) =>
    (((segment & 0xFFFF) << 4) + (offset & 0xFFFF)) & 0xFFFFF;

/// 1 MB of RAM stored as 256 pages of 4 KB with copy-on-write sharing.
///
/// [snapshot] is O(pages): it marks every page shared, and the first later
/// write to a shared page copies just that page. This keeps the "full snapshot
/// every 1000 steps" requirement cheap in memory.
final class Memory implements MemoryView {
  Memory()
      : _pages = List.generate(pageCount, (_) => Uint8List(pageSize)),
        _shared = List.filled(pageCount, false);

  static const size = 0x100000;
  static const pageBits = 12;
  static const pageSize = 1 << pageBits;
  static const pageCount = size >> pageBits;
  static const _pageMask = pageSize - 1;

  List<Uint8List> _pages;
  final List<bool> _shared;

  @override
  int read8(int physical) {
    final p = physical & 0xFFFFF;
    return _pages[p >> pageBits][p & _pageMask];
  }

  void write8(int physical, int value) {
    final p = physical & 0xFFFFF;
    final page = p >> pageBits;
    if (_shared[page]) {
      _pages[page] = Uint8List.fromList(_pages[page]);
      _shared[page] = false;
    }
    _pages[page][p & _pageMask] = value & 0xFF;
  }

  /// Little-endian word inside one segment (the offset wraps at 64 KB).
  @override
  int read16(int segment, int offset) =>
      read8(physicalAddress(segment, offset)) |
      (read8(physicalAddress(segment, offset + 1)) << 8);

  @override
  Uint8List readRange(int physical, int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = read8(physical + i);
    }
    return out;
  }

  /// Bulk write used by loaders (not traced).
  void writeRange(int physical, List<int> bytes) {
    for (var i = 0; i < bytes.length; i++) {
      write8(physical + i, bytes[i]);
    }
  }

  void clear() {
    _pages = List.generate(pageCount, (_) => Uint8List(pageSize));
    _shared.fillRange(0, pageCount, false);
  }

  MemorySnapshot snapshot() {
    _shared.fillRange(0, pageCount, true);
    return MemorySnapshot._(List.unmodifiable(_pages));
  }

  void restore(MemorySnapshot snapshot) {
    _pages = List.of(snapshot._pages);
    _shared.fillRange(0, pageCount, true);
  }

  /// Visits every page (used for hashing).
  void forEachPage(void Function(int index, Uint8List page) visit) {
    for (var i = 0; i < pageCount; i++) {
      visit(i, _pages[i]);
    }
  }
}

/// Immutable full-memory snapshot sharing pages with live memory.
final class MemorySnapshot implements MemoryView {
  MemorySnapshot._(this._pages);
  final List<Uint8List> _pages;

  @override
  int read8(int physical) {
    final p = physical & 0xFFFFF;
    return _pages[p >> Memory.pageBits][p & Memory._pageMask];
  }

  @override
  int read16(int segment, int offset) =>
      read8(physicalAddress(segment, offset)) |
      (read8(physicalAddress(segment, offset + 1)) << 8);

  @override
  Uint8List readRange(int physical, int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = read8(physical + i);
    }
    return out;
  }
}
