// Renders the GPU and CPU pages with their sensors: each graphics card's
// temperature and fan under its usage, the CPU's temperature and clock (and,
// where Windows reports no CPU temperature, the hint saying so), in English
// and German, light and dark, wide and narrow.
//
//   cd app && flutter test tool/sensor_pages_screenshots_test.dart --update-goldens
//
// The pictures land in app/build/design-review/<tag>/sensor-pages/ (tag as
// in design_review_test.dart). Needs the Rust core (`cargo build -p tm_bridge`).

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo.dart';

final _tag = Platform.environment['DESIGN_REVIEW_TAG'] ?? 'current';

Future<void> _snap(String name) => expectLater(
  find.byType(MaterialApp),
  matchesGoldenFile('../build/design-review/$_tag/sensor-pages/$name.png'),
);

TemperatureSample _temp(
  String chip,
  double celsius,
  SensorPlace place, {
  String label = '',
  String? model,
  double? high,
  double? critical,
}) => TemperatureSample(
  chip: chip,
  model: model,
  place: place,
  label: label,
  celsius: celsius,
  highCelsius: high,
  criticalCelsius: critical,
);

/// A desktop's sensors at second [t]: the graphics card's temperature and
/// fan (named as Windows names them), a drive, the clock of eight cores,
/// and – with [cpuTemperature], as Linux reports it – the CPU's own.
SensorsSample _desktop(int t, {required bool cpuTemperature}) {
  final load = 0.5 + 0.5 * math.sin(t / 40);
  return SensorsSample(
    temperatures: [
      if (cpuTemperature) ...[
        _temp('k10temp', 52 + 8 * load, SensorPlace.cpu, label: 'Tctl'),
        _temp('k10temp', 47 + 6 * load, SensorPlace.cpu, label: 'Tccd1'),
      ],
      _temp(
        'gpu@Graphics adapter',
        41 + 6 * load,
        SensorPlace.gpu,
        model: 'Graphics adapter',
        critical: 110,
      ),
      _temp(
        'drive@PhysicalDrive0',
        44,
        SensorPlace.drive,
        model: 'Samsung SSD 980 PRO 1TB',
      ),
    ],
    fans: [
      FanSample(
        id: 'gpu@Graphics adapter:1',
        label: 'Graphics adapter',
        rpm: (900 + 400 * load).round(),
      ),
    ],
    cpuClock: CpuClockSample(
      perCoreMhz: Uint32List.fromList([
        for (var i = 0; i < 8; i++) (3600 + 700 * load + 90 * i).round(),
      ]),
      maxMhz: 5100,
    ),
    batteries: const [],
  );
}

void main() {
  for (final (name, lang, brightness, size, section, cpuTemp) in [
    (
      'gpu-en-light-wide',
      'en',
      Brightness.light,
      const Size(1440, 900),
      OverviewSection.gpu,
      false,
    ),
    (
      'gpu-de-dark-wide',
      'de',
      Brightness.dark,
      const Size(1440, 900),
      OverviewSection.gpu,
      false,
    ),
    (
      'gpu-de-dark-narrow',
      'de',
      Brightness.dark,
      const Size(420, 900),
      OverviewSection.gpu,
      false,
    ),
    (
      'cpu-en-light-wide',
      'en',
      Brightness.light,
      const Size(1440, 900),
      OverviewSection.cpu,
      false,
    ),
    (
      'cpu-de-dark-wide',
      'de',
      Brightness.dark,
      const Size(1440, 900),
      OverviewSection.cpu,
      false,
    ),
    (
      'cpu-temp-en-light-narrow',
      'en',
      Brightness.light,
      const Size(420, 900),
      OverviewSection.cpu,
      true,
    ),
    (
      'cpu-temp-de-dark-wide',
      'de',
      Brightness.dark,
      const Size(1440, 900),
      OverviewSection.cpu,
      true,
    ),
  ]) {
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = cpuTemp
          ? TargetPlatform.linux
          : TargetPlatform.windows;
      try {
        final stream = await pumpDemo(
          tester,
          brightness: brightness,
          size: size,
          locale: Locale(lang),
          configure: (s) => s.overviewSection = section,
          sensors: (t) => _desktop(t, cpuTemperature: cpuTemp),
        );
        // The device card (or, before, the last chart) at the bottom.
        final card = find.byKey(
          Key(section == OverviewSection.gpu ? 'gpus' : 'cpu-sensors'),
          skipOffstage: false,
        );
        if (card.evaluate().isNotEmpty) {
          await tester.ensureVisible(card);
        } else {
          final scrollable = find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first;
          await tester.drag(scrollable, const Offset(0, -3000));
        }
        await tester.pumpAndSettle();
        await _snap(name);
        await stream.close();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
