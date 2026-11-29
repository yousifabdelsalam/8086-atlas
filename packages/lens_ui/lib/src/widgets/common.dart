import 'package:flutter/widgets.dart';

import '../theme/lens_theme.dart';
import 'guide_controls.dart';

/// A docked panel: white card, 1.5 px border, title row.
final class LensPanel extends StatelessWidget {
  const LensPanel({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding,
    this.borderColor,
    this.borderWidth,
    this.background,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets? padding;
  final Color? borderColor;
  final double? borderWidth;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    return Container(
      decoration: BoxDecoration(
        color: background ?? p.panel,
        borderRadius: BorderRadius.circular(t.px(14)),
        border: Border.all(color: borderColor ?? p.border, width: borderWidth ?? t.border),
      ),
      padding: padding ?? EdgeInsets.fromLTRB(t.px(20), t.px(14), t.px(20), t.px(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: EdgeInsets.only(bottom: t.px(10)),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title!,
                      style: t.sans(21, weight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (trailing != null) ...[
                    SizedBox(width: t.px(12)),
                    Expanded(
                      child: Align(alignment: Alignment.centerRight, child: trailing),
                    ),
                  ],
                ],
              ),
            ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Small rounded label, e.g. "CHANGED · was 0000".
final class LensChip extends StatelessWidget {
  const LensChip(
    this.text, {
    super.key,
    this.color,
    this.background,
    this.size = 14,
    this.mono = false,
    this.bold = true,
    this.dashed = false,
    this.maxLines = 1,
  });

  final String text;
  final Color? color;
  final Color? background;
  final double size;
  final bool mono;
  final bool bold;
  final bool dashed;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final c = color ?? t.palette.ink;
    final style = mono
        ? t.mono(size, color: c, weight: bold ? FontWeight.w700 : FontWeight.w500)
        : t.sans(size, color: c, weight: bold ? FontWeight.w700 : FontWeight.w500, spacing: 0.4);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.px(8), vertical: t.px(3)),
      decoration: BoxDecoration(color: background ?? t.palette.subtle, borderRadius: BorderRadius.circular(t.px(6))),
      child: Text(text, style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis),
    );
  }
}

/// A plain pressable used everywhere instead of Material buttons (the app
/// does not depend on Material theming).
final class LensButton extends StatefulWidget {
  const LensButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.shortcut,
    this.primary = false,
    this.dark = false,
    this.selected = false,
    this.compact = false,
    this.tooltip,
    this.guideId,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? shortcut;
  final bool primary;

  /// Drawn on the dark top bar.
  final bool dark;
  final bool selected;
  final bool compact;
  final String? tooltip;
  final String? guideId;

  @override
  State<LensButton> createState() => _LensButtonState();
}

final class _LensButtonState extends State<LensButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    final enabled = widget.onPressed != null;
    final guideId = widget.guideId ?? widget.label;
    Color bg;
    Color fg;
    Color border;
    if (widget.primary) {
      bg = p.code;
      fg = const Color(0xFFFFFFFF);
      border = p.code;
    } else if (widget.selected) {
      bg = widget.dark ? const Color(0xFFFFFFFF) : p.ink;
      fg = widget.dark ? p.topBar : p.panel;
      border = bg;
    } else if (widget.dark) {
      bg = _hover ? const Color(0xFF1F2A40) : const Color(0xFF131C2E);
      fg = const Color(0xFFFFFFFF);
      border = const Color(0xFF33415C);
    } else {
      bg = _hover ? p.subtle : p.panel;
      fg = p.ink;
      border = p.border;
    }
    if (!enabled) {
      // Faded by colour, not with an Opacity layer: a layer per disabled
      // button costs an offscreen pass on every frame on weak GPUs.
      bg = bg.withValues(alpha: bg.a * 0.45);
      fg = fg.withValues(alpha: fg.a * 0.45);
      border = border.withValues(alpha: border.a * 0.45);
    }
    final pad = widget.compact ? t.px(10) : t.px(16);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.icon != null) ...[Icon(widget.icon, size: t.px(20), color: fg), SizedBox(width: t.px(8))],
        Text(
          widget.label,
          style: t.sans(widget.compact ? 15 : 18, weight: FontWeight.w600, color: fg),
        ),
        if (widget.shortcut != null) ...[
          SizedBox(width: t.px(8)),
          Text(widget.shortcut!, style: t.mono(14, color: fg.withValues(alpha: fg.a * 0.75))),
        ],
      ],
    );
    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: enabled ? () => GuideControls.activate(context, guideId, widget.onPressed!) : null,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: pad, vertical: t.px(widget.compact ? 6 : 10)),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(t.px(10)),
            border: Border.all(color: border, width: t.border),
          ),
          child: content,
        ),
      ),
    );
    return Semantics(button: true, enabled: enabled, label: widget.label, child: GuideControls.mark(context, guideId, button));
  }
}

/// Segmented toggle (Hex/Dec/Bin, Full/Quick/Off…).
final class LensSegmented<T> extends StatelessWidget {
  const LensSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.dark = false,
    this.guideId,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;
  final bool dark;
  final String Function(T)? guideId;

  @override
  Widget build(BuildContext context) {
    final t = LensTheme.of(context);
    final p = t.palette;
    return Container(
      padding: EdgeInsets.all(t.px(3)),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF131C2E) : p.subtle,
        borderRadius: BorderRadius.circular(t.px(10)),
        border: Border.all(color: dark ? const Color(0xFF33415C) : p.border, width: t.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in values)
            GuideControls.mark(
              context,
              guideId?.call(v) ?? label(v),
              GestureDetector(
                onTap: () => GuideControls.activate(context, guideId?.call(v) ?? label(v), () => onChanged(v)),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: t.px(12), vertical: t.px(6)),
                    decoration: BoxDecoration(
                      color: v == selected ? (dark ? const Color(0xFFFFFFFF) : p.ink) : null,
                      borderRadius: BorderRadius.circular(t.px(7)),
                    ),
                    child: Text(
                      label(v),
                      style: t.sans(
                        16,
                        weight: FontWeight.w600,
                        color: v == selected ? (dark ? p.topBar : p.panel) : (dark ? const Color(0xFFE9EDF3) : p.ink),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
