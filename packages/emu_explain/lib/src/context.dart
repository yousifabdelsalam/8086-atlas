/// What the explainer may ask about the program (source lines, labels,
/// variables). The app implements it from the assembler's source map and
/// symbol table; emu_explain does not depend on the assembler.
abstract interface class ExplainContext {
  /// Source line of the instruction at `cs:ip`.
  int? lineFor(int cs, int ip);

  /// Label at `cs:offset`, e.g. `show`.
  String? labelFor(int cs, int offset);

  /// Variable covering [physical], e.g. `arr[1]` or `total`.
  String? variableAt(int physical);
}

/// No program information: anchors and text fall back to addresses.
final class NoExplainContext implements ExplainContext {
  const NoExplainContext();
  @override
  int? lineFor(int cs, int ip) => null;
  @override
  String? labelFor(int cs, int offset) => null;
  @override
  String? variableAt(int physical) => null;
}
