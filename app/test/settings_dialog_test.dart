import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/history.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

/// 6 MB per hour of full detail, 2 MB per day of summaries.
class FakeHistory implements HistoryService {
  HistoryRetention? retention;
  int size = 3 << 20;
  int clears = 0;
  final events = <MonitorEvent>[];

  @override
  String? error;

  @override
  int estimateBytes(HistoryRetention r) =>
      (r.full.inMinutes * (6 << 20) / 60 + r.downsampled.inDays * (2 << 20))
          .round();

  @override
  Future<int?> sizeBytes() async => size;

  @override
  void setRetention(HistoryRetention r) => retention = r;

  @override
  Future<void> clear() async {
    clears++;
    size = 0;
  }

  @override
  void recordEvents(List<MonitorEvent> e) => events.addAll(e);
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late FakeHistory history;
  late AppSettings settings;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    history = FakeHistory();
    settings = AppSettings.inMemory();
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  Future<void> open(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(1200, 900),
  }) async {
    final view = tester.view;
    view.physicalSize = size;
    view.devicePixelRatio = 1;
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          settings: settings,
          history: history,
          sampleInterval: const Duration(milliseconds: 100),
          onSampleIntervalChanged: (_) {},
        ),
        locale: locale,
      ),
    );
    stream.add(sample(t: 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String field, String option) async {
    await tester.tap(find.byKey(Key(field)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('shows the expected size and what a change costs', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('1 hour (recommended)'), findsOneWidget);
    expect(find.text('7 days (recommended)'), findsOneWidget);
    expect(text(tester, 'history-estimate'), 'Expected size: about 20 MB');
    expect(text(tester, 'history-estimate-change'), 'Current setting');
    expect(text(tester, 'history-size'), 'Uses 3.0 MB on disk now');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('settings-save')))
          .onPressed,
      isNull,
      reason: 'nothing to save yet',
    );

    // The open list shows what each choice would need in total.
    await tester.tap(find.byKey(const Key('history-full')));
    await tester.pumpAndSettle();
    expect(find.text('about 50 MB'), findsOneWidget, reason: '6 hours');
    expect(find.text('about 158 MB'), findsOneWidget, reason: '24 hours');
    await tester.tap(find.text('6 hours').last);
    await tester.pumpAndSettle();
    expect(text(tester, 'history-estimate'), 'Expected size: about 50 MB');
    expect(text(tester, 'history-estimate-change'), '30 MB more than now');

    await choose(tester, 'history-downsampled', '1 day');
    expect(text(tester, 'history-estimate-change'), '18 MB more than now');

    await tester.tap(find.byKey(const Key('settings-save')));
    await tester.pumpAndSettle();
    const chosen = HistoryRetention(Duration(hours: 6), Duration(days: 1));
    expect(history.retention, chosen);
    expect(settings.historyRetention, chosen);
    expect(find.text('Settings'), findsNothing);
  });

  testWidgets('a shorter history shows the space it frees; cancel keeps it', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'history-full', '15 min');
    expect(text(tester, 'history-estimate-change'), '5 MB less than now');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(history.retention, isNull);
    expect(settings.historyRetention, HistoryRetention.recommended);
  });

  testWidgets('deleting the history asks first', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('history-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Delete the stored history?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(history.clears, 0);

    await tester.tap(find.byKey(const Key('history-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('history-delete-confirm')));
    await tester.pumpAndSettle();
    expect(history.clears, 1);
    expect(text(tester, 'history-size'), 'Uses 0 B on disk now');
  });

  testWidgets('says why when the history is not available', (tester) async {
    history.error = 'disk full';
    await open(tester);
    expect(text(tester, 'history-size'), 'History is not available: disk full');
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('history-delete')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('fits a narrow window in German', (tester) async {
    await open(tester, locale: const Locale('de'), size: const Size(360, 700));
    expect(tester.takeException(), isNull);
    expect(find.text('Einstellungen'), findsOneWidget);
    expect(find.text('1 Stunde (empfohlen)'), findsOneWidget);
    await choose(tester, 'history-full', '6 Stunden');
    expect(tester.takeException(), isNull);
    expect(text(tester, 'history-estimate-change'), '30 MB mehr als jetzt');
  });

  test('retention is stored and unknown values fall back', () {
    final store = MemorySettingsStore();
    final s = AppSettings(store);
    expect(s.historyRetention, HistoryRetention.recommended);
    s.historyRetention = const HistoryRetention(
      Duration(minutes: 15),
      Duration(days: 90),
    );
    expect(AppSettings(store).historyRetention.downsampled.inDays, 90);
    store.values['historyFullMinutes'] = '7';
    expect(AppSettings(store).historyRetention.full, const Duration(hours: 1));
  });

  test('detected events are handed on for storage', () async {
    final events = <MonitorEvent>[];
    final s = StreamController<SystemSample>();
    final c = MonitorController(s.stream, onEvents: events.addAll);
    final busy = [process(1, 'init'), process(2, 'MsMpEng.exe', cpu: 40)];
    s
      ..add(sample(t: 1000, processes: [process(1, 'init')]))
      ..add(sample(t: 2000, cpu: 40, processes: busy));
    await pumpEventQueue();
    expect(events.map((e) => e.kind), [EventKind.antivirusScan]);
    c.dispose();
    await s.close();
  });
}
