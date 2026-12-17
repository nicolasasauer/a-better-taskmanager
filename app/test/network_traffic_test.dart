import 'dart:typed_data';

import 'package:a_better_taskmanager/src/model/app_stacks.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/network_traffic.dart';
import 'package:a_better_taskmanager/src/model/process_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

AppStack stack(
  List<int> ts,
  Map<String, List<double>> apps,
  List<double> other,
) => AppStack(
  timestampsMs: Int64List.fromList(ts),
  keys: [for (final k in apps.keys) k.toLowerCase()],
  names: apps.keys.toList(),
  values: [for (final v in apps.values) Float64List.fromList(v)],
  other: Float64List.fromList(other),
);

void main() {
  test('a moment stands for the time to its neighbour; gaps count once', () {
    expect(momentLengths([], forward: true), isEmpty);
    expect(momentLengths([5000], forward: false), [1000]);
    // Live lists: the time before each; the first as long as the usual.
    expect(momentLengths([0, 1000, 2000], forward: false), [1000, 1000, 1000]);
    // History spans: the time to the next; the last as long as the usual.
    expect(momentLengths([0, 60000, 120000], forward: true), [
      60000,
      60000,
      60000,
    ]);
    // The computer was off for an hour: that gap counts as one step.
    expect(momentLengths([0, 1000, 2000, 3602000], forward: false), [
      1000,
      1000,
      1000,
      1000,
    ]);
  });

  test('bytes are the rates over time, inside the span only', () {
    final rates = [for (var t = 0; t <= 4000; t += 1000) ChartPoint(t, 1000)];
    expect(bytesOf(rates, fromMs: 0, toMs: 4000, forward: false), 5000);
    expect(bytesOf(rates, fromMs: 2000, toMs: 3000, forward: false), 2000);
  });

  test('each app\'s traffic over the span, the most first, others last', () {
    final ts = [1000, 2000, 3000];
    final down = stack(
      ts,
      {
        'Chrome': [100, 100, 100],
        'Steam': [0, 1000, 1000],
      },
      [10, 10, 10],
    );
    final up = stack(
      ts,
      {
        'Chrome': [50, 50, 50],
      },
      [0, 0, 0],
    );
    expect(trafficOf(down, up, fromMs: 0, toMs: 3000, forward: false), [
      const AppTraffic('Steam', 2000, 0),
      const AppTraffic('Chrome', 300, 150),
      const AppTraffic(null, 30, 0),
    ]);
    expect(
      trafficOf(
        AppStack.empty,
        AppStack.empty,
        fromMs: 0,
        toMs: 1,
        forward: true,
      ),
      isEmpty,
    );
  });

  test('the apps at a moment, both ways, idle ones left out', () {
    final ts = [1000, 2000];
    final down = stack(
      ts,
      {
        'Chrome': [0, 300],
        'Steam': [0, 0],
      },
      [0, 5],
    );
    final up = stack(
      ts,
      {
        'Chrome': [0, 20],
      },
      [0, 0],
    );
    expect(trafficAt(down, up, 2000), [
      const AppTraffic('Chrome', 300, 20),
      const AppTraffic(null, 5, 0),
    ]);
    expect(trafficAt(down, up, 1000), isEmpty);
    expect(trafficAt(down, up, 60000), isNull, reason: 'no moment near');
  });

  test('download and upload stack the same apps: the most both ways', () {
    final history = ProcessHistory(retention: const Duration(minutes: 5));
    for (var t = 1000; t <= 3000; t += 1000) {
      history.add(t, [
        process(1, 'uploader', down: 0, up: 9000),
        process(2, 'browser', down: 5000, up: 100),
        for (var i = 0; i < 6; i++) process(10 + i, 'small$i', down: 10, up: 0),
      ]);
    }
    expect(history.knowsNetwork, isTrue);
    final (down, up) = history.networkStacks(0, 3000);
    expect(down.keys, up.keys);
    expect(down.keys.take(2), ['uploader', 'browser']);
    expect(down.keys, hasLength(stackedApps));
    // Three of the six small apps go to "Other".
    expect(down.other.last, 30);

    final unknown = ProcessHistory(retention: const Duration(minutes: 5))
      ..add(1000, [process(1, 'app')]);
    expect(unknown.knowsNetwork, isFalse);
  });
}
