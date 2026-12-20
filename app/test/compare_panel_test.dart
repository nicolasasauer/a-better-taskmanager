import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/live_area_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

void main() {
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

  Widget shell({AppSettings? settings, Locale locale = const Locale('en')}) =>
      localizedApp(
        HomeShell(
          controller: controller,
          settings: settings,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          processActions: FakeActions(),
        ),
        locale: locale,
      );

  /// A minute of samples: "builder" busy, "editor" calm.
  void feed({int until = 60000}) {
    for (var t = 0; t <= until; t += 1000) {
      stream.add(
        sample(
          t: t,
          cpu: 40,
          processes: [
            process(1, 'builder', cpu: t > 30000 ? 60 : 5, memory: 300 << 20),
            process(2, 'editor', cpu: 3, memory: 800 << 20, read: 4096),
          ],
        ),
      );
    }
  }

  Future<void> openProcesses(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Processes'));
    await tester.pumpAndSettle();
  }

  /// Drags the process list's row of [name] into the comparison with the
  /// mouse.
  Future<void> dragIn(WidgetTester tester, String name) async {
    final row = find.ancestor(
      of: find.text(name),
      matching: find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('row-'),
      ),
    );
    final from = tester.getCenter(row.first);
    final to = tester.getCenter(find.byKey(const Key('compare-section')));
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(40, 0));
    await tester.pump();
    // While dragging, the comparison says where to drop.
    expect(find.byKey(const Key('compare-section')), findsOneWidget);
    await mouse.moveTo(to);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
  }

  testWidgets('processes dragged into the live panel are compared over '
      'time, and kept', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = AppSettings.inMemory();
    await tester.pumpWidget(shell(settings: settings));
    feed();
    await tester.pumpAndSettle();
    await openProcesses(tester);

    // Empty, it says how to fill it.
    expect(find.byKey(const Key('compare-empty')), findsOneWidget);
    final section = find.byKey(const Key('compare-section'));
    final before = tester.getRect(section);

    await dragIn(tester, 'builder');
    expect(controller.comparedApps.value, ['builder']);
    expect(find.byKey(const Key('compare-empty')), findsNothing);
    expect(find.byKey(const Key('compare-chart-cpu')), findsOneWidget);
    expect(find.byKey(const Key('compare-chart-memory')), findsOneWidget);
    expect(tester.getRect(section).top, before.top, reason: 'stays put');

    await dragIn(tester, 'editor');
    expect(controller.comparedApps.value, ['builder', 'editor']);
    // The same app twice is one line.
    await dragIn(tester, 'builder');
    expect(controller.comparedApps.value, ['builder', 'editor']);
    expect(settings.comparedApps, ['builder', 'editor']);

    // The disk as reading and writing apart, not added up.
    expect(find.byKey(const Key('compare-chart-diskRead')), findsOneWidget);
    expect(find.byKey(const Key('compare-chart-diskWrite')), findsOneWidget);
    expect(find.byKey(const Key('compare-chart-disk')), findsNothing);

    // Taken out with its button.
    await tester.tap(find.byKey(const Key('compare-remove-editor')));
    await tester.pumpAndSettle();
    expect(controller.comparedApps.value, ['builder']);
    expect(settings.comparedApps, ['builder']);
  });

  testWidgets('a click on a small chart opens it large; it holds still '
      'while the mouse is on it', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = AppSettings.inMemory()
      ..comparedApps = ['builder', 'editor'];
    await tester.pumpWidget(shell(settings: settings));
    feed();
    await tester.pumpAndSettle();
    await openProcesses(tester);

    await tester.tap(find.byKey(const Key('compare-chart-cpu')));
    await tester.pumpAndSettle();
    final cpu = find.byKey(const Key('compare-large-cpu'));
    expect(cpu, findsOneWidget);
    expect(find.byKey(const Key('compare-large-memory')), findsOneWidget);
    final chart = tester.widget<LiveAreaChart>(cpu);
    expect(chart.lines, hasLength(2));
    // Builder's line: 60 % after 30 s.
    expect(chart.lines.first.points.last.value, 60);
    expect(chart.endMs, 60000);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(cpu));
    await tester.pumpAndSettle();
    // The tooltip names both apps with their values.
    expect(find.text('builder'), findsWidgets);
    expect(find.textContaining('Holding still'), findsOneWidget);
    // The same moment is marked in every other chart at once.
    final memory = tester.widget<LiveAreaChart>(
      find.byKey(const Key('compare-large-memory')),
    );
    expect(memory.pointedMs!.value, isNotNull);
    expect(
      find.descendant(
        of: find.byKey(const Key('compare-large-memory')),
        matching: find.byKey(const Key('chart-pointed')),
      ),
      findsOneWidget,
    );
    for (var t = 61000; t <= 64000; t += 1000) {
      stream.add(sample(t: t, processes: [process(1, 'builder', cpu: 60)]));
    }
    await tester.pumpAndSettle();
    expect(tester.widget<LiveAreaChart>(cpu).endMs, 60000);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(tester.widget<LiveAreaChart>(cpu).endMs, 64000);

    // As in the overview: Ctrl + wheel zooms, the wheel moves back in
    // time, and down to now it follows now again.
    final wheel = TestPointer(2, PointerDeviceKind.mouse);
    final at = tester.getCenter(cpu);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(wheel.hover(at));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -50)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester.widget<LiveAreaChart>(cpu).window,
      lessThan(const Duration(minutes: 1)),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -50)));
    await tester.pumpAndSettle();
    expect(tester.widget<LiveAreaChart>(cpu).endMs, lessThan(64000));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 500)));
    }
    await tester.sendEventToBinding(wheel.removePointer());
    await tester.pumpAndSettle();
    expect(tester.widget<LiveAreaChart>(cpu).endMs, 64000);

    // A longer span; removing an app there removes it everywhere.
    await tester.tap(find.text('5 min'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LiveAreaChart>(cpu).window,
      const Duration(minutes: 5),
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('compare-chip-editor')),
        matching: find.byTooltip('Remove editor from the comparison'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.comparedApps.value, ['builder']);

    await tester.tap(find.byKey(const Key('compare-close')));
    await tester.pumpAndSettle();
    expect(cpu, findsNothing);
  });

  testWidgets('disk read and write are charted apart, on one scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = AppSettings.inMemory()
      ..comparedApps = ['builder', 'editor'];
    await tester.pumpWidget(shell(settings: settings));
    for (var t = 0; t <= 60000; t += 1000) {
      stream.add(
        sample(
          t: t,
          processes: [
            process(1, 'builder', write: 8 << 20),
            process(2, 'editor', read: 1 << 20),
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    await openProcesses(tester);
    await tester.tap(find.byKey(const Key('compare-chart-diskRead')));
    await tester.pumpAndSettle();
    final read = tester.widget<LiveAreaChart>(
      find.byKey(const Key('compare-large-diskRead')),
    );
    final write = tester.widget<LiveAreaChart>(
      find.byKey(const Key('compare-large-diskWrite')),
    );
    expect(find.text('Disk read'), findsWidgets);
    expect(find.text('Disk written'), findsWidgets);
    // Builder only writes, editor only reads.
    expect([for (final l in read.lines) l.points.last.value], [0, 1 << 20]);
    expect([for (final l in write.lines) l.points.last.value], [8 << 20, 0]);
    // Both end at the same value: the higher of the two.
    expect(read.ceiling(1024.0 * 1024), write.ceiling(8.0 * 1024 * 1024));
    expect(read.ceiling(1024.0 * 1024), greaterThanOrEqualTo(8 << 20));
  });

  testWidgets('the process menu adds and removes an app, also without '
      'the live panel', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(shell());
    feed();
    await tester.pumpAndSettle();
    await openProcesses(tester);
    expect(find.byKey(const Key('live-panel')), findsNothing);

    Future<void> menu() async {
      await tester.tap(find.text('builder'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
    }

    await menu();
    await tester.tap(find.byKey(const Key('action-compare')));
    await tester.pumpAndSettle();
    expect(controller.comparedApps.value, ['builder']);
    // The snack bar leads to the comparison.
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('compare-large-cpu')), findsOneWidget);
    await tester.tap(find.byKey(const Key('compare-close')));
    await tester.pumpAndSettle();

    await menu();
    expect(find.text('Remove from the comparison'), findsOneWidget);
    await tester.tap(find.byKey(const Key('action-compare')));
    await tester.pumpAndSettle();
    expect(controller.comparedApps.value, isEmpty);
  });

  testWidgets('holds at most six apps', (tester) async {
    for (var i = 0; i < MonitorController.maxComparedApps; i++) {
      expect(controller.addToCompare('app$i'), isTrue);
    }
    expect(controller.addToCompare('one more'), isFalse);
    expect(controller.addToCompare('APP0'), isTrue, reason: 'already in');
    expect(controller.comparedApps.value, hasLength(6));
  });

  testWidgets('the empty comparison shows only on the process list; '
      'German', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(shell(locale: const Locale('de')));
    feed();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Prozesse'));
    await tester.pumpAndSettle();
    expect(find.text('Vergleich'), findsOneWidget);
    expect(find.byKey(const Key('compare-empty')), findsOneWidget);
    await tester.tap(find.byTooltip('Verbindungen'));
    // The page waits for its connections: no settling.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('compare-section')), findsNothing);
  });
}
