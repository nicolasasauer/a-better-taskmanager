import 'dart:async';
import 'dart:typed_data';

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/chart_colors.dart';
import 'package:a_better_taskmanager/src/ui/dashboard_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

SystemSample _sample({required int t, double cpu = 42, int used = 4 << 30}) =>
    SystemSample(
      timestampMs: t,
      cpuTotal: cpu,
      cpuPerCore: Float32List.fromList([10, 90]),
      memoryUsedBytes: used,
      memoryTotalBytes: 16 << 30,
      swapUsedBytes: 0,
      swapTotalBytes: 0,
      processCount: 123,
    );

Widget _wrap(
  Stream<SystemSample> samples, {
  Locale locale = const Locale('en'),
  Duration interval = const Duration(milliseconds: 100),
  ValueChanged<Duration>? onIntervalChanged,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: ThemeData(extensions: const [ChartColors.light]),
  home: DashboardPage(
    samples: samples,
    sampleInterval: interval,
    onSampleIntervalChanged: onIntervalChanged ?? (_) {},
  ),
);

Finder _inTile(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1200, 1600);
    view.devicePixelRatio = 1;
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  testWidgets('shows a spinner until the first sample arrives', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await controller.close();
  });

  testWidgets('renders the latest sample in English', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    controller
      ..add(_sample(t: 1000, cpu: 10))
      ..add(_sample(t: 1100, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU usage'), findsOneWidget);
    expect(_inTile('stat-cpu', '42%'), findsOneWidget);
    expect(_inTile('stat-memory', '25%'), findsOneWidget);
    expect(find.text('4.0 GB of 16.0 GB'), findsOneWidget);
    expect(_inTile('stat-processes', '123'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    await controller.close();
  });

  testWidgets('renders in German', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(
      _wrap(controller.stream, locale: const Locale('de')),
    );
    controller.add(_sample(t: 1000, cpu: 42));
    await tester.pumpAndSettle();

    expect(find.text('CPU-Auslastung'), findsOneWidget);
    expect(find.text('Auslastung pro Kern'), findsOneWidget);
    expect(_inTile('stat-cpu', '42 %'), findsOneWidget);
    expect(find.text('4,0 GB von 16,0 GB'), findsOneWidget);
    await controller.close();
  });

  testWidgets('shows an error when the stream fails', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    controller.addError('boom');
    await tester.pump();
    expect(find.text('Could not read system data.'), findsOneWidget);
    await controller.close();
  });

  testWidgets('lets the user pick a sampling interval', (tester) async {
    final controller = StreamController<SystemSample>();
    Duration? picked;
    await tester.pumpWidget(
      _wrap(controller.stream, onIntervalChanged: (d) => picked = d),
    );
    controller.add(_sample(t: 1000));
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
    await controller.close();
  });
}
