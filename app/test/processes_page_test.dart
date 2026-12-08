import 'dart:async';
import 'dart:convert';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/process_icon.dart';
import 'package:a_better_taskmanager/src/ui/processes_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

List<ProcessSample> _list({double editorCpu = 50}) => [
  process(10, 'browser', cpu: 20, memory: 2 << 30, swap: 300 << 20),
  process(20, 'editor', cpu: editorCpu, memory: 1 << 30, write: 4096, swap: 0),
  process(30, 'shell', cpu: 1, memory: 8 << 20, swap: 1 << 20),
];

/// Names of the visible rows, top to bottom.
List<String> _rowNames(WidgetTester tester) {
  final names = {'browser', 'editor', 'shell', 'daemon'};
  final texts = tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(const Key('process-list')),
          matching: find.byType(Text),
        ),
      )
      .map((t) => t.data)
      .whereType<String>()
      .where(names.contains);
  return texts.toList();
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1200, 900);
    view.devicePixelRatio = 1;
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Locale? locale,
    AppSettings? settings,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ProcessesPage(controller: controller, settings: settings),
        ),
        locale: locale ?? const Locale('en'),
      ),
    );
    stream.add(sample(t: 1000, processes: _list()));
    await tester.pumpAndSettle();
  }

  testWidgets('lists processes sorted by CPU', (tester) async {
    await pumpPage(tester);
    expect(_rowNames(tester), ['editor', 'browser', 'shell']);
    expect(find.text('3 of 3 processes'), findsOneWidget);
    expect(find.text('4.0 KB/s'), findsOneWidget);
  });

  testWidgets('sorts by a column and toggles the direction', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('sort-memory')));
    await tester.pump();
    expect(_rowNames(tester), ['browser', 'editor', 'shell']);
    await tester.tap(find.byKey(const Key('sort-memory')));
    await tester.pump();
    expect(_rowNames(tester), ['shell', 'editor', 'browser']);
    await tester.tap(find.byKey(const Key('sort-name')));
    await tester.pump();
    expect(_rowNames(tester), ['browser', 'editor', 'shell']);
  });

  testWidgets('filters by search text', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byKey(const Key('process-search')), 'ed');
    await tester.pump();
    expect(_rowNames(tester), ['editor']);
    expect(find.text('1 of 3 processes'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('process-search')), 'zzz');
    await tester.pump();
    expect(find.text('No process matches “zzz”.'), findsOneWidget);
  });

  testWidgets('freezes the order while the pointer is over the list', (
    tester,
  ) async {
    await pumpPage(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byKey(const Key('process-list'))));
    await tester.pump();
    expect(find.byKey(const Key('sorting-paused')), findsOneWidget);

    // The editor drops to almost no CPU and a new process appears: the
    // known rows stay where they are, the new one is appended.
    stream.add(
      sample(
        t: 2000,
        processes: [..._list(editorCpu: 0.1), process(40, 'daemon', cpu: 90)],
      ),
    );
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['editor', 'browser', 'shell', 'daemon']);

    await mouse.moveTo(const Offset(5, 5));
    await tester.pump();
    expect(find.byKey(const Key('sorting-paused')), findsNothing);
    expect(_rowNames(tester), ['daemon', 'browser', 'shell', 'editor']);
  });

  testWidgets('shows a process tree that can be collapsed', (tester) async {
    await tester.pumpWidget(
      localizedApp(Scaffold(body: ProcessesPage(controller: controller))),
    );
    stream.add(
      sample(
        t: 1000,
        processes: [
          process(10, 'browser', cpu: 20),
          process(20, 'editor', cpu: 50, parent: 10, start: 1),
          process(30, 'shell', cpu: 1, parent: 10, start: 1),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tree'));
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['browser', 'editor', 'shell']);

    await tester.tap(find.byKey(const Key('toggle-p:10')));
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['browser']);
  });

  testWidgets('groups processes by application', (tester) async {
    await tester.pumpWidget(
      localizedApp(Scaffold(body: ProcessesPage(controller: controller))),
    );
    stream.add(
      sample(
        t: 1000,
        processes: [
          process(10, 'browser', cpu: 20, exe: '/opt/browser'),
          process(11, 'browser', cpu: 5, exe: '/opt/browser'),
          process(20, 'editor', cpu: 50),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apps'));
    await tester.pumpAndSettle();
    expect(find.text('browser (2)'), findsOneWidget);
    expect(find.text('25.0%'), findsOneWidget);
    expect(_rowNames(tester), ['editor']);

    await tester.tap(find.byKey(const Key('toggle-a:/opt/browser')));
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['editor', 'browser', 'browser']);
  });

  testWidgets('renders in German', (tester) async {
    await pumpPage(tester, locale: const Locale('de'));
    expect(find.text('3 von 3 Prozessen'), findsOneWidget);
    expect(find.text('4,0 KB/s'), findsOneWidget);
  });

  testWidgets('remembers the view and sort order', (tester) async {
    final settings = AppSettings.inMemory();
    await pumpPage(tester, settings: settings);
    await tester.tap(find.byKey(const Key('sort-memory')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('sort-memory')));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.account_tree));
    await tester.pumpAndSettle();
    expect(settings.sortKey, ProcessSortKey.memory);
    expect(settings.sortDescending, isFalse);
    expect(settings.processView, ProcessView.tree);

    await tester.pumpWidget(const SizedBox());
    await pumpPage(tester, settings: settings);
    expect(_rowNames(tester), ['shell', 'editor', 'browser']);
  });

  testWidgets('fits every width, in German', (tester) async {
    for (final width in [400.0, 730.0, 900.0, 1100.0, 1600.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpPage(tester, locale: const Locale('de'));
      expect(tester.takeException(), isNull, reason: 'at $width px');
    }
  });

  testWidgets('shows swapped memory where there is room, sortable', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('Swap'), findsOne);
    expect(find.text('300.0 MB'), findsOne);
    await tester.tap(find.byKey(const Key('sort-swap')));
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['browser', 'shell', 'editor']);

    tester.view.physicalSize = const Size(800, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sort-swap')), findsNothing);
  });

  testWidgets('on Windows, the column says what the figure is', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await pumpPage(tester, locale: const Locale('de'));
    expect(find.text('Nicht im RAM'), findsOne);
    expect(find.text('Swap'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('shows program icons, with a placeholder where there is none', (
    tester,
  ) async {
    // A 1×1 PNG.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
    final source = _FakeIcons({'/usr/bin/editor': png});
    final cache = ProcessIconCache(source);
    addTearDown(cache.dispose);
    await tester.pumpWidget(
      localizedApp(
        ProcessIconScope(
          cache: cache,
          child: Scaffold(body: ProcessesPage(controller: controller)),
        ),
      ),
    );
    stream.add(
      sample(
        t: 1000,
        processes: [
          process(10, 'browser', cpu: 20),
          process(20, 'editor', cpu: 50, exe: '/usr/bin/editor'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    Finder iconOf(String key) => find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byType(ProcessIcon),
    );
    final editor = iconOf('row-p:20');
    final browser = iconOf('row-p:10');
    expect(find.descendant(of: editor, matching: find.byType(Image)), findsOne);
    expect(
      find.descendant(
        of: browser,
        matching: find.byIcon(Icons.web_asset_outlined),
      ),
      findsOne,
    );
    expect(tester.getSize(editor), tester.getSize(browser));
    expect(
      source.asked,
      unorderedEquals(['browser|null', 'editor|/usr/bin/editor']),
    );

    // Asked once per program, however often the list updates.
    stream.add(
      sample(
        t: 2000,
        processes: [
          process(10, 'browser', cpu: 30),
          process(20, 'editor', cpu: 40, exe: '/usr/bin/editor'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(source.asked, hasLength(2));
  });
}

class _FakeIcons implements ProcessIconSource {
  _FakeIcons(this.icons);

  final Map<String, Uint8List> icons;
  final asked = <String>[];

  @override
  Future<Uint8List?> icon(String name, String? exePath) async {
    asked.add('$name|$exePath');
    return icons[exePath];
  }
}
