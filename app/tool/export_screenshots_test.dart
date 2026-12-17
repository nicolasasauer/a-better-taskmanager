// Renders the chart and settings exports for review: a chart's title row
// with its export button, the chart export dialog, and the settings with
// "Export all stored data" and its dialog, in English and German, light
// and dark.
//
//   cd app && flutter test tool/export_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/export/ (tag as in
// design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';
import 'demo_sources.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(Finder finder, String name) => expectLater(
  finder,
  matchesGoldenFile('../build/design-review/$_tag/export/$name.png'),
);

void main() {
  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    final prefix = '$lang-$theme';
    testWidgets(prefix, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final stream = await pumpDemo(
          tester,
          brightness: brightness,
          size: const Size(1440, 900),
          locale: Locale(lang),
          sources: DemoSources(),
        );
        // The CPU chart's card, title row and all.
        final chart = find.byKey(const Key('chart-cpu'));
        await tester.ensureVisible(chart);
        await tester.pumpAndSettle();
        await _snap(chart, 'chart-card-$prefix');

        final button = find.descendant(
          of: chart,
          matching: find.byKey(const Key('chart-export')),
        );
        if (button.evaluate().isNotEmpty) {
          await tester.tap(button);
          await tester.pumpAndSettle();
          await _snap(find.byType(MaterialApp), 'chart-dialog-$prefix');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }

        await tester.tap(find.byKey(const Key('settings')).first);
        await tester.pumpAndSettle();
        final delete = find.byKey(const Key('history-delete'));
        await tester.ensureVisible(delete);
        await tester.pumpAndSettle();
        await _snap(find.byType(AlertDialog), 'settings-$prefix');

        final export = find.byKey(const Key('history-export'));
        if (export.evaluate().isNotEmpty) {
          await tester.tap(export);
          await tester.pumpAndSettle();
          await _snap(find.byType(MaterialApp), 'stored-dialog-$prefix');
        }
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
