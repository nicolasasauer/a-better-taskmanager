import 'package:a_better_taskmanager/src/ui/core_charts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  // A minute at 100 ms in a chart 150 pixels wide: four samples per column.
  const windowMs = 60000;
  const columns = 150;

  // Spiky usage of core 0: every seventh sample at 100 %.
  double usage(int i) => i % 7 == 0 ? 100 : 5;

  List<(int, double)> peaksUpTo(int last) => columnPeaks(
    [
      for (var i = last - 599; i <= last; i++)
        sample(t: i * 100, cores: [usage(i)]),
    ],
    0,
    windowMs: windowMs,
    columns: columns,
  );

  test('one point per column, keeping each spike', () {
    final points = peaksUpTo(1000);
    expect(points.length, inInclusiveRange(columns, columns + 1));
    // Every column of four samples that holds a spike shows it.
    final spikes = points.where((p) => p.$2 == 100).length;
    expect(spikes, greaterThanOrEqualTo(600 ~/ 7 - 1));
  });

  test('a new sample leaves the columns before it unchanged, so the lines '
      "move instead of flickering", () {
    // The columns that were complete then: not the first (partly cut off
    // at the left edge) nor the newest (still filling).
    final first = peaksUpTo(1000);
    final before = {
      for (final (ms, v) in first.skip(1).take(first.length - 2)) ms: v,
    };
    for (var last = 1001; last <= 1010; last++) {
      for (final (ms, v) in peaksUpTo(last).skip(1)) {
        if (before.containsKey(ms)) {
          expect(v, before[ms], reason: 'column at $ms after sample $last');
        }
      }
    }
  });
}
