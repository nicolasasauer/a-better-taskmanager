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

void main() {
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
            );
            if (wanted('overview')) await _snap('overview/$prefix');
            if (wanted('moment')) {
              await _selectBuild(tester);
              await _snap('moment/$prefix');
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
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
            await stream.close();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
