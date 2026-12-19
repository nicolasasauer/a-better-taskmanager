// Renders the overview before and after moving the charts with the mouse
// wheel, for review: live with the hint line, then turned back in time
// (paused, "Back to live" lit), in English and German, light and dark.
//
//   cd app && flutter test tool/wheel_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/wheel/ (tag as in
// design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/wheel/$name.png'),
);

void main() {
  for (final (lang, brightness, width) in [
    ('en', Brightness.light, 1440.0),
    ('de', Brightness.dark, 1440.0),
    ('en', Brightness.light, 900.0),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    final prefix = '$lang-$theme-${width.round()}';
    testWidgets(prefix, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final stream = await pumpDemo(
          tester,
          brightness: brightness,
          size: Size(width, 900),
          locale: Locale(lang),
          sources: DemoSources(),
        );
        // From the top: the timeline bar with the hint, and the charts.
        final chart = find.byKey(const Key('chart-cpu'));
        await _snap('live-$prefix');

        // Wheel up over the CPU chart, then the mouse leaves it.
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(tester.getCenter(chart)));
        for (var i = 0; i < 3; i++) {
          await tester.sendEventToBinding(
            mouse.scroll(
              const Offset(0, -100),
              timeStamp: Duration(milliseconds: 80 * i),
            ),
          );
        }
        await tester.sendEventToBinding(mouse.hover(const Offset(4, 4)));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        await _snap('panned-$prefix');
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
