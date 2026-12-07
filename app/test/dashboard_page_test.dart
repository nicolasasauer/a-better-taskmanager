import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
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
}
