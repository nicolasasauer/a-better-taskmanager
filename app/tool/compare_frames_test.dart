// Measures what one new sample costs while the comparison is open over the
// process list:
//
//   cd app && flutter test tool/compare_frames_test.dart
//
// Not part of `flutter test` (which only runs test/).
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

void main() {
  testWidgets('a sample with the comparison open', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final stream = await pumpDemo(
        tester,
        brightness: Brightness.dark,
        comparedApps: ['rustc.exe', 'firefox.exe', 'Code.exe'],
      );
      await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('compare-chart-cpu')));
      await tester.pumpAndSettle();
      var rebuilt = 0;
      debugProfileBuildsEnabled = true;
      debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
      final demo = Demo();
      final start = demoStart.millisecondsSinceEpoch;
      final times = <int>[];
      final builds = <int>[];
      // Warm up, then measure.
      for (var t = demoSeconds + 1; t <= demoSeconds + 40; t++) {
        stream.add(demo.sampleAt(t % demoSeconds, start + t * 1000));
        rebuilt = 0;
        final watch = Stopwatch()..start();
        await tester.pump();
        times.add(watch.elapsedMicroseconds);
        builds.add(rebuilt);
      }
      debugOnRebuildDirtyWidget = null;
      debugProfileBuildsEnabled = false;
      final measured = times.sublist(10)..sort();
      final b = builds.sublist(10)..sort();
      // ignore: avoid_print
      print(
        'PROBE frame per sample: median ${measured[measured.length ~/ 2] ~/ 1000} ms, '
        'max ${measured.last ~/ 1000} ms; widgets rebuilt median '
        '${b[b.length ~/ 2]}, max ${b.last}',
      );
      await stream.close();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
