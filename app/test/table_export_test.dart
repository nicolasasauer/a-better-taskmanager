import 'dart:async';
import 'dart:io';
import 'dart:typed_data' hide Int64List;

import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/export.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/stored_history.dart';
import 'package:a_better_taskmanager/src/model/table_export.dart';
import 'package:a_better_taskmanager/src/rust/api/history.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/chart_export.dart';
import 'package:a_better_taskmanager/src/ui/dashboard_page.dart';
import 'package:a_better_taskmanager/src/ui/stored_export.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'export_test.dart' show FakeExporter;
import 'fake_history.dart';
import 'helpers.dart';

// 2025-12-06T05:46:40Z
const t0 = 1765000000000;

void main() {
  group('chart table', () {
    test('a row per moment any line has, empty where a line has none', () {
      final table = ExportTable.ofChart(
        'disk_active',
        [
          const ExportSeries('disk_active', 'percent', 'Busiest drive', [
            ChartPoint(t0, 12.345),
            ChartPoint(t0 + 250, 50),
          ]),
          const ExportSeries('drive_active', 'percent', 'A drive', [
            ChartPoint(t0 + 250, 7.5),
            // Outside the range: left out.
            ChartPoint(t0 + 99999, 1),
          ]).about('C:'),
        ],
        fromMs: t0,
        toMs: t0 + 1000,
        exportedAtMs: t0 + 2000,
      );
      final lines = table.encode(ExportFormat.csv).split('\r\n');
      expect(
        lines[0],
        'time_utc,timestamp_ms,disk_active_percent,drive_active_percent [C:]',
      );
      expect(lines[1], '2025-12-06T05:46:40Z,$t0,12.35,');
      expect(lines[2], '2025-12-06T05:46:40.250Z,${t0 + 250},50,7.5');
      expect(lines, hasLength(4)); // the last line end
    });

    test('stored lines have an average and a peak column, in their unit', () {
      final table = ExportTable.ofChart(
        'memory',
        [
          const ExportSeries(
            'memory_used',
            'bytes',
            'Memory in use',
            [ChartPoint(t0, 50)],
            peaks: [ChartPoint(t0, 75)],
            scale: 1000 / 100,
          ),
        ],
        fromMs: t0,
        toMs: t0 + 60000,
        exportedAtMs: t0,
      );
      final csv = table.encode(ExportFormat.csv);
      expect(
        csv,
        'time_utc,timestamp_ms,memory_used_avg_bytes,memory_used_max_bytes\r\n'
        '2025-12-06T05:46:40Z,$t0,500,750\r\n',
      );
      final json = table.encode(ExportFormat.json);
      expect(json, contains('"format": "$exportPrefix-export"'));
      expect(json, contains('"kind": "chart"'));
      expect(json, contains('"chart": "memory"'));
      expect(json, contains('"from_ms": $t0, "to_ms": ${t0 + 60000}'));
      expect(
        json,
        contains(
          '{"name": "memory_used_max_bytes", '
          '"description": "Memory in use (peak)"}',
        ),
      );
      expect(json, contains('"memory_used_avg_bytes": 500'));
    });

    test('app names cannot start a formula and are quoted where needed', () {
      final table = ExportTable.ofChart(
        'cpu',
        [
          const ExportSeries('app_cpu', 'percent', 'An app', [
            ChartPoint(t0, 1),
          ]).about('=cmd, "x"'),
        ],
        fromMs: t0,
        toMs: t0,
        exportedAtMs: t0,
      );
      expect(
        table.encode(ExportFormat.csv).split('\r\n').first,
        'time_utc,timestamp_ms,"app_cpu_percent [=cmd, ""x""]"',
      );
      // Only a cell that starts with one is defused.
      final events = ExportTable.ofEvents(
        const [MonitorEvent(t0, EventKind.cpuSpike, process: '=evil', pid: 7)],
        fromMs: t0,
        toMs: t0,
        exportedAtMs: t0,
      );
      expect(
        events.encode(ExportFormat.csv).split('\r\n')[1],
        "2025-12-06T05:46:40Z,$t0,cpuSpike,'=evil,7,,,,,",
      );
    });

    test('an empty table is valid JSON', () {
      final table = ExportTable.ofChart(
        'fans',
        const [],
        fromMs: t0,
        toMs: t0,
        exportedAtMs: t0,
      );
      expect(table.encode(ExportFormat.json), contains('"rows": []'));
    });
  });

  test('the device history has a row per device and span, oldest first', () {
    final table = ExportTable.ofDevices(
      [
        HistoryDeviceSeries(
          kind: 2,
          device: 'gpu0\u0000compute',
          label: 'Radeon',
          timestampsMs: Int64List.fromList([t0 + 60000]),
          avg: Float32List.fromList([10.5]),
          max: Float32List.fromList([20]),
        ),
        HistoryDeviceSeries(
          kind: 3,
          device: 'k10temp',
          timestampsMs: Int64List.fromList([t0, t0 + 60000]),
          avg: Float32List.fromList([40, 41]),
          max: Float32List.fromList([45, 46]),
        ),
      ],
      fromMs: t0,
      toMs: t0 + 60000,
      exportedAtMs: t0 + 60000,
    );
    final lines = table.encode(ExportFormat.csv).split('\r\n');
    expect(lines[0], 'time_utc,timestamp_ms,kind,device,label,avg,max,unit');
    expect(
      lines[1],
      '2025-12-06T05:46:40Z,$t0,temperature,k10temp,,40,45,celsius',
    );
    expect(
      lines[2],
      '2025-12-06T05:47:40Z,${t0 + 60000},gpu_engine,gpu0 compute,Radeon,10.5,20,percent',
    );
    expect(
      lines[3],
      startsWith('2025-12-06T05:47:40Z,${t0 + 60000},temperature'),
    );
  });

  test('file names say what and when, in local time', () {
    expect(
      exportRangeFileName(
        'chart-disk-active',
        ExportFormat.csv,
        from: DateTime(2026, 12, 10, 14, 27),
        to: DateTime(2026, 12, 10, 14, 32),
      ),
      '$exportPrefix-chart-disk-active-2026-12-10_1427-1432.csv',
    );
    expect(
      exportRangeFileName(
        'events',
        ExportFormat.json,
        from: DateTime(2026, 12, 3, 9, 5),
        to: DateTime(2026, 12, 10, 14, 32),
      ),
      '$exportPrefix-events-2026-12-03_0905-2026-12-10_1432.json',
    );
    expect(chartExportName(OverviewChart.diskActive), 'disk_active');
  });

  group('chart lines', () {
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

    test('live: the total and each drive, as the chart draws them', () async {
      for (var i = 0; i < 3; i++) {
        stream.add(
          sample(
            t: t0 + i * 1000,
            cpu: 10.0 * i,
            drives: [
              drive('C:', active: 20.0 + i),
              drive('D:', active: 5),
            ],
          ),
        );
      }
      await Future<void>.delayed(Duration.zero);
      final cpu = chartExportSeries(
        OverviewChart.cpu,
        controller: controller,
        fromMs: t0,
        toMs: t0 + 2000,
      );
      expect(cpu.first.columns.single.name, 'cpu_percent');
      expect(cpu.first.points.map((p) => p.value), [0, 10, 20]);

      final drives = chartExportSeries(
        OverviewChart.diskActive,
        controller: controller,
        fromMs: t0,
        toMs: t0 + 2000,
      );
      expect(
        [for (final s in drives) s.columns.single.name],
        [
          'disk_active_percent',
          'drive_active_percent [C:]',
          'drive_active_percent [D:]',
        ],
      );
      final table = ExportTable.ofChart(
        'disk_active',
        drives,
        fromMs: t0,
        toMs: t0 + 2000,
        exportedAtMs: t0 + 2000,
      );
      expect(table.rows, hasLength(3));
      expect(table.rows.last.skip(2), [22, 22, 5]);
    });

    test('stored: averages and peaks, memory also in bytes', () {
      final window = StoredWindow(
        fromMs: t0,
        toMs: t0 + 60000,
        points: [historyPoint(t0, cpu: 10, cpuMax: 30, memoryUsed: 8 << 30)],
      );
      stream.add(sample(t: t0 + 60000));
      final cpu = chartExportSeries(
        OverviewChart.cpu,
        controller: controller,
        fromMs: t0,
        toMs: t0 + 60000,
        window: window,
      );
      expect(cpu.first.columns.map((c) => c.name), [
        'cpu_avg_percent',
        'cpu_max_percent',
      ]);
      final table = ExportTable.ofChart(
        'cpu',
        cpu,
        fromMs: t0,
        toMs: t0 + 60000,
        exportedAtMs: t0,
      );
      expect(table.rows.single.skip(2), [10, 30]);
    });
  });

  testWidgets('settings export everything stored into one folder', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('export-all');
    // On Windows the last file can still be open for a moment after the
    // dialog reports it, so deleting the folder is retried briefly.
    addTearDown(() {
      for (var attempt = 0; ; attempt++) {
        try {
          dir.deleteSync(recursive: true);
          return;
        } on FileSystemException {
          if (attempt == 20) rethrow;
          sleep(const Duration(milliseconds: 100));
        }
      }
    });
    final history = FakeHistory()
      ..storedDevices = [
        HistoryDeviceSeries(
          kind: 0,
          device: 'C:',
          timestampsMs: Int64List.fromList([t0]),
          avg: Float32List.fromList([5]),
          max: Float32List.fromList([9]),
        ),
      ]
      ..storedEvents = [
        MonitorEvent(
          DateTime(2026, 12, 5).millisecondsSinceEpoch,
          EventKind.diskBusy,
          percent: 99,
        ),
      ];
    final exporter = FakeExporter();
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showStoredExportDialog(
                context,
                history: history,
                exporter: exporter,
                pickFolder: () async => dir.path,
                now: () => DateTime(2026, 12, 10, 14, 32),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Export all stored data'), findsOneWidget);
    expect(find.text('Device history'), findsOneWidget);
    expect(find.text('Events'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('stored-export-save')));
      // Real file writes: wait until they are done (a fixed pause was too
      // short on a slow CI runner, and the progress kept animating).
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (exporter.calls.length == 2 && dir.listSync().length == 2) break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    // The core writes the two histories, the app the devices and events.
    expect(exporter.calls, hasLength(2));
    expect(
      exporter.calls.first,
      startsWith('systemHistory ${dir.path}${Platform.pathSeparator}'),
    );
    final names = dir.listSync().map((f) => f.uri.pathSegments.last).toList()
      ..sort();
    expect(names, [
      '$exportPrefix-device-history-2026-12-03_1432-2026-12-10_1432.csv',
      '$exportPrefix-events-2026-12-03_1432-2026-12-10_1432.csv',
    ]);
    expect(find.textContaining('4 files with 242 rows'), findsOneWidget);
  });
}
