import 'package:flutter/widgets.dart';

/// Highlights real controls and observes their actions during a guided tour.
final class GuideControls extends InheritedWidget {
  const GuideControls({super.key, required this.target, required this.onAction, required super.child});

  final String? target;
  final ValueChanged<Object> onAction;

  static bool active(BuildContext context) => context.dependOnInheritedWidgetOfExactType<GuideControls>() != null;

  static bool targets(BuildContext context, String id) => context.dependOnInheritedWidgetOfExactType<GuideControls>()?.target == id;

  static ValueChanged<Object>? observer(BuildContext context) => context.getInheritedWidgetOfExactType<GuideControls>()?.onAction;

  static void report(BuildContext context, Object action) => observer(context)?.call(action);

  static void activate(BuildContext context, String id, VoidCallback action) {
    final report = observer(context);
    action();
    report?.call(id);
  }

  static Widget mark(BuildContext context, String id, Widget child) {
    final guide = context.dependOnInheritedWidgetOfExactType<GuideControls>();
    return guide == null ? child : GuideHighlight(highlighted: guide.target == id, child: child);
  }

  @override
  bool updateShouldNotify(GuideControls oldWidget) => target != oldWidget.target;
}

final class GuideHighlight extends StatefulWidget {
  const GuideHighlight({super.key, this.highlighted = true, required this.child});

  final bool highlighted;
  final Widget child;

  @override
  State<GuideHighlight> createState() => _GuideHighlightState();
}

final class _GuideHighlightState extends State<GuideHighlight> {
  @override
  void initState() {
    super.initState();
    if (widget.highlighted) _reveal();
  }

  @override
  void didUpdateWidget(GuideHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlighted && !oldWidget.highlighted) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.highlighted) {
        Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
        Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
      }
    });
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: widget.highlighted
        ? BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFDB022), width: 2.5),
          )
        : const BoxDecoration(),
    child: widget.child,
  );
}
