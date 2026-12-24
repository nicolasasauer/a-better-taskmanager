import 'dart:async';
import 'dart:math' as math;

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/own_process.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/core_charts.dart';
import 'package:a_better_taskmanager/src/ui/design.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:a_better_taskmanager/src/ui/process_details_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

import 'process_actions_test.dart' show FakeActions;

/// The page's vertical scroll view (the device legends scroll sideways).
final _page = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

Finder _inTile(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

/// Shows a resource's charts by tapping its tile, e.g. `stat-disk`.
Future<void> _open(WidgetTester tester, String tile) async {
  await tester.tap(find.byKey(Key(tile)));
  await tester.pumpAndSettle();
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1200, 1600);
    view.devicePixelRatio = 1;
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  Widget shell({
    Locale locale = const Locale('en'),
    ValueChanged<Duration>? onIntervalChanged,
    AppSettings? settings,
  }) => localizedApp(
    HomeShell(
      controller: controller,
      settings: settings,
      sampleInterval: const Duration(milliseconds: 100),
      onSampleIntervalChanged: onIntervalChanged ?? (_) {},
      processActions: FakeActions(),
    ),
    locale: locale,
  );

  testWidgets('shows a spinner until the first sample arrives', (tester) async {
    await tester.pumpWidget(shell());
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });

  testWidgets('every chart offers to export the span in view', (tester) async {
    await tester.pumpWidget(shell());
    stream
      ..add(sample(t: 1000, cpu: 10))
      ..add(sample(t: 1100, cpu: 42));
    await tester.pumpAndSettle();
    final cpuChart = find.byKey(const Key('chart-cpu'));
    final button = find.descendant(
      of: cpuChart,
      matching: find.byKey(const Key('chart-export')),
    );
    expect(button, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('chart-memory')),
        matching: find.byKey(const Key('chart-export')),
      ),
      findsOneWidget,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Export: CPU usage'), findsOneWidget);
    expect(find.textContaining('every line and app'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Export: CPU usage'), findsNothing);
  });

  testWidgets('renders the latest sample in English', (tester) async {
    final settings = AppSettings.inMemory();
    await tester.pumpWidget(shell(settings: settings));
    stream
      ..add(sample(t: 1000, cpu: 10))
      ..add(sample(t: 1100, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU usage'), findsOneWidget);
    expect(_inTile('stat-cpu', '42%'), findsOneWidget);
    expect(_inTile('stat-memory', '25%'), findsOneWidget);
    expect(find.text('4.0 GB of 16.0 GB'), findsOneWidget);
    expect(_inTile('stat-processes', '123'), findsOneWidget);
    expect(_inTile('stat-cpu', '2 logical cores'), findsOneWidget);
    // The CPU chart switches to one chart per core, and stays so.
    expect(find.byKey(const Key('core-charts')), findsNothing);
    await tester.tap(find.text('Per core'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('core-charts')), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#0'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('core-value-1'))).data,
      '90%',
    );
    expect(settings.cpuPerCore, isTrue);
    // Both choices stay where they are, so switching back needs no move.
    final total = tester.getRect(find.text('Total'));
    await tester.tap(find.text('Total'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('core-charts')), findsNothing);
    expect(tester.getRect(find.text('Total')), total);
  });

  testWidgets('renders in German', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('de')));
    stream.add(sample(t: 1000, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU-Auslastung'), findsOneWidget);
    await tester.tap(find.text('Pro Kern'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('core-charts')), findsOneWidget);
    expect(find.text('Gesamt'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('stat-cpu')),
      -300,
      scrollable: _page,
    );
    expect(_inTile('stat-cpu', '42\u00a0%'), findsOneWidget);
    expect(find.text('4,0 GB von 16,0 GB'), findsOneWidget);
  });

  testWidgets('shows an error when the stream fails', (tester) async {
    await tester.pumpWidget(shell());
    stream.addError('boom');
    await tester.pump();
    expect(find.text('Could not read system data.'), findsOneWidget);
  });

  testWidgets('lets the user pick a sampling interval', (tester) async {
    Duration? picked;
    await tester.pumpWidget(shell(onIntervalChanged: (d) => picked = d));
    stream.add(sample(t: 1000));
    await tester.pumpAndSettle();

    expect(find.text('100 ms'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sample-interval-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Every 100 ms (recommended)'), findsOneWidget);
    expect(
      find.text('Windows Task Manager: 1000 ms by default, 500 ms at most'),
      findsOneWidget,
    );
    await tester.tap(find.text('Every 500 ms'));
    await tester.pumpAndSettle();
    expect(picked, const Duration(milliseconds: 500));
  });

  testWidgets('navigates to the process list', (tester) async {
    await tester.pumpWidget(shell());
    stream.add(sample(t: 1000, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.list_alt_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('process-list')), findsOneWidget);
    expect(find.text('init'), findsOneWidget);
  });

  testWidgets('pauses, scrolls back and shows the busiest processes', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    bool spike(int t) => t >= 25000 && t <= 35000;
    // Two minutes of history, one process list per second.
    for (var t = 0; t <= 120000; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: spike(t) ? 95 : 10,
          processes: [
            process(1, 'idle', cpu: 1, memory: 1 << 20),
            if (spike(t)) process(2, 'spike', cpu: 90, memory: 2 << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('CPU usage'), findsOneWidget);

    await tester.tap(find.text('5 min'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);

    // Click the CPU chart at the spike: x maps time linearly over 5 minutes
    // ending at 120 s, so 30 s is 30 % into the plot.
    final chart = tester.getRect(find.byType(LiveAreaChart).first);
    const left = 72.0, right = 8.0; // chart insets
    final plotWidth = chart.width - left - right;
    final x =
        chart.left + left + plotWidth * (30000 - (120000 - 300000)) / 300000;
    // What lies below the charts, to see that nothing moves.
    final events = find.byKey(const Key('events'), skipOffstage: false);
    final below = tester.getRect(events);
    final memory = tester.getRect(find.byType(LiveAreaChart).at(1));
    await tester.tapAt(Offset(x, chart.center.dy));
    await tester.pumpAndSettle();
    final top = find.byKey(const Key('top-processes'));
    expect(top, findsOneWidget);
    // The details float in a popover beside the click, on screen; nothing
    // on the page moves.
    expect(find.byKey(const Key('moment-popover')), findsOneWidget);
    expect(tester.getRect(find.byType(LiveAreaChart).first), chart);
    expect(tester.getRect(find.byType(LiveAreaChart).at(1)), memory);
    expect(tester.getRect(events), below);
    final popover = tester.getRect(find.byKey(const Key('moment-popover')));
    expect(popover.left, closeTo(x + 12, 1));
    expect(popover.top, closeTo(chart.center.dy + 12, 1));
    expect(popover.bottom, lessThanOrEqualTo(1600));
    expect(
      find.descendant(of: top, matching: find.text('spike')),
      findsWidgets,
    );
    // The spike has ended since: marked, not a way into its details.
    expect(
      find.descendant(of: top, matching: find.text('ended')),
      findsWidgets,
    );
    expect(find.byKey(const Key('top-process-2')), findsNothing);
    // A process still running opens its details.
    await tester.tap(find.byKey(const Key('top-process-1')).first);
    await tester.pumpAndSettle();
    final sheet = find.byType(ProcessDetailsSheet);
    expect(sheet, findsOneWidget);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('close-top-processes')));
    await tester.pumpAndSettle();
    expect(top, findsNothing);

    // Escape and a click beside it close it too.
    await tester.tapAt(Offset(x, chart.center.dy));
    await tester.pumpAndSettle();
    expect(top, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(top, findsNothing);
    await tester.tapAt(Offset(x, chart.center.dy));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(600, 5));
    await tester.pumpAndSettle();
    expect(top, findsNothing);

    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('the disk flow follows the moment pointed at in a disk chart', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(
          t: t,
          drives: [drive('0 C:', active: 50, read: (t ~/ 1000 + 1) << 20)],
          processes: [process(1, 'copy', read: (t ~/ 1000 + 1) << 20)],
        ),
      );
    }
    await tester.pumpAndSettle();
    await _open(tester, 'stat-disk');
    final title = find.byKey(const Key('disk-flow-title'));
    await tester.scrollUntilVisible(title, 300, scrollable: _page);
    String shown() => tester.widget<Text>(title).data!;
    expect(shown(), 'Disk flow now');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final chart = find.byKey(const Key('chart-diskActive'));
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    final paint = tester.getRect(
      find.descendant(of: chart, matching: find.byType(LiveAreaChart)),
    );
    // The samples fill the newer half of the minute shown.
    await mouse.moveTo(paint.centerLeft + Offset(paint.width * 0.95, 0));
    await tester.pumpAndSettle();
    expect(shown(), startsWith('Disk flow at '));
    final first = shown();
    // Another moment, another flow.
    await mouse.moveTo(paint.centerLeft + Offset(paint.width * 0.75, 0));
    await tester.pumpAndSettle();
    expect(shown(), startsWith('Disk flow at '));
    expect(shown(), isNot(first));

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(shown(), 'Disk flow now');

    // On the flow itself, it holds still: new samples don't change it.
    final card = find.byKey(const Key('disk-flow'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    expect(shown(), startsWith('Disk flow at '));
    final held = shown();
    // The charts stand still with it, say why, and mark its moment.
    expect(find.byKey(const Key('held-banner')), findsOneWidget);
    expect(find.textContaining('on the disk flow'), findsOneWidget);
    int? pointed(Finder chart) {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: chart,
          matching: find.byKey(const Key('chart-pointed')),
        ),
      );
      final chartWidget = tester.widget<LiveAreaChart>(
        find.descendant(of: chart, matching: find.byType(LiveAreaChart)),
      );
      expect(paint.painter, isNotNull);
      return chartWidget.pointedMs?.value;
    }

    expect(pointed(chart), 30000);
    final rate = find.descendant(
      of: card,
      matching: find.textContaining('31.0 MB/s'),
    );
    expect(rate, findsWidgets);
    for (var t = 31000; t <= 33000; t += 1000) {
      stream.add(
        sample(
          t: t,
          drives: [drive('0 C:', active: 50, read: 90 << 20)],
          processes: [process(1, 'copy', read: 90 << 20)],
        ),
      );
    }
    await tester.pumpAndSettle();
    expect(shown(), held);
    expect(rate, findsWidgets);
    expect(
      tester
          .widget<LiveAreaChart>(
            find.descendant(of: chart, matching: find.byType(LiveAreaChart)),
          )
          .endMs,
      30000,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(shown(), 'Disk flow now');
    expect(find.byKey(const Key('held-banner')), findsNothing);
    expect(pointed(chart), isNull);
  });

  testWidgets('pointing at one chart marks the same moment in the others', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(sample(t: t, cpu: 10));
    }
    await tester.pumpAndSettle();
    final cpu = find.byType(LiveAreaChart).first;
    final memory = find.byType(LiveAreaChart).at(1);
    final line = find.descendant(
      of: memory,
      matching: find.byKey(const Key('chart-pointed')),
    );
    expect(tester.widget<LiveAreaChart>(memory).pointedMs?.value, isNull);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(cpu);
    // In the newer half, where the samples are.
    await mouse.moveTo(rect.centerLeft + Offset(rect.width * 0.85, 0));
    await tester.pumpAndSettle();
    expect(line, findsOneWidget);
    final ms = tester.widget<LiveAreaChart>(memory).pointedMs?.value;
    expect(ms, isNotNull);
    expect(ms, greaterThan(0));
    // The chart under the mouse has its own crosshair instead.
    expect(
      find.descendant(
        of: cpu,
        matching: find.byKey(const Key('chart-pointed')),
      ),
      findsNothing,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.widget<LiveAreaChart>(memory).pointedMs?.value, isNull);
  });

  testWidgets('the tiles show the moment the mouse points at', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 60000; t += 1000) {
      stream.add(sample(t: t, cpu: t < 30000 ? 10 : 80));
    }
    await tester.pumpAndSettle();
    Finder inCpuTile(String text) => find.descendant(
      of: find.byKey(const Key('stat-cpu')),
      matching: find.text(text),
    );
    expect(inCpuTile('80%'), findsOneWidget);
    expect(find.byKey(const Key('tile-at')), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    // Early in the CPU chart, where the load was low.
    final chart = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(chart.centerLeft + Offset(chart.width * 0.25, 0));
    await tester.pumpAndSettle();
    expect(inCpuTile('10%'), findsOneWidget);
    // Marked with the time it is from, in every tile.
    expect(find.byKey(const Key('tile-at')), findsWidgets);

    // Back to now when the mouse leaves.
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(inCpuTile('80%'), findsOneWidget);
    expect(find.byKey(const Key('tile-at')), findsNothing);
  });

  testWidgets('a click turns the tooltip into the details, where it was', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: 40,
          processes: [process(1, 'busy', cpu: 40, memory: 1 << 30)],
        ),
      );
    }
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    // The memory chart, right of the CPU chart: room on the left.
    final chart = tester.getRect(find.byType(LiveAreaChart).at(1));
    final at = chart.centerLeft + Offset(chart.width * 0.9, 0);
    await mouse.moveTo(at);
    await tester.pumpAndSettle();
    final tooltip = tester.getRect(find.byKey(const Key('chart-tooltip')));
    // Left of the moment pointed at.
    expect(tooltip.right, lessThan(at.dx));
    Finder busyIn(Key key) =>
        find.descendant(of: find.byKey(key), matching: find.text('busy'));
    final busy = tester.getRect(busyIn(const Key('chart-tooltip')));

    await mouse.down(at);
    await mouse.up();
    // Seamless: in the very next frame the tooltip is pinned in place, not
    // gone for a frame.
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const Key('pinned-tooltip'))).topLeft,
      offsetMoreOrLessEquals(tooltip.topLeft),
    );
    await tester.pumpAndSettle();
    final popover = tester.getRect(find.byKey(const Key('moment-popover')));
    // It opens from the tooltip's corner on the same side.
    expect(popover.right, closeTo(tooltip.right, 1));
    expect(popover.top, closeTo(tooltip.top, 1));
    // The tooltip stays exactly where it was, with what it listed at the
    // same place: one cell of the grid, at its corner.
    final pinned = tester.getRect(find.byKey(const Key('pinned-tooltip')));
    expect(pinned.topLeft, offsetMoreOrLessEquals(tooltip.topLeft));
    expect(pinned.width, tooltip.width);
    expect(
      find.descendant(
        of: find.byKey(const Key('pinned-tooltip')),
        matching: find.text('Click a process for its details'),
      ),
      findsOneWidget,
    );
    expect(
      tester.getRect(busyIn(const Key('pinned-tooltip'))).topLeft,
      offsetMoreOrLessEquals(busy.topLeft),
    );
    // Memory, the clicked resource, is the tooltip's cell: top right, in
    // its own place. CPU stays beside it, disk beneath CPU.
    expect(find.byKey(const Key('pinned-section-memory')), findsNothing);
    final cpu = tester.getRect(find.byKey(const Key('pinned-section-cpu')));
    final disk = tester.getRect(find.byKey(const Key('pinned-section-disk')));
    expect(cpu.right, lessThanOrEqualTo(pinned.left + 1));
    expect(cpu.top, closeTo(pinned.top, 1));
    expect(disk.left, closeTo(cpu.left, 1));
    expect(disk.top, greaterThanOrEqualTo(cpu.bottom - 1));
    expect(disk.top, greaterThanOrEqualTo(pinned.bottom - 1));

    // Pointing at a row offers to highlight it; a click opens its details.
    await mouse.moveTo(tester.getCenter(busyIn(const Key('pinned-tooltip'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pinned-focus-busy')), findsWidgets);
    // ... and highlights its area in the charts.
    expect(controller.hoveredApp.value, 'busy');
    expect(tester.takeException(), isNull);
    // Its button's tooltip opens inside the floating card without
    // failing the card's layout.
    await mouse.moveTo(
      tester.getCenter(find.byKey(const Key('pinned-focus-busy')).first),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Highlight in all charts'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Future<void> click(Finder finder) async {
      final at = tester.getCenter(finder);
      await mouse.moveTo(at);
      await mouse.down(at);
      await mouse.up();
      await tester.pumpAndSettle();
    }

    await click(find.byKey(const Key('pinned-focus-busy')).first);
    expect(controller.focusedApp.value, 'busy');
    await click(busyIn(const Key('pinned-tooltip')));
    final sheet = find.byType(ProcessDetailsSheet);
    expect(sheet, findsOneWidget);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    await click(find.byKey(const Key('close-top-processes')));
    expect(find.byKey(const Key('top-processes')), findsNothing);
    await mouse.moveTo(at);
    await tester.pumpAndSettle();
    await mouse.down(at);
    await mouse.up();
    await tester.pumpAndSettle();
    // The tooltip doesn't run on beneath it.
    await mouse.moveTo(at + const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-tooltip')), findsNothing);
  });

  testWidgets('the per-core charts hold still like the others', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(sample(t: t, cpu: 10));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Per core'));
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('core-chart-0'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('held-banner')), findsOneWidget);
    // Into the next chart: still held.
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('core-chart-1'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('held-banner')), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('held-banner')), findsNothing);
  });

  testWidgets('narrow windows open the moment below its chart, in view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 900);
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 60000; t += 1000) {
      stream.add(
        sample(t: t, cpu: 40, processes: [process(1, 'busy', cpu: 40)]),
      );
    }
    await tester.pumpAndSettle();
    final chart = find.byType(LiveAreaChart).first;
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    final rect = tester.getRect(chart);
    await tester.tapAt(Offset(rect.right - 30, rect.center.dy));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moment-popover')), findsNothing);
    final top = tester.getRect(find.byKey(const Key('top-processes')));
    expect(top.top, greaterThan(tester.getRect(chart).bottom));
    // Scrolled so all of it shows, without having to look for it.
    expect(top.bottom, lessThanOrEqualTo(900));
  });

  testWidgets('holds the charts still while the mouse is on one', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(sample(t: t, cpu: 10));
    }
    await tester.pumpAndSettle();
    LiveAreaChart cpuChart() =>
        tester.widget<LiveAreaChart>(find.byType(LiveAreaChart).first);
    expect(cpuChart().endLabel, 'now');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(rect.center);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('held-banner')), findsOneWidget);

    // New samples keep coming, but the view stays where it was.
    for (var t = 31000; t <= 35000; t += 1000) {
      stream.add(sample(t: t, cpu: 10));
    }
    await tester.pumpAndSettle();
    expect(cpuChart().endMs, 30000);
    expect(cpuChart().endLabel, isNot('now'));

    // Leaving goes back to live.
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('held-banner')), findsNothing);
    expect(cpuChart().endMs, 35000);
    expect(cpuChart().endLabel, 'now');

    // A click while holding keeps the view after the mouse leaves.
    await mouse.moveTo(rect.center);
    await tester.pumpAndSettle();
    stream.add(sample(t: 36000, cpu: 10));
    await tester.pumpAndSettle();
    await mouse.down(rect.center);
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);
    expect(cpuChart().endMs, 35000);
  });

  testWidgets('closing a moment picked while live goes back to live; '
      'one picked while paused stays paused', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(t: t, cpu: 10, processes: [process(1, 'idle', cpu: 5)]),
      );
    }
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    final top = find.byKey(const Key('top-processes'));
    final paused = find.byKey(const Key('paused-banner'));
    final reminder = find.byKey(const Key('pause-reminder'));

    // A click on a chart pauses it and opens the moment; the live button
    // reminds of the pause.
    await mouse.moveTo(rect.center);
    await tester.pumpAndSettle();
    await mouse.down(rect.center);
    await mouse.up();
    await tester.pump();
    expect(reminder, findsOneWidget);
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(top, findsOneWidget);
    expect(paused, findsOneWidget);
    // The details of a process open and close above it: still paused.
    await tester.tap(find.byKey(const Key('top-process-1')).first);
    await tester.pumpAndSettle();
    final sheet = find.byType(ProcessDetailsSheet);
    expect(sheet, findsOneWidget);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    expect(paused, findsOneWidget);
    // Closing the moment: nothing is looked at any more, back to live.
    await tester.tap(find.byKey(const Key('close-top-processes')));
    await tester.pumpAndSettle();
    expect(top, findsNothing);
    expect(paused, findsNothing);
    expect(reminder, findsNothing);
    expect(find.byIcon(Icons.pause), findsOneWidget);

    // Escape does the same.
    await mouse.moveTo(rect.center);
    await tester.pumpAndSettle();
    await mouse.down(rect.center);
    await mouse.up();
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(paused, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(paused, findsNothing);

    // Paused with the button first: closing the moment keeps the pause.
    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    expect(top, findsOneWidget);
    await tester.tap(find.byKey(const Key('close-top-processes')));
    await tester.pumpAndSettle();
    expect(top, findsNothing);
    expect(paused, findsOneWidget);
    expect(reminder, findsOneWidget);
    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(paused, findsNothing);
  });

  testWidgets('the moment popover can be dragged aside, within the window', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(t: t, cpu: 10, processes: [process(1, 'idle', cpu: 5)]),
      );
    }
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    final click = rect.center - const Offset(100, 0);
    await tester.tapAt(click);
    await tester.pumpAndSettle();
    final popover = find.byKey(const Key('moment-popover'));
    final opened = tester.getRect(popover);

    // By its handle, with the mouse.
    await tester.drag(
      find.byKey(const Key('popover-drag-handle')),
      const Offset(-150, 200),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final moved = tester.getRect(popover);
    expect(moved.left, closeTo(opened.left - 150, 1));
    expect(moved.top, closeTo(opened.top + 200, 1));
    expect(find.byKey(const Key('top-processes')), findsOneWidget);

    // Never out of the window.
    await tester.drag(
      find.byKey(const Key('popover-drag-handle')),
      const Offset(-5000, -5000),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(popover).topLeft, const Offset(8, 8));

    // Closed and opened again: at its click.
    await tester.tap(find.byKey(const Key('close-top-processes')));
    await tester.pumpAndSettle();
    await tester.tapAt(click);
    await tester.pumpAndSettle();
    expect(tester.getRect(popover), opened);
  });

  testWidgets('the live button pulses a few times when paused, then rests', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 5000; t += 1000) {
      stream.add(sample(t: t, cpu: 10));
    }
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('pause-toggle'));
    final before = tester.getRect(button);
    await tester.tap(button);
    await tester.pump();
    // Pulsing: frames keep coming for a few seconds, then stop.
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    // A ring stays while paused; the button doesn't move or change size.
    expect(find.byKey(const Key('pause-reminder')), findsOneWidget);
    expect(tester.getRect(button), before);
    expect(find.byType(FilledButton), findsWidgets);
  });

  testWidgets(
    'an app highlighted from the process menu stands out everywhere',
    (tester) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 30000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: 50,
            processes: [
              process(1, 'idle', cpu: 1, memory: 1 << 20),
              process(2, 'compiler', cpu: 30, memory: 2 << 20),
              process(3, 'compiler', cpu: 10, memory: 2 << 20),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      LiveAreaChart cpuChart() =>
          tester.widget<LiveAreaChart>(find.byType(LiveAreaChart).first);
      expect(cpuChart().focus, isNull);
      expect(find.byKey(const Key('focus-chip')), findsNothing);

      await tester.tap(find.byTooltip('Processes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('row-menu-a:compiler')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Highlight in all charts'));
      await tester.pumpAndSettle();
      expect(controller.focusedApp.value, 'compiler');

      await tester.tap(find.byTooltip('Overview'));
      await tester.pumpAndSettle();
      // Both compiler processes add up to the line in the CPU chart.
      final focus = cpuChart().focus!;
      expect(focus.points.last.value, 40);
      expect(find.text('Highlighted: compiler'), findsOneWidget);

      // The chip ends the highlight.
      await tester.tap(find.byKey(const Key('focus-chip')));
      await tester.pumpAndSettle();
      expect(controller.focusedApp.value, isNull);
      expect(cpuChart().focus, isNull);
      expect(find.byKey(const Key('focus-chip')), findsNothing);
    },
  );

  testWidgets('hovering a chart lists the apps stacked at that moment', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: 50,
          processes: [
            process(1, 'idle', cpu: 1, memory: 1 << 20),
            process(2, 'compiler', cpu: 45, memory: 2 << 20),
            process(3, 'compiler', cpu: 4, memory: 2 << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(Offset(rect.right - 20, rect.center.dy));
    await tester.pumpAndSettle();
    final popup = find.byKey(const Key('chart-tooltip-stack'));
    expect(popup, findsOneWidget);
    expect(
      find.descendant(of: popup, matching: find.text('By app')),
      findsOneWidget,
    );
    final names = tester
        .widgetList<Text>(
          find.descendant(of: popup, matching: find.byType(Text)),
        )
        .map((t) => t.data)
        .toList();
    // The apps busiest first at that moment, then "Other" (left out at
    // 0 %, like every row that shows as zero); processes of one name added
    // up, with the value beside each name.
    expect(names.indexOf('compiler'), lessThan(names.indexOf('idle')));
    if (names.contains('Other')) {
      expect(names.indexOf('idle'), lessThan(names.indexOf('Other')));
    }
    expect(names.where((n) => n == '0 %' || n == '0%'), isEmpty);
    expect(names.any((n) => n != null && n.startsWith('49')), isTrue);

    // The popup follows the mouse and stays inside the chart.
    final first = tester.getRect(find.byKey(const Key('chart-tooltip')));
    await mouse.moveTo(Offset(rect.center.dx, rect.center.dy));
    await tester.pumpAndSettle();
    final second = tester.getRect(find.byKey(const Key('chart-tooltip')));
    expect(second.left, isNot(first.left));
    expect(second.left, greaterThanOrEqualTo(rect.left));
    expect(second.right, lessThanOrEqualTo(rect.right));

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
  });

  testWidgets('CPU and memory stack the busiest apps; pointing at one '
      'highlights it in all charts', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: 60,
          processes: [
            process(1, 'compiler', cpu: 40, memory: 4 << 30),
            process(2, 'compiler', cpu: 5, memory: 1 << 30),
            for (var i = 0; i < 6; i++)
              process(10 + i, 'tool$i', cpu: 1.0 + i, memory: (i + 1) << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    LiveAreaChart chartOf(String key) => tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(Key(key)),
        matching: find.byType(LiveAreaChart),
      ),
    );
    final cpu = chartOf('chart-cpu').stack!;
    // The five busiest at their own, the busiest at the bottom, the rest as
    // "Other" on top, and above it what no process accounts for.
    expect(cpu.apps, [
      'compiler',
      'tool5',
      'tool4',
      'tool3',
      'tool2',
      null,
      null,
    ]);
    expect(cpu.hasUnattributed, isTrue);
    // Scaled to the total line (60 %), each app keeping its share of the
    // processes (66 % in all, read a moment apart).
    expect(cpu.tops.last.last, closeTo(60, 1e-9));
    expect(cpu.tops.first.last, closeTo(45 / 66 * 60, 1e-9));
    // Memory in percent of the RAM: 5 of 16 GiB.
    final memory = chartOf('chart-memory').stack!;
    expect(memory.apps.first, 'compiler');
    expect(memory.tops.first.last, closeTo(5 / 16 * 100, 1e-9));

    // Each chart names its apps next to their colours.
    final legend = find.descendant(
      of: find.byKey(const Key('chart-cpu')),
      matching: find.byKey(const Key('app-legend')),
    );
    expect(
      find.descendant(of: legend, matching: find.text('compiler')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: legend, matching: find.text('Other')),
      findsOneWidget,
    );

    // Pointing at the compiler's area (the bottom of the CPU chart)
    // highlights it in the memory chart too, and the tooltip marks it.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final rect = tester.getRect(find.byType(LiveAreaChart).first);
    await mouse.moveTo(Offset(rect.right - 30, rect.bottom - 30));
    await tester.pumpAndSettle();
    expect(controller.hoveredApp.value, 'compiler');
    expect(controller.focusedApp.value, isNull, reason: 'not chosen');
    expect(chartOf('chart-memory').stack!.highlightedLayer, 0);
    final tooltip = find.byKey(const Key('chart-tooltip-stack'));
    final name = tester.widget<Text>(
      find.descendant(of: tooltip, matching: find.text('compiler')),
    );
    expect(name.style?.fontWeight, FontWeight.w700);

    // Up in "Other", or away: no app is highlighted.
    await mouse.moveTo(Offset(rect.right - 30, rect.top + 12));
    await tester.pumpAndSettle();
    expect(controller.hoveredApp.value, isNull);
    await mouse.moveTo(Offset(rect.right - 30, rect.bottom - 30));
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(controller.hoveredApp.value, isNull);
    expect(chartOf('chart-memory').stack!.highlightedLayer, isNull);

    // Pointing at an app in the legend does the same.
    await mouse.moveTo(
      tester.getCenter(
        find.descendant(of: legend, matching: find.text('tool3')),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.hoveredApp.value, 'tool3');
    expect(chartOf('chart-cpu').stack!.highlightedLayer, 3);

    // A click keeps it marked, in every chart, after the mouse left;
    // several can be marked, "Other" too; a second click lets go.
    Future<void> clickLegend(String key) async {
      final entry = find.descendant(
        of: find.byKey(const Key('chart-cpu')),
        matching: find.byKey(Key('legend-entry-$key')),
      );
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      final at = tester.getCenter(entry);
      await mouse.moveTo(at);
      await mouse.down(at);
      await mouse.up();
      await tester.pumpAndSettle();
    }

    await clickLegend('tool3');
    await clickLegend('compiler');
    await clickLegend(otherAppsKey);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(controller.hoveredApp.value, isNull);
    expect(controller.markedApps.value, ['tool3', 'compiler', otherAppsKey]);
    final cpuStack = chartOf('chart-cpu').stack!;
    expect(cpuStack.highlightedLayers, {0, 3, cpuStack.otherLayer});
    expect(chartOf('chart-memory').stack!.highlightedLayers, contains(0));
    await clickLegend('tool3');
    expect(controller.markedApps.value, ['compiler', otherAppsKey]);
  });

  testWidgets('by app, the CPU line runs at the pace of the process lists '
      'and the apps add up to it; off, it is the total of every tick', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    // The total ten times a second, jumping between 20 and 80 %; the
    // processes once a second.
    for (var t = 0; t <= 20000; t += 100) {
      final list = t % 1000 == 0;
      stream.add(
        sample(
          t: t,
          cpu: (t ~/ 100).isEven ? 20 : 80,
          processes: list
              ? [process(1, 'compiler', cpu: 30), process(2, 'editor', cpu: 10)]
              : null,
        ),
      );
    }
    await tester.pumpAndSettle();
    LiveAreaChart cpu() => tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(const Key('chart-cpu')),
        matching: find.byType(LiveAreaChart),
      ),
    );
    final chart = cpu();
    // One point per list, each the average of the readings since the list
    // before (half at 20, half at 80).
    expect(chart.points.length, lessThanOrEqualTo(21));
    for (final p in chart.points.skip(1)) {
      expect(p.timestampMs % 1000, 0);
      expect(p.value, closeTo(50, 1e-9));
    }
    // The top of the stack is the line at every moment: nothing jitters
    // or reaches past it.
    final stack = chart.stack!;
    for (var i = 1; i < stack.timestampsMs.length; i++) {
      expect(stack.tops.last[i], closeTo(50, 1e-9));
    }
    // The compiler as listed; what no process explains fills up to it.
    expect(stack.tops.first.last, closeTo(30, 1e-9));

    // With the apps put away, the line is the total as read.
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('chart-cpu')),
        matching: find.text('By app'),
      ),
    );
    await tester.pumpAndSettle();
    expect(cpu().stack, isNull);
    expect(cpu().points.length, greaterThan(100));
  });

  testWidgets('a stacked chart keeps its apps in place as time goes on', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    final random = math.Random(3);
    List<String?> apps() => tester
        .widget<LiveAreaChart>(find.byType(LiveAreaChart).first)
        .stack!
        .apps;
    final seen = <String>{};
    for (var t = 0; t <= 90000; t += 1000) {
      stream.add(
        sample(
          t: t,
          processes: [
            // Seven programs of nearly the same load, varying each second.
            for (var i = 0; i < 7; i++)
              process(i, 'app$i', cpu: 5 + random.nextDouble()),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      if (t >= 5000) seen.add(apps().join(','));
    }
    expect(seen, hasLength(1));
  });

  testWidgets('disk traffic no process accounts for is named, and so is '
      'this app', (tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(shell());
    const mb = 1 << 20;
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(
        sample(
          t: t,
          // An AI model being loaded through memory mapping: the drive is
          // busy, but no process is charged for the reads.
          drives: [drive('0 C:', active: 100, read: 500 * mb)],
          processes: [
            process(1, 'llama-server', cpu: 20),
            process(2, ownProgramName, cpu: 1, write: 2 * mb),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    // The chart shows what the drives moved, not only what processes did.
    expect(controller.disk.last.value, 500 * mb);
    expect(controller.unattributedDiskAt(30000), 498 * mb);

    await _open(tester, 'stat-disk');
    final chart = find.byKey(const Key('chart-disk'));
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    final rect = tester.getRect(chart);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(rect.right - 40, rect.center.dy));
    await tester.pumpAndSettle();
    final popup = find.byKey(const Key('chart-tooltip-stack'));
    expect(
      find.descendant(
        of: popup,
        matching: find.byKey(const Key('chart-tooltip-unattributed')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: popup,
        matching: find.text('$ownProgramName (this app)'),
      ),
      findsOneWidget,
    );
    // Last, set apart: it is no process, however much of the traffic it
    // is.
    final rows = tester.getTopLeft(
      find.byKey(const Key('chart-tooltip-unattributed')),
    );
    final own = tester.getTopLeft(
      find.descendant(
        of: popup,
        matching: find.text('$ownProgramName (this app)'),
      ),
    );
    expect(rows.dy, greaterThan(own.dy));

    // The details of that moment list it too, with an explanation.
    await mouse.down(Offset(rect.right - 40, rect.center.dy));
    await mouse.up();
    await tester.pumpAndSettle();
    // The tooltip keeps its list, with that row.
    expect(
      find.descendant(
        of: find.byKey(const Key('pinned-tooltip')),
        matching: find.byKey(const Key('chart-tooltip-unattributed')),
      ),
      findsOneWidget,
    );
    // The CPU at 42 % is only half explained by the processes (21 %).
    expect(
      find.descendant(
        of: find.byKey(const Key('pinned-section-cpu')),
        matching: find.byKey(const Key('chart-tooltip-unattributed')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('lists events and jumps to one', (tester) async {
    await tester.pumpWidget(shell());
    bool spike(int t) => t >= 25000 && t <= 35000;
    for (var t = 0; t <= 60000; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: spike(t) ? 95 : 10,
          processes: [
            process(1, 'idle', cpu: 1, memory: 1 << 20),
            if (spike(t)) process(2, 'compiler', cpu: 90, memory: 2 << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    final events = find.byKey(const Key('events'));
    await tester.scrollUntilVisible(events, 300, scrollable: _page);
    await tester.pumpAndSettle();
    Finder inEvents(String text) =>
        find.descendant(of: events, matching: find.text(text));
    expect(inEvents('3 events'), findsOneWidget);
    expect(inEvents('compiler ended'), findsOneWidget);
    expect(inEvents('CPU at 95% – mostly compiler'), findsOneWidget);
    expect(inEvents('compiler started'), findsOneWidget);
    // Newest first.
    expect(
      tester.getTopLeft(inEvents('compiler ended')).dy,
      lessThan(tester.getTopLeft(inEvents('compiler started')).dy),
    );
    // The spike is marked in the charts; the compiler starting and ending
    // has its own row in the event track, with one run.
    expect(
      tester
          .widget<LiveAreaChart>(
            find.byType(LiveAreaChart, skipOffstage: false).first,
          )
          .markers,
      hasLength(1),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('event-row-p:compiler')),
        matching: find.text('×1'),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(inEvents('CPU at 95% – mostly compiler'));
    await tester.pumpAndSettle();
    await tester.tap(inEvents('CPU at 95% – mostly compiler'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('paused-banner'), skipOffstage: false),
      findsOneWidget,
    );
    // The CPU chart in view, with the busiest processes floating over it.
    final cpu = tester.getRect(find.byType(LiveAreaChart).first);
    expect(cpu.top, greaterThanOrEqualTo(0));
    expect(cpu.bottom, lessThanOrEqualTo(1600));
    final top = find.byKey(const Key('top-processes'));
    expect(top, findsOneWidget);
    final popover = tester.getRect(find.byKey(const Key('moment-popover')));
    expect(popover.top, inInclusiveRange(cpu.top - 100, cpu.bottom));
    expect(
      find.descendant(of: top, matching: find.text('compiler')),
      findsWidgets,
    );
  });

  testWidgets('a swap growth leads to the swap chart and whose memory it is', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    const gb = 1 << 30;
    for (var t = 0; t <= 30000; t += 1000) {
      final grown = t >= 5000;
      stream.add(
        sample(
          t: t,
          swapUsed: grown ? 3 * gb : gb,
          swapTotal: 8 * gb,
          processes: [
            process(1, 'idle', memory: 1 << 20, swap: 0),
            process(2, 'browser', memory: 2 << 20, swap: grown ? 2 * gb : 0),
            process(3, 'editor', swap: 100 << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    // The summary shows CPU and memory only; the event leads further.
    final swapChart = find.byKey(const Key('chart-swap'), skipOffstage: false);
    expect(swapChart, findsNothing);

    const text = 'Swap grew by 2.0 GB – most from browser (+2.0 GB)';
    final event = find.descendant(
      of: find.byKey(const Key('events'), skipOffstage: false),
      matching: find.text(text, skipOffstage: false),
    );
    await tester.ensureVisible(event);
    await tester.pumpAndSettle();
    await tester.tap(event);
    await tester.pumpAndSettle();
    // The memory charts, with the swap chart in view and the processes
    // of that moment.
    expect(find.text('Swap in use'), findsOneWidget);
    expect(find.byKey(const Key('overview-back')), findsOneWidget);
    final rect = tester.getRect(swapChart);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(1600));
    final top = find.byKey(const Key('top-processes'));
    expect(
      find.descendant(of: top, matching: find.text('Swap')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: top, matching: find.text('editor')),
      findsOneWidget,
      reason: 'listed by swap only',
    );
  });

  testWidgets('events card keeps its height; German', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('de')));
    stream.add(sample(t: 0, processes: [process(1, 'idle')]));
    await tester.pumpAndSettle();
    final events = find.byKey(const Key('events'));
    await tester.scrollUntilVisible(events, 300, scrollable: _page);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: events,
        matching: find.text('Nichts Auffälliges in diesem Zeitraum'),
      ),
      findsOneWidget,
    );
    final empty = tester.getSize(events);
    stream.add(
      sample(
        t: 1000,
        processes: [
          process(1, 'idle'),
          process(3, 'MsMpEng.exe', cpu: 40),
          process(4, 'WerFault.exe'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Virenscan (MsMpEng.exe)'), findsOneWidget);
    expect(
      find.text('Ein Programm ist abgestürzt – Fehlerbericht von WerFault.exe'),
      findsOneWidget,
    );
    expect(tester.getSize(events), empty, reason: 'nothing below moves');
  });

  testWidgets('keeps the layout in place when pausing', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 30000; t += 1000) {
      stream.add(sample(t: t));
    }
    await tester.pumpAndSettle();
    // Not enough history to scroll yet: the slider is shown but disabled.
    final slider = find.byKey(const Key('timeline-slider'));
    expect(tester.widget<Slider>(slider).onChanged, isNull);
    final charts = find.byType(LiveAreaChart);
    final before = [for (var i = 0; i < 2; i++) tester.getRect(charts.at(i))];

    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);
    expect([for (var i = 0; i < 2; i++) tester.getRect(charts.at(i))], before);
  });

  testWidgets('dragging the slider pauses and scrolls back', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 180000; t += 1000) {
      stream.add(sample(t: t));
    }
    await tester.pumpAndSettle();
    final slider = find.byKey(const Key('timeline-slider'));
    expect(tester.widget<Slider>(slider).onChanged, isNotNull);
    expect(find.byIcon(Icons.pause), findsOneWidget);

    await tester.drag(slider, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);

    // Dragged back to the right end: live again.
    await tester.drag(slider, const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.byKey(const Key('paused-banner')), findsNothing);
  });

  testWidgets('Space pauses and resumes, but not on a focused button', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    stream.add(sample(t: 0));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pause), findsOneWidget);

    // On a focused "1 min" button, Space selects it as usual.
    await tester.tap(find.text('5 min'));
    await tester.pumpAndSettle();
    final oneMinute = find.descendant(
      of: find.byKey(const Key('chart-range')),
      matching: find.byType(TextButton),
    );
    Focus.of(tester.element(find.text('1 min'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(oneMinute, findsWidgets);
    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('Ctrl+F opens the process search, Escape clears and leaves it', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    stream.add(
      sample(t: 0, processes: [process(1, 'alpha'), process(2, 'beta')]),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.focusNode.hasFocus, isTrue);

    // Space types into the search instead of pausing.
    await tester.enterText(field, 'al pha');
    await tester.pumpAndSettle();
    expect(editable.controller.text, 'al pha');

    // Escape clears the search first, and leaves it when it is empty.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editable.controller.text, isEmpty);
    expect(editable.focusNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editable.focusNode.hasFocus, isFalse);
  });

  testWidgets('remembers the chart time span', (tester) async {
    final settings = AppSettings.inMemory();
    await tester.pumpWidget(shell(settings: settings));
    stream.add(sample(t: 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 min'));
    await tester.pumpAndSettle();
    expect(settings.chartRange, const Duration(minutes: 15));

    // A new window opens with the stored span.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(shell(settings: settings));
    await tester.pumpAndSettle();
    final range = tester.widget<SegmentedToggle<Duration>>(
      find.byKey(const Key('chart-range')),
    );
    expect(range.selected, const Duration(minutes: 15));
  });

  testWidgets('shows memory pressure with swap and commit details', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(shell());
    const gb = 1 << 30;
    for (var t = 0; t <= 3000; t += 1000) {
      stream.add(
        sample(
          t: t,
          used: 15 * gb,
          swapUsed: 3 * gb,
          swapTotal: 8 * gb,
          paging: paging(
            pageOut: 20 << 20,
            commitUsed: 20 * gb,
            commitLimit: 24 * gb,
          ),
        ),
      );
    }
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('stat-pressure'));
    expect(_inTile('stat-pressure', 'Swapping'), findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.error)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile,
        matching: find.textContaining('Page file: 3.0\u00a0GB / 8.0\u00a0GB'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: tile,
        matching: find.textContaining('Committed: 20.0\u00a0GB / 24.0\u00a0GB'),
      ),
      findsOneWidget,
    );
    expect(find.text('Paging between memory and disk'), findsNothing);
    await _open(tester, 'stat-pressure');
    expect(find.text('Paging between memory and disk'), findsOneWidget);
    // Said in the first line too, at the red light.
    expect(
      find.descendant(
        of: find.byKey(const Key('status-headline')),
        matching: find.text(
          'At its limit: memory is full, the system moves it to the disk',
        ),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('traffic-light-strained-on')), findsOneWidget);
    final tooltip = tester.widget<Tooltip>(
      find.descendant(of: tile, matching: find.byType(Tooltip)).first,
    );
    expect(tooltip.message, contains('moving data to the disk'));
  });

  testWidgets('memory pressure in German, relaxed, without swap', (
    tester,
  ) async {
    await tester.pumpWidget(shell(locale: const Locale('de')));
    stream.add(sample(t: 0, paging: paging()));
    await tester.pumpAndSettle();
    expect(_inTile('stat-pressure', 'Entspannt'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('stat-pressure')),
        matching: find.textContaining('Kein Swap eingerichtet'),
      ),
      findsOneWidget,
    );
    expect(find.text('Belegter Swap', skipOffstage: false), findsNothing);
  });

  testWidgets('hides the paging chart where the platform has no rates', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    stream.add(sample(t: 0, paging: paging(pageIn: null, pageOut: null)));
    await tester.pumpAndSettle();
    await _open(tester, 'stat-memory');
    expect(find.byKey(const Key('chart-memory')), findsOneWidget);
    expect(find.text('Paging between memory and disk'), findsNothing);
  });

  testWidgets('shows network and drive activity', (tester) async {
    final settings = AppSettings.inMemory();
    // Download above the zero line, then flipped to the default.
    settings.networkUploadAbove = false;
    await tester.pumpWidget(shell(settings: settings));
    stream.add(
      sample(
        t: 1000,
        networks: [
          adapter('Ethernet', down: 2 << 20, up: 512 << 10),
          adapter('WLAN'),
        ],
        drives: [
          drive('0 C:', active: 64, read: 3 << 20, write: 1 << 20),
          drive('nvme0n1', model: 'Fast SSD', active: 3),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(_inTile('stat-network', '2.5 MB/s'), findsOneWidget);
    expect(
      _inTile('stat-network', 'Down 2.0 MB/s\nUp 512.0 KB/s'),
      findsOneWidget,
    );

    await _open(tester, 'stat-disk');
    final drives = find.byKey(const Key('drives'));
    await tester.scrollUntilVisible(drives, 300, scrollable: _page);
    Finder inDrives(String text) =>
        find.descendant(of: drives, matching: find.text(text));
    expect(inDrives('Disk 0 (C:)'), findsOneWidget);
    expect(inDrives('Fast SSD'), findsOneWidget);
    expect(inDrives('nvme0n1'), findsOneWidget);
    expect(
      inDrives('Active 64% · Read 3.0 MB/s · Write 1.0 MB/s'),
      findsOneWidget,
    );
    expect(find.text('Disk active time (per drive)'), findsOneWidget);
    // One line per drive, each named with its value.
    Finder legendOf(String chart, String text) => find.descendant(
      of: find.descendant(
        of: find.byKey(Key(chart)),
        matching: find.byKey(const Key('device-legend')),
      ),
      matching: find.text(text),
    );
    expect(legendOf('chart-diskActive', 'Disk 0 (C:)'), findsOneWidget);
    expect(legendOf('chart-diskActive', 'Fast SSD'), findsOneWidget);
    expect(legendOf('chart-diskActive', '64%'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('stat-network')),
      -300,
      scrollable: _page,
    );
    await _open(tester, 'stat-network');
    // Each adapter in one colour: download above the zero line, upload
    // below; the legend names both directions.
    expect(find.text('Network (per adapter)'), findsOneWidget);
    expect(legendOf('chart-network', 'Ethernet'), findsOneWidget);
    // Ethernet, and all adapters together (the same, WLAN being idle).
    expect(legendOf('chart-network', 'All adapters'), findsOneWidget);
    expect(
      legendOf('chart-network', '↓ 2.0 MB/s  ↑ 512.0 KB/s'),
      findsNWidgets(2),
    );
    LiveAreaChart netChart() => tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(const Key('chart-network')),
        matching: find.byType(LiveAreaChart),
      ),
    );
    var chart = netChart();
    expect(chart.mirrored, isTrue);
    // The sum of all adapters as a faint area behind, then two adapters in
    // two directions.
    expect(chart.lines, hasLength(6));
    expect(chart.lines[0].background && chart.lines[1].background, isTrue);
    expect(chart.lines[0].color, chart.lines[2].color, reason: 'same hue');
    expect(chart.lines[2].color, chart.lines[3].color, reason: 'one colour');
    expect(chart.lines[2].points.last.value, 2 << 20);
    expect(chart.lines[3].points.last.value, -(512 << 10), reason: 'below');
    expect(chart.axisLabel!(1048576.0), '↓ 1 MB/s');
    expect(chart.axisLabel!(-1048576.0), '↑ 1 MB/s');

    final net = tester.getRect(find.byKey(const Key('chart-network')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    Future<void> point() async {
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await mouse.moveTo(Offset(net.right - 30, net.center.dy));
      await tester.pumpAndSettle();
    }

    final rows = find.byKey(const Key('chart-tooltip-rows'));
    Finder inRows(String text) =>
        find.descendant(of: rows, matching: find.text(text));
    await point();
    expect(inRows('Ethernet'), findsOneWidget);
    expect(inRows('↓ 2.0 MB/s'), findsNWidgets(2), reason: 'and the sum');
    expect(inRows('↑ 512.0 KB/s'), findsNWidgets(2));
    expect(
      find.descendant(of: rows, matching: find.textContaining('more')),
      findsNothing,
      reason: 'the idle adapter is left out',
    );
    expect(inRows('All adapters'), findsOneWidget);

    // Several busy: a row per busy adapter with both directions, the idle
    // ones left out.
    stream.add(
      sample(
        t: 2000,
        networks: [
          adapter('Ethernet', down: 2 << 20, up: 512 << 10),
          adapter('WLAN', down: 1 << 20),
          adapter('Bluetooth'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await point();
    expect(inRows('Ethernet'), findsOneWidget);
    expect(inRows('↓ 2.0 MB/s'), findsOneWidget);
    expect(inRows('↑ 512.0 KB/s'), findsNWidgets(2), reason: 'and the sum');
    expect(inRows('↓ 1.0 MB/s'), findsOneWidget);
    expect(inRows('↓ 3.0 MB/s'), findsOneWidget, reason: 'the sum');
    expect(inRows('Bluetooth'), findsNothing, reason: 'idle: left out');
    expect(find.byKey(const Key('drives')), findsNothing, reason: 'disk only');

    // Swapped: upload above the zero line, download below; kept.
    await mouse.moveTo(Offset.zero);
    await tester.tap(find.byKey(const Key('network-flip')));
    await tester.pumpAndSettle();
    chart = netChart();
    // Bluetooth first now (sorted by name), then Ethernet.
    expect(chart.lines[4].points.last.value, -(2 << 20), reason: 'below');
    expect(chart.lines[5].points.last.value, 512 << 10, reason: 'above');
    expect(chart.axisLabel!(1048576.0), '↑ 1 MB/s');
    expect(chart.axisLabel!(-1048576.0), '↓ 1 MB/s');
    expect(settings.networkUploadAbove, isTrue);

    // Split: a chart per adapter, each with the sum of all behind it.
    await tester.tap(find.text('Per adapter'));
    await tester.pumpAndSettle();
    expect(settings.networkSplit, isTrue);
    final charts = find.descendant(
      of: find.byKey(const Key('chart-network')),
      matching: find.byType(LiveAreaChart),
    );
    expect(charts, findsNWidgets(3));
    // Sorted by name: Bluetooth, Ethernet, WLAN.
    final wlan = tester.widget<LiveAreaChart>(charts.at(2));
    expect(wlan.lines, hasLength(4), reason: 'the sum, and WLAN');
    expect(wlan.lines[0].background, isTrue);
    expect(
      find.descendant(
        of: find.byKey(const Key('network-adapter-2')),
        matching: find.text('WLAN'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Together'));
    await tester.pumpAndSettle();
    expect(charts, findsOneWidget);
  });

  testWidgets('a download through WSL counts once', (tester) async {
    await tester.pumpWidget(shell());
    stream.add(
      sample(
        t: 1000,
        networks: [
          adapter('Ethernet', down: 8 << 20, up: 1 << 20),
          adapter(
            'vEthernet (WSL)',
            down: 1 << 20,
            up: 7 << 20,
            isVirtual: true,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(_inTile('stat-network', '9.0 MB/s'), findsOneWidget);
    await _open(tester, 'stat-network');
    final legend = find.descendant(
      of: find.byKey(const Key('chart-network')),
      matching: find.byKey(const Key('device-legend')),
    );
    Finder inLegend(String text) =>
        find.descendant(of: legend, matching: find.text(text));
    // WSL's own line stays; the sum says what it is made of.
    expect(inLegend('vEthernet (WSL)'), findsOneWidget);
    expect(inLegend('↓ 1.0 MB/s  ↑ 7.0 MB/s'), findsOneWidget);
    expect(inLegend('Physical adapters'), findsOneWidget);
    expect(inLegend('↓ 8.0 MB/s  ↑ 1.0 MB/s'), findsNWidgets(2));
    expect(find.text('All adapters'), findsNothing);
  });

  testWidgets('shows GPU usage per engine and memory', (tester) async {
    await tester.pumpWidget(shell());
    stream.add(
      sample(
        t: 1000,
        gpus: [
          gpu(
            'Radeon RX 7600',
            engines: {
              GpuEngineType.graphics: 72,
              GpuEngineType.videoDecode: 10,
            },
            vramUsed: 3 << 30,
            vramTotal: 8 << 30,
            sharedUsed: 256 << 20,
          ),
          gpu('NVIDIA GPU (nvidia)'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(_inTile('stat-gpu', '72%'), findsOneWidget);
    expect(_inTile('stat-gpu', '3.0 GB of 8.0 GB VRAM'), findsOneWidget);

    await _open(tester, 'stat-gpu');
    final gpus = find.byKey(const Key('gpus'));
    await tester.scrollUntilVisible(gpus, 300, scrollable: _page);
    Finder inGpus(String text) =>
        find.descendant(of: gpus, matching: find.text(text));
    expect(inGpus('Radeon RX 7600'), findsOneWidget);
    expect(inGpus('3D'), findsOneWidget);
    expect(inGpus('Video decode'), findsOneWidget);
    expect(inGpus('Dedicated memory: 3.0 GB of 8.0 GB'), findsOneWidget);
    expect(inGpus('Shared memory: 256.0 MB'), findsOneWidget);
    expect(inGpus("This driver doesn't report GPU usage."), findsOneWidget);
    expect(find.text('GPU usage (per engine)'), findsOneWidget);
    Finder inLegend(String text) => find.descendant(
      of: find.descendant(
        of: find.byKey(const Key('chart-gpu')),
        matching: find.byKey(const Key('device-legend')),
      ),
      matching: find.text(text),
    );
    expect(inLegend('3D'), findsOneWidget);
    expect(inLegend('Video decode'), findsOneWidget);
  });

  testWidgets('GPU in German; no chart without usage data', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('de')));
    stream.add(sample(t: 1000, gpus: [gpu('NVIDIA GPU (nvidia)')]));
    await tester.pumpAndSettle();
    expect(_inTile('stat-gpu', '–'), findsOneWidget);
    expect(
      _inTile('stat-gpu', 'Dieser Treiber meldet keine GPU-Auslastung.'),
      findsOneWidget,
    );
    await _open(tester, 'stat-gpu');
    await tester.scrollUntilVisible(
      find.byKey(const Key('gpus')),
      300,
      scrollable: _page,
    );
    expect(find.text('Grafikkarten'), findsOneWidget);
    expect(find.text('GPU-Auslastung (pro Engine)'), findsNothing);
  });

  testWidgets('the network chart stacks each app\'s download and upload '
      'and adds up the span', (tester) async {
    final settings = AppSettings.inMemory();
    // Download above the zero line: the other way round than by default.
    settings.networkUploadAbove = false;
    await tester.pumpWidget(shell(settings: settings));
    for (var t = 1000; t <= 5000; t += 1000) {
      stream.add(
        sample(
          t: t,
          networks: [
            adapter('Ethernet', down: 5 << 20, up: 200 << 10),
            adapter('WLAN'),
          ],
          processes: [
            process(1, 'chrome', down: 1 << 20, up: 100 << 10),
            process(2, 'steam', down: 4 << 20, up: 0),
            process(3, 'idle', down: 0, up: 0),
          ],
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    await _open(tester, 'stat-network');
    final chart = tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(const Key('chart-network')),
        matching: find.byType(LiveAreaChart),
      ),
    );
    // Download above the zero line, upload below, with the same apps.
    expect(chart.stack!.source.names, containsAll(['chrome', 'steam']));
    expect(chart.stack!.tops.last.last, 5 << 20);
    expect(chart.mirrorStack!.below, isTrue);
    expect(chart.mirrorStack!.tops.last.last, -(100 << 10));
    // The adapters stay as lines over the apps, without their faint sum.
    expect(chart.lines.where((l) => l.background), isEmpty);
    expect(chart.lines.where((l) => l.fill), isEmpty);

    // What each app moved in the span shown, the most first.
    final totals = find.byKey(const Key('network-totals'));
    await tester.scrollUntilVisible(totals, 300, scrollable: _page);
    Finder inTotals(String text) =>
        find.descendant(of: totals, matching: find.text(text));
    expect(inTotals('steam'), findsOneWidget);
    expect(inTotals('20.0 MB'), findsOneWidget, reason: '5 s of 4 MB/s');
    expect(inTotals('500.0 KB'), findsOneWidget, reason: "chrome's upload");
    expect(
      tester.getTopLeft(inTotals('steam')).dy,
      lessThan(tester.getTopLeft(inTotals('chrome')).dy),
    );
    expect(inTotals('All adapters'), findsOneWidget);
    expect(inTotals('25.0 MB'), findsOneWidget, reason: 'all adapters');

    // Pointing at the chart lists each app's rates at that moment.
    final net = tester.getRect(find.byKey(const Key('chart-network')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(Offset(net.right - 30, net.center.dy));
    await tester.pumpAndSettle();
    final apps = find.byKey(const Key('chart-tooltip-network-apps'));
    expect(apps, findsOneWidget);
    Finder inApps(String text) =>
        find.descendant(of: apps, matching: find.text(text));
    expect(inApps('steam'), findsOneWidget);
    expect(inApps('↓ 4.0 MB/s'), findsOneWidget);
    expect(inApps('↑ 100.0 KB/s'), findsOneWidget);
    expect(inApps('idle'), findsNothing, reason: 'idle apps are left out');
  });

  testWidgets('without the traffic per app, the network card says why', (
    tester,
  ) async {
    await tester.pumpWidget(shell(settings: AppSettings.inMemory()));
    stream.add(
      sample(
        t: 1000,
        networks: [adapter('Ethernet', down: 5 << 20, up: 200 << 10)],
        processes: [process(1, 'chrome')],
      ),
    );
    await tester.pumpAndSettle();
    await _open(tester, 'stat-network');
    final hint = find.byKey(const Key('network-totals-unavailable'));
    await tester.scrollUntilVisible(hint, 300, scrollable: _page);
    expect(hint, findsOneWidget);
    final chart = tester.widget<LiveAreaChart>(
      find.descendant(
        of: find.byKey(const Key('chart-network')),
        matching: find.byType(LiveAreaChart),
      ),
    );
    expect(chart.stack, isNull);
  });

  testWidgets('hides drive and network charts when there are none', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    stream.add(
      sample(t: 1000, networks: const [], drives: const [], gpus: const []),
    );
    await tester.pumpAndSettle();
    expect(_inTile('stat-network', 'No network adapter found'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('events')),
      300,
      scrollable: _page,
    );
    expect(find.text('Disk active time (per drive)'), findsNothing);
    expect(find.text('Network (per adapter)'), findsNothing);
    expect(find.byKey(const Key('drives')), findsNothing);
    expect(find.byKey(const Key('gpus')), findsNothing);
    expect(find.byKey(const Key('stat-gpu')), findsNothing);
  });

  group('zoom', () {
    // x of [ms] in the first chart, which ends at [endMs] and spans [span].
    double xOf(WidgetTester tester, int ms, int endMs, int span) {
      final chart = tester.getRect(find.byType(LiveAreaChart).first);
      const left = 72.0, right = 8.0; // chart insets
      return chart.left +
          left +
          (chart.width - left - right) * (ms - (endMs - span)) / span;
    }

    LiveAreaChart cpuChart(WidgetTester tester) =>
        tester.widget<LiveAreaChart>(find.byType(LiveAreaChart).first);

    testWidgets('dragging across a chart zooms in; the button zooms out', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 60000; t += 500) {
        stream.add(sample(t: t));
      }
      await tester.pumpAndSettle();
      final y = tester.getCenter(find.byType(LiveAreaChart).first).dy;
      final from = Offset(xOf(tester, 20000, 60000, 60000), y);
      final to = Offset(xOf(tester, 40000, 60000, 60000), y);
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(from + const Offset(20, 0));
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      final chart = cpuChart(tester);
      expect(chart.window.inSeconds, closeTo(20, 1));
      expect(chart.endMs! / 1000, closeTo(40, 1));
      expect(find.byKey(const Key('zoom-banner')), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget, reason: 'paused');
      expect(find.byKey(const Key('top-processes')), findsNothing);

      await tester.tap(find.byKey(const Key('zoom-reset')));
      await tester.pumpAndSettle();
      expect(cpuChart(tester).window, const Duration(minutes: 1));
      expect(find.byKey(const Key('zoom-reset')), findsNothing);
      expect(find.byKey(const Key('paused-banner')), findsOneWidget);
    });

    testWidgets('Ctrl + mouse wheel zooms around the pointer, without '
        'scrolling the page', (tester) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 60000; t += 500) {
        stream.add(sample(t: t));
      }
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      final scrolled = tester.state<ScrollableState>(list).position.pixels;
      final at = Offset(
        xOf(tester, 30000, 60000, 60000),
        tester.getCenter(find.byType(LiveAreaChart).first).dy,
      );

      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      var chart = cpuChart(tester);
      expect(chart.window.inSeconds, 48, reason: '0.8 × 60 s');
      // 30 s stays under the pointer: 30 − 0.8 × 30 = 6 s from the left.
      expect(chart.endMs! - chart.window.inMilliseconds, closeTo(6000, 50));
      expect(
        tester.state<ScrollableState>(list).position.pixels,
        scrolled,
        reason: 'the page did not scroll',
      );

      // Zooming out past the whole range shows the span chosen, live.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 3; i++) {
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      chart = cpuChart(tester);
      expect(chart.window, const Duration(minutes: 1));
      expect(find.byKey(const Key('paused-banner')), findsNothing);
      expect(find.byKey(const Key('zoom-banner')), findsNothing);

      // A wheel without Ctrl doesn't zoom.
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
      await tester.pumpAndSettle();
      expect(cpuChart(tester).window, const Duration(minutes: 1));
    });

    testWidgets('the mouse wheel moves the time axis, without scrolling '
        'the page; back at now the charts are live again', (tester) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 180000; t += 500) {
        stream.add(sample(t: t));
      }
      await tester.pumpAndSettle();
      double page() => tester.state<ScrollableState>(_page).position.pixels;
      final scrolled = page();
      final at = tester.getCenter(find.byType(LiveAreaChart).first);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.pump();
      expect(find.byKey(const Key('held-banner')), findsOneWidget);

      // Wheel up: back in time, by as much as a page would scroll.
      for (var i = 0; i < 4; i++) {
        await tester.sendEventToBinding(
          mouse.scroll(
            const Offset(0, -100),
            timeStamp: Duration(milliseconds: 100 * i),
          ),
        );
      }
      await tester.pumpAndSettle();
      var chart = cpuChart(tester);
      final plot = tester.getRect(find.byType(LiveAreaChart).first).width - 80;
      expect(
        180000 - chart.endMs!,
        closeTo(400 / plot * 60000, 50),
        reason: '400 px of wheel over a ${plot.round()} px wide minute',
      );
      expect(chart.window, const Duration(minutes: 1), reason: 'no zoom');
      expect(find.byKey(const Key('paused-banner')), findsOneWidget);
      expect(page(), scrolled, reason: 'the page did not scroll');

      // Not before the oldest sample in memory.
      for (var i = 0; i < 40; i++) {
        await tester.sendEventToBinding(
          mouse.scroll(
            const Offset(0, -400),
            timeStamp: Duration(milliseconds: 1000 + 50 * i),
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(cpuChart(tester).endMs, 60000);
      expect(page(), scrolled, reason: 'the turn stays with the chart');

      // A sideways scroll (tilt wheel, Shift + wheel) moves the same way:
      // forward, up to now, where the charts are live again.
      for (var i = 0; i < 40; i++) {
        await tester.sendEventToBinding(
          mouse.scroll(
            const Offset(400, 0),
            timeStamp: Duration(milliseconds: 5000 + 50 * i),
          ),
        );
      }
      await tester.pumpAndSettle();
      chart = cpuChart(tester);
      expect(chart.endMs, 180000);
      expect(find.byKey(const Key('paused-banner')), findsNothing);
      expect(find.byKey(const Key('held-banner')), findsOneWidget);
      expect(page(), scrolled);
    });

    testWidgets('a turn of the wheel that scrolls the page keeps scrolling '
        'it over a chart; one on a live chart going forward scrolls the '
        'page', (tester) async {
      // Short, so the page has something to scroll.
      tester.view.physicalSize = const Size(1200, 700);
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 180000; t += 500) {
        stream.add(sample(t: t));
      }
      await tester.pumpAndSettle();
      double page() => tester.state<ScrollableState>(_page).position.pixels;
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      final chart = tester.getCenter(find.byType(LiveAreaChart).first);

      // Down on a live chart: nothing later than now, so the page scrolls.
      await tester.sendEventToBinding(mouse.hover(chart));
      await tester.sendEventToBinding(
        mouse.scroll(const Offset(0, 60), timeStamp: Duration.zero),
      );
      await tester.pumpAndSettle();
      expect(page(), greaterThan(0));
      // Up again within the same turn: still the page.
      final before = page();
      await tester.sendEventToBinding(
        mouse.scroll(
          const Offset(0, -30),
          timeStamp: const Duration(milliseconds: 100),
        ),
      );
      await tester.pumpAndSettle();
      expect(page(), before - 30);
      expect(find.byKey(const Key('paused-banner')), findsNothing);

      // A new turn up, after a pause: the chart goes back in time.
      await tester.sendEventToBinding(
        mouse.scroll(
          const Offset(0, -30),
          timeStamp: const Duration(seconds: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(page(), before - 30);
      expect(find.byKey(const Key('paused-banner')), findsOneWidget);
    });

    testWidgets('dragging across a per-core chart zooms in, and '
        'Ctrl + wheel zooms there too', (tester) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 60000; t += 500) {
        stream.add(sample(t: t));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Per core'));
      await tester.pumpAndSettle();
      CoreCharts cores() => tester.widget<CoreCharts>(find.byType(CoreCharts));
      final rect = tester.getRect(find.byKey(const Key('core-chart-0')));
      double xOf(int ms) => rect.left + rect.width * ms / 60000;
      final from = Offset(xOf(20000), rect.center.dy);
      final to = Offset(xOf(40000), rect.center.dy);
      final gesture = await tester.startGesture(from);
      await gesture.moveTo(from + const Offset(20, 0));
      await gesture.moveTo(to);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(cores().window.inSeconds, closeTo(20, 1));
      expect(cores().endMs / 1000, closeTo(40, 1));
      expect(find.byKey(const Key('zoom-banner')), findsOneWidget);

      // Ctrl + wheel out, around the middle.
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(mouse.hover(rect.center));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(cores().window.inSeconds, 25, reason: '1.25 × 20 s');

      // The wheel alone moves it back in time.
      final end = cores().endMs;
      await tester.sendEventToBinding(
        mouse.scroll(
          const Offset(0, -50),
          timeStamp: const Duration(seconds: 5),
        ),
      );
      await tester.pumpAndSettle();
      expect(cores().endMs, lessThan(end));
      expect(cores().window.inSeconds, 25);
    });

    testWidgets('hovering an event marker explains the event', (tester) async {
      await tester.pumpWidget(shell());
      bool spike(int t) => t >= 20000 && t <= 30000;
      for (var t = 0; t <= 60000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: spike(t) ? 95 : 10,
            processes: [
              process(1, 'idle', cpu: 1),
              if (spike(t)) process(2, 'compiler', cpu: 90),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      // Only the spike is marked; the compiler has its row in the track.
      expect(cpuChart(tester).markers, hasLength(1));
      final spikeMs = cpuChart(tester).markers.single;
      final y = tester.getCenter(find.byType(LiveAreaChart).first).dy;
      const text = 'CPU at 95% – mostly compiler';
      // Far from the marker: just the value.
      await mouse.moveTo(Offset(xOf(tester, spikeMs + 20000, 60000, 60000), y));
      await tester.pump();
      expect(
        find.textContaining(text, skipOffstage: false),
        findsOneWidget,
        reason: 'only in the events card',
      );
      // A few pixels beside it: the event too.
      await mouse.moveTo(Offset(xOf(tester, spikeMs, 60000, 60000) + 4, y));
      // Hover updates come at most every [chartHoverInterval].
      await tester.pump(chartHoverInterval);
      expect(find.textContaining(text, skipOffstage: false), findsNWidgets(2));
    });

    testWidgets('pointing at a row of the event track marks its events', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      bool running(int t) => (t >= 10000 && t <= 20000) || t >= 40000;
      for (var t = 0; t <= 60000; t += 1000) {
        stream.add(
          sample(
            t: t,
            processes: [
              process(1, 'idle', cpu: 1),
              if (running(t)) process(t < 30000 ? 2 : 3, 'rustc', cpu: 20),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      final row = find.byKey(const Key('event-row-p:rustc'));
      await tester.scrollUntilVisible(row, 300, scrollable: _page);
      await tester.pumpAndSettle();
      // Two runs, the second still going.
      expect(
        find.descendant(of: row, matching: find.text('×2')),
        findsOneWidget,
      );
      expect(cpuChart(tester).markers, isEmpty);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(row));
      await tester.pump();
      expect(cpuChart(tester).highlightedMarkers, hasLength(3));
      expect(cpuChart(tester).markers, hasLength(3));
      // Leaving the track: unmarked again.
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(cpuChart(tester).highlightedMarkers, isEmpty);
    });

    testWidgets('pointing at an entry of the event list marks its line in '
        'the charts', (tester) async {
      await tester.pumpWidget(shell());
      bool spike(int t) => t >= 25000 && t <= 35000;
      for (var t = 0; t <= 60000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: spike(t) ? 95 : 10,
            processes: [
              process(1, 'idle', cpu: 1, memory: 1 << 20),
              if (spike(t)) process(2, 'compiler', cpu: 90, memory: 2 << 20),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      final entry = find.descendant(
        of: find.byKey(const Key('events')),
        matching: find.text('CPU at 95% – mostly compiler'),
      );
      await tester.scrollUntilVisible(entry, 300, scrollable: _page);
      await tester.pumpAndSettle();
      final spikeMs = cpuChart(tester).markers.single;
      expect(cpuChart(tester).highlightedMarkers, isEmpty);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(entry));
      await tester.pump();
      expect(cpuChart(tester).highlightedMarkers, [spikeMs]);
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(cpuChart(tester).highlightedMarkers, isEmpty);
    });

    testWidgets('events can be limited to important ones or hidden', (
      tester,
    ) async {
      final settings = AppSettings.inMemory();
      await tester.pumpWidget(shell(settings: settings));
      bool spike(int t) => t >= 20000 && t <= 30000;
      for (var t = 0; t <= 60000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: spike(t) ? 95 : 10,
            processes: [
              process(1, 'idle', cpu: 1),
              if (spike(t)) process(2, 'compiler', cpu: 90),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      final track = find.byKey(const Key('event-track'));
      await tester.scrollUntilVisible(track, 300, scrollable: _page);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-row-p:compiler')), findsOneWidget);

      await tester.tap(find.byKey(const Key('events-shown-important')));
      await tester.pumpAndSettle();
      expect(settings.eventsShown, EventsShown.important);
      expect(find.byKey(const Key('event-row-p:compiler')), findsNothing);
      expect(find.byKey(const Key('event-row-k:cpuSpike')), findsOneWidget);
      expect(cpuChart(tester).markers, hasLength(1));

      await tester.tap(find.byKey(const Key('events-shown-off')));
      await tester.pumpAndSettle();
      expect(settings.eventsShown, EventsShown.off);
      expect(find.byKey(const Key('event-track-rows')), findsNothing);
      expect(cpuChart(tester).markers, isEmpty);
      // The list keeps them.
      expect(
        find.descendant(
          of: find.byKey(const Key('events'), skipOffstage: false),
          matching: find.text('3 events', skipOffstage: false),
        ),
        findsOneWidget,
      );
    });
  });

  group('tiles and live panel', () {
    void feed() {
      for (var t = 0; t <= 60000; t += 1000) {
        stream.add(sample(t: t, processes: [process(1, 'idle')]));
      }
    }

    testWidgets('a tile shows its resource and is remembered; tapped again '
        'or with the button it goes back; processes open the list', (
      tester,
    ) async {
      final settings = AppSettings.inMemory();
      await tester.pumpWidget(shell(settings: settings));
      feed();
      await tester.pumpAndSettle();
      final chart = find.byKey(const Key('chart-network'), skipOffstage: false);
      final section = find.byKey(const Key('overview-section'));
      Finder inSection(String text) =>
          find.descendant(of: section, matching: find.text(text));
      Matcher selected(bool value) => isSemantics(isSelected: value);
      SemanticsNode tile(String key) => tester.getSemantics(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(InkWell),
        ),
      );
      // The summary: CPU and memory, and what happened.
      expect(inSection('Summary'), findsOneWidget);
      expect(chart, findsNothing);
      expect(find.byKey(const Key('chart-cpu')), findsOneWidget);
      expect(find.byKey(const Key('events')), findsOneWidget);
      expect(find.byKey(const Key('overview-back')), findsNothing);

      await _open(tester, 'stat-network');
      expect(chart, findsOneWidget);
      expect(find.byKey(const Key('chart-cpu')), findsNothing);
      expect(find.byKey(const Key('events')), findsNothing);
      expect(inSection('Network'), findsOneWidget);
      expect(tile('stat-network'), selected(true));
      expect(tile('stat-cpu'), selected(false));
      expect(settings.overviewSection, OverviewSection.network);

      // Tapped again: back to the summary; so does the button.
      await _open(tester, 'stat-network');
      expect(chart, findsNothing);
      expect(settings.overviewSection, OverviewSection.summary);
      await _open(tester, 'stat-cpu');
      expect(find.byKey(const Key('chart-cpu')), findsOneWidget);
      expect(find.byKey(const Key('chart-memory')), findsNothing);
      await tester.tap(find.byKey(const Key('overview-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chart-memory')), findsOneWidget);

      await tester.tap(find.byKey(const Key('stat-processes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('process-search')), findsOneWidget);
    });

    testWidgets('wide windows show two charts side by side; phones one, '
        'with two tiles per row', (tester) async {
      await tester.pumpWidget(shell());
      feed();
      await tester.pumpAndSettle();
      final charts = find.byType(LiveAreaChart, skipOffstage: false);
      final cpu = charts.at(0);
      final memory = charts.at(1);
      expect(tester.getRect(cpu).top, tester.getRect(memory).top);

      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(memory).top,
        greaterThan(tester.getRect(cpu).bottom),
      );
      final a = tester.getRect(find.byKey(const Key('stat-cpu')));
      // CPU and GPU first, side by side.
      final b = tester.getRect(find.byKey(const Key('stat-gpu')));
      expect(a.top, b.top, reason: 'two tiles per row');
      expect(a.width, b.width);
    });

    testWidgets('the live panel stays beside other pages and opens charts', (
      tester,
    ) async {
      final settings = AppSettings.inMemory();
      tester.view.physicalSize = const Size(1400, 900);
      await tester.pumpWidget(shell(settings: settings));
      feed();
      await tester.pumpAndSettle();
      final panel = find.byKey(const Key('live-panel'));
      expect(panel, findsNothing, reason: 'not on the overview');

      await tester.tap(find.byTooltip('Processes'));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text('CPU')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('live-panel-hide')));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(settings.livePanel, isFalse);
      await tester.tap(find.byKey(const Key('live-panel-toggle')));
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);

      await tester.tap(find.byKey(const Key('live-memory')));
      await tester.pumpAndSettle();
      expect(panel, findsNothing, reason: 'back on the overview');
      final memory = find.byKey(const Key('chart-memory'));
      expect(tester.getRect(memory).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(memory).bottom, lessThanOrEqualTo(900));

      // A chart the summary doesn't show: its resource is opened.
      await tester.tap(find.byTooltip('Processes'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('live-gpu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chart-gpu')), findsOneWidget);
      expect(settings.overviewSection, OverviewSection.gpu);
    });

    testWidgets('narrow windows have no live panel', (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      await tester.pumpWidget(shell());
      feed();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Processes'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live-panel')), findsNothing);
      expect(find.byKey(const Key('live-panel-toggle')), findsNothing);
    });
  });

  group('status line', () {
    Finder inStatus(String text) => find.descendant(
      of: find.byKey(const Key('status-headline')),
      matching: find.text(text),
    );
    String line(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('status-line'))).data!;
    String detail(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('status-detail'))).data!;

    testWidgets('says all is quiet with a green light, in English and German', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      stream.add(sample(t: 0, cpu: 10, processes: [process(1, 'idle')]));
      await tester.pumpAndSettle();
      expect(inStatus('All quiet'), findsOneWidget);
      expect(inStatus('Nothing is slowing the computer down.'), findsOneWidget);
      expect(find.byKey(const Key('traffic-light-calm-on')), findsOneWidget);
      expect(find.byKey(const Key('status-open-process')), findsNothing);
      expect(
        tester.getSemantics(find.byKey(const Key('traffic-light'))).label,
        'Status: All quiet',
      );

      await tester.pumpWidget(shell(locale: const Locale('de')));
      await tester.pumpAndSettle();
      expect(inStatus('Alles ruhig'), findsOneWidget);
    });

    testWidgets('names the program behind a busy processor and opens it; '
        'nothing below moves', (tester) async {
      await tester.pumpWidget(shell());
      stream.add(sample(t: 0, cpu: 10, processes: [process(1, 'idle')]));
      await tester.pumpAndSettle();
      final tiles = tester.getRect(find.byKey(const Key('kpi-strip')));
      final status = tester.getRect(find.byKey(const Key('status-headline')));
      for (var t = 1000; t <= 6000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: 95,
            processes: [
              process(1, 'idle', cpu: 1),
              process(2, 'compiler', cpu: 50),
              process(3, 'compiler', cpu: 30),
              process(4, 'browser', cpu: 10),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      // Its processes added up.
      expect(inStatus('At its limit: compiler uses 80% CPU'), findsOneWidget);
      expect(
        find.byKey(const Key('traffic-light-strained-on')),
        findsOneWidget,
      );
      expect(
        inStatus('This is probably why the computer is slow.'),
        findsOneWidget,
      );
      expect(tester.getRect(find.byKey(const Key('kpi-strip'))), tiles);
      expect(tester.getRect(find.byKey(const Key('status-headline'))), status);

      await tester.tap(find.byKey(const Key('status-open-process')));
      await tester.pumpAndSettle();
      expect(find.byType(ProcessDetailsSheet), findsOneWidget);
    });

    testWidgets('names two loads in one sentence, in German too', (
      tester,
    ) async {
      Future<void> feed() async {
        for (var t = 0; t <= 3000; t += 1000) {
          stream.add(
            sample(
              t: t,
              cpu: 85,
              drives: [drive('0 C:', active: 100, read: 50 << 20)],
              processes: [
                process(1, 'chrome', cpu: 62),
                process(2, 'backup', write: 40 << 20),
              ],
            ),
          );
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(shell());
      await feed();
      expect(
        line(tester),
        'At its limit: Disk 0 (C:) is 100% active, mostly backup, '
        'chrome uses 62% CPU',
      );
      await tester.pumpWidget(shell(locale: const Locale('de')));
      await tester.pumpAndSettle();
      expect(
        line(tester),
        'Am Limit: Datenträger 0 (C:) ist zu 100 % aktiv, vor allem '
        'durch backup, chrome nutzt 62 % der CPU',
      );
    });

    testWidgets('shows a load at once and keeps it until clearly lower', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      Future<void> feed(int from, int to, double cpu) async {
        for (var t = from; t <= to; t += 1000) {
          stream.add(
            sample(
              t: t,
              cpu: cpu,
              processes: [process(1, 'game', cpu: cpu)],
            ),
          );
        }
        await tester.pumpAndSettle();
      }

      await feed(0, 5000, 10);
      expect(inStatus('All quiet'), findsOneWidget);
      // Two seconds of load are enough.
      await feed(6000, 8000, 85);
      expect(inStatus('Busy: game uses 85% CPU'), findsOneWidget);
      expect(find.byKey(const Key('traffic-light-busy-on')), findsOneWidget);
      // Just below the limit: still said.
      await feed(9000, 11000, 75);
      expect(inStatus('Busy: game uses 75% CPU'), findsOneWidget);
      await feed(12000, 14000, 65);
      expect(inStatus('All quiet'), findsOneWidget);
      // Below the limit from quiet: not said.
      await feed(15000, 17000, 75);
      expect(inStatus('All quiet'), findsOneWidget);
    });

    testWidgets('changes at most once a second', (tester) async {
      await tester.pumpWidget(shell());
      stream.add(sample(t: 0, cpu: 10, processes: [process(1, 'game')]));
      await tester.pumpAndSettle();
      expect(inStatus('All quiet'), findsOneWidget);
      // A load from 100 ms on, sampled ten times a second.
      for (var t = 100; t <= 900; t += 100) {
        stream.add(
          sample(
            t: t,
            cpu: 99,
            processes: t % 500 == 0 ? [process(1, 'game', cpu: 99)] : null,
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(inStatus('All quiet'), findsOneWidget, reason: 'at $t ms');
      }
      stream.add(
        sample(t: 1000, cpu: 99, processes: [process(1, 'game', cpu: 99)]),
      );
      await tester.pumpAndSettle();
      // Averaged over the last two seconds, with the quiet start.
      expect(line(tester), startsWith('Busy: game uses'));
    });

    testWidgets('names a drive at its limit', (tester) async {
      await tester.pumpWidget(shell());
      for (var t = 0; t <= 3000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: 10,
            drives: [drive('0 C:', active: 100, read: 50 << 20)],
            processes: [process(1, 'backup', write: 40 << 20)],
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(
        inStatus('At its limit: Disk 0 (C:) is 100% active, mostly backup'),
        findsOneWidget,
      );
    });

    testWidgets('describes the moment picked and the span shown while paused', (
      tester,
    ) async {
      await tester.pumpWidget(shell());
      bool spike(int t) => t >= 25000 && t <= 35000;
      for (var t = 0; t <= 120000; t += 1000) {
        stream.add(
          sample(
            t: t,
            cpu: spike(t) ? 95 : 10,
            processes: [
              process(1, 'idle', cpu: 1),
              if (spike(t)) process(2, 'spike', cpu: 90),
            ],
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(inStatus('All quiet'), findsOneWidget);
      final status = tester.getRect(find.byKey(const Key('status-headline')));
      await tester.tap(find.text('5 min'));
      await tester.pumpAndSettle();

      // Paused: the span shown, with the spike in it.
      await tester.tap(find.byKey(const Key('pause-toggle')));
      await tester.pumpAndSettle();
      expect(detail(tester), startsWith('From '));
      expect(detail(tester), endsWith(', the span shown'));
      expect(
        line(tester),
        matches(r'^Busy: the processor was at its limit at .+ \(spike\)$'),
      );

      // A moment in the spike: what was measured then, in the past tense.
      final chart = tester.getRect(find.byType(LiveAreaChart).first);
      const left = 72.0, right = 8.0;
      final x =
          chart.left +
          left +
          (chart.width - left - right) * (30000 - (120000 - 300000)) / 300000;
      await tester.tapAt(Offset(x, chart.center.dy));
      await tester.pumpAndSettle();
      expect(line(tester), 'At its limit: spike used 90% CPU');
      expect(detail(tester), startsWith('At '));
      expect(detail(tester), endsWith(', the moment you picked'));
      // The process has ended: nothing to open.
      expect(find.byKey(const Key('status-open-process')), findsNothing);
      expect(tester.getRect(find.byKey(const Key('status-headline'))), status);

      // Back to live: live again.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tap(find.byKey(const Key('pause-toggle')));
      await tester.pumpAndSettle();
      expect(inStatus('All quiet'), findsOneWidget);
    });
  });

  testWidgets('a touch screen gets a hint without the mouse wheel', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(shell());
    stream.add(sample(t: 1000));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tap a chart'), findsOneWidget);
    expect(find.textContaining('mouse wheel'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the hint on the charts can be put away, and stays away', (
    tester,
  ) async {
    // A desktop, where the hint talks about the mouse.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final settings = AppSettings.inMemory();
    await tester.pumpWidget(shell(settings: settings));
    stream.add(sample(t: 0));
    await tester.pumpAndSettle();
    final hint = find.textContaining('Click a chart to see');
    expect(hint, findsOneWidget);
    final charts = tester.getRect(find.byKey(const Key('chart-cpu')));
    await tester.tap(find.byKey(const Key('hide-moment-hint')));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(find.text('Live'), findsOneWidget);
    expect(settings.momentHintHidden, isTrue);
    expect(
      tester.getRect(find.byKey(const Key('chart-cpu'))),
      charts,
      reason: 'nothing below moves',
    );
  });
}
