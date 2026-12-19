import 'dart:async';
import 'dart:typed_data' hide Int64List;

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/history.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/stored_history.dart';
import 'package:a_better_taskmanager/src/rust/api/history.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/design.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';

const hour = 3600 * 1000;

/// "Now" in these tests: a day after the epoch, so a week back is valid.
const now = 8 * 24 * hour;

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late FakeHistory history;
  late AppSettings settings;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    history = FakeHistory()
      // An hour of one-minute spans with one spike.
      ..stored = [
        for (var i = 0; i < 60; i++)
          historyPoint(
            now - hour + i * 60000,
            cpu: 10,
            cpuMax: i == 30 ? 97 : 15,
          ),
      ]
      ..storedEvents = [
        MonitorEvent(
          now - 30 * 60000,
          EventKind.cpuSpike,
          process: 'cl.exe',
          percent: 97,
        ),
      ]
      ..storedProcesses = [
        HistoryProcess(
          pid: 7,
          name: 'cl.exe',
          cpu: 60,
          memory: 300 << 20,
          disk: 0,
        ),
        HistoryProcess(
          pid: 8,
          name: 'explorer.exe',
          cpu: 1,
          memory: 100 << 20,
          disk: 0,
        ),
      ];
    settings = AppSettings.inMemory();
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
  });

  Future<void> pump(
    WidgetTester tester, {
    HistoryService? service,
    bool withHistory = true,
    Locale locale = const Locale('en'),
    Size size = const Size(1400, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          settings: settings,
          history: withHistory ? service ?? history : null,
          sampleInterval: const Duration(milliseconds: 100),
          onSampleIntervalChanged: (_) {},
        ),
        locale: locale,
      ),
    );
    stream.add(sample(t: now, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
  }

  LiveAreaChart cpuChart(WidgetTester tester) =>
      tester.widgetList<LiveAreaChart>(find.byType(LiveAreaChart)).first;

  testWidgets('longer spans are offered only with a history', (tester) async {
    await pump(tester, withHistory: false);
    expect(find.text('1 h'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await pump(tester);
    expect(find.text('1 h'), findsOneWidget);
    expect(find.text('24 h'), findsOneWidget);
    expect(find.text('7 days'), findsOneWidget);
  });

  testWidgets('a stored span shows each drive, also one unplugged since', (
    tester,
  ) async {
    HistoryDeviceSeries drive(String name, String? model, int minutes) =>
        HistoryDeviceSeries(
          kind: 0,
          device: name,
          label: model,
          timestampsMs: Int64List.fromList([
            for (var i = 0; i < minutes; i++) now - hour + i * 60000,
          ]),
          avg: Float32List.fromList([for (var i = 0; i < minutes; i++) 20]),
          max: Float32List.fromList([for (var i = 0; i < minutes; i++) 40]),
        );
    history.storedDevices = [
      drive('nvme0n1', 'NVMe SSD', 60),
      drive('sdb', 'USB Flash Drive', 30),
    ];
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    // The drives' charts are with the disk.
    await tester.tap(find.byKey(const Key('stat-disk')));
    await tester.pumpAndSettle();

    expect(find.text('Disk active time (per drive)'), findsOneWidget);
    Finder inLegend(String text) => find.descendant(
      of: find.descendant(
        of: find.byKey(const Key('chart-diskActive')),
        matching: find.byKey(const Key('device-legend')),
      ),
      matching: find.text(text),
    );
    expect(inLegend('NVMe SSD'), findsOneWidget);
    expect(inLegend('20%'), findsOneWidget);
    expect(inLegend('USB Flash Drive'), findsOneWidget);
    expect(inLegend('removed'), findsOneWidget);
    final disk = tester
        .widgetList<LiveAreaChart>(find.byType(LiveAreaChart))
        .firstWhere((c) => c.lines.isNotEmpty);
    expect(disk.lines, hasLength(2));
  });

  testWidgets('a stored span mirrors each adapter: download up, upload down', (
    tester,
  ) async {
    // Download above the zero line: the other way round than by default.
    settings.networkUploadAbove = false;
    HistoryDeviceSeries adapter(int kind, double avg, double max) =>
        HistoryDeviceSeries(
          kind: kind,
          device: 'eth0',
          timestampsMs: Int64List.fromList([
            for (var i = 0; i < 60; i++) now - hour + i * 60000,
          ]),
          avg: Float32List.fromList([for (var i = 0; i < 60; i++) avg]),
          max: Float32List.fromList([for (var i = 0; i < 60; i++) max]),
        );
    history.storedDevices = [
      adapter(8, 2048, 4096), // received
      adapter(9, 1024, 3072), // sent
    ];
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stat-network')));
    await tester.pumpAndSettle();

    final net = tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(const Key('chart-network')),
        matching: find.byType(LiveAreaChart),
      ),
    );
    expect(net.mirrored, isTrue);
    expect(net.lines, hasLength(2));
    expect(net.lines[0].color, net.lines[1].color);
    expect(net.lines[0].points.first.value, 2048);
    expect(net.lines[1].points.first.value, -1024);
  });

  testWidgets('history without devices keeps one line per resource', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    // The drives' charts are with the disk.
    await tester.tap(find.byKey(const Key('stat-disk')));
    await tester.pumpAndSettle();
    expect(find.text('Disk active time (busiest drive)'), findsOneWidget);
  });

  testWidgets('a stored span shows averages with their peaks', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('average-peak-legend')), findsNothing);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();

    expect(history.queries.last, (now - hour, now));
    final chart = cpuChart(tester);
    // The hour from the history, carried on to now by the live sample.
    expect(chart.points, hasLength(61));
    expect(chart.points.take(60).map((p) => p.value).toSet(), {10});
    expect(chart.points.last.timestampMs, now);
    expect(chart.points.last.value, 42);
    expect(chart.peaks[30].value, 97, reason: 'the spike survives');
    expect(chart.window, const Duration(hours: 1));
    expect(find.byKey(const Key('average-peak-legend')), findsWidgets);
    expect(chart.startLabel, '1 h ago');
    expect(settings.chartRange, const Duration(hours: 1));

    // Stored events are listed and marked.
    expect(
      find.descendant(
        of: find.byKey(const Key('events')),
        matching: find.textContaining('mostly cl.exe'),
      ),
      findsOneWidget,
    );
    expect(chart.markers, [now - 30 * 60000]);
  });

  testWidgets('a stored span stacks the apps from the history', (tester) async {
    HistoryAppPoints apps(List<(String, double)> each, double rest) =>
        HistoryAppPoints(
          timestampsMs: Int64List.fromList([
            for (var i = 0; i < 60; i++) now - hour + i * 60000,
          ]),
          apps: [
            for (final (name, value) in each)
              HistoryAppSeries(
                name: name,
                values: Float32List.fromList(List.filled(60, value)),
              ),
          ],
          rest: Float32List.fromList(List.filled(60, rest)),
        );
    history.storedApps = [
      apps([('cl.exe', 6), ('explorer.exe', 1), ('a', 0.5)], 0.25),
      apps([('cl.exe', 300.0 * (1 << 20))], 0),
      apps([], 0),
      apps([], 0),
    ];
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();

    final stack = cpuChart(tester).stack!;
    // "Other", then what no process accounts for, on top.
    expect(stack.apps, ['cl.exe', 'explorer.exe', 'a', null, null]);
    expect(stack.processTops.first, 7.75);
    // Up to the total line: the minute's average CPU.
    expect(stack.tops.last.first, 10.0);
    expect(stack.timestampsMs, hasLength(60));
    // The history keeps the busiest processes only: "Other" says so.
    final other = find.descendant(
      of: find.byKey(const Key('chart-cpu')),
      matching: find.text('Other'),
    );
    expect(other, findsOneWidget);
    final tip = tester.widget<Tooltip>(
      find.ancestor(of: other, matching: find.byType(Tooltip)).first,
    );
    expect(tip.message, contains('only the busiest processes'));

    // Hovering a minute lists its apps, as stacked.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(Offset(rect.center.dx, rect.bottom - 24));
    await tester.pumpAndSettle();
    final popup = find.byKey(const Key('chart-tooltip-stack'));
    expect(popup, findsOneWidget);
    expect(
      find.descendant(of: popup, matching: find.text('explorer.exe')),
      findsOneWidget,
    );
    expect(controller.hoveredApp.value, 'cl.exe');

    // A disk without apps in the span says so, keeping its place.
    await tester.tap(find.byKey(const Key('stat-disk')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app-legend-empty')), findsOneWidget);
    expect(find.text('No app used it in this span'), findsOneWidget);
  });

  testWidgets('clicking a stored moment loads its processes', (tester) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(LiveAreaChart).first);
    await tester.pumpAndSettle();
    expect(history.processQueries, hasLength(1));
    final card = find.byKey(const Key('top-processes'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('cl.exe')),
      findsWidgets,
    );
  });

  testWidgets('hovering a stored span reads the processes of that moment', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(rect.center);
    await tester.pump();
    final popup = find.byKey(const Key('chart-tooltip-processes'));
    expect(popup, findsOneWidget);
    await tester.pumpAndSettle();
    expect(history.processQueries, hasLength(1));
    expect(
      find.descendant(of: popup, matching: find.text('cl.exe')),
      findsOneWidget,
    );
    // Moving back onto the same moment reads it only once.
    await mouse.moveTo(rect.center + const Offset(1, 0));
    await tester.pumpAndSettle();
    await mouse.moveTo(rect.center);
    await tester.pumpAndSettle();
    expect(history.processQueries, hasLength(1));
  });

  testWidgets('a live stored span refreshes as time goes on', (tester) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    final before = history.queries.length;
    stream.add(sample(t: now + 1000));
    await tester.pumpAndSettle();
    expect(history.queries.length, before, reason: 'not on every sample');
    stream.add(sample(t: now + 6000));
    await tester.pumpAndSettle();
    expect(history.queries.length, before + 1);
    expect(history.queries.last.$2, now + 5000);
  });

  testWidgets('a live stored span ends now and shows the current reading', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    final before = history.queries.length;
    // Between two reads of the history, every sample still moves the
    // chart and its marker.
    for (final (t, cpu) in [(1000, 80.0), (2000, 30.0), (3000, 55.0)]) {
      stream.add(sample(t: now + t, cpu: cpu));
      await tester.pumpAndSettle();
      final chart = cpuChart(tester);
      expect(chart.endMs, now + t, reason: 'the right edge is now');
      expect(chart.points.last.timestampMs, now + t);
      expect(chart.points.last.value, cpu, reason: 'the marker is current');
      expect(
        find.descendant(
          of: find.byKey(const Key('chart-cpu')),
          matching: find.text('${cpu.round()}%'),
        ),
        findsWidgets,
        reason: 'the header shows the current reading',
      );
    }
    expect(history.queries.length, before, reason: 'not read on every sample');
    // The newest span, still filling, sums up the samples since the read
    // (5 s spans in an hour): average and peak.
    final chart = cpuChart(tester);
    final filling = chart.points.firstWhere((p) => p.timestampMs == now);
    expect(filling.value, closeTo((42 + 80 + 30 + 55) / 4, 0.01));
    expect(chart.peaks.firstWhere((p) => p.timestampMs == now).value, 80);
  });

  /// Where the CPU chart marks its newest reading, painted on its own on
  /// every sample.
  Offset newestMarker(WidgetTester tester) {
    final marker = find.descendant(
      of: find.byKey(const Key('chart-cpu')),
      matching: find.byKey(const Key('chart-newest')),
    );
    Offset? at;
    expect(
      tester.renderObject(marker),
      paints..something((method, args) {
        if (method != #drawCircle || args[1] != 4.0) return false;
        at = args[0] as Offset;
        return true;
      }),
    );
    return at!;
  }

  String cpuValue(WidgetTester tester) => tester
      .widget<ValueText>(
        find.descendant(
          of: find.byKey(const Key('chart-cpu')),
          matching: find.byKey(const Key('chart-value')),
        ),
      )
      .value;

  for (final range in ['15 min', '1 h']) {
    testWidgets('$range: the marker and value follow every sample', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text(range));
      await tester.pumpAndSettle();
      // The first sample after picking the span rebuilds the charts.
      stream.add(sample(t: now + 50));
      await tester.pumpAndSettle();
      final chart = cpuChart(tester);
      final right = newestMarker(tester).dx;
      final ys = <double>[];
      // Faster than the chart is rebuilt on this span (once a second).
      for (final (t, cpu) in [(100, 80.0), (200, 30.0), (300, 55.0)]) {
        stream.add(sample(t: now + t, cpu: cpu));
        await tester.pumpAndSettle();
        expect(cpuValue(tester), '${cpu.round()}%');
        final at = newestMarker(tester);
        expect(at.dx, right, reason: 'at the right edge');
        ys.add(at.dy);
      }
      expect(
        cpuChart(tester),
        same(chart),
        reason: 'the chart itself is not rebuilt',
      );
      expect(ys[0] < ys[2] && ys[2] < ys[1], isTrue, reason: '$ys');
    });
  }

  testWidgets('the remembered span needs the history', (tester) async {
    settings.chartRange = const Duration(days: 7);
    await pump(tester);
    expect(cpuChart(tester).window, const Duration(days: 7));
    await tester.pumpWidget(const SizedBox());

    await pump(tester, withHistory: false);
    expect(cpuChart(tester).window, const Duration(minutes: 1));
  });

  testWidgets('a phone picks the span from a menu, in German', (tester) async {
    await pump(tester, locale: const Locale('de'), size: const Size(380, 1400));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('chart-range')), findsNothing);
    await tester.tap(find.byKey(const Key('chart-range-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 Tage').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(cpuChart(tester).window, const Duration(days: 7));
    expect(cpuChart(tester).startLabel, 'vor 7 Tagen');
    expect(find.text('Spitze'), findsWidgets);
  });

  group('withLiveTail', () {
    const stored = StoredSeries(
      [ChartPoint(0, 10), ChartPoint(1000, 20), ChartPoint(2000, 99)],
      [ChartPoint(0, 15), ChartPoint(1000, 25), ChartPoint(2000, 99)],
    );

    test('sums up the samples after the cut, the newest span filling', () {
      final live = [
        for (final (t, v) in [
          (1500, 70.0), // Before the cut: the history has it.
          (2000, 10.0),
          (2400, 30.0),
          (3000, 50.0),
          (3300, 90.0),
          (3600, 20.0),
        ])
          ChartPoint(t, v),
      ];
      final s = withLiveTail(stored, live, cutMs: 2000, spanMs: 1000);
      String of(List<ChartPoint> l) =>
          l.map((p) => '${p.timestampMs}:${p.value}').join(' ');
      // The stored span at the cut is replaced, as it may have been read
      // while still filling.
      expect(
        of(s.average),
        '0:10.0 1000:20.0 2000:20.0 3000:'
        '${(50 + 90 + 20) / 3} 3600:20.0',
      );
      expect(of(s.peak), '0:15.0 1000:25.0 2000:30.0 3000:90.0 3600:20.0');

      // One more sample updates the filling span and the end.
      final next = withLiveTail(
        stored,
        [...live, const ChartPoint(3900, 80)],
        cutMs: 2000,
        spanMs: 1000,
      );
      expect(next.average[3].value, closeTo((50 + 90 + 20 + 80) / 4, 1e-9));
      expect(of(next.average.sublist(4)), '3900:80.0');
    });

    test('a sample at the start of a span ends the line itself', () {
      final s = withLiveTail(
        stored,
        const [ChartPoint(2000, 10), ChartPoint(3000, 50)],
        cutMs: 2000,
        spanMs: 1000,
      );
      expect(s.average.map((p) => p.timestampMs), [0, 1000, 2000, 3000]);
      expect(s.average.last.value, 50);
    });

    test('nothing newer than the cut keeps the history as it is', () {
      expect(
        withLiveTail(
          stored,
          const [ChartPoint(1500, 70)],
          cutMs: 2000,
          spanMs: 1000,
        ),
        same(stored),
      );
      expect(
        withLiveTail(stored, const [], cutMs: 2000, spanMs: 1000),
        same(stored),
      );
    });

    test('an empty history is carried by the samples alone', () {
      final s = withLiveTail(
        StoredSeries.empty,
        const [ChartPoint(5000, 40), ChartPoint(5100, 60)],
        cutMs: 2000,
        spanMs: 1000,
      );
      expect(s.average.map((p) => p.timestampMs), [5000, 5100]);
      expect(s.average.first.value, 50);
      expect(s.peak.first.value, 60);
    });
  });

  test('a stored window converts spans into chart series', () {
    final w = StoredWindow(
      fromMs: 0,
      toMs: 120000,
      points: [
        historyPoint(0, cpu: 20, cpuMax: 80, memoryUsed: 4 << 30),
        historyPoint(60000, cpu: 30, memoryUsed: 8 << 30),
      ],
    );
    expect(w.cpu.average.map((p) => p.value), [20, 30]);
    expect(w.cpu.peak.map((p) => p.value), [80, 30]);
    expect(w.memory.average.map((p) => p.value), [25, 50]);
    expect(w.gpu.isEmpty, isTrue, reason: 'no GPU values stored');
    expect(w.at(60000)?.cpuAvg, 30);
    expect(w.at(30000), isNull);
  });

  test('stored events of unknown kinds are skipped', () {
    expect(
      eventFromStored(HistoryEvent(timestampMs: 1, kind: 'fromTheFuture')),
      isNull,
    );
    final e = eventFromStored(
      HistoryEvent(
        timestampMs: 1,
        kind: 'diskBusy',
        detail: 'sda',
        percent: 99,
      ),
    )!;
    expect(e.kind, EventKind.diskBusy);
    expect(e.drive!.name, 'sda');
  });

  test('swap growth events keep their amounts when stored', () {
    const e = MonitorEvent(
      5,
      EventKind.swapGrew,
      process: 'browser',
      pid: 4,
      bytes: 3 << 30,
      processBytes: 1 << 30,
    );
    final stored = HistoryEvent(
      timestampMs: e.timestampMs,
      kind: e.kind.name,
      process: e.process,
      pid: e.pid,
      detail: storedDetail(e),
    );
    final back = eventFromStored(stored)!;
    expect(back.kind, EventKind.swapGrew);
    expect((back.bytes, back.processBytes), (3 << 30, 1 << 30));
    expect((back.process, back.pid), ('browser', 4));
    expect(back.drive, isNull);
  });

  test('file events keep their size and path when stored', () {
    for (final kind in [EventKind.bigFile, EventKind.cacheGrew]) {
      final e = MonitorEvent(
        7,
        kind,
        bytes: 5 << 30,
        path: r'C:\Users\me\My Downloads\game setup.iso',
      );
      final back = eventFromStored(
        HistoryEvent(
          timestampMs: e.timestampMs,
          kind: e.kind.name,
          detail: storedDetail(e),
        ),
      )!;
      expect(back.kind, kind);
      expect(back.bytes, 5 << 30);
      expect(back.path, r'C:\Users\me\My Downloads\game setup.iso');
    }
  });

  test('stored spans give the swap in use', () {
    final w = StoredWindow(
      fromMs: 0,
      toMs: 60000,
      points: [historyPoint(0, swapUsed: 1 << 30)],
    );
    expect(w.swap.average.single.value, 1 << 30);
  });

  testWidgets('zooming into a stored span reads it in finer detail', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('1 h'));
    await tester.pumpAndSettle();
    final chart = cpuChart(tester);
    final from = now - hour ~/ 2, to = now - hour ~/ 4;
    chart.onZoom!(from, to);
    await tester.pumpAndSettle();

    final zoomed = cpuChart(tester);
    expect(zoomed.window, const Duration(minutes: 15));
    final (qFrom, qTo) = history.queries.last;
    expect(qTo - qFrom, 15 * 60 * 1000, reason: 'only the zoomed span');
    expect((qTo - to).abs(), lessThan(5000));
    expect(find.byKey(const Key('zoom-banner')), findsOneWidget);
  });
}
