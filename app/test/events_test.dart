import 'package:a_better_taskmanager/src/model/devices.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/memory_pressure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final idle = [process(1, 'init')];

  List<EventKind> kinds(List<MonitorEvent> events) =>
      events.map((e) => e.kind).toList();

  test('recognises background work by process name', () {
    expect(backgroundKind('MsMpEng.exe'), EventKind.antivirusScan);
    expect(backgroundKind('TiWorker.exe'), EventKind.systemUpdate);
    expect(backgroundKind('unattended-upgr'), EventKind.systemUpdate);
    expect(backgroundKind('SearchIndexer.exe'), EventKind.searchIndexing);
    expect(backgroundKind('WerFault.exe'), EventKind.crashReport);
    expect(backgroundKind('firefox'), isNull);
  });

  test('a CPU spike is reported once, when it lasts, with its cause', () {
    final busy = [process(1, 'init'), process(7, 'ffmpeg', cpu: 80)];
    // ffmpeg was already running, so this is only about the spike.
    final d = EventDetector()..add(0, busy, cpuPercent: 5);
    expect(d.add(1000, busy, cpuPercent: 95), isEmpty, reason: 'too short');
    final events = d.add(3000, busy, cpuPercent: 97);
    expect(kinds(events), [EventKind.cpuSpike]);
    expect(events.single.timestampMs, 1000, reason: 'when it began');
    expect(events.single.process, 'ffmpeg');
    expect(events.single.percent, 97);

    // Still high, or dipping only a little: no new event.
    expect(d.add(4000, busy, cpuPercent: 99), isEmpty);
    expect(d.add(5000, busy, cpuPercent: 80), isEmpty);
    expect(d.add(6000, busy, cpuPercent: 95), isEmpty);
    expect(d.add(9000, busy, cpuPercent: 95), isEmpty, reason: 'not re-armed');

    // After it really calmed down, the next spike counts again.
    d.add(10000, busy, cpuPercent: 20);
    d.add(11000, busy, cpuPercent: 95);
    expect(kinds(d.add(13000, busy, cpuPercent: 95)), [EventKind.cpuSpike]);
  });

  test('a spike names a program only when it explains it', () {
    // The visible processes barely move; the load is in protected ones.
    final quiet = [
      process(1, 'init'),
      process(5, 'glasstask.exe', cpu: 2.3),
      process(6, 'code.exe', cpu: 1),
    ];
    final d = EventDetector()..add(0, quiet, cpuPercent: 5);
    d.add(1000, quiet, cpuPercent: 100);
    final events = d.add(3000, quiet, cpuPercent: 100);
    expect(kinds(events), [EventKind.cpuSpike]);
    expect(events.single.process, isNull);
    expect(events.single.pid, isNull);

    // Many processes of one program together are its cause.
    final build = [
      process(1, 'init'),
      for (var i = 0; i < 8; i++) process(10 + i, 'cl.exe', cpu: 5 + i / 1),
      process(30, 'code.exe', cpu: 3),
    ];
    final e = EventDetector()..add(0, build, cpuPercent: 5);
    e.add(1000, build, cpuPercent: 95);
    final spike = e.add(3000, build, cpuPercent: 95).single;
    expect(spike.process, 'cl.exe');
    expect(spike.pid, 17, reason: 'its busiest process');
  });

  test('a fully busy drive and the start of swapping are reported', () {
    final d = EventDetector()..add(0, idle, cpuPercent: 0);
    final ssd = drive('nvme0n1', active: 100);
    final point = DrivePoint(0, 100, ssd);
    expect(d.add(1000, idle, cpuPercent: 0, drive: point), isEmpty);
    final events = d.add(3000, idle, cpuPercent: 0, drive: point);
    expect(kinds(events), [EventKind.diskBusy]);
    expect(events.single.drive!.name, 'nvme0n1');

    expect(
      kinds(
        d.add(4000, idle, cpuPercent: 0, pressure: MemoryPressure.swapping),
      ),
      [EventKind.swapping],
    );
    expect(
      d.add(5000, idle, cpuPercent: 0, pressure: MemoryPressure.swapping),
      isEmpty,
    );
  });

  test('notable programs starting and ending, not small or old ones', () {
    final d = EventDetector()
      ..add(0, [
        process(1, 'init'),
        process(2, 'already-running', cpu: 50),
      ], cpuPercent: 10);
    // New: a game that gets busy, and a small helper.
    expect(
      d.add(1000, [
        process(1, 'init'),
        process(2, 'already-running', cpu: 50),
        process(10, 'game'),
        process(11, 'helper', cpu: 1),
      ], cpuPercent: 10),
      isEmpty,
      reason: 'not notable yet',
    );
    final started = d.add(2000, [
      process(1, 'init'),
      process(2, 'already-running', cpu: 50),
      process(10, 'game', memory: 2 << 30),
      process(11, 'helper', cpu: 1),
    ], cpuPercent: 10);
    expect(kinds(started), [EventKind.processStarted]);
    expect(started.single.process, 'game');
    expect(started.single.timestampMs, 1000, reason: 'when it was first seen');

    // Everything ends; only the notable ones are reported.
    final ended = d.add(3000, [process(1, 'init')], cpuPercent: 10);
    expect(kinds(ended), [EventKind.processEnded, EventKind.processEnded]);
    expect(ended.map((e) => e.process), ['already-running', 'game']);
  });

  test('background work is reported when busy, once per occurrence', () {
    final d = EventDetector()..add(0, idle, cpuPercent: 0);
    final scanning = [process(1, 'init'), process(5, 'MsMpEng.exe', cpu: 30)];
    final quiet = [process(1, 'init'), process(5, 'MsMpEng.exe')];
    final events = d.add(1000, scanning, cpuPercent: 30);
    expect(kinds(events), [EventKind.antivirusScan]);
    expect(events.single.process, 'MsMpEng.exe');
    expect(d.add(2000, scanning, cpuPercent: 30), isEmpty);
    expect(d.add(30000, quiet, cpuPercent: 0), isEmpty);
    expect(
      d.add(40000, scanning, cpuPercent: 30),
      isEmpty,
      reason: 'same scan',
    );
    d.add(50000, quiet, cpuPercent: 0);
    expect(kinds(d.add(120000, scanning, cpuPercent: 30)), [
      EventKind.antivirusScan,
    ], reason: 'a new scan after a quiet minute');

    // Disk activity alone counts too; background work is never "notable".
    final indexing = [
      process(1, 'init'),
      process(6, 'SearchIndexer.exe', read: 4 << 20, memory: 1 << 30),
    ];
    expect(kinds(d.add(121000, indexing, cpuPercent: 0)), [
      EventKind.searchIndexing,
    ]);
  });

  test('a crash reporter appearing means a program crashed', () {
    final d = EventDetector()
      ..add(0, [process(1, 'init'), process(3, 'WerFault.exe')], cpuPercent: 0);
    final events = d.add(1000, [
      process(1, 'init'),
      process(3, 'WerFault.exe'),
      process(4, 'WerFault.exe'),
    ], cpuPercent: 0);
    expect(kinds(events), [EventKind.crashReport], reason: 'only the new one');
    expect(events.single.pid, 4);
    expect(
      d.add(2000, [
        process(1, 'init'),
        process(4, 'WerFault.exe'),
      ], cpuPercent: 0),
      isEmpty,
    );
  });

  group('swap growth', () {
    const mb = 1 << 20;
    List<MonitorEvent> at(
      EventDetector d,
      int ms,
      int swapMb, {
      int browserMb = 0,
      int editorMb = 0,
    }) => d.add(
      ms,
      [
        process(1, 'init'),
        process(4, 'browser', swap: browserMb * mb),
        process(5, 'editor', swap: editorMb * mb),
      ],
      cpuPercent: 0,
      swapUsedBytes: swapMb * mb,
    );

    test('is reported with its amount and the process that grew most, '
        'once it stopped growing', () {
      final d = EventDetector();
      at(d, 0, 100, browserMb: 50, editorMb: 50);
      expect(at(d, 1000, 400, browserMb: 250, editorMb: 100), isEmpty);
      expect(at(d, 2000, 900, browserMb: 600, editorMb: 120), isEmpty);
      // Still at the peak, but not for long enough yet.
      expect(at(d, 8000, 900, browserMb: 600, editorMb: 120), isEmpty);
      final events = at(d, 12000, 880, browserMb: 590, editorMb: 120);
      expect(kinds(events), [EventKind.swapGrew]);
      final e = events.single;
      expect(e.timestampMs, 2000, reason: 'when it peaked');
      expect(e.bytes, 800 * mb);
      expect((e.process, e.pid, e.processBytes), ('browser', 4, 550 * mb));
      // Nothing more while it stays.
      expect(at(d, 30000, 880, browserMb: 590), isEmpty);
    });

    test('small or shrinking changes are no event', () {
      final d = EventDetector();
      at(d, 0, 1000);
      at(d, 1000, 1100);
      expect(at(d, 20000, 1100), isEmpty, reason: 'only 100 MB');
      // Memory read back, then the same amount out again: measured from
      // the low point, so still small.
      at(d, 21000, 600);
      at(d, 22000, 800);
      expect(at(d, 40000, 800), isEmpty);
      // Without a swap total (no swap configured) nothing is tracked.
      expect(d.add(41000, idle, cpuPercent: 0), isEmpty);
    });

    test('without per-process figures, only the amount is given', () {
      final d = EventDetector()
        ..add(0, idle, cpuPercent: 0, swapUsedBytes: 0)
        ..add(1000, idle, cpuPercent: 0, swapUsedBytes: 1 << 30);
      final e = d.add(20000, idle, cpuPercent: 0, swapUsedBytes: 1 << 30);
      expect(e.single.bytes, 1 << 30);
      expect(e.single.process, isNull);
    });
  });
}
