// Renders the drives' used space over time, for review: the drive cards,
// and (where the build has it) the large view, zoomed in and over
// everything kept, in English and German, light and dark.
//
//   cd app && flutter test tool/space_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/space/ (tag as in
// design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';
import 'dart:math' as math;

import 'package:a_better_taskmanager/src/rust/api/storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/space/$name.png'),
);

const _gb = 1 << 30;

/// A year and a half of a 512 GB drive: slow growth, a game installed, a
/// clean-up, a busy last week; hourly, then every 10 minutes for a month.
List<SpacePointInfo> _history(int nowMs) {
  const hour = 3600000;
  final random = math.Random(7);
  final points = <SpacePointInfo>[];
  var used = 228.0;
  for (var t = nowMs - 540 * 24 * hour; t <= nowMs;) {
    final daysAgo = (nowMs - t) / (24 * hour);
    final step = daysAgo > 30 ? 1.0 : 1 / 6;
    used += (0.008 + (random.nextDouble() - 0.5) * 0.05) * step;
    if ((daysAgo - 300).abs() < 0.5) used += 0.9; // a game, over a day
    if ((daysAgo - 120).abs() < 0.05) used -= 0.8; // a clean-up
    if (daysAgo < 6 && daysAgo > 4) used += 0.3 * step; // videos copied
    points.add(
      SpacePointInfo(
        atMs: t,
        totalBytes: 512 * _gb,
        freeBytes: ((512 - used) * _gb).round(),
      ),
    );
    t += daysAgo > 30 ? hour : hour ~/ 6;
  }
  return points;
}

void main() {
  for (final (lang, brightness, size) in [
    ('en', Brightness.light, const Size(1440, 900)),
    ('de', Brightness.dark, const Size(1440, 900)),
    ('de', Brightness.light, const Size(400, 860)),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    final prefix = '$lang-$theme-${size.width.round()}';
    testWidgets(prefix, (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final sources = DemoSources();
        final now = DateTime.now().millisecondsSinceEpoch;
        sources.storage.spaceOf = {'/': _history(now)};
        final stream = await pumpDemo(
          tester,
          brightness: brightness,
          size: size,
          locale: Locale(lang),
          sources: sources,
        );
        if (find.byKey(const Key('nav-5')).evaluate().isNotEmpty) {
          await tester.tap(find.byKey(const Key('nav-5')).first);
        } else {
          await tester.tap(find.byKey(const Key('nav-more')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('nav-more-5')));
        }
        await tester.pumpAndSettle();
        await _snap('page-$prefix');

        final open = find.byKey(const Key('storage-space-open'));
        if (open.evaluate().isNotEmpty) {
          await tester.ensureVisible(open.first);
          await tester.pumpAndSettle();
          await tester.tap(open.first);
          await tester.pumpAndSettle();
          await _snap('dialog-$prefix');
          final chart = tester.getRect(
            find
                .descendant(
                  of: find.byKey(const Key('storage-space-large')),
                  matching: find.byKey(const Key('storage-space-chart')),
                )
                .first,
          );
          await tester.dragFrom(
            chart.centerLeft + Offset(chart.width * 0.55, 0),
            Offset(chart.width * 0.25, 0),
          );
          await tester.pumpAndSettle();
          await _snap('dialog-zoomed-$prefix');
          await tester.tap(
            find.byKey(const Key('storage-space-dialog-range-all')),
          );
          await tester.pumpAndSettle();
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          addTearDown(mouse.removePointer);
          await mouse.addPointer(
            location: chart.centerLeft + Offset(chart.width * 0.4, 0),
          );
          await mouse.moveTo(chart.centerLeft + Offset(chart.width * 0.45, 0));
          await tester.pumpAndSettle();
          await _snap('dialog-all-$prefix');
        }
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
