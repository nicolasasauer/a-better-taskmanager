// Renders the process comparison with disk read and write apart, for
// review: the small charts in the live panel and the comparison opened
// large with the mouse on the disk, in English and German, light and dark.
//
//   cd app && flutter test tool/compare_disk_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/compare-disk/ (tag as
// in design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/compare-disk/$name.png'),
);

void main() {
  for (final (lang, brightness, width) in [
    ('en', Brightness.light, 1440.0),
    ('de', Brightness.dark, 1440.0),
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
          comparedApps: ['rustc.exe', 'firefox.exe', 'SearchIndexer.exe'],
        );
        await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
        await tester.pumpAndSettle();
        await _snap('panel-$prefix');
        await tester.tap(find.byKey(const Key('compare-chart-cpu')));
        await tester.pumpAndSettle();
        // Long enough to show a build of rustc.exe.
        await tester.tap(find.text('5 min'));
        await tester.pumpAndSettle();
        var disk = find.byKey(const Key('compare-large-diskRead'));
        if (disk.evaluate().isEmpty) {
          disk = find.byKey(const Key('compare-large-disk'));
        }
        await tester.ensureVisible(disk);
        await tester.pumpAndSettle();
        final rect = tester.getRect(disk);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(
          Offset(rect.left + rect.width * 0.35, rect.center.dy),
        );
        await tester.pumpAndSettle();
        await _snap('large-$prefix');
        await mouse.removePointer();
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
