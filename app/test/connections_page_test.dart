import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/connections.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/table_sort.dart';
import 'package:a_better_taskmanager/src/rust/api/connections.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/connections_page.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'connections_test.dart' show conn;
import 'helpers.dart';
import 'stable_controls.dart';
import 'process_actions_test.dart' show FakeActions;

class FakeSource implements ConnectionSource {
  FakeSource(this.connections);
  List<ConnectionInfo> connections;
  int calls = 0;

  @override
  Future<List<ConnectionInfo>> list() async {
    calls++;
    return connections;
  }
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

  final source = FakeSource([
    conn(1, '10.0.0.2', 50000, remote: '93.184.216.34', remotePort: 443),
    conn(2, '0.0.0.0', 8080, state: NetState.listen),
    conn(null, '10.0.0.2', 40000, remote: '1.1.1.1', remotePort: 53),
  ]);

  Future<void> pumpPage(WidgetTester tester, {Locale? locale}) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ConnectionsPage(controller: controller, source: source),
        ),
        locale: locale ?? const Locale('en'),
      ),
    );
    stream.add(
      sample(t: 0, processes: [process(1, 'browser'), process(2, 'server')]),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists active connections with their process', (tester) async {
    await pumpPage(tester);
    expect(find.text('browser'), findsOneWidget);
    expect(find.text('93.184.216.34:443'), findsOneWidget);
    expect(find.text('Connected'), findsNWidgets(2));
    expect(find.text('server'), findsNothing, reason: 'listening is hidden');
    expect(find.text('2 connections'), findsOneWidget);
    // Another user's process: explained instead of left blank.
    expect(find.text('Unknown process'), findsOneWidget);
    final tooltip = tester.widget<Tooltip>(
      find.ancestor(
        of: find.text('Unknown process'),
        matching: find.byType(Tooltip),
      ),
    );
    expect(tooltip.message, contains('background service'));
  });

  testWidgets('filters listening ports and searches', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Listening'));
    await tester.pumpAndSettle();
    expect(find.text('server'), findsOneWidget);
    expect(find.text('0.0.0.0:8080'), findsOneWidget);
    expect(find.text('Listening'), findsNWidgets(2)); // segment + state
    // Who can reach the port, with an explaining tooltip.
    expect(find.text('Network'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('Network'), matching: find.byType(Tooltip)),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.public), findsOneWidget);

    await tester.tap(find.text('All'));
    await tester.enterText(find.byKey(const Key('connection-search')), '443');
    await tester.pumpAndSettle();
    expect(find.text('1 connection'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('connection-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No matching connections'), findsOneWidget);
  });

  testWidgets('sorts by the column clicked, again the other way round, and '
      'keeps it', (tester) async {
    final settings = AppSettings.inMemory();
    Future<void> pump() async {
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: ConnectionsPage(
              controller: controller,
              source: source,
              settings: settings,
            ),
          ),
        ),
      );
      stream.add(
        sample(t: 0, processes: [process(1, 'browser'), process(2, 'server')]),
      );
      await tester.pumpAndSettle();
    }

    // The y of each remote end, top first.
    List<String> remotes() {
      final shown = ['93.184.216.34:443', '1.1.1.1:53'];
      return shown.toList()..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
    }

    await pump();
    // By process at first; unknown owners last.
    expect(remotes(), ['93.184.216.34:443', '1.1.1.1:53']);
    expect(find.bySemanticsLabel('Name, sorted ascending'), findsOneWidget);
    await tester.tap(find.byKey(const Key('connection-sort-remote')));
    await tester.pumpAndSettle();
    expect(remotes(), ['1.1.1.1:53', '93.184.216.34:443'], reason: 'by value');
    expect(find.byIcon(Icons.arrow_upward), findsOneWidget);
    await tester.tap(find.byKey(const Key('connection-sort-remote')));
    await tester.pumpAndSettle();
    expect(remotes(), ['93.184.216.34:443', '1.1.1.1:53']);
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
    expect(
      settings.tableSort('connections'),
      const TableSort('remote', descending: true),
    );

    // Kept for the next time the page opens.
    await tester.pumpWidget(const SizedBox());
    await pump();
    expect(remotes(), ['93.184.216.34:443', '1.1.1.1:53']);
    expect(find.byIcon(Icons.arrow_downward), findsOneWidget);
  });

  testWidgets('sorting leaves the header in place (L1)', (tester) async {
    await pumpPage(tester);
    final label = find.text('Local address');
    final before = tester.getTopLeft(label);
    await tester.tap(find.byKey(const Key('connection-sort-local')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(label), before);
  });

  testWidgets('renders in German', (tester) async {
    await pumpPage(tester, locale: const Locale('de'));
    expect(find.text('Verbunden'), findsNWidgets(2));
    expect(find.text('Unbekannter Prozess'), findsOneWidget);
    expect(find.text('Gegenstelle'), findsOneWidget);
  });

  testWidgets('opens from the process menu, filtered to that process', (
    tester,
  ) async {
    final shellSource = FakeSource(source.connections);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          connectionSource: shellSource,
          processActions: FakeActions(),
        ),
      ),
    );
    stream.add(
      sample(t: 0, processes: [process(1, 'browser'), process(2, 'server')]),
    );
    await tester.pumpAndSettle();
    expect(shellSource.calls, 0, reason: 'no polling while hidden');

    await tester.tap(find.byIcon(Icons.list_alt_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('row-menu-p:1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('action-connections')));
    await tester.pumpAndSettle();

    expect(shellSource.calls, greaterThan(0));
    expect(find.text('Process: browser (1)'), findsOneWidget);
    expect(find.text('1 connection'), findsOneWidget);
    expect(find.text('Unknown process'), findsNothing);

    await tester.tap(find.byTooltip('Remove filter'));
    await tester.pumpAndSettle();
    expect(find.text('2 connections'), findsOneWidget);

    // Leaving the page stops polling.
    await tester.tap(find.byIcon(Icons.dashboard_outlined));
    await tester.pumpAndSettle();
    final calls = shellSource.calls;
    await tester.pump(const Duration(seconds: 5));
    expect(shellSource.calls, calls);
  });

  testWidgets('the toolbar fits every width, in German', (tester) async {
    for (final width in [400.0, 730.0, 900.0, 1100.0, 1300.0, 1600.0]) {
      tester.view.physicalSize = Size(width, 900);
      await pumpPage(tester, locale: const Locale('de'));
      expect(tester.takeException(), isNull, reason: 'at $width px');
    }
  });

  testWidgets('the filter stays in place (L1)', (tester) async {
    await pumpPage(tester);
    await expectStableSegments(
      tester,
      find.byKey(const Key('connection-filter')),
    );
  });
}
