import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/window_mode.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

/// Records what the app asks of its window, and resizes the test's view
/// like the runner resizes the real one: at once, as on Linux, or, with
/// [animated], in steps the test takes itself, as on Windows.
class FakeWindowMode implements WindowMode {
  FakeWindowMode(this.view, {this.works = true, this.animated = false});

  final TestFlutterView view;
  final bool works;
  final bool animated;
  final calls = <String>[];
  Offset? openedAt;
  Size? _full;

  /// Where the full window's and the mini window's content areas are on
  /// the screen, when [animated].
  static final fullRect = Rect.fromLTWH(100, 100, 1200, 800);
  static final miniRect = Rect.fromLTWH(1500, 30, 244, 134);

  /// Holds back the end of [animate], while the test moves the window.
  Completer<void>? moving;

  @override
  Future<WindowChange?> enterMini(Size size, {Offset? position}) async {
    calls.add('enter');
    openedAt = position;
    if (!works) throw PlatformException(code: 'failed');
    _full = view.physicalSize;
    if (animated) return WindowChange(from: fullRect, to: miniRect);
    view.physicalSize = size;
    return const WindowChange();
  }

  @override
  Future<WindowChange> exitMini() async {
    calls.add('exit');
    if (animated) {
      return WindowChange(
        from: miniRect,
        to: fullRect,
        miniPosition: miniRect.topLeft,
      );
    }
    if (_full case final full?) view.physicalSize = full;
    return const WindowChange(miniPosition: Offset(1500, 30));
  }

  @override
  Future<void> animate() async {
    calls.add('animate');
    await moving?.future;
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

  testWidgets('the button\'s tooltip does not stay over the mini view', (
    tester,
  ) async {
    await show(tester);
    final button = find.byKey(const Key('mini-view-enter'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(button));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    const text = 'Mini view: a small window that stays on top of other apps';
    expect(find.text(text), findsOneWidget);

    await mouse.down(tester.getCenter(button));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mini-view')), findsOneWidget);
    // The tooltip is drawn in the app's overlay, so it would show even
    // though the full view is offstage: it must be gone, not half faded.
    expect(find.text(text, skipOffstage: false), findsNothing);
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
    expect(chart.top, greaterThanOrEqualTo(0), reason: '$chart');
    expect(chart.bottom, lessThanOrEqualTo(800), reason: '$chart');
    // The overview is shown, not the process list it started on.
    expect(page(), 0);
  });

  testWidgets('the window grows and shrinks around content that holds still', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mode = FakeWindowMode(tester.view, animated: true);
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
      ),
    );
    stream.add(sample(t: 1000, cpu: 37));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('mini-view-enter'));
    final atFull = tester.getTopLeft(button);
    final full = FakeWindowMode.fullRect, mini = FakeWindowMode.miniRect;

    // Halfway, the window is half way between both places and sizes.
    Future<Rect> halfway() async {
      final now = Rect.lerp(full, mini, 0.5)!;
      tester.view.physicalSize = now.size;
      await tester.pump();
      return now;
    }

    mode.moving = Completer();
    await tester.tap(button);
    await tester.pump();
    var now = await halfway();
    // The full view stays where the full window was on the screen, the
    // window only cuts it off ...
    expect(tester.getTopLeft(button), atFull + (full.topLeft - now.topLeft));
    // ... and the mini view is already where the mini window will be.
    expect(
      tester.getTopLeft(find.byKey(const Key('mini-view'))),
      mini.topLeft - now.topLeft,
    );
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = mini.size;
    mode.moving!.complete();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('mini-view'))), Offset.zero);
    expect(button.hitTestable(), findsNothing);

    // Back: the same, the other way round.
    mode.moving = Completer();
    await tester.tap(find.byKey(const Key('mini-view-exit')));
    await tester.pump();
    now = await halfway();
    expect(tester.getTopLeft(button), atFull + (full.topLeft - now.topLeft));
    tester.view.physicalSize = full.size;
    mode.moving!.complete();
    await tester.pumpAndSettle();
    expect(mode.calls, ['enter', 'animate', 'exit', 'animate']);
    expect(find.byKey(const Key('mini-view')), findsNothing);
    expect(tester.getTopLeft(button), atFull);
    expect(button.hitTestable(), findsOne);
    expect(settings.miniWindowPosition, mini.topLeft);
  });

  testWidgets('the overview scrolls only as far as the chart needs', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.byKey(const Key('mini-view-enter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mini-network')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final chart = tester.getRect(find.byKey(const Key('chart-network')));
    // Whole, at the bottom of the window, not scrolled up to the top with
    // empty space below.
    expect(chart.top, greaterThan(100), reason: '$chart');
    expect(chart.bottom, lessThanOrEqualTo(800), reason: '$chart');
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
