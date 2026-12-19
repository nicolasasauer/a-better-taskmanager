import 'dart:async';

import 'package:a_better_taskmanager/src/model/file_locks.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/file_locks_page.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'process_actions_test.dart' show FakeActions;

class FakeLocks implements FileLockSource {
  FakeLocks(this.result);
  FileLockResult result;
  Object? error;
  final paths = <String>[];

  @override
  Future<FileLockResult> find(String path) async {
    paths.add(path);
    if (error case final e?) throw e;
    return result;
  }
}

FileLockResult locks(
  List<FileUserInfo> users, {
  bool notFound = false,
  int unchecked = 0,
  bool countKnown = true,
  bool truncated = false,
  bool folder = false,
}) => FileLockResult(
  notFound: notFound,
  isFolder: folder,
  users: users,
  uncheckedProcesses: unchecked,
  uncheckedCountKnown: countKnown,
  truncated: truncated,
  maxFiles: 5000,
);

FileUserInfo user(
  int pid,
  String name, {
  List<FileUseKind> uses = const [FileUseKind.open],
  String path = '/data/report.xlsx',
  String? description,
  String? service,
  bool critical = false,
}) => FileUserInfo(
  pid: pid,
  name: name,
  uses: uses,
  path: path,
  description: description,
  service: service,
  critical: critical,
);

void main() {
  late StreamController<SystemSample> stream;
  late MonitorController controller;
  late FakeActions actions;
  late FakeLocks source;
  String? picked;

  setUp(() {
    stream = StreamController<SystemSample>();
    controller = MonitorController(stream.stream);
    actions = FakeActions();
    source = FakeLocks(
      locks([
        user(
          7,
          'EXCEL.EXE',
          description: 'Microsoft Excel',
          uses: const [FileUseKind.open, FileUseKind.mapped],
        ),
        user(9, 'svchost.exe', service: 'WSearch', critical: true),
      ]),
    );
    picked = null;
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
          body: FileLocksPage(
            controller: controller,
            source: source,
            actions: actions,
            pickFile: () async => picked,
            pickFolder: () async => picked,
          ),
        ),
        locale: locale,
      ),
    );
    stream.add(
      sample(t: 0, processes: [process(7, 'EXCEL.EXE'), process(1, 'init')]),
    );
    await tester.pumpAndSettle();
  }

  Future<void> check(WidgetTester tester, String path) async {
    await tester.enterText(find.byKey(const Key('file-lock-path')), path);
    await tester.pump();
    await tester.tap(find.byKey(const Key('file-lock-check')));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the programs using a file', (tester) async {
    await pumpPage(tester);
    expect(
      find.text(
        'Drop a file or folder onto this page, choose one, or enter its path.',
      ),
      findsOneWidget,
    );
    final button = find.byKey(const Key('file-lock-check'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await check(tester, ' /data/report.xlsx ');
    expect(source.paths, ['/data/report.xlsx']);
    expect(find.text('2 programs are using it'), findsOneWidget);
    expect(find.text('EXCEL.EXE  Microsoft Excel'), findsOneWidget);
    expect(find.text('PID 7 · Open, Loaded into memory'), findsOneWidget);
    expect(find.text('PID 9 · Open · Service WSearch'), findsOneWidget);
    expect(
      find.text('System process – ending it stops the computer'),
      findsOneWidget,
    );
    // The file asked about isn't repeated on every card.
    expect(
      find.descendant(
        of: find.byType(Card),
        matching: find.text('/data/report.xlsx'),
      ),
      findsNothing,
    );
  });

  testWidgets('a free file and a missing one are told apart', (tester) async {
    source.result = locks(const []);
    await pumpPage(tester);
    await check(tester, '/data/free.txt');
    expect(find.byKey(const Key('file-lock-free')), findsOneWidget);
    expect(find.textContaining('read-only'), findsOneWidget);

    source.result = locks(const [], notFound: true);
    await tester.tap(find.byKey(const Key('file-lock-check-again')));
    await tester.pumpAndSettle();
    expect(source.paths, hasLength(2));
    expect(find.byKey(const Key('file-lock-not-found')), findsOneWidget);
    expect(find.byKey(const Key('file-lock-free')), findsNothing);
  });

  testWidgets('a folder names the file each program holds', (tester) async {
    source.result = locks(
      [user(7, 'code', path: '/src/app/main.rs')],
      truncated: true,
      folder: true,
    );
    await pumpPage(tester);
    await check(tester, '/src');
    expect(find.text('/src/app/main.rs'), findsOneWidget);
    expect(
      find.text('Only the first 5000 files of the folder were checked.'),
      findsOneWidget,
    );
  });

  testWidgets('processes that could not be checked are mentioned', (
    tester,
  ) async {
    source.result = locks(const [], unchecked: 3);
    await pumpPage(tester);
    await check(tester, '/data/x');
    expect(find.textContaining('3 processes of other users'), findsOneWidget);

    source.result = locks(const [], countKnown: false);
    await tester.tap(find.byKey(const Key('file-lock-check-again')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Some processes of other'), findsOneWidget);
  });

  testWidgets('choosing a file checks it; cancelling does nothing', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('file-lock-choose-file')));
    await tester.pumpAndSettle();
    expect(source.paths, isEmpty);

    picked = '/data/picked.docx';
    await tester.tap(find.byKey(const Key('file-lock-choose-folder')));
    await tester.pumpAndSettle();
    expect(source.paths, ['/data/picked.docx']);
    expect(find.text('/data/picked.docx'), findsOneWidget, reason: 'field');
  });

  testWidgets('a dropped file is checked', (tester) async {
    await pumpPage(tester);
    final target = tester.widget<DropTarget>(find.byType(DropTarget));
    expect(target.enable, isTrue);
    target.onDragDone!(
      DropDoneDetails(
        files: [DropItemFile('/data/dropped.pdf')],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(source.paths, ['/data/dropped.pdf']);
  });

  testWidgets('ends a program after asking, then checks again', (tester) async {
    await pumpPage(tester);
    await check(tester, '/data/report.xlsx');
    await tester.tap(find.byKey(const Key('file-lock-end-7')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-end')), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-end-button')));
    await tester.pumpAndSettle();
    expect(actions.calls, ['end 7']);
    expect(find.text('Ended EXCEL.EXE.'), findsOneWidget);
    expect(source.paths, hasLength(2));
  });

  testWidgets('a program that is gone is not ended blindly', (tester) async {
    await pumpPage(tester);
    await check(tester, '/data/report.xlsx');
    // PID 9 isn't in the process list (any more).
    await tester.tap(find.byKey(const Key('file-lock-end-9')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('confirm-end')), findsNothing);
    expect(actions.calls, isEmpty);
    expect(find.text('svchost.exe had already exited.'), findsOneWidget);
    expect(source.paths, hasLength(2));
  });

  testWidgets('a failed check is shown', (tester) async {
    source.error = 'boom';
    await pumpPage(tester);
    await check(tester, '/data/x');
    expect(find.byKey(const Key('file-lock-error')), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
  });

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    await check(tester, '/data/report.xlsx');
    expect(tester.takeException(), isNull);
    expect(find.text('2 Programme verwenden sie'), findsOneWidget);
    // The button sits below the details instead of squeezing them.
    final card = tester.getRect(find.byKey(const Key('file-lock-user-7')));
    final button = tester.getRect(find.byKey(const Key('file-lock-end-7')));
    final name = tester.getRect(find.textContaining('EXCEL.EXE'));
    expect(button.top, greaterThan(name.bottom));
    expect(card.contains(button.center), isTrue);
  });

  testWidgets('is reachable from the navigation', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          fileLockSource: source,
        ),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    DropTarget target() =>
        tester.widget<DropTarget>(find.byType(DropTarget, skipOffstage: false));
    expect(target().enable, isFalse, reason: 'hidden pages take no drops');
    await tester.tap(find.byTooltip('Locked files'));
    await tester.pumpAndSettle();
    expect(target().enable, isTrue);
    expect(find.text('Who is using this file?'), findsOneWidget);
  });
}
