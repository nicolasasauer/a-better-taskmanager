import 'dart:async';
import 'dart:io' show pid;

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/about.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

void main() {
  testWidgets('the app icon opens the version and a link to the source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    addTearDown(controller.dispose);
    final actions = FakeActions();
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          processActions: actions,
          packageInfo: () async => PackageInfo(
            appName: 'a_better_taskmanager',
            packageName: 'a_better_taskmanager',
            version: '1.4.2',
            buildNumber: '57',
          ),
        ),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();

    expect(find.byTooltip('About GlassTask'), findsOne);
    await tester.tap(find.byKey(const Key('about')));
    await tester.pumpAndSettle();
    expect(find.text('Version 1.4.2 (build 57)'), findsOne);
    expect(find.textContaining('MIT or Apache 2.0'), findsOne);

    await tester.tap(find.byKey(const Key('about-source')));
    expect(actions.calls, ['open $repositoryUrl']);
    await stream.close();
  });
  testWidgets('it says what GlassTask itself costs, service included', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          processActions: FakeActions(),
          packageInfo: () async => PackageInfo(
            appName: 'a_better_taskmanager',
            packageName: 'a_better_taskmanager',
            version: '1.4.2',
            buildNumber: '57',
          ),
        ),
      ),
    );
    for (var t = 0; t <= 60000; t += 1000) {
      stream.add(
        sample(
          t: t,
          processes: [
            process(pid, 'glasstask', cpu: t < 30000 ? 1 : 3, memory: 90 << 20),
            process(77, 'tm-agent.exe', cpu: 0.2, memory: 5 << 20, write: 2048),
          ],
        ),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about')));
    await tester.pumpAndSettle();

    expect(find.text('GlassTask on this computer'), findsOne);
    expect(
      find.descendant(
        of: find.byKey(const Key('footprint-app')),
        matching: find.textContaining('memory 90.0 MB'),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('footprint-agent')),
        matching: find.textContaining('CPU 0.2%'),
      ),
      findsOne,
    );
    expect(find.textContaining('Average over the last minute'), findsOne);
    await stream.close();
  });
}
