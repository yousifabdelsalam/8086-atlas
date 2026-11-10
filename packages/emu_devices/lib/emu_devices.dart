/// Virtual devices attached to the 8086 port space.
///
/// Devices only *observe* the port latch through [IoDevice.write]; their
/// visible state is a pure function of the bytes written, so undo (which
/// restores the latch) and replay stay exact.
library;

export 'src/catalog.dart';
export 'src/traffic_lights.dart';
