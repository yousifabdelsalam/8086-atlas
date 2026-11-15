/// The panels of the projector view. Each can be hidden, moved and resized
/// on its own.
enum MainPanel {
  source('Source code'),
  registers('CPU registers'),
  flags('Flags'),
  insight('Instruction insight'),
  memory('Memory'),
  stack('Stack & screen');

  const MainPanel(this.label);
  final String label;
}
