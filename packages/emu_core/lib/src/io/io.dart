/// A virtual device attached to the I/O port space (implemented in
/// `emu_devices`). Devices must be deterministic: their output may depend only
/// on the values written to them.
abstract interface class IoDevice {
  /// Short stable id, e.g. `traffic_lights`.
  String get id;

  /// Whether this device answers [port].
  bool handles(int port);

  /// Value returned by `IN` from [port] (one byte).
  int read(int port);

  /// Called after the CPU wrote [value] (one byte) to [port].
  void write(int port, int value);

  /// Restores the device to its power-on state.
  void reset();
}

/// 64 K byte-wide ports. Words use two consecutive ports (low byte first),
/// like the 8086 bus. Every written byte is latched so that undo can restore
/// it and devices can redraw from the latch.
final class PortBus {
  PortBus([List<IoDevice> devices = const []]) : _devices = List.of(devices);

  final List<IoDevice> _devices;
  final Map<int, int> _latch = {};

  List<IoDevice> get devices => List.unmodifiable(_devices);

  void attach(IoDevice device) => _devices.add(device);

  int latched(int port) => _latch[port & 0xFFFF] ?? 0;

  /// Raw latch write used by undo (does not notify devices).
  void restoreLatch(int port, int value) {
    if (value == 0) {
      _latch.remove(port & 0xFFFF);
    } else {
      _latch[port & 0xFFFF] = value & 0xFF;
    }
  }

  int readByte(int port) {
    final p = port & 0xFFFF;
    for (final d in _devices) {
      if (d.handles(p)) return d.read(p) & 0xFF;
    }
    return _latch[p] ?? 0xFF;
  }

  void writeByte(int port, int value) {
    final p = port & 0xFFFF;
    _latch[p] = value & 0xFF;
    for (final d in _devices) {
      if (d.handles(p)) d.write(p, value & 0xFF);
    }
  }

  Map<int, int> snapshot() => Map.unmodifiable(_latch);

  void restore(Map<int, int> snapshot) {
    _latch
      ..clear()
      ..addAll(snapshot);
  }

  void reset() {
    _latch.clear();
    for (final d in _devices) {
      d.reset();
    }
  }
}
