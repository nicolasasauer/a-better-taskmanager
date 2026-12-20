// PROTOTYPE: renders the CPU chart "By app" in the variants up for choice,
// with the total read ten times a second and the processes once a second.
//
//   cd app && flutter test tool/cpu_apps_variants_test.dart --update-goldens

import 'package:a_better_taskmanager/src/ui/dashboard_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

void main() {
  for (final style in CpuAppsStyle.values) {
    for (final (lang, brightness) in [
      ('en', Brightness.light),
      ('de', Brightness.dark),
    ]) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final name = '${style.name}-$lang-$theme';
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        debugCpuAppsStyle = style;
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
          );
          final r = tester.getRect(find.byKey(const Key('chart-cpu')));
          debugPrint('RECT $name ${r.left} ${r.top} ${r.right} ${r.bottom}');
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('../build/cpu-apps/$name.png'),
          );
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
          debugCpuAppsStyle = CpuAppsStyle.today;
        }
      });
    }
  }
}
