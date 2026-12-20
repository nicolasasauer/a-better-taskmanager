import 'dart:async';

import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/mcp.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/mcp_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_history.dart';
import 'helpers.dart';
import 'stable_controls.dart';

const _tools = [
  'system_overview',
  'list_processes',
  'process_details',
  'network_connections',
  'history',
  'processes_at',
  'events',
  'file_users',
  'startup_programs',
  'services',
  'storage_overview',
  'storage_folders',
  'storage_changes',
];

class FakeMcp implements McpSource {
  FakeMcp({
    this.access = McpAccessLevel.read,
    List<String>? disabled,
    this.serverPath,
  }) : disabled = disabled ?? [];

  McpAccessLevel access;
  List<String> disabled;
  String? serverPath;
  int saves = 0;
  Object? failWith;

  @override
  McpSettingsInfo load() => McpSettingsInfo(
    access: access,
    disabled: [...disabled],
    tools: _tools,
    serverPath: serverPath,
  );

  @override
  Future<void> save({
    required McpAccessLevel access,
    required List<String> disabled,
  }) async {
    saves++;
    if (failWith case final e?) throw e;
    this.access = access;
    this.disabled = [...disabled];
  }
}

void main() {
  Future<void> openDialog(
    WidgetTester tester,
    FakeMcp mcp, {
    Locale locale = const Locale('en'),
    Size size = const Size(1200, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showMcpDialog(context, mcp),
              child: const Text('open'),
            ),
          ),
        ),
        locale: locale,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('one access level, saved at once', (tester) async {
    final mcp = FakeMcp();
    await openDialog(tester, mcp);
    expect(find.text('13 of 13 allowed'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mcp-access-off')));
    await tester.pumpAndSettle();
    expect(mcp.access, McpAccessLevel.off);
    expect(mcp.saves, 1);
    expect(find.text('Off – assistants get no answer'), findsOneWidget);
    expect(find.text('Assistants get no answer.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('mcp-access-read')));
    await tester.pumpAndSettle();
    expect(mcp.access, McpAccessLevel.read);

    // Nothing changes anything yet: writing can't be chosen.
    await tester.tap(find.byKey(const Key('mcp-access-readWrite')));
    await tester.pumpAndSettle();
    expect(mcp.access, McpAccessLevel.read);
    expect(mcp.saves, 2);
  });

  testWidgets('off until allowed, with no setup to copy', (tester) async {
    await openDialog(
      tester,
      FakeMcp(access: McpAccessLevel.off, serverPath: 'tm-mcp.exe'),
    );
    expect(find.byKey(const Key('mcp-connect-after')), findsOneWidget);
    expect(find.byKey(const Key('mcp-copy-desktop')), findsNothing);
  });

  testWidgets('single commands are turned off in the collapsed list', (
    tester,
  ) async {
    final mcp = FakeMcp();
    await openDialog(tester, mcp);
    // Collapsed at first.
    expect(find.byKey(const Key('mcp-tool-process_details')), findsNothing);
    await tester.tap(find.byKey(const Key('mcp-commands')));
    await tester.pumpAndSettle();

    final details = find.byKey(const Key('mcp-tool-process_details'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(mcp.disabled, ['process_details']);
    expect(find.text('12 of 13 allowed'), findsOneWidget);

    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(mcp.disabled, isEmpty);

    // Off, the single switches can't be used.
    await tester.ensureVisible(find.byKey(const Key('mcp-access-off')));
    await tester.tap(find.byKey(const Key('mcp-access-off')));
    await tester.pumpAndSettle();
    final tile = tester.widget<SwitchListTile>(details);
    expect(tile.onChanged, isNull);
  });

  testWidgets('offers the configuration to copy, with the server path', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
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
    const path = r'C:\Apps\a-better-taskmanager\tm-mcp.exe';
    await openDialog(tester, FakeMcp(serverPath: path));

    final desktop = find.byKey(const Key('mcp-copy-desktop'));
    await tester.ensureVisible(desktop);
    await tester.tap(desktop);
    await tester.pump();
    // Backslashes are escaped: the snippet is valid JSON.
    expect(copied.single, contains(r'"command": "C:\\Apps\\a-better'));
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byIcon(Icons.check), findsNothing);

    await tester.tap(find.byKey(const Key('mcp-copy-code')));
    await tester.pump();
    expect(copied.last, 'claude mcp add glasstask -- "$path"');
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('says when this build has no server', (tester) async {
    await openDialog(tester, FakeMcp());
    expect(find.byKey(const Key('mcp-no-server')), findsOneWidget);
    expect(find.byKey(const Key('mcp-copy-desktop')), findsNothing);
  });

  testWidgets('a failed save is shown', (tester) async {
    final mcp = FakeMcp()..failWith = Exception('read-only folder');
    await openDialog(tester, mcp);
    await tester.tap(find.byKey(const Key('mcp-access-off')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mcp-error')), findsOneWidget);
    expect(find.textContaining('read-only folder'), findsOneWidget);
  });

  testWidgets('fits a phone-sized window in German', (tester) async {
    final mcp = FakeMcp(serverPath: '/opt/a-better-taskmanager/tm-mcp');
    await openDialog(
      tester,
      mcp,
      locale: const Locale('de'),
      size: const Size(360, 700),
    );
    await tester.ensureVisible(find.byKey(const Key('mcp-commands')));
    await tester.tap(find.byKey(const Key('mcp-commands')));
    await tester.pumpAndSettle();
    expect(find.text('Befehle'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('in the settings', () {
    late StreamController<SystemSample> stream;
    late MonitorController controller;

    setUp(() {
      stream = StreamController<SystemSample>();
      controller = MonitorController(stream.stream);
    });
    tearDown(() async {
      controller.dispose();
      unawaited(stream.close());
    });

    Future<void> openSettings(WidgetTester tester, McpSource? mcp) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        localizedApp(
          HomeShell(
            controller: controller,
            settings: AppSettings.inMemory(),
            history: FakeHistory(),
            sampleInterval: const Duration(milliseconds: 100),
            onSampleIntervalChanged: (_) {},
            mcpSource: mcp,
          ),
        ),
      );
      stream.add(sample(t: 1000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings')));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the state and opens the MCP settings', (tester) async {
      final mcp = FakeMcp(disabled: ['services']);
      await openSettings(tester, mcp);
      final entry = find.byKey(const Key('settings-mcp'));
      await tester.ensureVisible(entry);
      expect(find.text('Reading allowed · 12 of 13 commands'), findsOneWidget);

      await tester.tap(entry);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mcp-access-off')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mcp-close')));
      await tester.pumpAndSettle();
      // The summary follows the change.
      expect(find.text('Off – assistants get no answer'), findsOneWidget);
    });

    testWidgets('is not shown where there is no server (Android)', (
      tester,
    ) async {
      await openSettings(tester, null);
      expect(find.byKey(const Key('settings-mcp')), findsNothing);
    });
  });

  testWidgets('the access level stays in place (L1)', (tester) async {
    await openDialog(tester, FakeMcp());
    await expectStableSegments(tester, find.byKey(const Key('mcp-access')));
  });
}
