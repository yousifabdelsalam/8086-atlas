import '../cpu/registers.dart';
import '../memory/memory.dart';
import 'status.dart';

/// FNV-1a over the whole machine state, using only 32-bit-safe arithmetic so
/// the Dart VM and JavaScript produce the same digest.
String computeStateHash({
  required RegisterSnapshot registers,
  required Memory memory,
  required Map<int, int> ports,
  required int keyboardIndex,
  required MachineStatus status,
}) {
  final a = _Fnv(0x811C9DC5);
  final b = _Fnv(0x01000193 ^ 0x5BD1E995);
  void add(int byte) {
    a.add(byte);
    b.add(byte ^ 0xA5);
  }

  void addWord(int word) {
    add(word & 0xFF);
    add((word >> 8) & 0xFF);
  }

  for (final v in registers.toList()) {
    addWord(v);
    if (registers.model.hasDoubleword) addWord(v >> 16);
  }
  for (final v in registers.highList()) {
    addWord(v);
    addWord(v >> 16);
  }
  memory.forEachPage((_, page) {
    for (final byte in page) {
      add(byte);
    }
  });
  final portKeys = ports.keys.toList()..sort();
  for (final k in portKeys) {
    addWord(k);
    add(ports[k]!);
  }
  addWord(keyboardIndex & 0xFFFF);
  addWord(keyboardIndex >> 16);
  add(status.state.index);
  add(status.exitCode ?? 0);
  return a.hex + b.hex;
}

final class _Fnv {
  _Fnv(this.value);
  int value;

  static const _prime = 0x01000193;

  void add(int byte) {
    value = _mul32((value ^ byte) & 0xFFFFFFFF, _prime);
  }

  String get hex => value.toRadixString(16).padLeft(8, '0');

  static int _mul32(int a, int b) {
    final aLo = a & 0xFFFF;
    final aHi = (a >> 16) & 0xFFFF;
    return ((aLo * b) + (((aHi * b) & 0xFFFF) * 0x10000)) & 0xFFFFFFFF;
  }
}
