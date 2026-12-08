import 'package:a_better_taskmanager/src/model/event_track.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:flutter_test/flutter_test.dart';

MonitorEvent _start(int t, String name, int pid) =>
    MonitorEvent(t, EventKind.processStarted, process: name, pid: pid);
MonitorEvent _end(int t, String name, int pid) =>
    MonitorEvent(t, EventKind.processEnded, process: name, pid: pid);

void main() {
  test('one row per program, with its runs from start to end', () {
    final rows = eventRows(
      [
        _start(100, 'rustc.exe', 1),
        _end(300, 'rustc.exe', 1),
        _start(400, 'rustc.exe', 2),
        _start(450, 'cargo.exe', 9),
        _end(500, 'rustc.exe', 2),
        _start(600, 'rustc.exe', 3),
      ],
      fromMs: 0,
      toMs: 1000,
    );
    expect([for (final r in rows) r.process], ['rustc.exe', 'cargo.exe']);
    final rustc = rows.first;
    expect(rustc.count, 3, reason: 'three runs, not six events');
    // The last one still runs: it reaches the right edge.
    expect(rustc.runs, [(100, 300), (400, 500), (600, 1000)]);
    expect(rows[1].runs, [(450, 1000)]);
  });

  test('an end without its start began before the time span', () {
    final rows = eventRows([_end(200, 'backup', 5)], fromMs: 0, toMs: 1000);
    expect(rows.single.runs, [(0, 200)]);
  });

  test('a reused pid closes the earlier run', () {
    final rows = eventRows(
      [_start(100, 'a', 1), _start(300, 'a', 1), _end(400, 'a', 1)],
      fromMs: 0,
      toMs: 1000,
    );
    expect(rows.single.runs, [(100, 300), (300, 400)]);
  });

  test('important kinds come first, in a fixed order', () {
    final rows = eventRows(
      [
        _start(100, 'rustc.exe', 1),
        const MonitorEvent(150, EventKind.cpuSpike, process: 'rustc.exe'),
        const MonitorEvent(200, EventKind.antivirusScan, process: 'MsMpEng'),
        const MonitorEvent(250, EventKind.crashReport, process: 'WerFault'),
        const MonitorEvent(260, EventKind.cpuSpike, process: 'rustc.exe'),
      ],
      fromMs: 0,
      toMs: 1000,
    );
    expect(
      [for (final r in rows) r.key],
      ['k:crashReport', 'k:antivirusScan', 'k:cpuSpike', 'p:rustc.exe'],
    );
    expect(rows[2].count, 2);
    expect(rows[2].latest.timestampMs, 260);
    expect(rows.first.important, isTrue);
    expect(rows.last.important, isFalse);
  });

  test('only important ones, and only within the time span', () {
    final rows = eventRows(
      [
        _start(100, 'rustc.exe', 1),
        const MonitorEvent(50, EventKind.systemUpdate),
        const MonitorEvent(500, EventKind.systemUpdate),
        const MonitorEvent(2000, EventKind.systemUpdate),
      ],
      fromMs: 100,
      toMs: 1000,
      importantOnly: true,
    );
    expect(rows.single.key, 'k:systemUpdate');
    expect(rows.single.count, 1);
  });
}
