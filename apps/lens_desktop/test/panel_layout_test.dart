import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/features/projector/layout/panel_arranger.dart';
import 'package:lens_desktop/features/projector/layout/panel_layout.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';

/// The projector canvas of a 1920×1080 window.
const _area = PanelArranger.design;

PanelLayout<MainPanel> _solve(Set<MainPanel> hidden) {
  List<MainPanel> shown(List<MainPanel> c) => [
    for (final p in c)
      if (!hidden.contains(p)) p,
  ];
  return PanelLayoutSolver.solve(
    panels: PanelArranger.specs,
    defaultColumns: [
      shown([MainPanel.source]),
      shown([MainPanel.registers, MainPanel.memory]),
      shown([MainPanel.flags, MainPanel.stack]),
    ].where((c) => c.isNotEmpty).toList(),
    size: _area,
    gap: 16,
    pinnedFirst: MainPanel.source,
  );
}

bool _overlap(Rect a, Rect b) {
  final i = a.intersect(b);
  return i.width > 0.001 && i.height > 0.001;
}

void main() {
  group('automatic arrangement', () {
    test('everything shown keeps the familiar layout at full size', () {
      final l = _solve({});
      expect(l.signature, 'source|registers+memory|flags+stack');
      for (final p in [MainPanel.registers, MainPanel.flags]) {
        expect(l.scales[p]!, closeTo(1.0, 0.03));
      }
    });

    test('hiding memory rearranges the rest so the text grows', () {
      final l = _solve({MainPanel.memory});
      expect(l.signature, isNot('source|registers|flags+stack'));
      expect(l.scales[MainPanel.registers]!, greaterThan(1.1), reason: '${l.signature} ${l.scales}');
    });

    test('panels never overlap and stay inside the area', () {
      for (final hidden in [
        <MainPanel>{},
        {MainPanel.memory},
        {MainPanel.source, MainPanel.stack},
        {MainPanel.flags, MainPanel.memory, MainPanel.stack},
      ]) {
        final l = _solve(hidden);
        final rects = l.rects.values.toList();
        for (final r in rects) {
          expect(r.left, greaterThanOrEqualTo(-0.01));
          expect(r.top, greaterThanOrEqualTo(-0.01));
          expect(r.right, lessThanOrEqualTo(_area.width + 0.01));
          expect(r.bottom, lessThanOrEqualTo(_area.height + 0.01));
        }
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            expect(_overlap(rects[i], rects[j]), isFalse, reason: '$hidden: ${l.signature}');
          }
        }
      }
    });

    test('a list panel made shorter keeps its text size until it is very short', () {
      final memory = PanelArranger.spec(MainPanel.memory);
      expect(memory.scaleFor(const Size(680, 278)), closeTo(1.0, 1e-9));
      expect(memory.scaleFor(const Size(680, 230)), closeTo(1.0, 1e-9), reason: 'fewer rows, same text');
      expect(memory.scaleFor(const Size(680, 139)), closeTo(0.625, 1e-9), reason: 'half the height: text only 37 % smaller');
      expect(memory.scaleFor(const Size(1360, 278)), closeTo(1.25, 1e-9), reason: 'wide and short: text does not explode');
      final registers = PanelArranger.spec(MainPanel.registers);
      expect(registers.scaleFor(const Size(680, 325)), closeTo(0.5, 1e-9), reason: 'fixed content shrinks to fit');
    });
  });

  group('free canvas', () {
    const fresh = AppSettings();

    test('the first layout is the tidy one, as fractions of the canvas', () {
      final layout = fresh.panelLayout;
      expect(layout.keys.toSet(), fresh.visiblePanels);
      for (final r in layout.values) {
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(1.0001));
        expect(r.bottom, lessThanOrEqualTo(1.0001));
      }
    });

    test('hiding a panel leaves every other panel exactly where it was', () {
      final before = fresh.panelLayout;
      final after = fresh.toggle(MainPanel.memory);
      expect(after.shows(MainPanel.memory), isFalse);
      for (final p in after.visiblePanels) {
        expect(after.panelLayout[p], before[p], reason: '$p moved');
      }
      // It comes back to the same place.
      final back = after.toggle(MainPanel.memory);
      expect(back.panelLayout[MainPanel.memory], before[MainPanel.memory]);
      for (final p in after.visiblePanels) {
        expect(back.panelLayout[p], before[p]);
      }
    });

    test('a panel shown when its old place is taken goes to free space, not on top of others', () {
      // Hide memory, then stretch the registers down over its old place.
      var s = fresh.toggle(MainPanel.memory);
      final regs = s.panelLayout[MainPanel.registers]!;
      s = s.withPanelRect(MainPanel.registers, Rect.fromLTRB(regs.left, regs.top, regs.right, 1));
      // Free a column for it: hide the source code.
      s = s.toggle(MainPanel.source);
      final others = Map.of(s.panelLayout);
      s = s.toggle(MainPanel.memory);
      final placed = s.panelLayout[MainPanel.memory]!;
      for (final e in others.entries) {
        expect(s.panelLayout[e.key], e.value, reason: '${e.key} moved');
        expect(_overlap(placed, e.value), isFalse, reason: 'memory covers ${e.key}');
      }
      expect(placed.width, greaterThan(0.2));
    });

    test('moving a panel stores it, on top, and keeps the rest', () {
      final before = fresh.panelLayout;
      final s = fresh.withPanelRect(MainPanel.flags, const Rect.fromLTWH(0.1, 0.1, 0.3, 0.2));
      expect(s.panelLayout[MainPanel.flags], const Rect.fromLTWH(0.1, 0.1, 0.3, 0.2));
      expect(s.panelLayout.keys.last, MainPanel.flags);
      expect(s.panelLayout[MainPanel.stack], before[MainPanel.stack]);
    });

    test('auto-arrange is opt-in and tidies on every show / hide', () {
      final auto = fresh.arranged().copyWith(autoArrange: true);
      final before = auto.panelLayout[MainPanel.registers]!;
      final after = auto.toggle(MainPanel.source).toggle(MainPanel.memory).panelLayout[MainPanel.registers]!;
      expect(after.width, greaterThan(before.width * 1.2));
    });

    test('the layout, text sizes and text options survive JSON', () {
      final s = fresh
          .withPanelRect(MainPanel.memory, const Rect.fromLTWH(0.5, 0.6, 0.25, 0.3))
          .withPanelZoom(MainPanel.memory, 1.4)
          .copyWith(textWeight: TextWeight.bold, textColor: 0xFF0B2A6F, autoScreen: true, layoutLocked: true);
      final back = AppSettings.fromJson(s.toJson());
      expect(back.panelLayout, s.panelLayout);
      expect(back.panelLayout.keys.toList(), s.panelLayout.keys.toList(), reason: 'drawing order kept');
      expect(back.panelZoom, {MainPanel.memory: 1.4});
      expect(back.textWeight, TextWeight.bold);
      expect(back.textColor, 0xFF0B2A6F);
      expect(back.autoScreen, isTrue);
      expect(back.layoutLocked, isTrue);
      expect(s.copyWith(textColor: null).textColor, isNull);
      expect(s.withPanelZoom(MainPanel.memory, 1.0).panelZoom, isEmpty);
      // Settings written by older versions (no layout keys) still load.
      expect(AppSettings.fromJson({'theme': 'labDark', 'layouts': <String, Object?>{}}).panelLayout, fresh.panelLayout);
      final oldLayout = AppSettings.fromJson({
        'hiddenPanels': ['insight'],
        'panelRects': {'insight': [0.6, 0.2, 0.3, 0.35], 'memory': [0.5, 0.6, 0.25, 0.3]},
        'panelZoom': {'insight': 1.4, 'memory': 1.2},
      });
      expect(oldLayout.hiddenPanels, isEmpty);
      expect(oldLayout.panelRects, {MainPanel.memory: const Rect.fromLTWH(0.5, 0.6, 0.25, 0.3)});
      expect(oldLayout.panelZoom, {MainPanel.memory: 1.2});
    });
  });
}
