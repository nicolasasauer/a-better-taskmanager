import 'dart:async';
import 'dart:typed_data';

import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/chart_colors.dart';
import 'package:a_better_taskmanager/src/ui/dashboard_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

SystemSample _sample({double cpu = 42, int used = 4 << 30}) => SystemSample(
  timestampMs: 0,
  cpuTotal: cpu,
  cpuPerCore: Float32List.fromList([10, 90]),
  memoryUsedBytes: used,
  memoryTotalBytes: 16 << 30,
  swapUsedBytes: 0,
  swapTotalBytes: 0,
  processCount: 123,
);

Widget _wrap(Stream<SystemSample> samples) => MaterialApp(
  theme: ThemeData(extensions: const [ChartColors.light]),
  home: DashboardPage(
    samples: samples,
    sampleInterval: const Duration(milliseconds: 500),
  ),
);

void main() {
  testWidgets('shows a spinner until the first sample arrives', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await controller.close();
  });

  testWidgets('renders the latest sample', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    controller
      ..add(_sample(cpu: 10))
      ..add(_sample(cpu: 42));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const Key('stat-cpu')),
        matching: find.text('42 %'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('stat-memory')),
        matching: find.text('25 %'),
      ),
      findsOneWidget,
    );
    expect(find.text('4.0 GB von 16.0 GB'), findsOneWidget);
    expect(find.text('123'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    await controller.close();
  });

  testWidgets('shows an error when the stream fails', (tester) async {
    final controller = StreamController<SystemSample>();
    await tester.pumpWidget(_wrap(controller.stream));
    controller.addError('boom');
    await tester.pump();
    expect(
      find.text('Systemdaten konnten nicht gelesen werden.'),
      findsOneWidget,
    );
    await controller.close();
  });
}
