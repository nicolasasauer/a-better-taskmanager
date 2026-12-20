import 'dart:async';

import 'package:a_better_taskmanager/src/model/capabilities.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/capabilities_page.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

CapabilityEntry cap(
  CapabilityFeature feature,
  CapabilityStatus status, [
  CapabilityReason reason = CapabilityReason.none,
]) => CapabilityEntry(feature: feature, status: status, reason: reason);

/// A standard user on Linux.
CapabilityReport standardUser() => CapabilityReport(
  elevated: false,
  entries: [
    cap(CapabilityFeature.systemTotals, CapabilityStatus.available),
    cap(
      CapabilityFeature.connectionsPerProcess,
      CapabilityStatus.partial,
      CapabilityReason.ownProcessesOnly,
    ),
    cap(
      CapabilityFeature.endOtherProcesses,
      CapabilityStatus.missing,
      CapabilityReason.needsAdmin,
    ),
    cap(
      CapabilityFeature.bandwidthPerProcess,
      CapabilityStatus.missing,
      CapabilityReason.needsService,
    ),
  ],
);

class FakeCapabilities implements CapabilitySource {
  FakeCapabilities(this.report);

  CapabilityReport report;
  int reads = 0;
  Completer<void>? gate;
  AgentInfo agent = AgentInfo(state: AgentRunState.notInstalled, bundled: true);
  AgentActionStatus next = AgentActionStatus.done;
  final actions = <String>[];

  @override
  AgentInfo agentInfo() => agent;

  @override
  Future<AgentActionResult> installAgent() async {
    actions.add('install');
    if (next == AgentActionStatus.done) {
      agent = AgentInfo(
        state: AgentRunState.running,
        version: '0.1.0',
        bundled: true,
      );
    }
    return AgentActionResult(status: next, message: 'exit code 1');
  }

  @override
  Future<AgentActionResult> uninstallAgent() async {
    actions.add('uninstall');
    agent = AgentInfo(state: AgentRunState.notInstalled, bundled: true);
    return AgentActionResult(status: next);
  }

  @override
  Future<CapabilityReport> read() async {
    reads++;
    await gate?.future;
    return report;
  }
}

void main() {
  late FakeCapabilities source;

  setUp(() => source = FakeCapabilities(standardUser()));

  Future<void> pumpPage(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(1200, 900),
    bool windows = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        CapabilitiesPage(
          source: source,
          windows: windows,
          startDelay: Duration.zero,
        ),
        locale: locale,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says what works, partly works, and why', (tester) async {
    await pumpPage(tester);
    expect(find.text('1 available · 1 partly · 2 not available'), findsOne);
    expect(find.text('Running without root rights'), findsOne);
    expect(
      find.text(
        "Partly · Only for your own processes; other users' processes need root rights.",
      ),
      findsOne,
    );
    expect(find.text('Not available · Needs root rights.'), findsOne);
    expect(
      find.text(
        "Not available · Needs the optional background service, which isn't installed.",
      ),
      findsOne,
    );
    expect(find.text('Available'), findsOne);
    expect(find.byKey(const Key('cap-elevate-hint')), findsOne);
  });

  testWidgets('says which sensors work and why the others don\'t', (
    tester,
  ) async {
    source.report = CapabilityReport(
      elevated: false,
      entries: [
        cap(
          CapabilityFeature.temperatures,
          CapabilityStatus.partial,
          CapabilityReason.driverFreeOnly,
        ),
        cap(
          CapabilityFeature.fans,
          CapabilityStatus.missing,
          CapabilityReason.needsDriver,
        ),
        cap(CapabilityFeature.cpuClock, CapabilityStatus.available),
        cap(
          CapabilityFeature.battery,
          CapabilityStatus.missing,
          CapabilityReason.noBattery,
        ),
      ],
    );
    await pumpPage(tester, windows: true);
    expect(find.text('Temperatures (CPU, graphics card, drives)'), findsOne);
    expect(
      find.textContaining(
        'Partly · Only what Windows shares with every program',
      ),
      findsOne,
    );
    expect(find.text('Fan speeds'), findsOne);
    expect(
      find.textContaining(
        'Not available · Windows has no interface for these sensors, not '
        'even for programs with administrator rights.',
      ),
      findsOne,
    );
    expect(find.text('Current CPU clock per core'), findsOne);
    expect(find.text('Not available · No battery found.'), findsOne);
    // No hint to run as administrator: that wouldn't unlock them.
    expect(find.byKey(const Key('cap-elevate-hint')), findsNothing);

    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 1600),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Lüfterdrehzahlen'), findsOne);
    await tester.scrollUntilVisible(
      find.textContaining('Kein Akku gefunden.'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Kein Akku gefunden.'), findsOne);
  });

  testWidgets('speaks of administrator rights on Windows, in German', (
    tester,
  ) async {
    await pumpPage(tester, locale: const Locale('de'), windows: true);
    expect(find.text('Läuft ohne Administrator-Rechte'), findsOne);
    expect(
      find.text('Nicht verfügbar · Braucht Administrator-Rechte.'),
      findsOne,
    );
    expect(find.textContaining('Als Administrator ausführen'), findsOne);
  });

  testWidgets('no hint to elevate when already elevated', (tester) async {
    source.report = CapabilityReport(
      elevated: true,
      entries: [
        cap(
          CapabilityFeature.remoteAccess,
          CapabilityStatus.missing,
          CapabilityReason.needsService,
        ),
      ],
    );
    await pumpPage(tester, windows: true);
    expect(find.text('Running as administrator'), findsOne);
    expect(find.byKey(const Key('cap-elevate-hint')), findsNothing);
  });

  testWidgets('checks again on request, without jumping', (tester) async {
    await pumpPage(tester);
    final before = tester.getTopLeft(find.byKey(const Key('cap-rights')));
    source.gate = Completer();
    await tester.tap(find.byKey(const Key('cap-refresh')));
    await tester.pump();
    expect(source.reads, 2);
    expect(find.byType(LinearProgressIndicator), findsOne);
    expect(tester.getTopLeft(find.byKey(const Key('cap-rights'))), before);
    source.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('installs the background service and shows it running', (
    tester,
  ) async {
    await pumpPage(tester, windows: true);
    expect(find.text('Not installed'), findsOne);
    await tester.tap(find.byKey(const Key('agent-install')));
    await tester.pumpAndSettle();
    expect(source.actions, ['install']);
    expect(find.text('Running'), findsOne);
    expect(source.reads, 2, reason: 'checked again afterwards');
    expect(find.byKey(const Key('agent-install')), findsNothing);
    expect(find.byKey(const Key('agent-remove')), findsOne);
  });

  testWidgets('removing asks first; a declined prompt is explained', (
    tester,
  ) async {
    source.agent = AgentInfo(state: AgentRunState.stopped, bundled: true);
    await pumpPage(tester, locale: const Locale('de'));
    expect(find.text('Installiert, läuft aber nicht'), findsOne);
    await tester.tap(find.byKey(const Key('agent-remove')));
    await tester.pumpAndSettle();
    expect(find.text('Hintergrunddienst entfernen?'), findsOne);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(source.actions, isEmpty);

    source.next = AgentActionStatus.declined;
    await tester.tap(find.byKey(const Key('agent-install')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nichts geändert – die Anfrage nach mehr Rechten wurde abgelehnt.',
      ),
      findsOne,
    );
  });

  testWidgets('a build without the service says so', (tester) async {
    source.agent = AgentInfo(state: AgentRunState.notInstalled, bundled: false);
    await pumpPage(tester);
    expect(find.byKey(const Key('agent-not-bundled')), findsOne);
    final install = tester.widget<FilledButton>(
      find.byKey(const Key('agent-install')),
    );
    expect(install.onPressed, isNull);
  });

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.byKey(const Key('cap-summary')), 200);
    expect(
      find.text('1 verfügbar · 1 teilweise · 2 nicht verfügbar'),
      findsOne,
    );
  });

  testWidgets('opens from the app bar', (tester) async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    addTearDown(() async {
      controller.dispose();
      await stream.close();
    });
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          capabilitySource: source,
        ),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    expect(source.reads, 0, reason: 'only checked when opened');
    await tester.tap(find.byTooltip('What works on this computer'));
    await tester.pumpAndSettle();
    expect(source.reads, 1);
    expect(find.byKey(const Key('cap-summary')), findsOne);
  });
}
