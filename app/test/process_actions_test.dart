import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/process_details_sheet.dart';
import 'package:a_better_taskmanager/src/ui/processes_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'stable_controls.dart';

class FakeActions implements ProcessActions {
  final calls = <String>[];
  ActionStatus result = ActionStatus.done;
  ProcessPriority current = ProcessPriority.normal;

  ActionOutcome get _outcome => ActionOutcome(status: result);

  @override
  Future<ActionOutcome> end(ProcessSample p, {bool tree = false}) async {
    calls.add('end ${p.pid}${tree ? ' tree' : ''}');
    return _outcome;
  }

  @override
  Future<ProcessPriority?> priority(ProcessSample p) async => current;

  @override
  Future<ActionOutcome> setPriority(
    ProcessSample p,
    ProcessPriority priority,
  ) async {
    calls.add('priority ${p.pid} ${priority.name}');
    return _outcome;
  }

  @override
  Future<ActionOutcome> reveal(String path) async {
    calls.add('reveal $path');
    return _outcome;
  }

  /// What [details] answers; `null` means a minimal record of the process.
  ProcessInfoResult? info;
  ProcessRunState state = ProcessRunState.running;
  List<int>? cores = [0, 1, 2, 3];

  @override
  Future<ProcessInfoResult> details(ProcessSample p) async =>
      info ??
      ProcessInfoResult(
        status: ActionStatus.done,
        info: ProcessInfo(
          pid: p.pid,
          parentPid: p.parentPid,
          name: p.name,
          exePath: p.exePath,
          commandLine: [p.exePath ?? p.name, '--flag'],
          workingDir: '/home/user',
          user: 'user',
          startTimeS: p.startTimeS,
          state: state,
          threads: 7,
          handles: 42,
          company: 'Example Corp',
          description: 'Example program',
          version: '1.2.3',
          signature: FileSignature.valid,
          signer: 'Example Corp',
        ),
      );

  @override
  Future<ActionOutcome> suspend(
    ProcessSample p, {
    required bool suspend,
  }) async {
    calls.add('${suspend ? 'suspend' : 'resume'} ${p.pid}');
    if (result == ActionStatus.done) {
      state = suspend ? ProcessRunState.suspended : ProcessRunState.running;
    }
    return _outcome;
  }

  @override
  Future<List<int>?> affinity(ProcessSample p) async => cores;

  @override
  Future<ActionOutcome> setAffinity(ProcessSample p, List<int> cpus) async {
    calls.add('affinity ${p.pid} ${cpus.join(',')}');
    return _outcome;
  }

  @override
  Future<ActionOutcome> openUrl(String url) async {
    calls.add('open $url');
    return _outcome;
  }

  /// Readings [threadCpus] answers one after another; the last one repeats.
  /// Empty means the system doesn't tell (Windows).
  List<List<ThreadCpuSample>> threadReadings = [];

  /// How long [threadCpus] takes (a machine under full load).
  Duration threadDelay = Duration.zero;
  int threadCallsInFlight = 0;
  int mostThreadCallsInFlight = 0;

  @override
  Future<List<ThreadCpuSample>?> threadCpus(ProcessSample p) async {
    if (threadReadings.isEmpty) return null;
    threadCallsInFlight++;
    if (threadCallsInFlight > mostThreadCallsInFlight) {
      mostThreadCallsInFlight = threadCallsInFlight;
    }
    if (threadDelay > Duration.zero) await Future<void>.delayed(threadDelay);
    threadCallsInFlight--;
    return threadReadings.length > 1
        ? threadReadings.removeAt(0)
        : threadReadings.single;
  }
}

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late FakeActions actions;

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1200, 900);
    view.devicePixelRatio = 1;
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    actions = FakeActions();
  });
  tearDown(() async {
    controller.dispose();
    await stream.close();
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.first.reset();
  });

  Future<void> pumpPage(
    WidgetTester tester,
    List<ProcessSample> processes,
  ) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ProcessesPage(controller: controller, actions: actions),
        ),
      ),
    );
    stream.add(sample(t: 1000, processes: processes));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key('row-menu-$key')));
    await tester.pumpAndSettle();
  }

  testWidgets('ends a process only after confirmation', (tester) async {
    await pumpPage(tester, [process(20, 'editor', exe: '/usr/bin/editor')]);

    await openMenu(tester, 'p:20');
    await tester.tap(find.byKey(const Key('action-end')));
    await tester.pumpAndSettle();
    expect(find.text('End “editor” (PID 20)?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(actions.calls, isEmpty);

    await openMenu(tester, 'p:20');
    await tester.tap(find.byKey(const Key('action-end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 20']);
    expect(find.text('Ended editor.'), findsOneWidget);
  });

  testWidgets('offers the process tree when there are children', (
    tester,
  ) async {
    await pumpPage(tester, [
      process(10, 'shell'),
      process(11, 'build', parent: 10, start: 1),
      process(12, 'test', parent: 11, start: 2),
    ]);
    await openMenu(tester, 'p:12');
    expect(find.byKey(const Key('action-end-tree')), findsNothing);
    await tester.tapAt(const Offset(5, 5)); // close the menu
    await tester.pumpAndSettle();

    await openMenu(tester, 'p:10');
    await tester.tap(find.byKey(const Key('action-end-tree')));
    await tester.pumpAndSettle();
    expect(find.text('This also ends 2 processes it started.'), findsOneWidget);
    expect(find.text('End “shell” (PID 10)?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 10 tree']);
    expect(
      find.text('Ended shell and the processes it started.'),
      findsOneWidget,
    );
  });

  testWidgets('warns before ending a system process', (tester) async {
    await pumpPage(tester, [process(600, 'csrss.exe')]);
    await openMenu(tester, 'p:600');
    await tester.tap(find.byKey(const Key('action-end')));
    await tester.pumpAndSettle();
    expect(find.textContaining('essential system process'), findsOneWidget);
  });

  testWidgets('explains a refusal', (tester) async {
    actions.result = ActionStatus.accessDenied;
    await pumpPage(tester, [process(20, 'editor')]);
    await openMenu(tester, 'p:20');
    await tester.tap(find.byKey(const Key('action-end')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Access to editor was denied'), findsOneWidget);
  });

  testWidgets('shows and changes the priority', (tester) async {
    actions.current = ProcessPriority.aboveNormal;
    await pumpPage(tester, [process(20, 'editor')]);
    await openMenu(tester, 'p:20');
    final checked = tester.widget<CheckedPopupMenuItem<Object>>(
      find.byKey(const Key('priority-aboveNormal')),
    );
    expect(checked.checked, isTrue);
    await tester.tap(find.byKey(const Key('priority-belowNormal')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['priority 20 belowNormal']);
    expect(
      find.text('Priority of editor set to “Below normal”.'),
      findsOneWidget,
    );
  });

  testWidgets('opens the menu with a right click', (tester) async {
    await pumpPage(tester, [process(20, 'editor', exe: '/usr/bin/editor')]);
    await tester.tap(find.text('editor'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('action-reveal')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['reveal /usr/bin/editor']);
  });

  testWidgets('ends the selected process with the Delete key', (tester) async {
    await pumpPage(tester, [process(20, 'editor'), process(30, 'shell')]);
    await tester.tap(find.text('shell'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('End “shell” (PID 30)?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 30']);
  });

  testWidgets('selects with the keyboard alone: Down from the search, '
      'arrows, Delete, Enter', (tester) async {
    await pumpPage(tester, [
      process(20, 'editor', cpu: 9),
      process(30, 'shell', cpu: 5),
      process(40, 'daemon', cpu: 1),
    ]);
    await tester.tap(find.byKey(const Key('process-search')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    // The first row is selected, and the list has the focus.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // stays last
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('End “shell” (PID 30)?'), findsOneWidget);
    // Enter alone takes the safe default: Cancel.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(actions.calls, isEmpty);
    // Still selected; Tab on to "End process", then Enter.
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 30']);
  });

  testWidgets('ends all processes of an app group', (tester) async {
    await pumpPage(tester, [
      process(10, 'browser', exe: '/opt/browser'),
      process(11, 'browser', exe: '/opt/browser'),
    ]);
    await tester.tap(find.text('Apps'));
    await tester.pumpAndSettle();
    await openMenu(tester, 'a:/opt/browser');
    await tester.tap(find.text('End all 2 processes'));
    await tester.pumpAndSettle();
    expect(find.text('End all 2 “browser” processes?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 10', 'end 11']);
    expect(find.text('Ended 2 processes.'), findsOneWidget);
  });

  group('details', () {
    Future<void> openDetails(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on double-click and shows what the system says', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1400);
      await pumpPage(tester, [
        process(1, 'init'),
        process(20, 'editor', exe: '/usr/bin/editor', parent: 1, cpu: 12),
      ]);
      await openDetails(tester, 'editor');
      expect(find.byType(ProcessDetailsSheet), findsOneWidget);
      expect(find.text('PID 20 · Running'), findsOneWidget);
      expect(find.text('/usr/bin/editor --flag'), findsOneWidget);
      expect(find.text('/home/user'), findsOneWidget);
      expect(find.text('init (PID 1)'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('Open files'), findsOneWidget);
      // The Windows-only rows are left out elsewhere.
      expect(find.text('Signature'), findsNothing);

      await tester.tap(find.byKey(const Key('details-close')));
      await tester.pumpAndSettle();
      expect(find.byType(ProcessDetailsSheet), findsNothing);
    });

    testWidgets('a single click only selects', (tester) async {
      await pumpPage(tester, [process(20, 'editor')]);
      await tester.tap(find.text('editor'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('editor'));
      await tester.pumpAndSettle();
      expect(find.byType(ProcessDetailsSheet), findsNothing);
    });

    testWidgets('opens from the menu and with Enter', (tester) async {
      await pumpPage(tester, [process(20, 'editor')]);
      await openMenu(tester, 'p:20');
      await tester.tap(find.byKey(const Key('action-details')));
      await tester.pumpAndSettle();
      expect(find.byType(ProcessDetailsSheet), findsOneWidget);
      await tester.tap(find.byKey(const Key('details-close')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('editor'));
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ProcessDetailsSheet), findsOneWidget);
    });

    testWidgets('shows publisher and signature on Windows', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1200, 1400);
      try {
        await pumpPage(tester, [process(20, 'editor.exe')]);
        await openDetails(tester, 'editor.exe');
        expect(find.text('Signed by Example Corp'), findsOneWidget);
        expect(find.text('Example program'), findsOneWidget);
        expect(find.text('1.2.3'), findsOneWidget);
        expect(find.text('Handles'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('says which values are not readable', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      actions.info = const ProcessInfoResult(
        status: ActionStatus.done,
        info: ProcessInfo(
          pid: 20,
          name: 'daemon',
          commandLine: [],
          startTimeS: 0,
          state: ProcessRunState.sleeping,
          signature: FileSignature.unknown,
        ),
      );
      await pumpPage(tester, [process(20, 'daemon')]);
      await openDetails(tester, 'daemon');
      expect(find.text('Not readable'), findsNWidgets(6));
    });

    testWidgets('suspends and resumes', (tester) async {
      await pumpPage(tester, [process(20, 'editor')]);
      await openDetails(tester, 'editor');
      await tester.tap(find.byKey(const Key('details-suspend')));
      await tester.pumpAndSettle();
      expect(actions.calls, ['suspend 20']);
      expect(find.text('editor is suspended.'), findsOneWidget);
      expect(find.text('PID 20 · Suspended'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);

      await tester.tap(find.byKey(const Key('details-suspend')));
      await tester.pumpAndSettle();
      expect(actions.calls, ['suspend 20', 'resume 20']);
      expect(find.text('PID 20 · Running'), findsOneWidget);
    });

    testWidgets('"Suspend / Resume" stays in place (L1)', (tester) async {
      await pumpPage(tester, [process(20, 'editor')]);
      await openDetails(tester, 'editor');
      await expectStableButton(
        tester,
        find.byKey(const Key('details-suspend')),
        neighbours: [
          find.byKey(const Key('details-affinity')),
          find.byKey(const Key('details-end')),
        ],
      );
    });

    testWidgets('never suspends a system process', (tester) async {
      await pumpPage(tester, [process(600, 'csrss.exe')]);
      await openDetails(tester, 'csrss.exe');
      final button = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('details-suspend')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('limits a process to chosen cores', (tester) async {
      await pumpPage(tester, [process(20, 'editor')]);
      await openDetails(tester, 'editor');
      await tester.tap(find.byKey(const Key('details-affinity')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('affinity-dialog')), findsOneWidget);

      await tester.tap(find.byKey(const Key('affinity-all')));
      await tester.pumpAndSettle();
      expect(find.text('Choose at least one core.'), findsOneWidget);
      final apply = tester.widget<FilledButton>(
        find.byKey(const Key('affinity-apply')),
      );
      expect(apply.onPressed, isNull);

      await tester.tap(find.byKey(const Key('affinity-core-1')));
      await tester.tap(find.byKey(const Key('affinity-core-3')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('affinity-apply')));
      await tester.pumpAndSettle();
      expect(actions.calls, ['affinity 20 1,3']);
      expect(find.text('editor now uses 2 of 4 cores.'), findsOneWidget);
    });

    testWidgets('opens the program and working folders on click', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1400);
      await pumpPage(tester, [process(20, 'editor', exe: '/usr/bin/editor')]);
      await openDetails(tester, 'editor');
      await tester.tap(find.byKey(const Key('details-path')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('details-working-dir')));
      await tester.pumpAndSettle();
      expect(actions.calls, ['reveal /usr/bin/editor', 'reveal /home/user']);
      // Copying stays possible.
      expect(find.byKey(const Key('details-copy-path')), findsOneWidget);
      expect(find.byKey(const Key('details-copy-working-dir')), findsOneWidget);
    });

    testWidgets('searches the web for the program', (tester) async {
      await pumpPage(tester, [process(20, 'svchost.exe')]);
      await openDetails(tester, 'svchost.exe');
      await tester.tap(find.byKey(const Key('details-look-up')));
      await tester.pumpAndSettle();
      expect(actions.calls, [
        'open https://duckduckgo.com/?q=%22svchost.exe%22+process',
      ]);
    });

    testWidgets('notices when the process ends', (tester) async {
      await pumpPage(tester, [process(20, 'editor'), process(30, 'shell')]);
      await openDetails(tester, 'editor');
      expect(find.byKey(const Key('details-ended')), findsNothing);
      stream.add(sample(t: 2000, processes: [process(30, 'shell')]));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('details-ended')), findsOneWidget);
    });

    testWidgets('shows which cores the process keeps busy (Linux)', (
      tester,
    ) async {
      // 80 ticks (0.8 s of CPU time) per second, on core 1.
      actions.threadReadings = [
        for (var i = 0; i < 20; i++)
          [ThreadCpuSample(threadId: 20, cpu: 1, cpuTicks: 100 + i * 80)],
      ];
      await pumpPage(tester, [process(20, 'editor', cpu: 40)]);
      await openDetails(tester, 'editor');
      // The test sample has two cores.
      expect(find.text('≈ 0.8 of 2 cores busy'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final cell = tester.widget<Tooltip>(
        find.descendant(
          of: find.byKey(const Key('core-1')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(cell.message, 'Core 1: 80%');
      expect(find.textContaining('administrator rights'), findsNothing);
    });

    testWidgets('a slow core reading is not asked for again meanwhile', (
      tester,
    ) async {
      // Each reading takes 2.5 s; the process keeps 0.8 of a core busy.
      var ticks = 100;
      actions
        ..threadDelay = const Duration(milliseconds: 2500)
        ..threadReadings = [
          for (var i = 0; i < 20; i++)
            [ThreadCpuSample(threadId: 20, cpu: 1, cpuTicks: ticks += 240)],
        ];
      await pumpPage(tester, [process(20, 'editor', cpu: 40)]);
      await openDetails(tester, 'editor');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(actions.mostThreadCallsInFlight, 1);
      // Readings 3 s apart (240 ticks): still 80 % of core 1, not 240 %.
      final cell = tester.widget<Tooltip>(
        find.descendant(
          of: find.byKey(const Key('core-1')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(cell.message, 'Core 1: 80%');
      actions.threadReadings = [];
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('explains why Windows shows only the allowed cores', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      actions.cores = [1];
      await pumpPage(tester, [process(20, 'editor')]);
      await openDetails(tester, 'editor');
      expect(find.textContaining('administrator rights'), findsOneWidget);
      final cell = tester.widget<Tooltip>(
        find.descendant(
          of: find.byKey(const Key('core-0')),
          matching: find.byType(Tooltip),
        ),
      );
      expect(cell.message, 'Core 0: not allowed');
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('on macOS, the note names macOS, not Windows', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      actions.cores = [1];
      await pumpPage(tester, [process(20, 'editor')]);
      await openDetails(tester, 'editor');
      final note = tester.widget<Text>(
        find.byKey(const Key('details-cores-note')),
      );
      expect(note.data, contains('macOS'));
      expect(note.data, isNot(contains('Windows')));
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
