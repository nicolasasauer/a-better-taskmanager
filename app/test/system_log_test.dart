import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/system_log.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

/// A system log with the given entries; records what was asked.
class FakeSystemLog implements SystemLogSource {
  FakeSystemLog(
    this.entries, {
    this.access = SystemLogAccess.full,
    this.truncated = false,
    this.fails = false,
  });

  List<SystemLogEntry> entries;
  SystemLogAccess access;
  bool truncated;
  bool fails;
  final queries = <(int, int, SystemLogLevel)>[];

  @override
  Future<SystemLogResult> read({
    required int fromMs,
    required int toMs,
    required SystemLogLevel minLevel,
    required int limit,
  }) async {
    queries.add((fromMs, toMs, minLevel));
    if (fails) throw StateError('no log');
    return SystemLogResult(
      entries: [
        for (final e in entries)
          if (e.level.index <= minLevel.index &&
              e.timestampMs >= fromMs &&
              e.timestampMs <= toMs)
            e,
      ],
      truncated: truncated,
      access: access,
    );
  }
}

SystemLogEntry logEntry(
  int ms,
  String source,
  String message, {
  SystemLogLevel level = SystemLogLevel.error,
  int? eventId,
}) => SystemLogEntry(
  timestampMs: ms,
  level: level,
  source: source,
  eventId: eventId,
  channel: 'System',
  message: message,
);

void main() {
  group('feed', () {
    testWidgets('reads a span once and again when it or the filter changes', (
      tester,
    ) async {
      final source = FakeSystemLog([logEntry(1500, 'disk', 'bad block')]);
      final feed = SystemLogFeed(source);
      addTearDown(feed.dispose);
      feed.show(0, 60000, live: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(source.queries, [(0, 60000, SystemLogLevel.warning)]);
      expect(feed.entriesIn(0, 60000), hasLength(1));

      // A tiny move is not worth reading again.
      feed.show(100, 60100, live: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(source.queries, hasLength(1));

      feed.show(30000, 90000, live: false);
      await tester.pump(const Duration(milliseconds: 300));
      expect(source.queries.last, (30000, 90000, SystemLogLevel.warning));

      feed.filter = SystemLogFilter.errors;
      await tester.pump();
      expect(source.queries.last.$3, SystemLogLevel.error);
    });

    testWidgets('a failing read shows as no log', (tester) async {
      final feed = SystemLogFeed(FakeSystemLog(const [], fails: true));
      addTearDown(feed.dispose);
      feed.show(0, 1000, live: false, now: true);
      await tester.pump();
      expect(feed.result?.access, SystemLogAccess.unavailable);
    });
  });

  group('panel', () {
    late StreamController<SystemSample> stream;
    late MonitorController controller;

    setUp(() {
      stream = StreamController<SystemSample>();
      controller = MonitorController(stream.stream);
    });
    tearDown(() async {
      controller.dispose();
      await stream.close();
      TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
    });

    void size(Size s) {
      final view =
          TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
      view.physicalSize = s;
      view.devicePixelRatio = 1;
    }

    Widget shell(
      SystemLogSource log, {
      Locale locale = const Locale('en'),
      AppSettings? settings,
    }) => localizedApp(
      HomeShell(
        controller: controller,
        settings: settings,
        sampleInterval: const Duration(milliseconds: 100),
        onSampleIntervalChanged: (_) {},
        processActions: FakeActions(),
        systemLogSource: log,
      ),
      locale: locale,
    );

    Future<void> start(
      WidgetTester tester,
      SystemLogSource log, {
      Locale locale = const Locale('en'),
      AppSettings? settings,
    }) async {
      await tester.pumpWidget(shell(log, locale: locale, settings: settings));
      for (var t = 1000; t <= 20000; t += 1000) {
        stream.add(sample(t: t, cpu: t == 12000 ? 90 : 10));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Finder inLog(String text) => find.descendant(
      of: find.byKey(const Key('system-log')),
      matching: find.text(text),
    );

    testWidgets('lists the entries beside the charts on wide windows', (
      tester,
    ) async {
      size(const Size(1800, 1000));
      final log = FakeSystemLog([
        logEntry(12000, 'Netwtw10', 'Wi-Fi adapter reset', eventId: 5002),
        logEntry(
          15000,
          'disk',
          'The device has a bad block',
          level: SystemLogLevel.warning,
        ),
        logEntry(16000, 'Chatty', 'hello', level: SystemLogLevel.info),
      ]);
      await start(tester, log);

      final panel = tester.getRect(find.byKey(const Key('system-log')));
      final cpu = tester.getRect(find.byKey(const Key('chart-cpu')));
      expect(panel.left, greaterThan(cpu.right), reason: 'beside the charts');
      expect(inLog('Netwtw10'), findsOneWidget);
      expect(inLog('The device has a bad block'), findsOneWidget);
      expect(inLog('Chatty'), findsNothing, reason: 'information hidden');
      expect(inLog('2 entries'), findsOneWidget);
      // Newest first.
      expect(
        tester.getRect(inLog('disk')).top,
        lessThan(tester.getRect(inLog('Netwtw10')).top),
      );

      // All levels: also information.
      await tester.tap(find.byKey(const Key('system-log-all')));
      await tester.pumpAndSettle();
      expect(log.queries.last.$3, SystemLogLevel.info);
      expect(inLog('Chatty'), findsOneWidget);

      // A click shows the whole message with its event ID.
      await tester.tap(inLog('Wi-Fi adapter reset'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('system-log-details')),
          matching: find.text('Error · System · Event ID 5002'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('pointing at an entry marks its moment in every chart', (
      tester,
    ) async {
      size(const Size(1800, 1000));
      await start(
        tester,
        FakeSystemLog([logEntry(12000, 'Netwtw10', 'Wi-Fi adapter reset')]),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(inLog('Netwtw10')));
      await tester.pumpAndSettle();
      final charts = tester.widgetList<LiveAreaChart>(
        find.byType(LiveAreaChart),
      );
      expect(charts, isNotEmpty);
      for (final c in charts) {
        expect(c.highlightedMarkers, contains(12000));
      }
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<LiveAreaChart>(find.byType(LiveAreaChart))
            .first
            .highlightedMarkers,
        isNot(contains(12000)),
      );
    });

    testWidgets('pointing at a chart highlights the entries of that moment', (
      tester,
    ) async {
      size(const Size(1800, 1000));
      await start(
        tester,
        FakeSystemLog([
          logEntry(12000, 'Netwtw10', 'Wi-Fi adapter reset'),
          logEntry(3000, 'early', 'long before'),
        ]),
      );
      bool highlighted(String text) {
        final row = find.ancestor(
          of: inLog(text),
          matching: find.byType(Container),
        );
        return tester
            .widgetList<Container>(row)
            .any((c) => (c.decoration as BoxDecoration?)?.color != null);
      }

      expect(highlighted('Netwtw10'), isFalse);
      final chart = find.byKey(const Key('chart-cpu'));
      final cpu = tester.widget<LiveAreaChart>(
        find.descendant(of: chart, matching: find.byType(LiveAreaChart)),
      );
      expect(cpu.onHoverMoment, isNotNull);
      cpu.onHoverMoment!(12000);
      await tester.pumpAndSettle();
      expect(highlighted('Netwtw10'), isTrue);
      expect(highlighted('early'), isFalse);
      cpu.onHoverMoment!(null);
      await tester.pumpAndSettle();
      expect(highlighted('Netwtw10'), isFalse);
    });

    testWidgets('below the charts on narrow windows, in German', (
      tester,
    ) async {
      size(const Size(400, 900));
      final settings = AppSettings.inMemory();
      final log = FakeSystemLog([
        logEntry(12000, 'NetworkManager', 'Verbindung getrennt'),
      ], access: SystemLogAccess.userOnly);
      await start(tester, log, locale: const Locale('de'), settings: settings);
      final panel = find.byKey(const Key('system-log'));
      await tester.scrollUntilVisible(
        panel,
        300,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(inLog('Systemprotokoll'), findsOneWidget);
      expect(inLog('NetworkManager'), findsOneWidget);
      expect(find.byKey(const Key('system-log-notice')), findsOneWidget);
      // The filter is remembered.
      await tester.tap(find.byKey(const Key('system-log-errors')));
      await tester.pumpAndSettle();
      expect(settings.systemLogFilter, SystemLogFilter.errors);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says when there is no system log', (tester) async {
      size(const Size(1800, 1000));
      await start(
        tester,
        FakeSystemLog(const [], access: SystemLogAccess.unavailable),
      );
      expect(
        inLog('No system log can be read on this computer.'),
        findsOneWidget,
      );
    });
  });
}
