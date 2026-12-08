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
        CapabilitiesPage(source: source, windows: windows),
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
        'Not available · Needs the optional background service – planned, not available yet.',
      ),
      findsOne,
    );
    expect(find.text('Available'), findsOne);
    expect(find.byKey(const Key('cap-elevate-hint')), findsOne);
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

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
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
