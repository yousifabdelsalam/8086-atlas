import 'package:emu_core/emu_core.dart';

import 'traffic_lights.dart';

/// Maps emu8086 `#start=...#` device names to device factories.
abstract final class DeviceCatalog {
  static final Map<String, IoDevice Function()> _factories = {
    'traffic_lights.exe': TrafficLightsDevice.new,
  };

  /// Names accepted in `#start=name#`, lower-case.
  static Iterable<String> get names => _factories.keys;

  /// Creates the device for a `#start=...#` value, or null if unknown.
  static IoDevice? create(String startName) =>
      _factories[startName.trim().toLowerCase()]?.call();
}
