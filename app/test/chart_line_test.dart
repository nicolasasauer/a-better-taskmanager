import 'dart:typed_data';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/app_stacks.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The y of [path] at [x], found by walking along it.
double _yAt(Path path, double x) {
  for (final metric in path.computeMetrics()) {
    for (var d = 0.0; d <= metric.length; d += 0.05) {
      final p = metric.getTangentForOffset(d)!.position;
      if ((p.dx - x).abs() < 0.03) return p.dy;
    }
  }
  throw StateError('no point at $x');
}

void main() {
  group('smooth line', () {
    const points = [
      Offset(0, 50),
      Offset(10, 10),
      Offset(20, 10),
      Offset(30, 90),
      Offset(40, 40),
    ];

    test('passes through every point', () {
      final path = chartLine(points, ChartLineStyle.smooth);
      for (final p in points) {
        expect(_yAt(path, p.dx), closeTo(p.dy, 0.3));
      }
    });

    test('never goes beyond its neighbours', () {
      final path = chartLine(points, ChartLineStyle.smooth);
      for (var i = 0; i < points.length - 1; i++) {
        final a = points[i], b = points[i + 1];
        final low = a.dy < b.dy ? a.dy : b.dy;
        final high = a.dy < b.dy ? b.dy : a.dy;
        for (var x = a.dx + 0.5; x < b.dx; x += 0.5) {
          expect(_yAt(path, x), inInclusiveRange(low - 0.3, high + 0.3));
        }
      }
    });

    test('is flat at peaks and dips', () {
      final m = monotoneTangents(points);
      expect(m[1], 0, reason: 'turns at 10 → flat');
      expect(m[3], 0, reason: 'peak at 90');
    });

    test('steps hold each value until the next one', () {
      final path = chartLine(points, ChartLineStyle.step);
      expect(_yAt(path, 5), 50);
      expect(_yAt(path, 25), 10);
    });
  });

  group('downsampling', () {
    Offset at(ChartPoint p) => Offset(p.timestampMs / 10, 100 - p.value);

    test('keeps all points when they fit', () {
      final points = [for (var i = 0; i < 5; i++) ChartPoint(i * 10, 1)];
      expect(downsample(points, at, 100), hasLength(5));
    });

    test('keeps a short peak and a short dip', () {
      // 100 points in 10 pixel columns, one spike up and one down.
      final points = [
        for (var i = 0; i < 100; i++)
          ChartPoint(i, i == 33 ? 95 : (i == 77 ? 2 : 50)),
      ];
      final out = downsample(points, at, 10);
      expect(out.length, lessThanOrEqualTo(20));
      expect(out.map((o) => 100 - o.dy), containsAll([95, 2]));
    });

    test('keeps the order of low and high within a column', () {
      final points = [
        for (var i = 0; i < 10; i++)
          ChartPoint(i, switch (i) {
            2 => 90,
            7 => 10,
            _ => 50,
          }),
      ];
      final out = downsample(points, at, 1);
      expect([for (final o in out) 100 - o.dy], [90, 10]);
    });
  });

  test('the line style is stored', () {
    final settings = AppSettings.inMemory();
    expect(settings.chartLineStyle, ChartLineStyle.smooth);
    settings.chartLineStyle = ChartLineStyle.step;
    expect(settings.chartLineStyle, ChartLineStyle.step);
  });

  group('stacked edges', () {
    const points = [
      Offset(0, 50),
      Offset(10, 10),
      Offset(20, 40),
      Offset(30, 30),
    ];
    for (final style in ChartLineStyle.values) {
      test('traced backwards, $style follows the same line', () {
        final forward = chartLine(points, style);
        final back = Path()..moveTo(points.last.dx, points.last.dy);
        continueChartLine(back, points, style, backwards: true);
        for (final x in [2.0, 5.0, 9.0, 14.0, 21.0, 27.0]) {
          expect(_yAt(back, x), closeTo(_yAt(forward, x), 0.5), reason: '$x');
        }
      });
    }
  });

  test('chartRuns splits a series where values are missing', () {
    final runs = chartRuns(const [
      ChartPoint(0, 1),
      ChartPoint(1, 2),
      ChartPoint(2, double.nan),
      ChartPoint(3, double.nan),
      ChartPoint(4, 5),
    ]);
    expect([for (final r in runs) r.length], [2, 1]);
  });

  test('hovering a stack names the area drawn under the pointer, between '
      'moments too, in every line style', () {
    final stack = ChartStack.of(
      AppStack(
        timestampsMs: Int64List.fromList([0, 1000, 2000, 3000]),
        keys: const ['a'],
        names: const ['a'],
        values: [
          Float64List.fromList([10, 40, 20, 30]),
        ],
        other: Float64List.fromList([5, 5, 5, 5]),
      ),
      colorOf: (_) => const Color(0xFF000000),
      otherColor: const Color(0xFF888888),
    );
    for (final style in ChartLineStyle.values) {
      // The drawn edge, in chart units (x: ms, y: value).
      final edge = chartLine([
        for (var j = 0; j < 4; j++)
          Offset(stack.timestampsMs[j].toDouble(), stack.tops[0][j]),
      ], style);
      for (final ms in [250, 500, 1400, 2600]) {
        final drawn = _yAt(edge, ms.toDouble());
        expect(
          stack.edgeAt(0, ms, style),
          closeTo(drawn, 0.05),
          reason: '$style at $ms',
        );
        // Just below the drawn edge: the app; just above: "Other"; above
        // the stack: nothing.
        expect(stack.appAt(ms, drawn - 0.5, style), 'a');
        expect(stack.appAt(ms, drawn + 0.5, style), otherAppsKey);
        expect(stack.appAt(ms, 60, style), isNull);
      }
    }
  });
}
