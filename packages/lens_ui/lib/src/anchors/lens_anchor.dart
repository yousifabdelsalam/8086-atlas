import 'package:flutter/rendering.dart' show MatrixUtils, RenderAbstractViewport;
import 'package:flutter/widgets.dart';

/// Maps anchor ids to the widgets currently showing them, so overlays (Stage
/// Mode light hole, flights) can find the on-screen rectangle of any element
/// at any moment.
///
/// Every [LensAnchor] owns its own [GlobalKey] for its whole life; the
/// registry only records which anchor currently shows an id. The latest
/// claim wins, and a release only removes the entry if the releasing anchor
/// still holds it. That makes the order of rebuilds irrelevant: when rows of
/// a grid shift and widgets swap ids within one frame, every id still ends up
/// registered (and two widgets can never share a key).
final class AnchorRegistry {
  final Map<String, ({GlobalKey key, Object owner})> _entries = {};

  void register(String id, Object owner, GlobalKey key) => _entries[id] = (key: key, owner: owner);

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

  /// Rectangle of [id] in global (screen) coordinates. Use [visibleOnly]
  /// for a target whose scrollable content can extend past its viewports.
  Rect? globalRectOf(String id, {bool visibleOnly = false}) {
    final box = _entries[id]?.key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    var bounds = box.localToGlobal(Offset.zero) & box.size;
    if (!visibleOnly) return bounds;

    var viewport = RenderAbstractViewport.maybeOf(box.parent);
    while (viewport != null) {
      bounds = bounds.intersect(MatrixUtils.transformRect(viewport.getTransformTo(null), viewport.paintBounds));
      if (bounds.isEmpty) return null;
      viewport = RenderAbstractViewport.maybeOf(viewport.parent);
    }
    return bounds;
  }

  /// [globalRectOf] with the parent-id fallback of [resolve].
  Rect? resolveGlobal(String id, {bool visibleOnly = false}) {
    var current = id;
    while (true) {
      final rect = globalRectOf(current, visibleOnly: visibleOnly);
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

  static AnchorRegistry? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<AnchorScope>()?.registry;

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
  /// This anchor's own key, stable for its whole life.
  final GlobalKey _key = GlobalKey();
  AnchorRegistry? _registry;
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
    registry?.register(widget.id, this, _key);
  }

  @override
  void deactivate() {
    // Layout may resolve anchors before Flutter disposes the removed subtree.
    if (_id != null) _registry?.release(_id!, this);
    _registry = null;
    _id = null;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _rebind();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _key, child: widget.child);
}
