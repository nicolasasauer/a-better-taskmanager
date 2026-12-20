import 'dart:io';

import 'package:a_better_taskmanager/main.dart';
import 'package:a_better_taskmanager/src/rust/api/actions.dart';
import 'package:a_better_taskmanager/src/rust/api/connections.dart';
import 'package:a_better_taskmanager/src/rust/api/export.dart';
import 'package:a_better_taskmanager/src/rust/api/file_locks.dart';
import 'package:a_better_taskmanager/src/rust/api/history.dart';
import 'package:a_better_taskmanager/src/rust/api/icons.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/rust/api/process_details.dart';
import 'package:a_better_taskmanager/src/rust/api/services.dart';
import 'package:a_better_taskmanager/src/rust/api/agent.dart';
import 'package:a_better_taskmanager/src/rust/api/capabilities.dart';
import 'package:a_better_taskmanager/src/rust/api/startup.dart';
import 'package:a_better_taskmanager/src/rust/api/storage.dart';
import 'package:a_better_taskmanager/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => RustLib.init());

  testWidgets('shows live CPU usage collected by Rust', (tester) async {
    final interval = Duration(milliseconds: setSampleInterval(intervalMs: 100));
    await tester.pumpWidget(
      TaskManagerApp(
        samples: watchSystem(),
        initialSampleInterval: interval,
        setSampleInterval: (d) => Duration(
          milliseconds: setSampleInterval(intervalMs: d.inMilliseconds),
        ),
      ),
    );
    // Wait for the first samples to arrive from the Rust collector.
    for (
      var i = 0;
      i < 40 && find.byKey(const Key('stat-cpu')).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.byKey(const Key('stat-cpu')), findsOneWidget);
    expect(find.byKey(const Key('stat-processes')), findsOneWidget);

    // The process page lists this very process.
    await tester.tap(find.byIcon(Icons.list_alt_outlined));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(const Key('process-search')), '$pid');
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.descendant(
        of: find.byKey(const Key('process-list')),
        matching: find.text('$pid'),
      ),
      findsOneWidget,
    );
  });

  test('the process list includes this process with sane values', () async {
    final list = await watchSystem()
        .map((s) => s.processes)
        .firstWhere((p) => p != null);
    final self = list!.singleWhere((p) => p.pid == pid);
    expect(self.name, isNotEmpty);
    expect(self.memoryBytes, greaterThan(0));
    expect(self.cpuPercent, inInclusiveRange(0, 100));
    // How much of it is out of RAM is known on Linux and Windows.
    if (_fullSupport) expect(self.swapBytes, isNotNull);
    expect(list.length, greaterThan(5));
  });

  test('reads this process\'s command line for the search', () async {
    final list = await watchSystem()
        .map((s) => s.processes)
        .firstWhere((p) => p != null);
    final self = list!.singleWhere((p) => p.pid == pid);
    final infos = await processSearchInfo(
      processes: [
        ProcessKey(pid: self.pid, startTimeS: self.startTimeS),
        // A PID that was reused is left out.
        ProcessKey(pid: self.pid, startTimeS: self.startTimeS - 1),
      ],
    );
    expect(infos.single.pid, pid);
    expect(infos.single.commandLine, isNotEmpty);
  });

  test('exports the process list as CSV and JSON', () async {
    final dir = await Directory.systemTemp.createTemp('tm-export-');
    addTearDown(() => dir.delete(recursive: true));
    final list = await watchSystem()
        .map((s) => s.processes)
        .firstWhere((p) => p != null);
    final csv = '${dir.path}/p.csv';
    expect(
      await exportProcesses(
        path: csv,
        format: ExportFileFormat.csv,
        processes: list!,
      ),
      list.length,
    );
    final lines = File(csv).readAsLinesSync();
    expect(lines.first, startsWith('pid,parent_pid,name,cpu_percent,'));
    expect(lines, hasLength(list.length + 1));
    final json = '${dir.path}/p.json';
    await exportProcesses(
      path: json,
      format: ExportFileFormat.json,
      processes: list,
    );
    expect(File(json).readAsStringSync(), contains('"kind": "processes"'));
  });

  test('Rust clamps the sampling interval to its minimum', () {
    expect(minSampleIntervalMs(), 100);
    expect(setSampleInterval(intervalMs: 10), 100);
    expect(setSampleInterval(intervalMs: 500), 500);
    expect(sampleIntervalMs(), 500);
    setSampleInterval(intervalMs: 100);
  });

  test('Rust delivers samples at roughly 100 ms', () async {
    setSampleInterval(intervalMs: 100);
    final samples = await watchSystem().take(11).toList();
    final spanMs = samples.last.timestampMs - samples.first.timestampMs;
    // 10 intervals of 100 ms; allow generous slack for slow CI machines.
    expect(spanMs, inInclusiveRange(800, 2000));
    for (final s in samples) {
      expect(s.cpuTotal, inInclusiveRange(0, 100));
    }
  });

  test('ends a real process through the Rust core', () async {
    final child = Platform.isWindows
        ? await Process.start('powershell', [
            '-NoProfile',
            '-Command',
            'Start-Sleep -Seconds 60',
          ])
        : await Process.start('sleep', ['60']);
    // Find its start time in the process list, as the UI would.
    final list = await watchSystem()
        .map((s) => s.processes)
        .where((p) => p != null && p.any((q) => q.pid == child.pid))
        .first
        .timeout(const Duration(seconds: 10));
    final target = list!.singleWhere((p) => p.pid == child.pid);

    final wrongStart = await endProcess(
      pid: target.pid,
      startTimeS: target.startTimeS + 1000,
      tree: false,
    );
    expect(wrongStart.status, ActionStatus.changed);

    final outcome = await endProcess(
      pid: target.pid,
      startTimeS: target.startTimeS,
      tree: false,
    );
    expect(outcome.status, ActionStatus.done);
    await child.exitCode.timeout(const Duration(seconds: 10));
  });

  test('describes, suspends and pins a real process', () async {
    final child = Platform.isWindows
        ? await Process.start('powershell', [
            '-NoProfile',
            '-Command',
            'Start-Sleep -Seconds 60',
          ])
        : await Process.start('sleep', ['60']);
    final list = await watchSystem()
        .map((s) => s.processes)
        .where((p) => p != null && p.any((q) => q.pid == child.pid))
        .first
        .timeout(const Duration(seconds: 10));
    final target = list!.singleWhere((p) => p.pid == child.pid);
    final start = target.startTimeS;

    final result = await processInfo(pid: target.pid, startTimeS: start);
    expect(result.status, ActionStatus.done);
    final info = result.info!;
    expect(info.commandLine, isNotEmpty);
    if (_fullSupport) expect(info.threads, greaterThanOrEqualTo(1));
    expect(info.user, isNotEmpty);
    expect(info.parentPid, pid);
    if (Platform.isWindows) {
      expect(info.signature, FileSignature.valid);
      expect(info.company, contains('Microsoft'));
    }

    final threads = await processThreadCpus(pid: target.pid, startTimeS: start);
    if (Platform.isLinux) {
      expect(threads, isNotEmpty);
    } else {
      expect(threads, isNull);
    }

    final suspended = await suspendProcess(
      pid: target.pid,
      startTimeS: start,
      suspend: true,
    );
    expect(suspended.status, ActionStatus.done);
    final paused = await processInfo(pid: target.pid, startTimeS: start);
    expect(paused.info!.state, ProcessRunState.suspended);
    final resumed = await suspendProcess(
      pid: target.pid,
      startTimeS: start,
      suspend: false,
    );
    expect(resumed.status, ActionStatus.done);

    final cores = await processAffinity(pid: target.pid, startTimeS: start);
    if (!_fullSupport) {
      // macOS has no CPU affinity for processes.
      expect(cores, isNull);
      final refused = await setProcessAffinity(
        pid: target.pid,
        startTimeS: start,
        cpus: [0],
      );
      expect(refused.status, ActionStatus.unsupported);
      await endProcess(pid: target.pid, startTimeS: start, tree: false);
      await child.exitCode.timeout(const Duration(seconds: 10));
      return;
    }
    expect(cores, isNotEmpty);
    final pinned = await setProcessAffinity(
      pid: target.pid,
      startTimeS: start,
      cpus: [cores!.first],
    );
    expect(pinned.status, ActionStatus.done);
    expect(await processAffinity(pid: target.pid, startTimeS: start), [
      cores.first,
    ]);

    await endProcess(pid: target.pid, startTimeS: start, tree: false);
    await child.exitCode.timeout(const Duration(seconds: 10));
  });

  test('lists this app\'s own listening socket with its PID', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final all = await listConnections();
    if (!_fullSupport) {
      expect(all, isEmpty, reason: 'not implemented on this platform yet');
      return;
    }
    final own = all.where(
      (c) => c.protocol == NetProtocol.tcp && c.localPort == server.port,
    );
    expect(own, isNotEmpty);
    expect(own.first.state, NetState.listen);
    expect(own.first.pid, pid);
  });

  test('finds this app holding a file open', () async {
    final dir = await Directory.systemTemp.createTemp('tm-locks-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/held.txt')..writeAsStringSync('x');
    final handle = await file.open(mode: FileMode.append);
    if (!_fullSupport) {
      // Not implemented on this platform yet: an error, not a wrong answer.
      await expectLater(findFileUsers(path: file.path), throwsA(anything));
      await handle.close();
      return;
    }

    final held = await findFileUsers(path: file.path);
    expect(held.notFound, isFalse);
    expect(held.isFolder, isFalse);
    final own = held.users.where((u) => u.pid == pid);
    expect(own, hasLength(1));
    expect(own.single.uses, contains(FileUseKind.open));

    final inFolder = await findFileUsers(path: dir.path);
    expect(inFolder.isFolder, isTrue);
    expect(inFolder.users.map((u) => u.pid), contains(pid));

    await handle.close();
    final free = await findFileUsers(path: file.path);
    expect(free.users.map((u) => u.pid), isNot(contains(pid)));

    final missing = await findFileUsers(path: '${dir.path}/missing.txt');
    expect(missing.notFound, isTrue);
  });

  test('reads the startup programs', () async {
    final entries = await listStartupItems();
    expect(entries.map((e) => e.id).toSet(), hasLength(entries.length));
    final missing = await setStartupEnabled(
      id: Platform.isWindows ? 'hkcu-run|tm-missing' : 'tm-missing.desktop',
      enabled: false,
    );
    expect(missing.status, ActionStatus.gone);
  });

  test('reads the services, or says why it can\'t', () async {
    final list = await listServices();
    if (Platform.isWindows) {
      expect(list.unavailable, isNull);
      expect(
        list.services.where((s) => s.state == ServiceRunState.running),
        isNotEmpty,
      );
    } else {
      // Containers may have no systemd; then the reason is given.
      expect(list.services.isNotEmpty || list.unavailable != null, isTrue);
    }
    final missing = await controlService(
      name: 'tm-no-such-service${Platform.isWindows ? '' : '.service'}',
      userService: !Platform.isWindows,
      command: ServiceCommand.start,
    );
    expect(missing.status, isNot(ActionStatus.done));
  });

  test('checks what works on this computer', () async {
    final report = await readCapabilities();
    expect(report.entries, hasLength(CapabilityFeature.values.length));
    expect(report.entries.first.status, CapabilityStatus.available);
    // The test build doesn't ship the background service.
    expect(agentInfo().bundled, isFalse);
  });

  test('looks up program icons', () async {
    // Windows: every program has its own icon. Linux: only programs with a
    // desktop entry, which the test runner may not have.
    final own = await processIcon(
      name: 'a_better_taskmanager',
      exePath: Platform.resolvedExecutable,
    );
    if (Platform.isWindows) {
      expect(own, isNotNull);
      expect(String.fromCharCodes(own!.sublist(1, 4)), 'PNG');
    }
    expect(
      await processIcon(name: 'no-such-program', exePath: '/no/such/file'),
      isNull,
    );
  });

  test('analyses the space a folder takes', () async {
    final dir = await Directory.systemTemp.createTemp('tm-storage-');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/a.bin').writeAsBytesSync(List.filled(1000, 0));
    Directory('${dir.path}/big').createSync();
    File('${dir.path}/big/b.bin').writeAsBytesSync(List.filled(5000, 0));

    expect(await listVolumes(), isNotEmpty);
    final done = await startStorageScan(path: dir.path)
        .firstWhere((u) => u.kind != ScanUpdateKind.progress);
    expect(done.kind, ScanUpdateKind.done);
    expect(done.cancelled, isFalse);
    final root = storageFolder(generation: done.generation, id: 0)!;
    expect(root.size, 6000);
    expect(root.files, 2);
    expect(root.children.single.name, 'big');
    expect(storageLargestFiles(generation: done.generation).first.size, 5000);
    expect(storageFolder(generation: done.generation + 1, id: 0), isNull);

    // A temp folder holds nothing worth suggesting; an old result is refused.
    expect(await storageCleanup(generation: done.generation), isEmpty);
    expect(await storageCleanup(generation: done.generation + 1), isNull);
    final outdated = await storageClean(
      generation: done.generation + 1,
      index: 0,
    );
    expect(outdated.status, CleanStatus.outdated);
  });

  testWidgets('records the history on disk while sampling', (tester) async {
    final dir = await Directory.systemTemp.createTemp('tm-history-');
    // Close first: Windows can't delete a file that is still open.
    addTearDown(() async {
      await closeHistory();
      await dir.delete(recursive: true);
    });
    await openHistory(
      directory: dir.path,
      fullSeconds: 3600,
      downsampledSeconds: 7 * 24 * 3600,
    );
    expect(
      estimateHistoryBytes(fullSeconds: 3600, downsampledSeconds: 604800),
      greaterThan(BigInt.from(1 << 20)),
    );
    final subscription = watchSystem().listen((_) {});
    final file = File('${dir.path}/history.sqlite3');
    // Reading writes what is buffered; the first samples take a moment.
    final now = DateTime.now().millisecondsSinceEpoch;
    var points = <HistoryPointSample>[];
    for (var i = 0; i < 50 && points.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      points = await historyPoints(
        fromMs: now - 60000,
        toMs: DateTime.now().millisecondsSinceEpoch,
        maxPoints: 60,
      );
    }
    expect(file.existsSync(), isTrue);
    expect(await historySizeBytes(), greaterThan(BigInt.zero));
    expect(points, isNotEmpty);
    expect(points.first.memoryTotal, greaterThan(0));
    expect(await historyOldestMs(), isNotNull);
    await recordHistoryEvents(
      events: [HistoryEvent(timestampMs: now, kind: 'cpuSpike', percent: 95)],
    );
    // Events are written in the background; wait until one can be read.
    var stored = <HistoryEvent>[];
    for (var i = 0; i < 25 && stored.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      stored = await historyEvents(fromMs: now - 1, toMs: now + 1);
    }
    expect(stored.single.kind, 'cpuSpike');

    // The recorded range exports as a table per span and per process.
    final export = '${dir.path}/system.csv';
    final rows = await exportHistory(
      path: export,
      format: ExportFileFormat.csv,
      what: HistoryExport.system,
      fromMs: now - 60000,
      toMs: DateTime.now().millisecondsSinceEpoch,
    );
    expect(rows, greaterThan(0));
    expect(
      File(export).readAsLinesSync().first,
      startsWith('time_utc,timestamp_ms,cpu_avg_percent,'),
    );
    await exportHistory(
      path: '${dir.path}/processes.json',
      format: ExportFileFormat.json,
      what: HistoryExport.processes,
      fromMs: now - 60000,
      toMs: DateTime.now().millisecondsSinceEpoch,
    );
    expect(
      File('${dir.path}/processes.json').readAsStringSync(),
      contains('"kind": "process_history"'),
    );
    await clearHistory();
    await subscription.cancel();
  });

  testWidgets(
    'the mini view makes the real window small and gives it back',
    (tester) async {
      final interval = Duration(
        milliseconds: setSampleInterval(intervalMs: 100),
      );
      await tester.pumpWidget(
        TaskManagerApp(
          samples: watchSystem(),
          initialSampleInterval: interval,
          setSampleInterval: (d) => Duration(
            milliseconds: setSampleInterval(intervalMs: d.inMilliseconds),
          ),
        ),
      );
      Size windowSize() =>
          tester.view.physicalSize / tester.view.devicePixelRatio;
      // In the mini view once it has settled: while the window still moves,
      // the mini view shows but takes no clicks.
      bool mini() => find
          .byKey(const Key('mini-view-exit'))
          .hitTestable()
          .evaluate()
          .isNotEmpty;
      // Settled in the mini view, or the mini view gone (it fades out
      // while the window grows).
      bool settled(bool inMini) => inMini
          ? mini()
          : find.byKey(const Key('mini-view')).evaluate().isEmpty;
      // Waits for the window to take a size and the view to follow
      // (both are asynchronous; on Windows the window moves in steps).
      Future<void> until(
        bool Function(Size) done, {
        required bool inMini,
      }) async {
        for (
          var i = 0;
          i < 40 && !(done(windowSize()) && settled(inMini));
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      for (
        var i = 0;
        i < 40 && find.byKey(const Key('stat-cpu')).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      final full = windowSize();
      await tester.tap(find.byKey(const Key('mini-view-enter')));
      await until((s) => s.width < 400, inMini: true);
      expect(find.byKey(const Key('mini-view')), findsOneWidget);
      expect(windowSize().width, closeTo(244, 2));
      expect(windowSize().height, closeTo(134, 2));
      expect(find.byKey(const Key('mini-cpu')), findsOneWidget);

      await tester.tap(find.byKey(const Key('mini-view-exit')));
      await until((s) => s.width > 400, inMini: false);
      expect(find.byKey(const Key('mini-view')), findsNothing);
      expect(windowSize().width, closeTo(full.width, 2));
      expect(windowSize().height, closeTo(full.height, 2));
    },
    // Only the runners of Windows and Linux can change their window.
    skip: !_fullSupport,
  );
}

/// Linux and Windows have every collector; macOS only the portable ones.
final _fullSupport = Platform.isLinux || Platform.isWindows;
