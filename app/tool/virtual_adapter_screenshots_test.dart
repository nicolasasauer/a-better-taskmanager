// Renders the network page while WSL downloads something, for review: the
// download comes in through Ethernet and goes on to WSL through a virtual
// adapter. With that adapter marked as virtual it counts once; "before"
// leaves the mark out, so it counts twice. English and German, light and
// dark, wide and narrow.
//
//   cd app && flutter test tool/virtual_adapter_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/virtual-adapter/ (tag
// as in design_review_test.dart). Needs the Rust core (`cargo build -p
// tm_bridge`).

import 'dart:io';
import 'dart:math' as math;

import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

/// A download by WSL in two bursts, then a copy from the computer to WSL.
List<NetworkSample> _wsl(int t, {required bool marked}) {
  final left = demoSeconds - t;
  final download = left < 70 || (left > 90 && left < 130)
      ? (84 + 4 * math.sin(t / 5)) * (1 << 20)
      : 0.0;
  final copy = left > 170 && left < 200 ? 60.0 * (1 << 20) : 0.0;
  return [
    NetworkSample(
      name: 'Ethernet',
      isVirtual: false,
      receivedBytesPerSec: (download * 1.04).round() + 9000,
      sentBytesPerSec: (download * 0.007).round() + 4000,
    ),
    NetworkSample(
      name: 'vEthernet (WSL (Hyper-V firewall))',
      isVirtual: marked,
      receivedBytesPerSec: (download * 0.007).round(),
      sentBytesPerSec: (download + copy).round(),
    ),
  ];
}

void main() {
  for (final (lang, brightness, width) in [
    ('en', Brightness.light, 1440.0),
    ('de', Brightness.dark, 1440.0),
    ('en', Brightness.light, 420.0),
    ('de', Brightness.dark, 420.0),
  ]) {
    for (final marked in [false, true]) {
      final theme = brightness == Brightness.dark ? 'dark' : 'light';
      final name =
          '$lang-$theme-${width.round()}-${marked ? 'after' : 'before'}';
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final stream = await pumpDemo(
            tester,
            brightness: brightness,
            size: Size(width * 2, 1800),
            pixelRatio: 2,
            locale: Locale(lang),
            networkPerProcess: false,
            networks: (t) => _wsl(t, marked: marked),
          );
          await tester.tap(find.byKey(const Key('stat-network')));
          await tester.pumpAndSettle();
          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: Offset.zero);
          final chart = tester.getRect(find.byKey(const Key('chart-network')));
          if (width > 1000) {
            await mouse.moveTo(Offset(chart.right - 60, chart.center.dy));
            await tester.pumpAndSettle();
          }
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              '../build/design-review/$_tag/virtual-adapter/$name.png',
            ),
          );
          await mouse.removePointer();
          await stream.close();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
}
