// Renders the process list sorted by disk with the Disk column's tooltip
// (what it counts: drives only, or all I/O without administrator rights)
// and a value's tooltip (how it splits into reading and writing), in
// English and German, light and dark.
//
//   cd app && flutter test tool/disk_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/disk/ (tag as in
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
  matchesGoldenFile('../build/design-review/$_tag/disk/$name.png'),
);

void main() {
  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    for (final allIo in [false, true]) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final prefix = '$lang-$theme${allIo ? '-all-io' : ''}';
      testWidgets(prefix, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: const Size(1440, 900),
            locale: Locale(lang),
            diskAllIo: allIo,
          );
          await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('sort-disk')));
          await tester.pumpAndSettle();
          final mouse = TestPointer(1, PointerDeviceKind.mouse);
          await tester.sendEventToBinding(
            mouse.hover(tester.getCenter(find.byKey(const Key('sort-disk')))),
          );
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          await _snap('header-$prefix');

          if (!allIo) {
            // The busiest process's disk value.
            final header = tester.getRect(find.byKey(const Key('sort-disk')));
            final firstRow = tester.getRect(
              find.byKey(const Key('process-list')),
            );
            await tester.sendEventToBinding(
              mouse.hover(Offset(header.right - 20, firstRow.top + 18)),
            );
            await tester.pump(const Duration(seconds: 2));
            await tester.pumpAndSettle();
            await _snap('value-$prefix');
          }
          await tester.sendEventToBinding(mouse.removePointer());
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
