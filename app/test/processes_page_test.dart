import 'dart:async';
import 'dart:convert';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/export.dart';
import 'package:a_better_taskmanager/src/model/process_columns.dart';
import 'package:a_better_taskmanager/src/model/process_search.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/process_icon.dart';
import 'package:a_better_taskmanager/src/ui/export_dialog.dart';
import 'package:a_better_taskmanager/src/ui/processes_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'export_test.dart' show FakeExporter;
import 'process_actions_test.dart' show FakeActions;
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
      .map((t) => t.data ?? t.textSpan?.toPlainText())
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
    ProcessSearchDetails? searchDetails,
    Exporter? exporter,
    ExportPathPicker? pickExportPath,
    ProcessActions? actions,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ProcessesPage(
            controller: controller,
            settings: settings,
            searchDetails:
                searchDetails ??
                ProcessSearchDetails(read: (_) async => const {}),
            exporter: exporter ?? const RustExporter(),
            pickExportPath: pickExportPath,
            actions: actions ?? const RustProcessActions(),
          ),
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

  testWidgets('keeps the order frozen while a row menu is open', (
    tester,
  ) async {
    await pumpPage(tester, actions: FakeActions());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final row = tester.getCenter(find.text('editor'));
    await mouse.moveTo(row);
    await tester.pump();
    // A right-click opens the menu, which covers the list.
    await tester.tapAt(row, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action-end')), findsOneWidget);

    stream.add(
      sample(
        t: 2000,
        processes: [..._list(editorCpu: 0.1), process(40, 'daemon', cpu: 90)],
      ),
    );
    await tester.pumpAndSettle();
    // Still in the order the user right-clicked in.
    expect(_rowNames(tester), ['editor', 'browser', 'shell', 'daemon']);
    expect(find.byKey(const Key('sorting-paused')), findsOneWidget);

    // Closed with the mouse back over the list: still frozen.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_rowNames(tester), ['editor', 'browser', 'shell', 'daemon']);

    // Away from the list: sorted again.
    await mouse.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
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

  testWidgets('the disk column says what it counts, the value how it splits', (
    tester,
  ) async {
    await pumpPage(tester);
    final header = find.ancestor(
      of: find.byKey(const Key('sort-disk')),
      matching: find.byType(Tooltip),
    );
    String message(Finder f) => tester.widget<Tooltip>(f.first).message!;
    expect(message(header), contains('read from and wrote to the drives'));
    final cell = find.ancestor(
      of: find.text('4.0 KB/s'),
      matching: find.byType(Tooltip),
    );
    expect(message(cell), 'Read – · Write 4.0 KB/s');

    // Windows without administrator rights: all I/O, and it says so.
    stream.add(sample(t: 2000, processes: _list(), processDiskAllIo: true));
    await tester.pumpAndSettle();
    expect(message(header), contains('network, pipes and devices too'));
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
        matching: find.byKey(const Key('process-icon-placeholder')),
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

  group('fuzzy search', () {
    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key('process-search')), text);
      await tester.pumpAndSettle();
    }

    String nameText(WidgetTester tester, String key) => tester
        .widget<Text>(find.byKey(Key('name-$key')))
        .textSpan!
        .toPlainText();

    /// The highlighted parts of a row's name.
    List<String> highlighted(WidgetTester tester, String key) {
      final span = tester.widget<Text>(find.byKey(Key('name-$key'))).textSpan!;
      final parts = <String>[];
      span.visitChildren((s) {
        if (s is TextSpan && s.style?.backgroundColor != null) {
          parts.add(s.text!);
        }
        return true;
      });
      return parts;
    }

    testWidgets('tolerates typos and highlights the match', (tester) async {
      await pumpPage(tester);
      await type(tester, 'edtior');
      expect(_rowNames(tester), ['editor']);
      expect(highlighted(tester, 'p:20'), ['editor']);

      await type(tester, 'bro');
      expect(highlighted(tester, 'p:10'), ['bro']);
    });

    testWidgets('keeps the order while typing', (tester) async {
      await pumpPage(tester);
      // Sorted by CPU, not by how well each name matches.
      await type(tester, 'r');
      expect(_rowNames(tester), ['editor', 'browser']);
      await type(tester, 'ro');
      expect(_rowNames(tester), ['browser']);
    });

    testWidgets('finds command line and publisher, and says so', (
      tester,
    ) async {
      final details = ProcessSearchDetails(
        read: (list) async => {
          for (final p in list)
            if (p.pid == 30)
              ProcessSearchDetails.keyOf(p): const SearchDetails(
                commandLine: '/bin/bash --rcfile /home/me/.bashrc',
                publisher: 'GNU Project',
              ),
        },
      );
      await pumpPage(tester, searchDetails: details);
      await type(tester, 'bashrc');
      expect(find.byKey(const Key('name-p:30')), findsOneWidget);
      expect(find.text('1 of 3 processes'), findsOneWidget);
      expect(nameText(tester, 'p:30'), contains('command line: '));
      expect(highlighted(tester, 'p:30'), ['bashrc']);

      await type(tester, 'gnu proj');
      expect(nameText(tester, 'p:30'), 'shell  ·  publisher: GNU Project');
    });

    testWidgets('Escape and the clear button empty the search', (tester) async {
      await pumpPage(tester);
      await type(tester, 'zzz');
      expect(find.text('No process matches “zzz”.'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_rowNames(tester), hasLength(3));

      await type(tester, 'shell');
      await tester.tap(find.byKey(const Key('process-search-clear')));
      await tester.pumpAndSettle();
      expect(_rowNames(tester), hasLength(3));
    });
  });

  group('columns', () {
    double x(WidgetTester tester, String key) =>
        tester.getCenter(find.byKey(Key(key))).dx;

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('process-columns')));
      await tester.pumpAndSettle();
    }

    testWidgets('can be switched on and off, and are remembered', (
      tester,
    ) async {
      final settings = AppSettings.inMemory();
      await pumpPage(tester, settings: settings);
      expect(find.byKey(const Key('sort-started')), findsNothing);

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('column-toggle-started')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('column-toggle-pid')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sort-started')), findsOneWidget);
      expect(find.byKey(const Key('sort-pid')), findsNothing);
      expect(settings.processColumns.isVisible(ProcessColumn.started), isTrue);

      // Sorting by a new column works.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sort-started')));
      await tester.pumpAndSettle();

      await openMenu(tester);
      await tester.tap(find.byKey(const Key('columns-reset')));
      await tester.pumpAndSettle();
      expect(settings.processColumns, ColumnLayout.defaults);
      expect(find.byKey(const Key('sort-pid')), findsOneWidget);
    });

    testWidgets('can be reordered', (tester) async {
      await pumpPage(tester);
      expect(x(tester, 'sort-pid'), lessThan(x(tester, 'sort-cpu')));
      await openMenu(tester);
      await tester.tap(find.byKey(const Key('column-left-cpu')));
      await tester.pumpAndSettle();
      expect(x(tester, 'sort-cpu'), lessThan(x(tester, 'sort-pid')));
    });

    testWidgets('say why a switched-on column is missing', (tester) async {
      await pumpPage(tester);
      await openMenu(tester);
      // No process reports GPU usage here.
      expect(
        find.descendant(
          of: find.byKey(const Key('column-gpu')),
          matching: find.text('No data on this computer'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a right-click on the header opens them', (tester) async {
      await pumpPage(tester);
      await tester.tap(
        find.byKey(const Key('sort-name')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('column-editor')), findsOneWidget);
    });

    testWidgets('the menu fits narrow windows, in German', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      addTearDown(tester.view.reset);
      await pumpPage(tester, locale: const Locale('de'));
      await openMenu(tester);
      expect(find.text('Standard wiederherstellen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('exports the list in its order', (tester) async {
    final exporter = FakeExporter();
    await pumpPage(
      tester,
      exporter: exporter,
      pickExportPath: (name, format) async => '/tmp/$name',
    );
    await tester.enterText(find.byKey(const Key('process-search')), 'shell');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('process-export')));
    await tester.pumpAndSettle();
    expect(
      find.text('Only the 1 processes that match the search'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('export-save')));
    await tester.pumpAndSettle();
    expect(exporter.calls.single, endsWith('csv (20, 10, 30)'));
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
