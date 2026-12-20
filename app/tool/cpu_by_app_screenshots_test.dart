// Renders the CPU chart with the total read ten times a second and the
// processes once a second, "By app" on and off, for review: in English and
// German, light and dark.
//
//   cd app && flutter test tool/cpu_by_app_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/cpu-by-app/ (tag as in
// design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

void main() {
  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    for (final byApp in [true, false]) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final name = '${byApp ? 'by-app' : 'total'}-$lang-$theme';
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: const Size(2880, 1800),
            pixelRatio: 2,
            locale: Locale(lang),
            sources: DemoSources(),
            chartRange: const Duration(minutes: 1),
            ticksPerSecond: 10,
            fastSeconds: 75,
            configure: (settings) => settings.cpuByApp = byApp,
          );
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              '../build/design-review/$_tag/cpu-by-app/$name.png',
            ),
          );
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
