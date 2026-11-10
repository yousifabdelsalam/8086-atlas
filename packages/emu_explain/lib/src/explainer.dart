import 'package:emu_core/emu_core.dart';

import 'beat_builder.dart';
import 'context.dart';
import 'facts.dart';
import 'insight_builder.dart';
import 'l10n/strings.dart';
import 'model.dart';

/// Explains executed steps. Stateless; everything comes from the trace.
final class Explainer {
  const Explainer({
    this.strings = ExplainStrings.en,
    this.context = const NoExplainContext(),
  });

  final ExplainStrings strings;
  final ExplainContext context;

  Explainer withContext(ExplainContext context) =>
      Explainer(strings: strings, context: context);

  Insight insight(StepTrace trace) =>
      InsightBuilder(Facts(trace, context), strings).build();

  BeatPlan beats(StepTrace trace) =>
      BeatBuilder(Facts(trace, context), strings).build();

  /// Both at once (they share the analysis).
  (Insight, BeatPlan) explain(StepTrace trace) {
    final facts = Facts(trace, context);
    return (
      InsightBuilder(facts, strings).build(),
      BeatBuilder(facts, strings).build(),
    );
  }
}
