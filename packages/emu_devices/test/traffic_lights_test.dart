import 'dart:typed_data';

import 'package:emu_core/emu_core.dart';
import 'package:emu_devices/emu_devices.dart';
import 'package:test/test.dart';

void main() {
  test('OUT 4, AX lights lamps and undo restores them', () {
    final lights = TrafficLightsDevice();
    final m = Machine(devices: [lights]);
    // MOV AX,0249h (all reds) / OUT 4,AX
    m.load(ComImage(Uint8List.fromList([0xB8, 0x49, 0x02, 0xE7, 0x04])));
    m
      ..step()
      ..step();
    for (final a in Approach.values) {
      expect(lights.isOn(a, Lamp.red), isTrue);
      expect(lights.isOn(a, Lamp.green), isFalse);
    }
    m.stepBack();
    lights.syncFrom(m.ports);
    expect(lights.word, 0);
  });

  test('catalog knows the emu8086 device name', () {
    expect(DeviceCatalog.create('Traffic_Lights.exe'), isA<TrafficLightsDevice>());
    expect(DeviceCatalog.create('nope.exe'), isNull);
  });
}
