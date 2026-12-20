import 'package:a_better_taskmanager/src/model/process_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  ProcessHistory history() =>
      ProcessHistory(retention: const Duration(seconds: 10))
        ..add(1000, [
          process(1, 'idle', cpu: 1, memory: 100),
          process(2, 'build', cpu: 80, memory: 900, write: 50 << 20),
          process(3, 'browser', cpu: 10, memory: 2000, read: 1 << 20),
        ])
        ..add(2000, [
          process(1, 'idle', cpu: 2, memory: 100),
          process(3, 'browser', cpu: 30, memory: 2100),
        ]);

  test('finds the busiest processes of the list covering a moment', () {
    final h = history();
    // 900 ms lies in the interval measured by the list taken at 1000 ms.
    final (at, cpu) = h.topAt(900, ProcessMetric.cpu)!;
    expect(at, 1000);
    expect([for (final c in cpu) c.name], ['build', 'browser', 'idle']);
    expect(cpu.first.value, 80);

    final (_, later) = h.topAt(1500, ProcessMetric.cpu)!;
    expect([for (final c in later) c.name], ['browser', 'idle']);
  });

  test('ranks memory and disk, leaving out idle processes', () {
    final h = history();
    final (_, memory) = h.topAt(1000, ProcessMetric.memory, count: 2)!;
    expect([for (final c in memory) c.pid], [3, 2]);
    final (_, disk) = h.topAt(1000, ProcessMetric.disk)!;
    expect([for (final c in disk) c.name], ['build', 'browser']);
    expect(disk.first.value, 50 << 20);
  });

  test("gives each process's reads and writes of a moment's list", () {
    final h = history();
    final at = h.diskAt(900)!;
    expect(at.fromMs, 0);
    expect(at.toMs, 1000);
    expect(at.processes, [
      (pid: 2, name: 'build', read: 0, write: 50 << 20),
      (pid: 3, name: 'browser', read: 1 << 20, write: 0),
    ]);
    // The next list: nothing read or written.
    final later = h.diskAt(1500)!;
    expect((later.fromMs, later.toMs), (1000, 2000));
    expect(later.processes, isEmpty);
    expect(ProcessHistory(retention: Duration.zero).diskAt(0), isNull);
  });

  test("charts an app's reads and writes apart", () {
    final h = history();
    List<double> of(String app, ProcessMetric m) => [
      for (final p in h.seriesOfApp(app, m)) p.value,
    ];
    expect(of('build', ProcessMetric.diskWrite), [50 << 20, 0]);
    expect(of('build', ProcessMetric.diskRead), [0, 0]);
    expect(of('browser', ProcessMetric.diskRead), [1 << 20, 0]);
    expect(of('browser', ProcessMetric.diskWrite), [0, 0]);
    // The total stays read and write added up.
    expect(of('build', ProcessMetric.disk), [50 << 20, 0]);
  });

  test('ranks swapped memory, leaving out what has none', () {
    final h = ProcessHistory(retention: const Duration(seconds: 10))
      ..add(1000, [
        process(1, 'idle', swap: 0),
        process(2, 'browser', swap: 300 << 20),
        process(3, 'unknown'),
        process(4, 'editor', swap: 500 << 20),
      ]);
    final (_, swap) = h.topAt(1000, ProcessMetric.swap)!;
    expect([for (final c in swap) c.name], ['editor', 'browser']);
    expect(swap.first.value, 500 << 20);
  });

  test('uses the newest list for moments after it', () {
    final (at, _) = history().topAt(99999, ProcessMetric.cpu)!;
    expect(at, 2000);
  });

  test('sums disk rates per list', () {
    expect(history().diskTotals(), [(1000, (50 << 20) + (1 << 20)), (2000, 0)]);
  });

  test('drops lists older than the retention', () {
    final h = history()..add(11500, [process(4, 'new')]);
    expect(h.length, 2);
    expect(h.topAt(0, ProcessMetric.cpu)!.$1, 2000);
  });

  test('is empty without lists', () {
    expect(
      ProcessHistory(retention: const Duration(minutes: 1))
          .topAt(0, ProcessMetric.cpu),
      isNull,
    );
  });

  test('sums an app over its processes, 0 where none ran', () {
    final h = ProcessHistory(retention: const Duration(seconds: 10))
      ..add(1000, [
        process(1, 'compiler', cpu: 30),
        process(2, 'Compiler', cpu: 10),
        process(3, 'shell', cpu: 1),
      ])
      ..add(2000, [process(3, 'shell', cpu: 2)]);
    final series = h.seriesOfApp('COMPILER', ProcessMetric.cpu);
    expect(
      [for (final p in series) (p.timestampMs, p.value)],
      [(1000, 40.0), (2000, 0.0)],
    );
    // Asked again without a new list: the same list, so charts needn't
    // redraw.
    expect(
      identical(h.seriesOfApp('compiler', ProcessMetric.cpu), series),
      isTrue,
    );
  });

  test('with gaps, a moment the app did not run is NaN, not 0', () {
    final h = ProcessHistory(retention: const Duration(seconds: 10))
      ..add(1000, [process(1, 'compiler', cpu: 0)])
      ..add(2000, [process(3, 'shell', cpu: 2)]);
    final series = h.seriesOfApp('compiler', ProcessMetric.cpu, gaps: true);
    expect(series.first.value, 0, reason: 'running, but idle');
    expect(series.last.value.isNaN, isTrue, reason: 'not running');
    expect(h.seriesOfApp('compiler', ProcessMetric.cpu).last.value, 0);
  });

  test('keeps an app series up to date and within the retention', () {
    final h = ProcessHistory(retention: const Duration(seconds: 2))
      ..add(1000, [process(1, 'app', memory: 100)]);
    expect(h.seriesOfApp('app', ProcessMetric.memory).length, 1);
    h
      ..add(2000, [process(1, 'app', memory: 200)])
      ..add(4000, [process(1, 'app', memory: 300)]);
    final series = h.seriesOfApp('app', ProcessMetric.memory);
    expect([for (final p in series) p.timestampMs], [2000, 4000]);
    expect(series.last.value, 300);
  });

  test('groupByApp adds up an app\'s processes, busiest app first', () {
    final apps = groupByApp([
      for (var i = 0; i < 6; i++) ProcessContribution(10 + i, 'rustc.exe', 9.9),
      const ProcessContribution(20, 'firefox.exe', 12),
      const ProcessContribution(21, 'Firefox.exe', 30),
      const ProcessContribution(30, 'idle', 0),
    ], count: 5);
    expect([for (final a in apps) a.name], ['rustc.exe', 'Firefox.exe']);
    expect(apps.first.value, closeTo(59.4, 1e-9));
    expect(apps.first.count, 6);
    // The busiest process of the app comes first and names the row.
    expect(apps.last.pids, [21, 20]);
    expect(apps.last.value, 42);
    expect(groupByApp(apps, count: 1), hasLength(1));
  });
}
