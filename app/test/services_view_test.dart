import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/model/services.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/startup_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'stable_controls.dart';
import 'startup_page_test.dart' show FakeStartup;

ServiceEntry service(
  String name,
  String display, {
  ServiceRunState state = ServiceRunState.running,
  ServiceStartKind start = ServiceStartKind.automatic,
  int? pid,
  String? description,
  bool user = false,
  bool canControl = true,
}) => ServiceEntry(
  name: name,
  displayName: display,
  description: description,
  state: state,
  startMode: start,
  pid: pid,
  userService: user,
  canControl: canControl,
);

class FakeServices implements ServiceSource {
  FakeServices(this.services, {this.unavailable});
  List<ServiceEntry> services;
  String? unavailable;
  ActionStatus result = ActionStatus.done;
  final commands = <String>[];
  int lists = 0;

  /// The state a service has after [control], as the real one would.
  ServiceRunState Function(ServiceCommand)? after;

  @override
  Future<ServiceList> list() async {
    lists++;
    return ServiceList(services: services, unavailable: unavailable);
  }

  @override
  Future<ActionOutcome> control(ServiceEntry s, ServiceCommand c) async {
    commands.add('${s.name} ${c.name}');
    if (result == ActionStatus.done && after != null) {
      services = [
        for (final x in services)
          x.name == s.name
              ? service(
                  x.name,
                  x.displayName,
                  state: after!(c),
                  start: x.startMode,
                  canControl: x.canControl,
                )
              : x,
      ];
    }
    return ActionOutcome(status: result);
  }
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late FakeServices source;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    source = FakeServices([
      service(
        'Spooler',
        'Print Spooler',
        pid: 812,
        description: 'Loads files to memory for later printing',
      ),
      service(
        'wuauserv',
        'Windows Update',
        state: ServiceRunState.stopped,
        start: ServiceStartKind.manual,
      ),
      service(
        'nginx.service',
        'nginx web server',
        state: ServiceRunState.failed,
        start: ServiceStartKind.disabled,
      ),
      service('sync.service', 'Sync', user: true, pid: 99),
    ]);
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(1200, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: StartupPage(
            controller: controller,
            source: FakeStartup(const []),
            serviceSource: source,
          ),
        ),
        locale: locale,
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    expect(source.lists, 0, reason: 'only read when its tab is shown');
    await tester.tap(
      find.text(locale.languageCode == 'de' ? 'Dienste' : 'Services'),
    );
    await tester.pumpAndSettle();
  }

  String count(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('services-count'))).data!;

  Future<void> menu(WidgetTester tester, String name, String item) async {
    await tester.tap(find.byKey(Key('service-menu-$name')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item).last);
    await tester.pumpAndSettle();
  }

  testWidgets('lists services with state, start mode and process', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(source.lists, 1);
    expect(count(tester), '4 of 4 services');
    expect(
      find.text('Spooler · PID 812 · Starts automatically'),
      findsOneWidget,
    );
    expect(
      find.text('Loads files to memory for later printing'),
      findsOneWidget,
    );
    expect(find.text('wuauserv · Starts when needed'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(
      find.text('sync.service · PID 99 · Starts automatically · Your session'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('services-need-admin')), findsNothing);
  });

  testWidgets('search and the running filter narrow the list', (tester) async {
    await pumpPage(tester);
    await tester.enterText(find.byKey(const Key('service-search')), 'print');
    await tester.pump();
    expect(count(tester), '1 of 4 services');
    expect(find.text('Print Spooler'), findsOneWidget);
    // The technical name and the description are searched as well.
    await tester.enterText(find.byKey(const Key('service-search')), 'wuau');
    await tester.pump();
    expect(find.text('Windows Update'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('service-search')), '');
    await tester.tap(find.text('Running'));
    await tester.pumpAndSettle();
    expect(count(tester), '2 of 4 services');
    expect(find.text('Windows Update'), findsNothing);

    await tester.enterText(find.byKey(const Key('service-search')), 'zzz');
    await tester.pump();
    expect(find.text('No service matches.'), findsOneWidget);
  });

  testWidgets('starting needs no confirmation and reads the state again', (
    tester,
  ) async {
    await pumpPage(tester);
    source.after = (_) => ServiceRunState.running;
    // Stop and restart don't apply to a stopped service.
    await tester.tap(find.byKey(const Key('service-menu-wuauserv')));
    await tester.pumpAndSettle();
    final stop = tester.widget<PopupMenuItem<Object?>>(
      find.ancestor(
        of: find.text('Stop'),
        matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
      ),
    );
    expect(stop.enabled, isFalse);
    await tester.tap(find.text('Start').last);
    await tester.pumpAndSettle();
    expect(source.commands, ['wuauserv start']);
    expect(find.text('Windows Update is starting.'), findsOneWidget);
    expect(source.lists, 2);
    expect(
      find.descendant(
        of: find.byKey(const Key('service-wuauserv')),
        matching: find.text('Running'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('stopping asks first', (tester) async {
    await pumpPage(tester);
    await menu(tester, 'Spooler', 'Stop');
    expect(find.byKey(const Key('service-confirm')), findsOneWidget);
    expect(find.text('Stop Print Spooler?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(source.commands, isEmpty);

    await menu(tester, 'Spooler', 'Restart');
    await tester.tap(find.byKey(const Key('service-confirm-button')));
    await tester.pumpAndSettle();
    expect(source.commands, ['Spooler restart']);
    expect(find.text('Print Spooler is restarting.'), findsOneWidget);
  });

  testWidgets('a refusal is explained', (tester) async {
    await pumpPage(tester);
    source.result = ActionStatus.accessDenied;
    await menu(tester, 'wuauserv', 'Start');
    expect(
      find.text(
        'Starting or stopping Windows Update needs administrator rights.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('without rights it says so once, not on every row', (
    tester,
  ) async {
    source.services = [
      for (final s in source.services)
        service(s.name, s.displayName, state: s.state, canControl: false),
    ];
    await pumpPage(tester);
    expect(find.byKey(const Key('services-need-admin')), findsOneWidget);
    expect(find.text('Changing it needs administrator rights'), findsNothing);

    // Mixed: only the rows that can't be changed say so.
    source.services = [service('a', 'A'), service('b', 'B', canControl: false)];
    await tester.tap(find.byKey(const Key('service-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('services-need-admin')), findsNothing);
    expect(find.text('Changing it needs administrator rights'), findsOneWidget);
  });

  testWidgets('a missing service manager is explained', (tester) async {
    source = FakeServices(const [], unavailable: 'no systemd');
    await pumpPage(tester);
    expect(find.byKey(const Key('services-unavailable')), findsOneWidget);
    expect(find.textContaining('no systemd'), findsOneWidget);
  });

  testWidgets('services that are starting are read again shortly', (
    tester,
  ) async {
    source.services = [service('a', 'A', state: ServiceRunState.starting)];
    await pumpPage(tester);
    expect(source.lists, 1);
    source.services = [service('a', 'A')];
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(source.lists, 2);
    await tester.pump(const Duration(seconds: 5));
    expect(source.lists, 2, reason: 'settled: no more reading');
  });

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
    expect(count(tester), '4 von 4 Diensten');
  });

  testWidgets('the filter stays in place (L1)', (tester) async {
    await pumpPage(tester);
    await expectStableSegments(
      tester,
      find.byKey(const Key('service-filter')),
      neighbours: [find.byKey(const Key('service-search'))],
    );
  });
}
