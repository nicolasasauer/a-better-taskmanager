// Renders the settings' "Start with Windows" switch for review: the
// settings without it (before), off, on, and switched off in Windows'
// settings, in English and German, light and dark.
//
//   cd app && flutter test tool/autostart_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/autostart/ (tag as in
// design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';

import 'package:a_better_taskmanager/src/model/autostart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/settings_dialog_test.dart' show FakeAutostart;
import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(Finder finder, String name) => expectLater(
  finder,
  matchesGoldenFile('../build/design-review/$_tag/autostart/$name.png'),
);

void main() {
  for (final (lang, brightness) in [
    ('en', Brightness.light),
    ('de', Brightness.dark),
  ]) {
    final theme = brightness == Brightness.dark ? 'dark' : 'light';
    final prefix = '$lang-$theme';
    for (final (state, status) in [
      ('before', null),
      ('off', AutostartStatus.disabled),
      ('on', AutostartStatus.enabled),
      ('blocked', AutostartStatus.disabledInSystemSettings),
    ]) {
      for (final (width, narrow) in [(1440.0, ''), (400.0, '-narrow')]) {
        if (narrow.isNotEmpty && state != 'off') continue;
        testWidgets('$prefix $state$narrow', (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          try {
            final sources = DemoSources()
              ..autostart = status == null ? null : FakeAutostart(status);
            final stream = await pumpDemo(
              tester,
              brightness: brightness,
              size: Size(width, 900),
              locale: Locale(lang),
              sources: sources,
            );
            await tester.tap(find.byKey(const Key('settings')).first);
            await tester.pumpAndSettle();
            // The end of the history section and what follows it.
            final anchor = find.byKey(const Key('history-delete'));
            await tester.ensureVisible(anchor);
            await tester.pumpAndSettle();
            await tester.drag(
              find.byType(SingleChildScrollView).last,
              const Offset(0, -400),
            );
            await tester.pumpAndSettle();
            await _snap(find.byType(AlertDialog), '$state$narrow-$prefix');
            await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
            await stream.close();
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  }
}
