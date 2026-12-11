import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/model/startup.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/startup_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'stable_controls.dart';
import 'process_actions_test.dart' show FakeActions;

StartupEntry entry(
  String id,
  String name, {
  String command = '',
  String? executable,
  StartupSourceKind source = StartupSourceKind.registry,
  StartupScopeKind scope = StartupScopeKind.user,
  bool enabled = true,
  bool canChange = true,
}) => StartupEntry(
  id: id,
  name: name,
  command: command,
  executable: executable,
  location: source == StartupSourceKind.registry ? r'HKCU\Run' : '/x/$id',
  source: source,
  scope: scope,
  enabled: enabled,
  canChange: canChange,
);

class FakeStartup implements StartupSource {
  FakeStartup(this.entries);
  List<StartupEntry> entries;
  ActionStatus result = ActionStatus.done;
  final changes = <String>[];
  int lists = 0;

  /// Completes [setEnabled]; when `null`, it completes at once.
  Completer<void>? gate;

  @override
  Future<List<StartupEntry>> list() async {
    lists++;
    return entries;
  }

  @override
  Future<ActionOutcome> setEnabled(StartupEntry e, bool enabled) async {
    changes.add('${e.id} $enabled');
    await gate?.future;
    if (result == ActionStatus.done) {
      entries = [
        for (final x in entries)
          x.id == e.id
              ? entry(
                  x.id,
                  x.name,
                  command: x.command,
                  executable: x.executable,
                  source: x.source,
                  scope: x.scope,
                  enabled: enabled,
                  canChange: x.canChange,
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
  late FakeStartup source;
  late FakeActions actions;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    actions = FakeActions();
    source = FakeStartup([
      entry(
        'chat',
        'Chat',
        command: '"/opt/chat/chat" --minimized',
        executable: '/opt/chat/chat',
      ),
      entry('sync', 'Sync', command: 'sync-daemon', enabled: false),
      entry(
        'vendor',
        'Vendor Updater',
        command: r'C:\Vendor\update.exe',
        scope: StartupScopeKind.allUsers,
        canChange: false,
      ),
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
            source: source,
            actions: actions,
          ),
        ),
        locale: locale,
      ),
    );
    stream.add(
      sample(
        t: 0,
        processes: [
          process(7, 'chat', exe: '/opt/chat/chat', memory: 100 << 20),
          process(8, 'chat', exe: '/opt/chat/chat', memory: 50 << 20),
          process(1, 'init', exe: '/sbin/init'),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  Switch switchOf(WidgetTester tester, String id) =>
      tester.widget<Switch>(find.byKey(Key('startup-switch-$id')));

  testWidgets('lists the programs with their state', (tester) async {
    await pumpPage(tester);
    expect(source.lists, 1);
    expect(
      tester.widget<Text>(find.byKey(const Key('startup-summary'))).data,
      '2 of 3 start automatically',
    );
    expect(switchOf(tester, 'chat').value, isTrue);
    expect(switchOf(tester, 'sync').value, isFalse);
    // Running instances are summed up.
    expect(find.text('Running now · 150 MB'), findsOneWidget);
    expect(find.text('Only you'), findsNWidgets(2));
    expect(find.text('All users'), findsOneWidget);
    // Not changeable: the switch is off-limits and says why.
    expect(switchOf(tester, 'vendor').onChanged, isNull);
    expect(find.text('Changing it needs administrator rights'), findsOneWidget);
  });

  testWidgets('switching keeps the row in place and confirms', (tester) async {
    await pumpPage(tester);
    final before = tester.getTopLeft(find.byKey(const Key('startup-chat')));
    source.gate = Completer();
    await tester.tap(find.byKey(const Key('startup-switch-chat')));
    await tester.pump();
    // Shown at once, but locked until the system confirms.
    expect(switchOf(tester, 'chat').value, isFalse);
    expect(switchOf(tester, 'chat').onChanged, isNull);
    source.gate!.complete();
    await tester.pumpAndSettle();
    expect(source.changes, ['chat false']);
    expect(find.text('Chat no longer starts by itself.'), findsOneWidget);
    expect(switchOf(tester, 'chat').value, isFalse);
    expect(switchOf(tester, 'chat').onChanged, isNotNull);
    expect(tester.getTopLeft(find.byKey(const Key('startup-chat'))), before);
    expect(
      tester.widget<Text>(find.byKey(const Key('startup-summary'))).data,
      '1 of 3 start automatically',
    );

    await tester.tap(find.byKey(const Key('startup-switch-sync')));
    await tester.pumpAndSettle();
    expect(find.text('Sync now starts with the computer.'), findsOneWidget);
  });

  testWidgets('a refused change is undone and explained', (tester) async {
    await pumpPage(tester);
    source.result = ActionStatus.accessDenied;
    await tester.tap(find.byKey(const Key('startup-switch-chat')));
    await tester.pumpAndSettle();
    expect(switchOf(tester, 'chat').value, isTrue);
    expect(
      find.text('Changing Chat needs administrator rights.'),
      findsOneWidget,
    );

    source.result = ActionStatus.gone;
    await tester.tap(find.byKey(const Key('startup-switch-chat')));
    await tester.pumpAndSettle();
    expect(find.text('Chat is no longer in the startup list.'), findsOneWidget);
  });

  testWidgets('the menu opens the location and copies the command', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpPage(tester);
    Future<void> choose(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('startup-chat')),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('Open file location');
    expect(actions.calls, ['reveal /opt/chat/chat']);
    await choose('Copy command');
    expect(copied, '"/opt/chat/chat" --minimized');
    expect(find.text('Command copied.'), findsOneWidget);
  });

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<Text>(find.byKey(const Key('startup-summary'))).data,
      '2 von 3 starten automatisch',
    );
    expect(find.text('Ändern erfordert Administratorrechte'), findsOneWidget);
  });

  testWidgets('an empty list says so', (tester) async {
    source.entries = [];
    await pumpPage(tester);
    expect(find.byKey(const Key('startup-empty')), findsOneWidget);
  });

  testWidgets('is read when shown in the navigation', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          startupSource: source,
        ),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    expect(source.lists, 0, reason: 'not while hidden');
    await tester.tap(find.byTooltip('Startup'));
    await tester.pumpAndSettle();
    expect(source.lists, 1);
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('"programs / services" stays in place (L1)', (tester) async {
    await pumpPage(tester);
    await expectStableSegments(tester, find.byKey(const Key('startup-tabs')));
  });
}
