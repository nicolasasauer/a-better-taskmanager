import 'package:a_better_taskmanager/src/ui/core_charts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  // A minute at 100 ms in a chart 150 pixels wide: four samples per column.
  const windowMs = 60000;
  const columns = 150;

  // Spiky usage of core 0: every seventh sample at 100 %.
  double usage(int i) => i % 7 == 0 ? 100 : 5;

  List<(int, double, double)> usageUpTo(int last) => columnUsage(
    [
      for (var i = last - 599; i <= last; i++)
        sample(t: i * 100, cores: [usage(i)]),
    ],
    0,
    windowMs: windowMs,
    columns: columns,
  );

  test('a point per half second: a calm average, each spike as peak', () {
    final points = usageUpTo(1000);
    // At least 1/120 of the span a point (here 500 ms, five samples).
    expect(points.length, inInclusiveRange(120, 121));
    final spikes = points.where((p) => p.$3 == 100).length;
    expect(spikes, greaterThanOrEqualTo(600 ~/ 7 - 1));
    expect(points.every((p) => p.$2 <= 25), isTrue, reason: 'averaged');
  });

  test('the grid is about as wide as tall, in full rows', () {
    expect(CoreCharts.columnsFor(16, 1700), 4);
    expect(CoreCharts.columnsFor(8, 1700), 4);
    expect(CoreCharts.columnsFor(12, 1700), 4);
    expect(CoreCharts.columnsFor(24, 1700), 6);
    expect(CoreCharts.columnsFor(32, 1700), 8);
    expect(CoreCharts.columnsFor(2, 1700), 2);
    // Narrow: as many as fit.
    expect(CoreCharts.columnsFor(16, 400), 2);
  });

  test('a new sample leaves the columns before it unchanged, so the lines '
      "move instead of flickering", () {
    // The columns that were complete then: not the first (partly cut off
    // at the left edge) nor the newest (still filling).
    final first = usageUpTo(1000);
    final before = {
      for (final (ms, avg, peak) in first.skip(1).take(first.length - 2))
        ms: (avg, peak),
    };
    for (var last = 1001; last <= 1010; last++) {
      for (final (ms, avg, peak) in usageUpTo(last).skip(1)) {
        final v = (avg, peak);
        if (before.containsKey(ms)) {
          expect(v, before[ms], reason: 'column at $ms after sample $last');
        }
      }
    }
  });
}
