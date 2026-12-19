import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/window_mode.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

/// Records what the app asks of its window, and resizes the test's view
/// like the runner resizes the real one.
class FakeWindowMode implements WindowMode {
  FakeWindowMode(this.view, {this.works = true});

  final TestFlutterView view;
  final bool works;
  final calls = <String>[];
  Offset? openedAt;
  Size? _full;

  /// Holds back the end of [exitMini], like the window unfolding.
  Completer<void>? unfolding;

  @override
  Future<bool> enterMini(Size size, {Offset? position}) async {
    calls.add('enter');
    openedAt = position;
    if (!works) throw PlatformException(code: 'failed');
    _full = view.physicalSize;
    view.physicalSize = size;
    return true;
  }

  @override
  Future<Offset?> exitMini() async {
    calls.add('exit');
    await unfolding?.future;
    if (_full case final full?) view.physicalSize = full;
    return const Offset(1500, 30);
  }

  @override
  Future<void> startDrag() async => calls.add('drag');
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late AppSettings settings;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    settings = AppSettings.inMemory();
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
  });

  Future<FakeWindowMode> show(
    WidgetTester tester, {
    bool works = true,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mode = FakeWindowMode(tester.view, works: works);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          settings: settings,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          processActions: FakeActions(),
          windowMode: mode,
        ),
        locale: locale,
      ),
    );
    stream.add(
      sample(
        t: 1000,
        cpu: 37,
        gpus: [gpu('GPU 0')],
        networks: [adapter('eth0', down: 2 << 20, up: 1 << 19)],
      ),
    );
    await tester.pumpAndSettle();
    return mode;
  }

  testWidgets('no mini view button where the window cannot change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          settings: settings,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          processActions: FakeActions(),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('capabilities')), findsOneWidget);
    expect(find.byKey(const Key('mini-view-enter')), findsNothing);
  });

  testWidgets('the mini view shows the resources and returns', (tester) async {
    final mode = await show(tester);
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();

    expect(mode.calls, ['enter']);
    expect(mode.openedAt, isNull);
    expect(find.byKey(const Key('mini-view')), findsOneWidget);
    expect(tester.takeException(), isNull);
    for (final key in ['mini-cpu', 'mini-memory', 'mini-network']) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.text('37%'), findsOneWidget);
    // While the window changes size it can be briefly smaller: the view
    // is cut off then, not squeezed.
    tester.view.physicalSize = const Size(150, 60);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(244, 134);
    await tester.pump();
    // The full view is kept, not drawn.
    expect(
      find.byKey(const Key('mini-view-enter')).hitTestable(),
      findsNothing,
    );

    // Dragging moves the window.
    await tester.drag(find.byKey(const Key('mini-cpu')), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(mode.calls.last, 'drag');

    // A double-click on the title brings the full view back.
    final body = find.text('GlassTask');
    await tester.tap(body);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(body);
    await tester.pumpAndSettle();
    expect(mode.calls.last, 'exit');
    expect(find.byKey(const Key('mini-view')), findsNothing);
    expect(find.byKey(const Key('mini-view-enter')).hitTestable(), findsOne);
    // Next time it opens where it was.
    expect(settings.miniWindowPosition, const Offset(1500, 30));
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    expect(mode.openedAt, const Offset(1500, 30));
  });

  testWidgets('Escape and the corner button leave the mini view', (
    tester,
  ) async {
    final mode = await show(tester, locale: const Locale('de'));
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(mode.calls, ['enter', 'exit']);
    expect(find.byKey(const Key('mini-view')), findsNothing);

    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    // No hint text pops up over the mini view; screen readers still get
    // the button's name.
    expect(
      find.descendant(
        of: find.byKey(const Key('mini-view')),
        matching: find.byType(Tooltip),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Zurück zur vollen Ansicht'), findsOneWidget);
    await tester.tap(find.byKey(const Key('mini-view-exit')));
    await tester.pumpAndSettle();
    expect(mode.calls, ['enter', 'exit', 'enter', 'exit']);
  });

  testWidgets('a click on a resource opens its chart in the full view', (
    tester,
  ) async {
    final mode = await show(tester);
    // Start on another page: the click goes to the overview.
    await tester.tap(find.byKey(const Key('nav-1')));
    await tester.pump(const Duration(seconds: 1));
    int page() => tester
        .widget<IndexedStack>(
          find
              .ancestor(
                of: find.byKey(const Key('chart-memory'), skipOffstage: false),
                matching: find.byType(IndexedStack, skipOffstage: false),
              )
              .last,
        )
        .index!;
    expect(page(), 1);
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('mini-memory')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(mode.calls, ['enter', 'exit']);
    expect(find.byKey(const Key('mini-view')), findsNothing);
    expect(find.byKey(const Key('chart-memory')), findsOneWidget);
    final chart = tester.getRect(find.byKey(const Key('chart-memory')));
    expect(chart.top, lessThan(800), reason: '$chart');
    // The overview is shown, not the process list it started on.
    expect(page(), 0);
  });

  testWidgets('the full view shows while the window unfolds', (tester) async {
    final mode = await show(tester);
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    mode.unfolding = Completer();
    await tester.tap(find.byKey(const Key('mini-view-exit')));
    await tester.pump();
    // The growing window shows the full view at its full size, not the
    // mini view stretched.
    expect(find.byKey(const Key('mini-view')), findsNothing);
    expect(find.byKey(const Key('mini-view-enter')), findsOneWidget);
    expect(tester.takeException(), isNull);
    mode.unfolding!.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mini-view-enter')).hitTestable(), findsOne);
  });

  testWidgets('a window that cannot change keeps the full view', (
    tester,
  ) async {
    await show(tester, works: false);
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mini-view')), findsNothing);
    expect(find.byKey(const Key('mini-view-enter')).hitTestable(), findsOne);
  });

  test('the mini window position survives a restart', () {
    final store = MemorySettingsStore();
    AppSettings(store).miniWindowPosition = const Offset(-1200.4, 300);
    expect(AppSettings(store).miniWindowPosition, const Offset(-1200, 300));
    store.values['miniWindowPosition'] = 'garbage';
    expect(AppSettings(store).miniWindowPosition, isNull);
  });
}
