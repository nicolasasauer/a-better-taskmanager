import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

Finder _inTile(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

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
  }) => localizedApp(
    HomeShell(
      controller: controller,
      sampleInterval: const Duration(milliseconds: 100),
      onSampleIntervalChanged: onIntervalChanged ?? (_) {},
    ),
    locale: locale,
  );

  testWidgets('shows a spinner until the first sample arrives', (tester) async {
    await tester.pumpWidget(shell());
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });

  testWidgets('renders the latest sample in English', (tester) async {
    await tester.pumpWidget(shell());
    stream
      ..add(sample(t: 1000, cpu: 10))
      ..add(sample(t: 1100, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU usage'), findsOneWidget);
    expect(_inTile('stat-cpu', '42%'), findsOneWidget);
    expect(_inTile('stat-memory', '25%'), findsOneWidget);
    expect(find.text('4.0 GB of 16.0 GB'), findsOneWidget);
    expect(_inTile('stat-processes', '123'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
  });

  testWidgets('renders in German', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('de')));
    stream.add(sample(t: 1000, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU-Auslastung'), findsOneWidget);
    expect(find.text('Auslastung pro Kern'), findsOneWidget);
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
    expect(find.text('Disk activity (all processes)'), findsOneWidget);

    await tester.tap(find.text('5 min'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Back to live'), findsOneWidget);
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);

    // Click the CPU chart at the spike: x maps time linearly over 5 minutes
    // ending at 120 s, so 30 s is 30 % into the plot.
    final chart = tester.getRect(find.byType(LiveAreaChart).first);
    const left = 72.0, right = 8.0; // chart insets
    final plotWidth = chart.width - left - right;
    final x =
        chart.left + left + plotWidth * (30000 - (120000 - 300000)) / 300000;
    await tester.tapAt(Offset(x, chart.center.dy));
    await tester.pumpAndSettle();
    final top = find.byKey(const Key('top-processes'));
    expect(top, findsOneWidget);
    // The details open below the clicked chart, which stays in place.
    expect(tester.getRect(find.byType(LiveAreaChart).first), chart);
    expect(tester.getTopLeft(top).dy, greaterThan(chart.bottom));
    expect(
      find.descendant(of: top, matching: find.text('spike')),
      findsWidgets,
    );

    await tester.tap(find.byKey(const Key('close-top-processes')));
    await tester.pumpAndSettle();
    expect(top, findsNothing);

    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Pause'), findsOneWidget);
  });

  testWidgets('offers a slider to scroll back while paused', (tester) async {
    await tester.pumpWidget(shell());
    for (var t = 0; t <= 180000; t += 1000) {
      stream.add(sample(t: t));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('timeline-slider')), findsNothing);
    await tester.tap(find.byKey(const Key('pause-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('timeline-slider')), findsOneWidget);
  });
}
