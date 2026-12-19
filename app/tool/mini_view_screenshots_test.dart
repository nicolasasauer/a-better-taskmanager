// Renders the mini view for review: the overview's header with and without
// the button that opens it, and the mini window itself, in English and
// German, light and dark.
//
//   cd app && flutter test tool/mini_view_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/mini-view/ (tag as in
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
  matchesGoldenFile('../build/design-review/$_tag/mini-view/$name.png'),
);

void main() {
  for (final lang in ['en', 'de']) {
    for (final brightness in Brightness.values) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final prefix = '$lang-$theme';
      testWidgets(prefix, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          for (final withButton in [false, true]) {
            final stream = await pumpDemo(
              tester,
              brightness: brightness,
              size: const Size(2880, 1800),
              pixelRatio: 2,
              locale: Locale(lang),
              windowMode: withButton ? DemoWindowMode(tester) : null,
            );
            await _snap('$prefix-full-${withButton ? 'after' : 'before'}');
            if (withButton) {
              await tester.tap(find.byKey(const Key('mini-view-enter')));
              await tester.pumpAndSettle();
              await _snap('$prefix-mini');
              // The pointer over a resource: the row lights up.
              final mouse = await tester.createGesture(
                kind: PointerDeviceKind.mouse,
              );
              await mouse.addPointer(
                location: tester.getCenter(
                  find.byKey(const Key('mini-memory')),
                ),
              );
              await tester.pumpAndSettle();
              await _snap('$prefix-mini-hover');
              await mouse.removePointer();
            }
            await stream.close();
            await tester.pumpWidget(const SizedBox());
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
