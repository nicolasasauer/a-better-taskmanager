import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/autostart.dart';
import 'package:a_better_taskmanager/src/model/events.dart';
import 'package:a_better_taskmanager/src/model/history.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';

class FakeAutostart implements AutostartSource {
  FakeAutostart(this.state);

  AutostartStatus state;
  Object? failWith;
  final changes = <bool>[];
  var opened = 0;

  @override
  Future<AutostartStatus> status() async => state;

  @override
  Future<AutostartStatus> setEnabled(bool enabled) async {
    changes.add(enabled);
    if (failWith case final e?) throw e;
    state = enabled ? AutostartStatus.enabled : AutostartStatus.disabled;
    return state;
  }

  @override
  Future<bool> openSystemSettings() async {
    opened++;
    return true;
  }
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
    ThemeMode? themeMode,
    ValueChanged<ThemeMode>? onThemeMode,
    AutostartSource? autostart,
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
          themeMode: themeMode,
          onThemeModeChanged: onThemeMode,
          autostartSource: autostart,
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

  testWidgets('appearance: back to following the system, applied at once', (
    tester,
  ) async {
    final chosen = <ThemeMode>[];
    await open(tester, themeMode: ThemeMode.dark, onThemeMode: chosen.add);
    final dark = find.text('Dark');
    expect(dark, findsOneWidget);
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(chosen, [ThemeMode.system]);
    // Nothing to save for it: it is already applied.
    final save = tester.widget<FilledButton>(
      find.byKey(const Key('settings-save')),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('appearance in German', (tester) async {
    await open(
      tester,
      locale: const Locale('de'),
      themeMode: ThemeMode.system,
      onThemeMode: (_) {},
    );
    expect(find.text('Darstellung'), findsOneWidget);
    expect(find.text('Dunkel'), findsOneWidget);
  });

  testWidgets('chart lines: the style is applied at once and stored', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Chart lines'), findsOneWidget);
    await tester.tap(find.text('Steps'));
    await tester.pumpAndSettle();
    expect(settings.chartLineStyle, ChartLineStyle.step);
  });

  testWidgets('chart lines in German, narrow', (tester) async {
    await open(tester, locale: const Locale('de'), size: const Size(360, 700));
    expect(tester.takeException(), isNull);
    expect(find.text('Diagrammlinien'), findsOneWidget);
    expect(find.text('Stufen'), findsOneWidget);
  });

  group('start at sign-in', () {
    final toggle = find.byKey(const Key('settings-autostart'));
    bool? value(WidgetTester tester) =>
        tester.widget<SwitchListTile>(toggle).value;
    void onWindows() {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    }

    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

    bool enabled(WidgetTester tester) =>
        tester.widget<SwitchListTile>(toggle).onChanged != null;

    testWidgets('switches on and off; nothing moves', (tester) async {
      onWindows();
      final source = FakeAutostart(AutostartStatus.disabled);
      await open(tester, autostart: source);
      expect(inDialog('Startup'), findsOneWidget);
      expect(find.text('Start with Windows'), findsOneWidget);
      expect(
        text(tester, 'settings-autostart-hint'),
        startsWith('Opens minimised when you sign in'),
      );
      expect(value(tester), isFalse);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(toggle);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(source.changes, [true]);
      expect(value(tester), isTrue);
      expect(tester.getTopLeft(toggle), before);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(source.changes, [true, false]);
      expect(value(tester), isFalse);
    });

    testWidgets('a failure moves the switch back and says why', (tester) async {
      final source = FakeAutostart(AutostartStatus.disabled)
        ..failWith = 'Access is denied.';
      await open(tester, autostart: source);
      expect(find.text('Start when I sign in'), findsOneWidget);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(value(tester), isFalse);
      expect(
        text(tester, 'settings-autostart-hint'),
        "Couldn't be changed: Access is denied.",
      );
      expect(enabled(tester), isTrue, reason: 'can be tried again');
    });

    testWidgets('switched off in Windows settings: only there', (tester) async {
      onWindows();
      final source = FakeAutostart(AutostartStatus.disabledInSystemSettings);
      await open(tester, autostart: source);
      expect(value(tester), isFalse);
      expect(enabled(tester), isFalse);
      expect(
        text(tester, 'settings-autostart-hint'),
        startsWith("Switched off in Windows' settings"),
      );
      final button = find.byKey(const Key('settings-autostart-open'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(source.opened, 1);

      // Switched on there; the app reads it again when it is back in front.
      source.state = AutostartStatus.enabled;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(value(tester), isTrue);
      expect(enabled(tester), isTrue);
      expect(find.byKey(const Key('settings-autostart-open')), findsNothing);
    });

    testWidgets('set by policy: shown, not changeable', (tester) async {
      await open(
        tester,
        autostart: FakeAutostart(AutostartStatus.enabledByPolicy),
      );
      expect(value(tester), isTrue);
      expect(enabled(tester), isFalse);
      expect(
        text(tester, 'settings-autostart-hint'),
        'Set by your administrator.',
      );
    });

    testWidgets('hidden where it is not possible', (tester) async {
      await open(tester, autostart: FakeAutostart(AutostartStatus.unsupported));
      expect(toggle, findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expect(toggle, findsNothing);
    });

    testWidgets('German', (tester) async {
      onWindows();
      await open(
        tester,
        locale: const Locale('de'),
        autostart: FakeAutostart(AutostartStatus.disabled),
      );
      expect(inDialog('Autostart'), findsOneWidget);
      expect(find.text('Mit Windows starten'), findsOneWidget);
    });
  });
}
