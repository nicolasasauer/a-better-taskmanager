import 'dart:math' as math;

import 'package:a_better_taskmanager/src/model/app_stacks.dart';
import 'package:a_better_taskmanager/src/model/process_history.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  group('pickTopApps', () {
    test('takes the five busiest, busiest at the bottom; skips idle apps', () {
      final top = pickTopApps({
        'a': 1,
        'b': 9,
        'c': 3,
        'd': 7,
        'e': 5,
        'f': 2,
        'idle': 0,
      });
      expect(top, ['b', 'd', 'e', 'c', 'f']);
      expect(pickTopApps({'a': 2, 'idle': 0}), ['a']);
      expect(pickTopApps({}), isEmpty);
    });

    test('an app shown keeps its place against a slightly busier one', () {
      final previous = ['b', 'd', 'e', 'c', 'f'];
      // "a" overtakes "f" by 10 %: not enough to swap.
      final totals = <String, double>{
        'a': 2.2,
        'b': 9,
        'c': 3,
        'd': 7,
        'e': 5,
        'f': 2,
      };
      expect(pickTopApps(totals, previous: previous), previous);
      // Without hysteresis it would have.
      expect(pickTopApps(totals).last, 'a');
    });

    test('a clearly busier app takes the place of the one it replaces', () {
      final previous = ['b', 'd', 'e', 'c', 'f'];
      // "a" has more than "e" by far; "e" drops to the least.
      final top = pickTopApps({
        'a': 6,
        'b': 9,
        'c': 3,
        'd': 7,
        'e': 0.5,
        'f': 2,
      }, previous: previous);
      expect(top, ['b', 'd', 'a', 'c', 'f'], reason: 'in the slot of "e"');
    });

    test('apps that stay keep their order even when their ranks swap', () {
      final top = pickTopApps({'x': 1, 'y': 10}, previous: ['x', 'y']);
      expect(top, ['x', 'y']);
    });

    test('an app shown that went idle leaves; newcomers go on top', () {
      final top = pickTopApps({'a': 0, 'b': 4, 'c': 3}, previous: ['a', 'b']);
      expect(top, ['c', 'b']);
      expect(pickTopApps({'a': 1, 'b': 4, 'c': 3}, previous: ['b']), [
        'b',
        'c',
        'a',
      ]);
    });

    test('scrolling a little never swaps apps of similar load', () {
      // Two apps alternate as the fifth busiest, about 10 % apart, window
      // by window: the one shown first stays.
      var previous = <String>[];
      final seen = <List<String>>[];
      for (var step = 0; step < 20; step++) {
        final wobble = step.isEven ? 1.0 : 1.1;
        previous = pickTopApps({
          'a': 50,
          'b': 40,
          'c': 30,
          'd': 20,
          'p': 10 * wobble,
          'q': 11 / wobble,
        }, previous: previous);
        seen.add(previous);
      }
      expect(seen.map((s) => s.join()).toSet(), hasLength(1));
    });
  });

  group('AppStack', () {
    test('"Other" adds up the apps not shown and the rest', () {
      final stack = AppStack.of(
        timestampsMs: Int64List.fromList([0, 1000]),
        apps: {
          for (final (i, name) in ['A', 'B', 'C', 'D', 'E', 'F', 'G'].indexed)
            name.toLowerCase(): (name, [10.0 - i, 1.0]),
        },
        rest: [0.5, 0.5],
      );
      expect(stack.names, ['A', 'B', 'C', 'D', 'E']);
      // F and G, and the rest.
      expect(stack.other, [5 + 4 + 0.5, 1 + 1 + 0.5]);
      // A tooltip lists them as drawn: "Other" on top, then down to A.
      expect(stack.layersAt(0).map((l) => l.$1), [
        null,
        'E',
        'D',
        'C',
        'B',
        'A',
      ]);
      expect(stack.indexAt(900), 1);
      expect(stack.indexAt(9000), isNull);
      expect(stack.indexAt(9000, tolerance: 10000), 1);
    });

    test('chooses by the span in view only', () {
      final stack = AppStack.of(
        timestampsMs: Int64List.fromList([0, 1000, 2000]),
        apps: {
          'early': ('early', [100.0, 0, 0]),
          'late': ('late', [0.0, 1, 1]),
        },
        fromMs: 1000,
        toMs: 2000,
        count: 1,
      );
      expect(stack.keys, ['late']);
      expect(stack.other, [100, 0, 0]);
    });
  });

  group('LiveAppStacks via ProcessHistory', () {
    test('adds up an app\'s processes, case-insensitively, and the rest', () {
      final history = ProcessHistory(retention: const Duration(minutes: 15));
      for (var t = 0; t <= 5000; t += 1000) {
        history.add(t, [
          process(1, 'Code', cpu: 10, memory: 100),
          process(2, 'code', cpu: 5, memory: 50),
          for (var i = 0; i < 6; i++) process(10 + i, 'app$i', cpu: 1.0 + i),
        ]);
      }
      final stack = history.appStack(ProcessMetric.cpu, 0, 5000);
      expect(stack.names, ['Code', 'app5', 'app4', 'app3', 'app2']);
      expect(stack.values.first, everyElement(15));
      // app0 (1 %) and app1 (2 %) are "Other".
      expect(stack.other, everyElement(3));
      expect(stack.timestampsMs, hasLength(6));

      final memory = history.appStack(ProcessMetric.memory, 0, 5000);
      expect(memory.names, ['Code']);
      expect(memory.values.single, everyElement(150));
    });

    test('the same lists in view give the same stack, without work', () {
      final history = ProcessHistory(retention: const Duration(minutes: 15));
      for (var t = 0; t <= 10000; t += 1000) {
        history.add(t, [process(1, 'a', cpu: 5)]);
      }
      final first = history.appStack(ProcessMetric.cpu, 2000, 8000);
      // Live redraws move the edges a little; the lists in view stay.
      expect(
        history.appStack(ProcessMetric.cpu, 2050, 8050, previous: first.keys),
        same(history.appStack(ProcessMetric.cpu, 2050, 8050, previous: ['a'])),
      );
      expect(
        identical(
          history.appStack(ProcessMetric.cpu, 2000, 8000),
          history.appStack(ProcessMetric.cpu, 2000, 8000),
        ),
        isTrue,
      );
      // One list on each side, so the areas run into the edges.
      expect(first.timestampsMs.first, 1000);
      expect(first.timestampsMs.last, 9000);
    });

    test('forgets lists older than the retention', () {
      final history = ProcessHistory(retention: const Duration(seconds: 10));
      for (var t = 0; t <= 30000; t += 1000) {
        history.add(t, [process(1, t < 15000 ? 'old' : 'new', cpu: 5)]);
      }
      final stack = history.appStack(ProcessMetric.cpu, 0, 30000);
      expect(stack.timestampsMs.first, greaterThanOrEqualTo(20000));
      expect(stack.names, ['new']);
    });

    test('scrolling keeps the apps of similar load in place', () {
      final history = ProcessHistory(retention: const Duration(minutes: 15));
      final random = math.Random(1);
      for (var t = 0; t <= 600000; t += 1000) {
        history.add(t, [
          for (var i = 0; i < 8; i++)
            // Eight apps of nearly the same load, shuffled each second.
            process(i, 'app$i', cpu: 10 + random.nextDouble()),
        ]);
      }
      var previous = <String>[];
      final seen = <String>{};
      for (var end = 120000; end <= 600000; end += 1000) {
        previous = history
            .appStack(ProcessMetric.cpu, end - 120000, end, previous: previous)
            .keys;
        seen.add(previous.join(','));
      }
      expect(seen, hasLength(1), reason: 'the first five stay all along');
    });

    test('measures: cheap enough at 100 ms sampling', () {
      // 15 minutes of process lists (one a second) with 400 processes of
      // 150 programs: what the live charts keep.
      final history = ProcessHistory(retention: const Duration(minutes: 15));
      final lists = [
        for (var k = 0; k < 4; k++)
          [
            for (var i = 0; i < 400; i++)
              process(
                i,
                'program${i % 150}',
                cpu: (i * 7 + k) % 13 / 10,
                memory: (i + 1) << 20,
                read: i * 100,
              ),
          ],
      ];
      final add = Stopwatch()..start();
      for (var t = 0; t < 900; t++) {
        history.add(t * 1000, lists[t % 4]);
      }
      add.stop();
      final perList = add.elapsedMicroseconds / 900;

      // A new list arrived: the stack is built afresh, once per chart.
      var previous = <String>[];
      final build = Stopwatch()..start();
      for (var r = 0; r < 20; r++) {
        previous = history
            .appStack(ProcessMetric.cpu, r, 900000 + r, previous: previous)
            .keys;
        history.add(900000 + r * 1000 + 1000, lists[r % 4]);
      }
      build.stop();
      final perBuild = build.elapsedMicroseconds / 20;

      // A redraw in between (up to 10 a second): the cached stack.
      final cached = Stopwatch()..start();
      for (var r = 0; r < 1000; r++) {
        history.appStack(ProcessMetric.cpu, 5000, 900000, previous: previous);
      }
      cached.stop();
      final perRedraw = cached.elapsedMicroseconds / 1000;

      debugPrint(
        'app stacks: ${perList.toStringAsFixed(0)} µs to add a list of 400 '
        'processes, ${perBuild.toStringAsFixed(0)} µs to build a 15 min '
        'stack, ${perRedraw.toStringAsFixed(1)} µs per redraw (cached)',
      );
      // Generous bounds (debug build on a shared machine): a list a second
      // and four charts must stay far below a frame's budget.
      expect(perList, lessThan(20000));
      expect(perBuild, lessThan(50000));
      expect(perRedraw, lessThan(200));
    });
  });

  test('what no process accounts for compares the total over the same '
      'span as the process lists', () {
    final stack = AppStack(
      timestampsMs: Int64List.fromList([1000, 2000]),
      keys: const ['a'],
      names: const ['a'],
      values: [
        Float64List.fromList([10, 20]),
      ],
      other: Float64List.fromList([0, 2]),
    );
    final spans = <(int, int)>[];
    final withRest = stack.withUnattributed((from, to) {
      spans.add((from, to));
      // The total averaged over the span: more than the processes in the
      // first, less in the second (never below zero).
      return to == 1000 ? 25 : 15;
    });
    expect(spans, [(0, 1000), (1000, 2000)]);
    expect(withRest.unattributed, [15, 0]);
  });

  test('scaled to a finer total, the stack meets it at every moment and '
      'runs on past the newest list with its shares', () {
    final stack = AppStack(
      timestampsMs: Int64List.fromList([1000, 2000]),
      keys: const ['a'],
      names: const ['a'],
      values: [
        Float64List.fromList([30, 10]),
      ],
      other: Float64List.fromList([10, 30]),
    ).withUnattributed((_, _) => null);
    final scaled = stack.scaledTo(
      Int64List.fromList([500, 1500, 2000, 2300, 2600]),
      [20, 80, 40, 60, 100],
    );
    expect(scaled.timestampsMs, [500, 1500, 2000, 2300, 2600]);
    for (var k = 0; k < 5; k++) {
      final sum =
          scaled.values[0][k] + scaled.other[k] + scaled.unattributed![k];
      expect(sum, closeTo([20, 80, 40, 60, 100][k], 1e-9));
    }
    // 500: the first list's shares (3 : 1); 1500: the second's (1 : 3).
    expect(scaled.values[0][0], closeTo(15, 1e-9));
    expect(scaled.values[0][1], closeTo(20, 1e-9));
    // Past the newest list: its shares, scaled to the line.
    expect(scaled.values[0][4], closeTo(25, 1e-9));
  });
}
