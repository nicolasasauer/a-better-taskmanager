// Renders the main screens in every look the UI quality checklist asks for
// (docs/ui-quality-checklist.md): English and German, light and dark,
// narrow (400 px), medium (900 px) and wide (1440 px).
//
//   cd app && flutter test tool/design_review_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/ (not committed; the
// tag is "current" unless DESIGN_REVIEW_TAG says otherwise, e.g. "before"
// and "after" for a redesign). Pick the ones worth keeping into
// docs/design-review/ by hand. Needs the Rust core, like the tests
// (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

/// Only these screens, if set (comma-separated), to iterate faster.
final _only = Platform.environment['DESIGN_REVIEW_ONLY']?.split(',');

const _widths = {
  'narrow': Size(400, 860),
  'medium': Size(900, 800),
  'wide': Size(1440, 900),
};

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/$name.png'),
);

Future<void> _go(WidgetTester tester, IconData icon) async {
  await tester.tap(find.byIcon(icon).first);
  await tester.pumpAndSettle();
}

/// Clicks the CPU chart in the middle of the build (see
/// readme_screenshots_test.dart), scrolled into view first.
Future<void> _selectBuild(WidgetTester tester) async {
  final chart = find.byKey(const Key('chart-cpu'));
  await tester.scrollUntilVisible(
    chart,
    200,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
  );
  await tester.ensureVisible(chart);
  await tester.pumpAndSettle();
  final rect = tester.getRect(chart);
  const plotLeft = 100.0, plotRight = 25.0;
  final x = rect.left + plotLeft + (rect.width - plotLeft - plotRight) * 0.3;
  await tester.tapAt(Offset(x, rect.center.dy));
  await tester.pumpAndSettle();
}

/// Opens page [i] from the rail, or from "More" on narrow windows.
Future<void> _page(WidgetTester tester, int i) async {
  final direct = find.byKey(Key('nav-$i'));
  // The bottom bar of narrow windows: its first three pages by their icon.
  const barIcons = {
    0: [Icons.dashboard_outlined, Icons.dashboard],
    1: [Icons.list_alt_outlined, Icons.list_alt],
    2: [Icons.lan_outlined, Icons.lan],
  };
  final inBar = [
    for (final icon in barIcons[i] ?? const <IconData>[]) find.byIcon(icon),
  ].where((f) => f.evaluate().isNotEmpty);
  if (direct.evaluate().isNotEmpty) {
    await tester.tap(direct.first);
  } else if (inBar.isNotEmpty) {
    await tester.tap(inBar.first.first);
  } else {
    await tester.tap(find.byKey(const Key('nav-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('nav-more-$i')));
  }
  await tester.pumpAndSettle();
}

/// Taps the button with [key], which narrow windows keep under "More".
Future<void> _tapMaybeMore(WidgetTester tester, Key key) async {
  if (find.byKey(key).evaluate().isEmpty) {
    await tester.tap(find.byKey(const Key('nav-more')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(key).first);
  await tester.pumpAndSettle();
}

void main() {
  // The system log beside the charts (wide enough only from about 1500 px),
  // with an entry pointed at: its moment marked in every chart.
  for (final lang in ['en', 'de']) {
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final prefix = '$lang-$theme-xwide';
      if (!(_only?.contains('system-log') ?? true)) continue;
      testWidgets(prefix, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: const Size(1920, 1080),
            locale: Locale(lang),
            sources: DemoSources(),
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          final entry = find.text('Netwtw10');
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(tester.getCenter(entry));
          await tester.pumpAndSettle();
          await _snap('system-log/$prefix');
          await mouse.removePointer();
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  // A chart's tooltip, and the same moment clicked: the tooltip stays and
  // the other resources unfold beside it (wide windows only).
  for (final lang in ['en', 'de']) {
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final prefix = '$lang-$theme-wide';
      if (!(_only?.contains('pinned') ?? true)) continue;
      testWidgets('pinned $prefix', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: _widths['wide']!,
            locale: Locale(lang),
            sources: DemoSources(),
          );
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          // The mouse on a chart near the top: the tiles show its moment,
          // and the status line says since when the view holds still.
          final cpu = tester.getRect(find.byKey(const Key('chart-cpu')));
          await mouse.moveTo(
            Offset(cpu.left + cpu.width * 0.3, cpu.top + cpu.height * 0.45),
          );
          await tester.pumpAndSettle();
          await _snap('tiles-held/$prefix');
          await mouse.moveTo(Offset.zero);
          await tester.pumpAndSettle();
          for (final (chart, at, name) in [
            ('chart-cpu', 0.3, 'pinned'),
            ('chart-memory', 0.85, 'pinned-left'),
            // A chart without processes of its own: all four resources
            // unfold beside its tooltip.
            ('chart-network', 0.85, 'pinned-network'),
          ]) {
            final finder = find.byKey(Key(chart));
            if (finder.evaluate().isEmpty) {
              // In its own section: its tile, at the top, opens it.
              for (final state in tester.stateList<ScrollableState>(
                find.byType(Scrollable),
              )) {
                if (state.axisDirection == AxisDirection.down) {
                  state.position.jumpTo(0);
                }
              }
              await tester.pumpAndSettle();
              await tester.tap(
                find.byKey(Key('stat-${chart.substring(6)}')).first,
              );
              await tester.pumpAndSettle();
            }
            await tester.ensureVisible(finder);
            await tester.pumpAndSettle();
            final rect = tester.getRect(finder);
            final point = Offset(
              rect.left + rect.width * at,
              rect.top + rect.height * 0.45,
            );
            await mouse.moveTo(point);
            await tester.pumpAndSettle();
            await _snap('$name-hover/$prefix');
            await mouse.down(point);
            await mouse.up();
            await tester.pumpAndSettle();
            await _snap('$name/$prefix');
            // Pointing at a row: it can be clicked, and highlighted.
            final row = find.descendant(
              of: find.byKey(const Key('pinned-tooltip')),
              matching: find.byType(InkWell),
            );
            if (row.evaluate().isNotEmpty) {
              await mouse.moveTo(tester.getCenter(row.first));
              await tester.pumpAndSettle();
              await _snap('$name-row/$prefix');
            }
            await mouse.moveTo(Offset.zero);
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('close-top-processes')));
            await tester.pumpAndSettle();
          }
          // The process list held still under the mouse.
          await _go(tester, Icons.list_alt_outlined);
          await mouse.moveTo(
            tester.getCenter(find.byKey(const Key('process-list'))),
          );
          await tester.pumpAndSettle();
          await _snap('process-held/$prefix');
          await mouse.removePointer();
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  // The pause reminder on the live button, and the comparison of processes
  // in the live panel (wide windows only) and opened large.
  for (final lang in ['en', 'de']) {
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final prefix = '$lang-$theme-wide';
      if (!(_only?.contains('compare') ?? true)) continue;
      testWidgets('compare $prefix', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: _widths['wide']!,
            locale: Locale(lang),
            sources: DemoSources(),
            comparedApps: ['rustc.exe', 'firefox.exe', 'Code.exe'],
          );
          await tester.tap(find.byKey(const Key('pause-toggle')));
          // Mid-pulse.
          await tester.pump(const Duration(milliseconds: 700));
          await _snap('paused/$prefix');
          await tester.pumpAndSettle();
          await _snap('paused-rest/$prefix');
          await tester.tap(find.byKey(const Key('pause-toggle')));
          await tester.pumpAndSettle();
          // The disk flow under the mouse: the charts hold still with it
          // and mark its moment.
          await tester.tap(find.byKey(const Key('stat-disk')).first);
          await tester.pumpAndSettle();
          // Tall enough for the disk charts and the flow below them.
          tester.view.physicalSize = const Size(1440, 1500);
          await tester.pumpAndSettle();
          final flow = find.byKey(const Key('disk-flow'));
          await tester.scrollUntilVisible(
            flow,
            200,
            scrollable: find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                )
                .first,
          );
          // The disk charts at the top, the flow below them.
          await tester.ensureVisible(find.byKey(const Key('chart-diskActive')));
          await tester.pumpAndSettle();
          // One mouse for all the pointing below (a second one on the
          // same device trips the mouse tracker).
          final hover = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await hover.addPointer(location: Offset.zero);
          await hover.moveTo(
            tester.getRect(flow).topCenter + const Offset(0, 40),
          );
          await tester.pumpAndSettle();
          await _snap('flow-held/$prefix');
          await hover.moveTo(Offset.zero);
          tester.view.physicalSize = _widths['wide']!;
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('stat-disk'), skipOffstage: false).first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('stat-disk')).first);
          await tester.pumpAndSettle();
          // A moment's details, dragged aside by their handle.
          await _selectBuild(tester);
          await tester.drag(
            find.byKey(const Key('popover-drag-handle')),
            const Offset(260, 120),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
          await _snap('moment-dragged/$prefix');
          await tester.tap(find.byKey(const Key('close-top-processes')));
          await tester.pumpAndSettle();
          await _go(tester, Icons.list_alt_outlined);
          await _snap('compare/$prefix');
          await tester.tap(find.byKey(const Key('compare-chart-cpu')));
          await tester.pumpAndSettle();
          final mouse = hover;
          final chart = tester.getRect(
            find.byKey(const Key('compare-large-cpu')),
          );
          await mouse.moveTo(
            Offset(chart.left + chart.width * 0.6, chart.center.dy),
          );
          await tester.pumpAndSettle();
          await _snap('compare-large/$prefix');
          await mouse.removePointer();
          await tester.tap(find.byKey(const Key('compare-close')));
          await tester.pumpAndSettle();
          // Empty: it says how to fill it.
          for (final app in ['rustc.exe', 'firefox.exe', 'Code.exe']) {
            await tester.tap(find.byKey(Key('compare-remove-$app')));
            await tester.pumpAndSettle();
          }
          await _snap('compare-empty/$prefix');
          // A row dragged over it.
          final drag = await tester.startGesture(
            tester.getCenter(find.byKey(const Key('row-p:5411'))),
            kind: PointerDeviceKind.mouse,
          );
          await drag.moveBy(const Offset(40, 0));
          await tester.pump();
          await drag.moveTo(
            tester.getCenter(find.byKey(const Key('compare-section'))),
          );
          await tester.pump();
          await _snap('compare-drop/$prefix');
          await drag.up();
          await tester.pumpAndSettle();
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  for (final lang in ['en', 'de']) {
    for (final brightness in Brightness.values) {
      for (final MapEntry(key: width, value: size) in _widths.entries) {
        final theme = brightness == Brightness.dark ? 'dark' : 'light';
        final prefix = '$lang-$theme-$width';
        bool wanted(String screen) => _only?.contains(screen) ?? true;

        testWidgets(prefix, (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          try {
            final stream = await pumpDemo(
              tester,
              brightness: brightness,
              size: size,
              locale: Locale(lang),
              sources: DemoSources(),
            );
            if (wanted('overview')) await _snap('overview/$prefix');
            if (wanted('moment')) {
              await _selectBuild(tester);
              await _snap('moment/$prefix');
              // Left open: the next page replaces it. (Closing it with
              // Escape at 900 px trips a debug-only semantics assertion of
              // Flutter 3.50 in this tool; the widget tests cover Escape.)
            }
            if (wanted('network-chart')) {
              // The network chart: each adapter's download above the zero
              // line, its upload below.
              await tester.tap(find.byKey(const Key('stat-network')).first);
              await tester.pumpAndSettle();
              final chart = find.byKey(const Key('chart-network'));
              await tester.scrollUntilVisible(
                chart,
                200,
                scrollable: find
                    .byWidgetPredicate(
                      (w) =>
                          w is Scrollable &&
                          w.axisDirection == AxisDirection.down,
                    )
                    .first,
              );
              await tester.pumpAndSettle();
              await _snap('network-chart/$prefix');
              // One chart per adapter, the sum of all behind each.
              final split = find.descendant(
                of: find.byKey(const Key('network-split-toggle')),
                matching: find.byIcon(Icons.view_agenda_outlined),
              );
              await tester.tap(split);
              await tester.pumpAndSettle();
              await tester.ensureVisible(chart);
              await tester.pumpAndSettle();
              await _snap('network-split/$prefix');
              await tester.tap(
                find.descendant(
                  of: find.byKey(const Key('network-split-toggle')),
                  matching: find.byIcon(Icons.show_chart),
                ),
              );
              await tester.pumpAndSettle();
              await tester.ensureVisible(
                find.byKey(const Key('stat-network')).first,
              );
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(const Key('stat-network')).first);
              await tester.pumpAndSettle();
            }
            if (wanted('processes') || wanted('apps') || wanted('details')) {
              await _go(tester, Icons.list_alt_outlined);
              if (wanted('processes')) await _snap('processes/$prefix');
              if (wanted('details')) {
                final row = find.byKey(const Key('row-p:5411'));
                await tester.ensureVisible(row);
                await tester.tap(row);
                await tester.pump(const Duration(milliseconds: 50));
                await tester.tap(row);
                await tester.pumpAndSettle();
                await _snap('details/$prefix');
                await tester.sendKeyEvent(LogicalKeyboardKey.escape);
                await tester.pumpAndSettle();
              }
              if (wanted('apps')) {
                final apps = find.descendant(
                  of: find.byKey(const Key('process-view')),
                  matching: find.byIcon(Icons.apps),
                );
                if (apps.evaluate().isNotEmpty) {
                  await tester.tap(apps);
                  await tester.pumpAndSettle();
                  await _snap('apps/$prefix');
                }
              }
            }
            // The other pages, each opened from the navigation.
            for (final (i, screen) in [
              (2, 'network'),
              (3, 'locks'),
              (4, 'startup'),
              (5, 'storage'),
            ]) {
              if (!wanted(screen)) continue;
              await _page(tester, i);
              await _snap('$screen/$prefix');
            }
            if (wanted('capabilities')) {
              await _page(tester, 0);
              await _tapMaybeMore(tester, const Key('capabilities'));
              await _snap('capabilities/$prefix');
              await tester
                  .state<NavigatorState>(find.byType(Navigator).first)
                  .maybePop();
              await tester.pumpAndSettle();
            }
            if (wanted('settings')) {
              await _page(tester, 0);
              await _tapMaybeMore(tester, const Key('settings'));
              await _snap('settings/$prefix');
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              await tester.pumpAndSettle();
            }
            await stream.close();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
