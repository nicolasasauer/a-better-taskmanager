// Measures how often the overview draws while a 144 Hz mouse moves over a
// chart (each frame draws the whole window again):
//
//   cd app && flutter test tool/hover_frames_test.dart
//
// Not part of `flutter test` (which only runs test/).
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

void main() {
  testWidgets('frames while hovering', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final stream = await pumpDemo(tester, brightness: Brightness.dark);
      final rect = tester.getRect(find.byType(LiveAreaChart).first);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: rect.centerLeft + const Offset(80, 0));
      await tester.pump();
      for (final (label, step) in const [('slow', 0.5), ('normal', 3.0)]) {
        var frames = 0;
        for (var i = 0; i < 144; i++) {
          await gesture.moveBy(Offset(step, 0));
          await tester.pump(const Duration(microseconds: 6944));
        }
        frames = 0;
        var painted = false;
        debugProfilePaintsEnabled = true;
        debugOnProfilePaint = (_) => painted = true;
        for (var i = 0; i < 144; i++) {
          await gesture.moveBy(Offset(-step, 0));
          painted = false;
          await tester.pump(const Duration(microseconds: 6944));
          if (painted) frames++;
        }
        debugOnProfilePaint = null;
        debugProfilePaintsEnabled = false;
        // ignore: avoid_print
        print(
          'PROBE $label (${step}px per event, 144 events in 1 s): $frames frames',
        );
      }
      await gesture.removePointer();
      await tester.pumpAndSettle();
      await stream.close();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
