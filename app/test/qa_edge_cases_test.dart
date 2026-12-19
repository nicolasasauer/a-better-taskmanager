// Edge cases from the QA pass of December 2026 (docs/qa-report-2026-12.md):
// the whole app fed with extreme samples, at several window sizes, in both
// languages and both themes. Any overflow or exception fails the test.
import 'dart:async';
import 'dart:typed_data';

import 'package:a_better_taskmanager/main.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const _tb = 1 << 40;

/// Names that tend to break layouts: very long, right-to-left, wide
/// characters, emoji, control-like and empty.
final _awkwardNames = [
  'a' * 300,
  'برنامج-عربي-طويل-جدا.exe',
  'עברית',
  '中文进程名称测试程序',
  '🔥🚀 emoji app',
  'with\ttab and  spaces',
  '',
  'C:\\Program Files\\Some Vendor\\${'Sub\\' * 30}app.exe',
];

List<ProcessSample> _manyProcesses(int count, {required int t}) => [
  for (var i = 0; i < count; i++)
    process(
      1000 + i,
      i < _awkwardNames.length ? _awkwardNames[i] : 'proc-${i % 400}',
      cpu: i == 0 ? 100 : (i % 7 == 0 ? 0 : (i % 100) / 10),
      memory: i == 1 ? 2 * _tb : i * 4096,
      read: i == 2 ? 5 * _tb : i,
      write: i == 3 ? 3 * _tb : 0,
      parent: i == 0 ? null : 1000 + (i ~/ 3),
      start: t ~/ 1000 - i,
    ),
];

SystemSample _extreme({
  required int t,
  required int cores,
  required int processes,
  double cpu = 100,
}) {
  final s = sample(
    t: t,
    cpu: cpu,
    used: 16 << 30,
    processes: _manyProcesses(processes, t: t),
    cores: [for (var i = 0; i < cores; i++) i.isEven ? 100.0 : 0.0],
  );
  return SystemSample(
    timestampMs: s.timestampMs,
    cpuTotal: s.cpuTotal,
    cpuPerCore: Float32List.fromList(s.cpuPerCore),
    memoryUsedBytes: s.memoryUsedBytes,
    memoryTotalBytes: s.memoryTotalBytes,
    // No swap at all.
    swapUsedBytes: 0,
    swapTotalBytes: 0,
    processCount: processes,
    processes: s.processes,
    // No paging, drive, network or GPU information.
    processDiskAllIo: false,
  );
}

void main() {
  late StreamController<SystemSample> stream;

  setUp(() => stream = StreamController<SystemSample>());
  tearDown(() => stream.close());

  Future<void> pumpApp(
    WidgetTester tester, {
    required Size size,
    required Locale locale,
    required ThemeMode theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localesTestValue = [locale];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpWidget(
      TaskManagerApp(
        samples: stream.stream,
        settings: AppSettings.inMemory()..themeMode = theme,
        initialSampleInterval: const Duration(seconds: 1),
        setSampleInterval: (d) => d,
      ),
    );
  }

  Future<void> feed(
    WidgetTester tester, {
    required int cores,
    required int processes,
    int from = 0,
    int count = 3,
  }) async {
    for (var i = 0; i < count; i++) {
      stream.add(
        _extreme(t: (from + i) * 1000, cores: cores, processes: processes),
      );
      await tester.pump(const Duration(seconds: 1));
    }
  }

  Future<void> openProcesses(WidgetTester tester) async {
    final icon = find.byIcon(Icons.list_alt_outlined);
    if (icon.evaluate().isNotEmpty) {
      await tester.tap(icon.first);
    } else {
      await tester.tap(find.byKey(const Key('nav-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.list_alt_outlined).last);
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  const sizes = {
    'phone': Size(360, 640),
    'small window': Size(800, 600),
    'full HD': Size(1920, 1080),
  };

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    for (final (locale, theme) in [
      (const Locale('en'), ThemeMode.light),
      (const Locale('de'), ThemeMode.dark),
    ]) {
      testWidgets('3000 awkward processes, 1 core, no swap/GPU – $name, '
          '${locale.languageCode}, ${theme.name}', (tester) async {
        await pumpApp(tester, size: size, locale: locale, theme: theme);
        await feed(tester, cores: 1, processes: 3000);
        expect(tester.takeException(), isNull);
        await openProcesses(tester);
        await feed(tester, cores: 1, processes: 3000, from: 3);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('process-list')), findsOneWidget);
      });
    }
  }

  testWidgets('128 cores at 0 and 100 % on the overview', (tester) async {
    await pumpApp(
      tester,
      size: const Size(1280, 800),
      locale: const Locale('en'),
      theme: ThemeMode.light,
    );
    await feed(tester, cores: 128, processes: 50);
    expect(tester.takeException(), isNull);
  });

  testWidgets('samples whose clock goes backwards don\'t break the charts', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(1280, 800),
      locale: const Locale('en'),
      theme: ThemeMode.light,
    );
    // An hour of time, then the clock is set back by half an hour, then a
    // jump of a day ahead.
    for (final t in [3600, 3601, 3602, 1800, 1801, 1802, 90000, 90001]) {
      stream.add(_extreme(t: t * 1000, cores: 4, processes: 20, cpu: 50));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(tester.takeException(), isNull);
    await openProcesses(tester);
    stream.add(_extreme(t: 10 * 1000, cores: 4, processes: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('every process ends at once, and new ones start', (tester) async {
    await pumpApp(
      tester,
      size: const Size(1280, 800),
      locale: const Locale('en'),
      theme: ThemeMode.light,
    );
    await openProcesses(tester);
    await feed(tester, cores: 4, processes: 500);
    stream.add(sample(t: 10000, processes: const []));
    await tester.pump(const Duration(seconds: 1));
    stream.add(sample(t: 11000, processes: [process(1, 'init')]));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('init'), findsWidgets);
  });

  testWidgets('a failing or slow file-activity check neither piles up nor '
      'throws', (tester) async {
    var calls = 0;
    var inFlight = 0;
    var most = 0;
    await tester.pumpWidget(
      TaskManagerApp(
        samples: stream.stream,
        settings: AppSettings.inMemory(),
        initialSampleInterval: const Duration(seconds: 1),
        setSampleInterval: (d) => d,
        fileActivity: () async {
          calls++;
          inFlight++;
          if (inFlight > most) most = inFlight;
          await Future<void>.delayed(const Duration(seconds: 7));
          inFlight--;
          if (calls.isOdd) throw StateError('the watcher went away');
          return [];
        },
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(tester.takeException(), isNull);
    expect(most, 1);
    expect(calls, greaterThan(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  });
}
