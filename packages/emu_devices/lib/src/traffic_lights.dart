import 'package:emu_core/emu_core.dart';

/// Light colours of one traffic light.
enum Lamp { red, yellow, green }

/// Compass direction of one traffic light.
enum Approach { north, east, south, west }

/// Four traffic lights on port 4 (word). Bit `approach * 3 + lamp` turns a
/// lamp on, so `OUT 4, AX` with AX = 0249h lights the reds of all approaches.
/// See docs/DECISIONS.md (D-010) for the bit layout.
final class TrafficLightsDevice implements IoDevice {
  TrafficLightsDevice({this.port = 4});

  final int port;
  int _low = 0;
  int _high = 0;

  @override
  String get id => 'traffic_lights';

  @override
  bool handles(int p) => p == port || p == port + 1;

  @override
  int read(int p) => p == port ? _low : _high;

  @override
  void write(int p, int value) {
    if (p == port) {
      _low = value & 0xFF;
    } else {
      _high = value & 0xFF;
    }
  }

  @override
  void reset() {
    _low = 0;
    _high = 0;
  }

  /// The 12-bit lamp word.
  int get word => ((_high << 8) | _low) & 0x0FFF;

  /// Rebuilds the visible state from the port latch (after undo or seek).
  void syncFrom(PortBus bus) {
    _low = bus.latched(port);
    _high = bus.latched(port + 1);
  }

  bool isOn(Approach approach, Lamp lamp) =>
      (word >> (approach.index * 3 + lamp.index)) & 1 == 1;
}
