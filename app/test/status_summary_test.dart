import 'dart:async';

import 'package:a_better_taskmanager/l10n/generated/app_localizations_de.dart';
import 'package:a_better_taskmanager/l10n/generated/app_localizations_en.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/status_summary.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/rust/api/status.dart';
import 'package:a_better_taskmanager/src/ui/status_headline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

StatusCause cause(
  StatusCauseKind kind, {
  StatusLevel level = StatusLevel.busy,
  double value = 0,
  String? drive,
  StatusCulprit? culprit,
  int count = 1,
  int? atMs,
  StatusEventKind? background,
}) => StatusCause(
  kind: kind,
  level: level,
  value: value,
  drive: drive,
  culprit: culprit,
  count: count,
  atMs: atMs,
  background: background,
);

StatusCulprit app(String name, double value, {StatusEventKind? background}) =>
    StatusCulprit(pid: 1, name: name, value: value, background: background);

StatusSummary summary(StatusLevel level, List<StatusCause> causes) =>
    StatusSummary(level: level, causes: causes);

const _readings = StatusReadings(
  live: true,
  fromMs: 0,
  toMs: 0,
  memory: StatusMemoryPressure.relaxed,
  drives: [],
  processes: [],
  events: [],
);

void main() {
  group('StatusTracker', () {
    test('decides live at most once a second, passing the previous', () {
      final calls = <(int, StatusSummary?)>[];
      var n = 0;
      final tracker = StatusTracker(
        summarize: (r, previous) {
          calls.add((r.toMs, previous));
          return summary(StatusLevel.values[n++ % 3], const []);
        },
      );
      StatusReadings at(int ms) => StatusReadings(
        live: true,
        fromMs: ms,
        toMs: ms,
        memory: StatusMemoryPressure.relaxed,
        drives: const [],
        processes: const [],
        events: const [],
      );
      final first = tracker.live(0, () => at(0));
      for (final ms in [100, 500, 999]) {
        expect(tracker.live(ms, () => at(ms)), same(first));
      }
      final second = tracker.live(1000, () => at(1000));
      expect(second.level, StatusLevel.busy);
      tracker.live(1500, () => at(1500));
      tracker.live(2100, () => at(2100));
      expect([for (final c in calls) c.$1], [0, 1000, 2100]);
      expect(calls[0].$2, isNull);
      expect(calls[1].$2, same(first));
      expect(calls[2].$2, same(second));
    });

    test('decides a past span once per input, without hysteresis', () {
      final previous = <StatusSummary?>[];
      final tracker = StatusTracker(
        summarize: (r, p) {
          previous.add(p);
          return summary(StatusLevel.calm, const []);
        },
      );
      tracker.live(0, () => _readings);
      final a = tracker.past(const MomentSpan(5), () => _readings);
      expect(tracker.past(const MomentSpan(5), () => _readings), same(a));
      tracker.past(const MomentSpan(6), () => _readings);
      tracker.past(const RangeSpan(1, 2), () => _readings);
      expect(previous, [isNull, isNull, isNull, isNull]);
    });

    test('uses the Rust core by default', () {
      final s = StatusTracker().live(
        0,
        () => const StatusReadings(
          live: true,
          fromMs: 0,
          toMs: 2000,
          cpuPercent: 99,
          memory: StatusMemoryPressure.relaxed,
          drives: [],
          processes: [],
          events: [],
        ),
      );
      expect(s.level, StatusLevel.strained);
      expect(s.causes.single.kind, StatusCauseKind.cpu);
    });
  });

  group('statusText', () {
    final en = AppLocalizationsEn();
    final de = AppLocalizationsDe();
    String clock(int ms) => 'T$ms';
    String text(
      StatusSummary s, {
      bool past = false,
      bool german = false,
      bool full = false,
    }) {
      final t = statusText(
        german ? de : en,
        german ? 'de' : 'en',
        s,
        past: past,
        clock: clock,
        driveName: (d) => 'Drive $d',
      );
      return full ? t.full : t.line;
    }

    test('all quiet', () {
      expect(text(summary(StatusLevel.calm, const [])), 'All quiet');
      expect(
        text(summary(StatusLevel.calm, const []), german: true),
        'Alles ruhig',
      );
    });

    test('loads now and in the past, in English and German', () {
      final s = summary(StatusLevel.strained, [
        cause(
          StatusCauseKind.disk,
          level: StatusLevel.strained,
          value: 100,
          drive: '0 C:',
          culprit: app('backup', (40 << 20).toDouble()),
        ),
        cause(StatusCauseKind.cpu, value: 90, culprit: app('chrome', 62)),
        cause(StatusCauseKind.network, value: (30 << 20).toDouble()),
      ]);
      expect(
        text(s),
        'At its limit: Drive 0 C: is 100% active, mostly backup, '
        'chrome uses 62% CPU',
      );
      // The tooltip has every cause.
      expect(text(s, full: true), endsWith(', the network moves 30.0 MB/s'));
      expect(
        text(s, past: true),
        'At its limit: Drive 0 C: was 100% active, mostly backup, '
        'chrome used 62% CPU',
      );
      expect(
        text(s, german: true),
        'Am Limit: Drive 0 C: ist zu 100 % aktiv, vor allem durch '
        'backup, chrome nutzt 62 % der CPU',
      );
      expect(
        text(s, german: true, past: true),
        'Am Limit: Drive 0 C: war zu 100 % aktiv, vor allem durch '
        'backup, chrome nutzte 62 % der CPU',
      );
    });

    test('loads without a program', () {
      String one(StatusCause c) => text(summary(StatusLevel.busy, [c]));
      expect(
        one(cause(StatusCauseKind.cpu, value: 85)),
        'Busy: the processor is 85% busy',
      );
      expect(
        one(cause(StatusCauseKind.disk, value: 90, drive: '')),
        'Busy: the disk is 90% active',
      );
      expect(
        one(cause(StatusCauseKind.memoryTight)),
        'Busy: memory is getting tight',
      );
      expect(
        one(cause(StatusCauseKind.gpu, value: 95)),
        'Busy: the graphics card is 95% busy',
      );
    });

    test('memory names the program and how much it holds', () {
      expect(
        text(
          summary(StatusLevel.strained, [
            cause(
              StatusCauseKind.memorySwapping,
              level: StatusLevel.strained,
              culprit: app('game', (3 << 30).toDouble()),
            ),
          ]),
        ),
        'At its limit: memory is full – game uses 3.0 GB',
      );
    });

    test('background work is named as such', () {
      final s = summary(StatusLevel.busy, [
        cause(
          StatusCauseKind.cpu,
          value: 90,
          culprit: app(
            'MsMpEng.exe',
            70,
            background: StatusEventKind.antivirusScan,
          ),
        ),
      ]);
      expect(text(s), 'Busy: MsMpEng.exe (virus scan) uses 70% CPU');
      expect(
        text(s, german: true),
        'Ausgelastet: MsMpEng.exe (Virenscan) nutzt 70 % der CPU',
      );
      final note = summary(StatusLevel.calm, [
        cause(
          StatusCauseKind.background,
          level: StatusLevel.calm,
          background: StatusEventKind.systemUpdate,
          atMs: 5,
        ),
      ]);
      expect(text(note), 'All quiet – a system update is running');
      expect(text(note, past: true), 'All quiet – a system update ran at T5');
    });

    test('events of a past span', () {
      final s = summary(StatusLevel.strained, [
        cause(
          StatusCauseKind.swapping,
          level: StatusLevel.strained,
          count: 2,
          atMs: 1,
        ),
        cause(
          StatusCauseKind.cpuSpikes,
          count: 1,
          atMs: 2,
          value: 99,
          culprit: app('compiler', 0),
        ),
        cause(StatusCauseKind.diskBusySpells, count: 3, atMs: 3, drive: '1'),
        cause(StatusCauseKind.crash, level: StatusLevel.calm, atMs: 4),
      ]);
      expect(
        text(s, past: true, full: true),
        'At its limit: memory ran out 2 times, first at T1, the processor '
        'was at its limit at T2 (compiler), Drive 1 was fully busy 3 times, '
        'hardest at T3, a program crashed at T4',
      );
      expect(
        text(s, past: true, german: true),
        'Am Limit: der Arbeitsspeicher reichte 2-mal nicht, zuerst um T1, '
        'der Prozessor war um T2 am Limit (compiler)',
      );
    });
  });

  group('memoryReadings', () {
    late StreamController<SystemSample> stream;
    late MonitorController controller;
    setUp(() {
      stream = StreamController<SystemSample>();
      controller = MonitorController(stream.stream);
    });
    tearDown(() async {
      controller.dispose();
      await stream.close();
    });

    Future<void> feed() async {
      for (var t = 0; t <= 10000; t += 1000) {
        final busy = t >= 4000 && t <= 6000;
        stream.add(
          sample(
            t: t,
            cpu: busy ? 90 : 10,
            drives: [drive('0 C:', active: busy ? 100 : 0)],
            processes: [
              process(1, 'idle', cpu: 1),
              if (busy) process(2, 'spike', cpu: 80, write: 1 << 20),
            ],
          ),
        );
      }
      await pumpEventQueue();
    }

    test('live: the last two seconds and the newest processes', () async {
      await feed();
      final r = memoryReadings(controller, const LiveSpan());
      expect(r.live, isTrue);
      expect((r.fromMs, r.toMs), (8000, 10000));
      expect(r.cpuPercent, 10);
      expect(r.drives.single.activePercent, 0);
      expect([for (final p in r.processes) p.name], ['idle']);
    });

    test('a moment: what was measured around it', () async {
      await feed();
      final r = memoryReadings(controller, const MomentSpan(5000));
      expect(r.live, isFalse);
      expect(r.cpuPercent, 90);
      expect(r.drives.single.name, '0 C:');
      expect(r.drives.single.activePercent, 100);
      final spike = r.processes.singleWhere((p) => p.name == 'spike');
      expect(spike.cpuPercent, 80);
      expect(spike.diskBytesPerSec, 1 << 20);
      // Events a few seconds around it.
      expect((r.fromMs, r.toMs), (0, 10000));
    });

    test('a span: averages, and each process averaged over it', () async {
      await feed();
      final r = memoryReadings(controller, const RangeSpan(3000, 6000));
      expect(r.cpuPercent, (10 + 90 * 3) / 4);
      final spike = r.processes.singleWhere((p) => p.name == 'spike');
      expect(spike.cpuPercent, 80 * 3 / 4);
      expect((r.fromMs, r.toMs), (3000, 6000));
    });

    test('passes the events with their kinds', () {
      final e = statusEvent(
        MonitorEvent(
          5,
          EventKind.diskBusy,
          percent: 99,
          drive: drive('0 C:', active: 99),
        ),
      );
      expect(e.kind, StatusEventKind.diskBusy);
      expect(e.drive, '0 C:');
      expect(e.percent, 99);
      for (final k in EventKind.values) {
        expect(statusEvent(MonitorEvent(0, k)).kind.name, k.name);
      }
    });
  });
}
