import 'package:a_better_taskmanager/src/model/export.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/export_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class FakeExporter implements Exporter {
  final calls = <String>[];
  Object? fail;

  @override
  Future<int> processes(
    String path,
    ExportFormat format,
    List<ProcessSample> processes,
  ) async {
    if (fail != null) throw fail!;
    calls.add('processes $path ${format.name} ${processes.map((p) => p.pid)}');
    return processes.length;
  }

  @override
  Future<int> history(
    String path,
    ExportFormat format,
    ExportContent content, {
    required DateTime from,
    required DateTime to,
  }) async {
    calls.add(
      '${content.name} $path ${format.name} ${to.difference(from).inMinutes}',
    );
    return 120;
  }

  @override
  Future<DateTime?> oldest() async => DateTime(2026, 12, 3, 14, 32);
}

void main() {
  group('exportFileName', () {
    final now = DateTime(2026, 12, 10, 14, 32, 59);

    test('names the content and the moment', () {
      expect(
        exportFileName(ExportContent.processes, ExportFormat.csv, now: now),
        'glasstask-processes-2026-12-10_1432.csv',
      );
    });

    test('names the range of a history', () {
      expect(
        exportFileName(
          ExportContent.systemHistory,
          ExportFormat.json,
          now: now,
          from: now.subtract(const Duration(hours: 1)),
        ),
        'glasstask-system-history-2026-12-10_1332-1432.json',
      );
      expect(
        exportFileName(
          ExportContent.processHistory,
          ExportFormat.csv,
          now: now,
          from: DateTime(2026, 12, 3, 9, 5),
        ),
        'glasstask-process-history-2026-12-03_0905-2026-12-10_1432.csv',
      );
    });
  });

  group('export dialog', () {
    late FakeExporter exporter;
    final suggested = <String>[];
    String? chosen;

    setUp(() {
      exporter = FakeExporter();
      suggested.clear();
      chosen = '/home/me/out';
    });

    Future<void> open(
      WidgetTester tester, {
      ExportContent initial = ExportContent.processes,
      bool withProcesses = true,
    }) async {
      final all = [process(1, 'a'), process(2, 'b'), process(3, 'c')];
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showExportDialog(
                  context,
                  initial: initial,
                  processes: withProcesses ? () => all : null,
                  matching: withProcesses ? () => all.take(2).toList() : null,
                  exporter: exporter,
                  pickPath: (name, format) async {
                    suggested.add(name);
                    return chosen;
                  },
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
    }

    testWidgets('saves the process list and says where', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(suggested, ['glasstask-processes-2026-12-10_1432.csv']);
      // The extension is added when the dialog's name lacks it.
      expect(exporter.calls, ['processes /home/me/out.csv csv (1, 2, 3)']);
      expect(find.text('Exported 3 rows to out.csv.'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('only the matching processes, if asked', (tester) async {
      await open(tester);
      await tester.tap(find.text('Only the 2 processes that match the search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(exporter.calls.single, endsWith('(1, 2)'));
    });

    testWidgets('a history range as JSON', (tester) async {
      chosen = '/tmp/h.json';
      await open(tester, initial: ExportContent.processHistory);
      await tester.ensureVisible(find.text('JSON'));
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export-range')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last 24 hours').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(
        suggested.single,
        endsWith('2026-12-09_1432-2026-12-10_1432.json'),
      );
      expect(exporter.calls, ['processHistory /tmp/h.json json 1440']);
      expect(find.text('Exported 120 rows to h.json.'), findsOneWidget);
    });

    testWidgets('everything recorded starts at the oldest data', (
      tester,
    ) async {
      await open(tester, withProcesses: false);
      // Without a process list, the history is offered only.
      expect(find.byKey(const Key('export-processes')), findsNothing);
      await tester.tap(find.byKey(const Key('export-range')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everything recorded').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(exporter.calls.single, startsWith('systemHistory'));
      expect(exporter.calls.single, endsWith(' ${7 * 24 * 60}'));
    });

    testWidgets('cancelling the file dialog keeps the export open', (
      tester,
    ) async {
      chosen = null;
      await open(tester);
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(exporter.calls, isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('a failure is shown in the dialog', (tester) async {
      exporter.fail = Exception('disk full');
      await open(tester);
      await tester.tap(find.byKey(const Key('export-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export-error')), findsOneWidget);
      expect(find.textContaining('disk full'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('renders in German, narrow', (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        localizedApp(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showExportDialog(
                  context,
                  processes: () => [process(1, 'a')],
                  exporter: exporter,
                ),
                child: const Text('open'),
              ),
            ),
          ),
          locale: const Locale('de'),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Daten exportieren'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
