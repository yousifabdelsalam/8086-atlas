/// Meaning of a piece of text, mapped to the design-token colours by the UI.
enum SpanRole {
  plain,

  /// Code bytes, IP, the next instruction (blue).
  code,

  /// What the step changed (green).
  changed,

  /// Registers or values used to build an address (amber).
  address,

  /// SS:SP and the stack (violet).
  stack,

  /// 20-bit physical addresses (cyan).
  physical,
}

/// A run of text with one meaning.
final class Span {
  const Span(this.text, [this.role = SpanRole.plain]);
  final String text;
  final SpanRole role;

  @override
  String toString() => text;
}

/// One numbered calculation line of the insight card.
final class CalcLine {
  const CalcLine(this.spans);
  final List<Span> spans;

  String get text => spans.join();

  @override
  String toString() => text;
}

/// Why one flag has its new value.
final class FlagReason {
  const FlagReason({
    required this.name,
    required this.value,
    required this.reason,
    this.changed = true,
    this.undefined = false,
  });

  final String name;
  final bool value;
  final String reason;
  final bool changed;

  /// The 8086 leaves this flag undefined after the instruction.
  final bool undefined;

  @override
  String toString() => '$name = ${value ? 1 : 0}: $reason';
}

/// Everything the "Instruction insight" card shows for one step.
final class Insight {
  const Insight({
    required this.instruction,
    required this.title,
    required this.lines,
    required this.flags,
    required this.bytes,
    required this.addressingMode,
    this.modrm,
    this.line,
    this.notes = const [],
  });

  /// `MOV CX, [BX+SI]`
  final String instruction;

  /// "Copy one word from memory into CX"
  final String title;
  final List<CalcLine> lines;
  final List<FlagReason> flags;

  /// `8B 08`
  final String bytes;

  /// `00·001·000`
  final String? modrm;

  /// "based-indexed"
  final String addressingMode;

  /// Source line, when known.
  final int? line;

  /// Extra remarks (service output, repeat counter, warnings).
  final List<String> notes;
}

/// What a beat is about. Quick mode keeps only [address] and [result].
enum BeatKind {
  fetch,
  address,
  read,
  write,
  move,
  operands,
  compute,
  result,
  flags,
  stack,
  test,
  jump,
  lookup,
  service,
  port,
  advance,
}

enum FlightKind { data, address }

/// A value travelling between two anchors.
final class Flight {
  const Flight({
    required this.value,
    required this.from,
    required this.to,
    this.kind = FlightKind.data,
    this.label,
  });

  /// Text on the chip, e.g. `FF`.
  final String value;
  final String from;
  final String to;
  final FlightKind kind;

  /// Small caption, e.g. "low → CL".
  final String? label;

  @override
  String toString() => '$value: $from -> $to';
}

/// One step of the Stage Mode story.
final class Beat {
  const Beat({
    required this.kind,
    required this.name,
    required this.headline,
    required this.body,
    required this.focus,
    this.flights = const [],
  });

  final BeatKind kind;

  /// Short chip label, e.g. "Move".
  final String name;
  final String headline;
  final String body;

  /// Anchor id the light hole surrounds.
  final String focus;
  final List<Flight> flights;

  @override
  String toString() => '$name($focus)';
}

/// The ordered beats of one instruction.
final class BeatPlan {
  const BeatPlan(this.instruction, this.beats);
  final String instruction;
  final List<Beat> beats;

  List<String> get names => [for (final b in beats) b.name];

  /// The beats Quick mode plays.
  List<Beat> get quick => [
        for (final b in beats)
          if (b.kind == BeatKind.address || b.kind == BeatKind.result) b,
      ];

  Beat? byKind(BeatKind kind) {
    for (final b in beats) {
      if (b.kind == kind) return b;
    }
    return null;
  }
}
