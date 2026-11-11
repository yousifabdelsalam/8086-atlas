import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lens_desktop/features/projector/layout/panel_layout.dart';
import 'package:lens_desktop/features/settings/domain/app_settings.dart';

const _specs = [
  PanelSpec(MainPanel.source, width: 640, height: 420),
  PanelSpec(MainPanel.registers, width: 680, height: 650, flexible: false),
  PanelSpec(MainPanel.flags, width: 520, height: 132, flexible: false),
  PanelSpec(MainPanel.insight, width: 520, height: 360),
  PanelSpec(MainPanel.memory, width: 680, height: 278),
  PanelSpec(MainPanel.stack, width: 520, height: 278),
];

/// The projector grid area of a 1920×1080 window.
const _area = Size(1872, 940);

PanelLayout<MainPanel> _solve(Set<MainPanel> hidden, {LayoutOverride? override}) {
  List<MainPanel> shown(List<MainPanel> c) => [
    for (final p in c)
      if (!hidden.contains(p)) p,
  ];
  return PanelLayoutSolver.solve(
    panels: _specs,
    defaultColumns: [
      shown([MainPanel.source]),
      shown([MainPanel.registers, MainPanel.memory]),
      shown([MainPanel.flags, MainPanel.insight, MainPanel.stack]),
    ].where((c) => c.isNotEmpty).toList(),
    size: _area,
    gap: 16,
    pinnedFirst: MainPanel.source,
    overrideFor: (_) => override,
  );
}

void main() {
  test('everything shown keeps the familiar layout at full size', () {
    final l = _solve({});
    expect(l.signature, 'source|registers+memory|flags+insight+stack');
    for (final s in l.scales.values) {
      expect(s, closeTo(1.0, 0.03));
    }
  });

  test('hiding memory and insight rearranges the rest so the text grows', () {
    final l = _solve({MainPanel.memory, MainPanel.insight});
    expect(l.signature, isNot('source|registers|flags+stack'));
    final smallest = l.scales.values.reduce((a, b) => a < b ? a : b);
    expect(smallest, greaterThan(1.1), reason: '${l.signature} ${l.scales}');
  });

  test('hiding the source code lets the other panels grow', () {
    final l = _solve({MainPanel.source});
    final scales = l.scales.values;
    expect(scales.reduce((a, b) => a < b ? a : b), greaterThan(0.98));
    expect(scales.reduce((a, b) => a > b ? a : b), greaterThan(1.15), reason: '${l.signature} ${l.scales}');
  });

  test('panels never overlap and stay inside the area', () {
    for (final hidden in [
      <MainPanel>{},
      {MainPanel.memory},
      {MainPanel.insight, MainPanel.memory},
      {MainPanel.source, MainPanel.stack},
      {MainPanel.flags, MainPanel.insight, MainPanel.memory, MainPanel.stack},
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
          final o = rects[i].intersect(rects[j]);
          expect(o.width <= 0.01 || o.height <= 0.01, isTrue, reason: '$hidden: ${l.signature}');
        }
      }
      // Content scaled to its box always fits it.
      for (final spec in _specs) {
        final r = l.rects[spec.id];
        if (r == null) continue;
        expect(spec.width * l.scales[spec.id]!, lessThanOrEqualTo(r.width + 0.01));
        expect(spec.height * l.scales[spec.id]!, lessThanOrEqualTo(r.height + 0.01));
      }
    }
  });

  test('dragged divider sizes are applied and survive JSON', () {
    final auto = _solve({});
    const manual = LayoutOverride(
      columns: [0.25, 0.45, 0.30],
      rows: [
        [1],
        [0.8, 0.2],
        [0.15, 0.45, 0.4],
      ],
    );
    final l = _solve({}, override: manual);
    expect(l.columnWidths[1], closeTo(0.45 * (1872 - 32), 0.01));
    expect(l.scales[MainPanel.registers]!, greaterThan(auto.scales[MainPanel.registers]!));
    expect(LayoutOverride.fromJson(manual.toJson()), manual);
    final settings = AppSettings.fromJson(const AppSettings().withLayout('a|b', manual).toJson());
    expect(settings.layouts['a|b'], manual);
    expect(settings.withLayout('a|b', null).layouts, isEmpty);
  });
}
