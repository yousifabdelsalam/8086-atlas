import 'package:flutter/widgets.dart';

/// Keeps one [GlobalKey] per anchor id so overlays (Stage Mode light hole,
/// flights) can find the on-screen rectangle of any element at any moment.
///
/// Each id has one owner at a time; a second widget asking for the same id is
/// simply not anchored (never a duplicate-key crash).
final class AnchorRegistry {
  final Map<String, ({GlobalKey key, Object owner})> _entries = {};

  GlobalKey? claim(String id, Object owner) {
    final existing = _entries[id];
    if (existing != null && !identical(existing.owner, owner)) return null;
    if (existing != null) return existing.key;
    final key = GlobalKey(debugLabel: id);
    _entries[id] = (key: key, owner: owner);
    return key;
  }

  void release(String id, Object owner) {
    if (identical(_entries[id]?.owner, owner)) _entries.remove(id);
  }

  bool has(String id) => _entries[id]?.key.currentContext != null;

  Iterable<String> get ids => _entries.keys;

  /// Rectangle of [id] in [ancestor]'s coordinates, or null if not on screen.
  Rect? rectOf(String id, RenderBox ancestor) {
    final box = _entries[id]?.key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: ancestor) & box.size;
  }

  /// Rectangle of [id] in global (screen) coordinates.
  Rect? globalRectOf(String id) {
    final box = _entries[id]?.key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// [globalRectOf] with the parent-id fallback of [resolve].
  Rect? resolveGlobal(String id) {
    var current = id;
    while (true) {
      final rect = globalRectOf(current);
      if (rect != null) return rect;
      final dot = current.lastIndexOf('.');
      if (dot <= 0 || current.startsWith('mem.') || current.startsWith('stack.')) return null;
      current = current.substring(0, dot);
    }
  }

  /// Like [rectOf] but falls back to the parent id (`reg.CX.lo` → `reg.CX`).
  Rect? resolve(String id, RenderBox ancestor) {
    var current = id;
    while (true) {
      final rect = rectOf(current, ancestor);
      if (rect != null) return rect;
      final dot = current.lastIndexOf('.');
      if (dot <= 0 || current.startsWith('mem.') || current.startsWith('stack.')) return null;
      current = current.substring(0, dot);
    }
  }
}

/// Makes an [AnchorRegistry] available below it.
final class AnchorScope extends InheritedWidget {
  const AnchorScope({super.key, required this.registry, required super.child});

  final AnchorRegistry registry;

  static AnchorRegistry? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AnchorScope>()?.registry;

  @override
  bool updateShouldNotify(AnchorScope oldWidget) => oldWidget.registry != registry;
}

/// Registers [child] under [id] (ids come from `Anchors` in emu_explain).
final class LensAnchor extends StatefulWidget {
  const LensAnchor({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<LensAnchor> createState() => _LensAnchorState();
}

final class _LensAnchorState extends State<LensAnchor> {
  AnchorRegistry? _registry;
  GlobalKey? _key;
  String? _id;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rebind();
  }

  @override
  void didUpdateWidget(LensAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) _rebind();
  }

  void _rebind() {
    final registry = AnchorScope.maybeOf(context);
    if (identical(registry, _registry) && _id == widget.id) return;
    if (_id != null) _registry?.release(_id!, this);
    _registry = registry;
    _id = widget.id;
    _key = registry?.claim(widget.id, this);
  }

  @override
  void dispose() {
    if (_id != null) _registry?.release(_id!, this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    return key == null ? widget.child : KeyedSubtree(key: key, child: widget.child);
  }
}
