import 'dart:async';

import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/storage.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/recent_files_view.dart';
import 'package:a_better_taskmanager/src/ui/storage_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'stable_controls.dart';
import 'process_actions_test.dart' show FakeActions;

const mb = 1 << 20;
const gb = 1 << 30;

/// The page's "now": 8 Dec 2026, 12:00 local time.
final nowMs = DateTime(2026, 12, 8, 12).millisecondsSinceEpoch;
const hourMs = 3600000;

SpacePointInfo spacePoint(int hoursAgo, int usedGb, {int totalGb = 512}) =>
    SpacePointInfo(
      atMs: nowMs - hoursAgo * hourMs,
      totalBytes: totalGb * gb,
      freeBytes: (totalGb - usedGb) * gb,
    );

ScanUpdate update(
  ScanUpdateKind kind, {
  int files = 0,
  int bytes = 0,
  String current = '',
  int generation = 0,
  bool cancelled = false,
  String? error,
  int? storedAtMs,
}) => ScanUpdate(
  kind: kind,
  files: files,
  folders: 0,
  bytes: bytes,
  current: current,
  generation: generation,
  cancelled: cancelled,
  durationMs: 2500,
  error: error,
  storedAtMs: storedAtMs,
);

FolderChild child(int id, String name, int size, {int files = 1}) =>
    FolderChild(
      id: id,
      name: name,
      size: size,
      files: files,
      hasChildren: true,
    );

/// A scan of /data: projects (with app and lib inside), music, and files.
class FakeStorage implements StorageSource {
  final scans = <String>[];
  int cancels = 0;
  int volumeReads = 0;
  int generation = 1;
  StreamController<ScanUpdate>? running;

  /// While set, reading the drives waits for it, like a sleeping disk.
  Completer<void>? volumesGate;

  @override
  Future<List<VolumeInfo>> volumes() async {
    volumeReads++;
    await volumesGate?.future;
    return [
      VolumeInfo(
        mountPoint: '/',
        name: 'nvme0n1p2',
        totalBytes: 512 * 1024 * mb,
        availableBytes: 200 * 1024 * mb,
        removable: false,
      ),
      VolumeInfo(
        mountPoint: '/media/usb',
        name: 'USB',
        totalBytes: 64 * 1024 * mb,
        availableBytes: 2 * 1024 * mb,
        removable: true,
      ),
    ];
  }

  /// Fill levels by mount point; the asked spans are noted.
  Map<String, List<SpacePointInfo>> spaceOf = {};
  final spaceAsked = <(String, int, int)>[];

  @override
  Future<List<SpacePointInfo>> space(
    String mountPoint,
    int fromMs,
    int toMs, {
    int maxPoints = 600,
  }) {
    spaceAsked.add((mountPoint, fromMs, toMs));
    // Like the store: the last value before the span, then those in it.
    final all = spaceOf[mountPoint] ?? const <SpacePointInfo>[];
    final before = all.where((p) => p.atMs < fromMs);
    return Future.value([
      if (before.isNotEmpty) before.last,
      ...all.where((p) => p.atMs >= fromMs && p.atMs <= toMs),
    ]);
  }

  final autoScan = <int>[];
  String? dailyRunning;
  Map<String, int> analysed = {};

  /// What [driveChanges] answers per drive; the asked times are noted.
  Map<String, StorageChangesInfo> driveChangesOf = {};
  final driveChangesAsked = <(String, int)>[];

  /// Stored analyses per drive (newest first), and what each comparison
  /// and folder history answers.
  Map<String, List<AnalysisInfo>> analysesOf = {};
  Map<int, StorageChangesInfo> changesFromOf = {};
  Map<String, List<FolderSizeAt>> folderHistoryOf = {};
  Map<String, List<RecentFileInfo>> recentFilesOf = {};
  Map<String, GrowthInfo> growthOf = {};
  final changesFromAsked = <int>[];

  @override
  Future<List<AnalysisInfo>> analyses(String root) =>
      Future.value(analysesOf[root] ?? const []);

  @override
  Future<StorageChangesInfo?> changesFrom(String root, int beforeId) {
    changesFromAsked.add(beforeId);
    return Future.value(changesFromOf[beforeId]);
  }

  @override
  Future<List<FolderSizeAt>> folderHistory(String root, String path) =>
      Future.value(folderHistoryOf[path] ?? const []);

  @override
  Future<GrowthInfo> growth(String root) =>
      Future.value(growthOf[root] ?? const GrowthInfo(groups: [], steps: []));

  @override
  Future<List<RecentFileInfo>> recentFiles(String root) =>
      Future.value(recentFilesOf[root] ?? const []);

  @override
  void setAutoScan(int everyHours) => autoScan.add(everyHours);

  final fileWatch = <bool>[];
  final opened = <int>[];

  @override
  Future<ScanUpdate?> openAnalysis(int id) async {
    opened.add(id);
    final at = analysesOf.values
        .expand((l) => l)
        .where((a) => a.id == id)
        .firstOrNull
        ?.atMs;
    return at == null
        ? null
        : update(
            ScanUpdateKind.done,
            generation: generation,
            files: 120,
            storedAtMs: at,
          );
  }

  @override
  Future<List<String>> setFileWatch(bool enabled) async {
    fileWatch.add(enabled);
    return enabled ? ['/home/me'] : const [];
  }

  @override
  Future<StorageChangesInfo?> driveChanges(String root, int sinceMs) {
    driveChangesAsked.add((root, sinceMs));
    return Future.value(driveChangesOf[root]);
  }

  @override
  String? dailyScanRunning() => dailyRunning;

  @override
  Future<int?> lastAnalysis(String root) async => analysed[root];

  bool? battery;

  @override
  bool? hasBattery() => battery;

  @override
  Stream<ScanUpdate> scan(String path) {
    scans.add(path);
    running = StreamController<ScanUpdate>();
    return running!.stream;
  }

  @override
  void cancel() => cancels++;

  final folders = <int, FolderInfo>{
    0: FolderInfo(
      id: 0,
      name: '/data',
      path: '/data',
      size: 1000 * mb,
      files: 120,
      ownSize: 100 * mb,
      ownFiles: 3,
      unreadable: 2,
      children: [child(1, 'projects', 600 * mb), child(2, 'music', 300 * mb)],
    ),
    1: FolderInfo(
      id: 1,
      name: 'projects',
      path: '/data/projects',
      parent: 0,
      size: 600 * mb,
      files: 100,
      ownSize: 0,
      ownFiles: 0,
      unreadable: 0,
      children: [child(3, 'app', 500 * mb), child(4, 'lib', 100 * mb)],
    ),
    3: FolderInfo(
      id: 3,
      name: 'app',
      path: '/data/projects/app',
      parent: 1,
      size: 500 * mb,
      files: 90,
      ownSize: 500 * mb,
      ownFiles: 90,
      unreadable: 0,
      children: const [],
    ),
  };

  @override
  FolderInfo? folder(int generation, int id) =>
      generation == this.generation ? folders[id] : null;

  final cleans = <int>[];
  CleanStatus cleanStatus = CleanStatus.done;
  List<CleanupItem> suggestions = [
    CleanupItem(
      index: 0,
      kind: CleanupKindInfo.buildFolder,
      name: 'old-game',
      path: '/data/projects/old-game/target',
      size: 300 * mb,
      files: 900,
      untouchedDays: 120,
      needsAdmin: false,
      permanent: false,
    ),
    CleanupItem(
      index: 1,
      kind: CleanupKindInfo.browserCache,
      name: 'Firefox',
      path: '/data/.cache/mozilla/firefox',
      size: 200 * mb,
      files: 4000,
      needsAdmin: false,
      permanent: false,
    ),
    CleanupItem(
      index: 2,
      kind: CleanupKindInfo.recycleBin,
      name: '',
      path: '/data/.local/share/Trash',
      size: 50 * mb,
      files: 12,
      needsAdmin: false,
      permanent: true,
    ),
    CleanupItem(
      index: 3,
      kind: CleanupKindInfo.windowsUpdate,
      name: '',
      path: r'C:\Windows\SoftwareDistribution\Download',
      size: 10 * mb,
      files: 30,
      needsAdmin: true,
      permanent: false,
    ),
  ];

  @override
  Future<List<CleanupItem>?> cleanup(int generation) async =>
      generation == this.generation ? suggestions : null;

  @override
  Future<CleanOutcome> clean(int generation, int index) async {
    cleans.add(index);
    return CleanOutcome(
      status: cleanStatus,
      moved: cleanStatus == CleanStatus.partly ? 10 : 1,
      failed: cleanStatus == CleanStatus.partly ? 3 : 0,
    );
  }

  /// What [changes] answers; `null`: no history.
  StorageChangesInfo? changesInfo = StorageChangesInfo(
    scans: 2,
    beforeMs: DateTime(2026, 12, 1, 9, 30).millisecondsSinceEpoch,
    afterMs: 0,
    beforeTotal: 600 * mb,
    afterTotal: 1000 * mb,
    changes: [
      StorageChangeInfo(
        path: '/data/.cache/thumbnails',
        before: 50 * mb,
        after: 350 * mb,
        delta: 300 * mb,
        isCache: true,
      ),
      StorageChangeInfo(
        path: '/data/projects/app',
        after: 200 * mb,
        delta: 200 * mb,
        isCache: false,
      ),
      StorageChangeInfo(
        path: '/data/old',
        before: 100 * mb,
        delta: -100 * mb,
        isCache: false,
      ),
    ],
  );

  @override
  Future<StorageChangesInfo?> changes(int generation) async => changesInfo;

  @override
  List<LargeFileInfo> largestFiles(int generation) => [
    LargeFileInfo(path: '/data/projects/app/video.mp4', size: 400 * mb),
    LargeFileInfo(path: '/data/music/album.flac', size: 200 * mb),
  ];
}

void main() {
  late FakeStorage source;
  late FakeActions actions;

  setUp(() {
    source = FakeStorage();
    actions = FakeActions();
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Size size = const Size(1200, 900),
    String? picked,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: StoragePage(
            source: source,
            actions: actions,
            pickFolder: () async => picked,
            now: () => nowMs,
          ),
        ),
        locale: locale,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester, {bool cancelled = false}) async {
    source.running!.add(
      update(
        ScanUpdateKind.done,
        generation: source.generation,
        cancelled: cancelled,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('offers the drives with their free space', (tester) async {
    await pumpPage(tester);
    expect(find.text('200.0 GB free of 512.0 GB'), findsOneWidget);
    expect(find.text('/media/usb  USB'), findsOneWidget);
    expect(find.byIcon(Icons.usb), findsOneWidget);
  });

  testWidgets('shows how full each drive was over time', (tester) async {
    source.spaceOf = {
      '/': [spacePoint(200, 290), spacePoint(100, 300), spacePoint(2, 312)],
    };
    await pumpPage(tester);
    // A week by default, for each drive.
    expect(source.spaceAsked, [
      ('/', nowMs - 7 * 24 * hourMs, nowMs),
      ('/media/usb', nowMs - 7 * 24 * hourMs, nowMs),
    ]);
    expect(find.byKey(const Key('storage-space-chart')), findsOneWidget);
    expect(find.text('+22.0 GB since Dec 1 12:00'), findsOneWidget);
    // The USB stick has no history yet.
    expect(find.byKey(const Key('storage-space-collecting')), findsOneWidget);

    // Pointing at the chart tells the value there; the caption keeps its place.
    final caption = tester.getRect(
      find.byKey(const Key('storage-space-caption')),
    );
    final chart = tester.getRect(find.byKey(const Key('storage-space-chart')));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: chart.centerLeft + const Offset(4, 0));
    await mouse.moveTo(chart.centerRight - const Offset(4, 0));
    await tester.pump();
    expect(find.textContaining('312.0 GB used'), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const Key('storage-space-caption'))),
      caption,
    );

    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.text('+22.0 GB since Dec 1 12:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('storage-space-range-day')));
    await tester.pumpAndSettle();
    expect(source.spaceAsked.last, ('/media/usb', nowMs - 24 * hourMs, nowMs));
    // Within the day only the value before it and the last one: +12 GB.
    expect(find.textContaining('+12.0 GB since'), findsOneWidget);
  });

  testWidgets('the fill level opens large, zooms in and reads finer steps', (
    tester,
  ) async {
    source.spaceOf = {
      '/': [
        for (var h = 200; h >= 2; h -= 2) spacePoint(h, 290 + (200 - h) ~/ 10),
      ],
    };
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('storage-space-open')));
    await tester.pumpAndSettle();
    expect(find.text('Used space on /  nvme0n1p2'), findsOneWidget);
    expect(find.byKey(const Key('storage-space-time-axis')), findsOneWidget);
    // The page's range, read again for the large chart.
    const week = 7 * 24 * hourMs;
    expect(source.spaceAsked.last, ('/', nowMs - week, nowMs));
    final status = tester.getRect(
      find.byKey(const Key('storage-space-status')),
    );

    // Dragging across the middle half zooms into it and reads that span.
    final large = find.descendant(
      of: find.byKey(const Key('storage-space-large')),
      matching: find.byKey(const Key('storage-space-chart')),
    );
    final chart = tester.getRect(large);
    await tester.dragFrom(
      chart.centerLeft + Offset(chart.width / 4, 0),
      Offset(chart.width / 2, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-space-zoom-reset')), findsOneWidget);
    final (_, from, to) = source.spaceAsked.last;
    expect((to - from - week / 2).abs(), lessThan(week / 20));
    expect(from, greaterThan(nowMs - week));
    // The status line and the chart kept their place.
    expect(
      tester.getRect(find.byKey(const Key('storage-space-status'))).top,
      status.top,
    );
    expect(tester.getRect(large), chart);

    // Ctrl + wheel out, all the way: the whole range again.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(chart.center));
    for (var i = 0; i < 6; i++) {
      await tester.sendEventToBinding(
        mouse.scroll(
          const Offset(0, 100),
          timeStamp: Duration(milliseconds: 600 * i),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.byKey(const Key('storage-space-zoom-reset')), findsNothing);
    expect(source.spaceAsked.last, ('/', nowMs - week, nowMs));

    // "All" reads from the beginning.
    await tester.tap(find.byKey(const Key('storage-space-dialog-range-all')));
    await tester.pumpAndSettle();
    expect(source.spaceAsked.last, ('/', 0, nowMs));
    expect(find.byKey(const Key('storage-space-large')), findsOneWidget);

    await tester.tap(find.byKey(const Key('storage-space-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-space-large')), findsNothing);
  });

  for (final (battery, says) in [(true, true), (null, true), (false, false)]) {
    testWidgets('the background analysis mentions the battery only on a '
        'computer that may have one (battery: $battery)', (tester) async {
      source.battery = battery;
      await pumpPage(tester);
      final hint = find.textContaining('at the lowest priority');
      await tester.scrollUntilVisible(hint, 100);
      expect(
        find.textContaining('not running on battery'),
        says ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets(
    'the daily analysis is off until turned on, and says when it ran',
    (tester) async {
      source
        ..analysed = {'/': nowMs - 9 * hourMs}
        ..dailyRunning = '/media/usb';
      await pumpPage(tester);
      expect(source.autoScan, isEmpty);
      expect(find.text('Last analysed Dec 8 03:00'), findsOneWidget);
      expect(find.text('Being analysed in the background…'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('storage-auto-scan-hourly')),
        100,
      );
      await tester.tap(find.byKey(const Key('storage-auto-scan-hourly')));
      await tester.pump();
      expect(source.autoScan, [1]);
      await tester.tap(find.byKey(const Key('storage-auto-scan-off')));
      await tester.pump();
      expect(source.autoScan, [1, 0]);

      // The live file watch is on by default and can be turned off.
      final watch = find.byKey(const Key('storage-watch-files'));
      await tester.scrollUntilVisible(watch, 100);
      expect(tester.widget<Switch>(watch).value, isTrue);
      await tester.tap(watch);
      await tester.pump();
      expect(source.fileWatch, [false]);
      expect(tester.widget<Switch>(watch).value, isFalse);
    },
  );

  testWidgets('a drive card tells which folders grew in the shown span', (
    tester,
  ) async {
    source
      ..analysed = {'/': nowMs - hourMs, '/media/usb': nowMs - hourMs}
      ..driveChangesOf = {
        '/': StorageChangesInfo(
          scans: 5,
          beforeMs: nowMs - 6 * 24 * hourMs,
          afterMs: nowMs - hourMs,
          beforeTotal: 300 * gb,
          afterTotal: 312 * gb,
          changes: [
            StorageChangeInfo(
              path: '/home/me/.cache/thumbnails',
              after: 3 * gb,
              delta: 3 * gb,
              isCache: true,
            ),
            StorageChangeInfo(
              path: '/home/me/Downloads/iso',
              before: 1 * gb,
              after: 9 * gb,
              delta: 8 * gb,
              isCache: false,
            ),
            StorageChangeInfo(
              path: '/home/me/old',
              before: 2 * gb,
              delta: -2 * gb,
              isCache: false,
            ),
          ],
        ),
      };
    await pumpPage(tester);
    // Compared from the start of the shown week.
    expect(source.driveChangesAsked.first, ('/', nowMs - 7 * 24 * hourMs));
    final growth = find.byKey(const Key('storage-growth-/'));
    expect(growth, findsOneWidget);
    expect(
      find.descendant(of: growth, matching: find.textContaining('+12.0 GB')),
      findsOneWidget,
    );
    // Only what grew, the cache marked.
    expect(find.text('…/.cache/thumbnails'), findsOneWidget);
    expect(find.text('cache'), findsOneWidget);
    expect(find.text('…/Downloads/iso'), findsOneWidget);
    expect(find.text('…/me/old'), findsNothing);
    // One analysis only: says what comes.
    expect(
      find.byKey(const Key('storage-growth-later-/media/usb')),
      findsOneWidget,
    );
  });

  testWidgets('compares any two analyses and tells when a folder grew', (
    tester,
  ) async {
    GrowthStepInfo growthStep(
      int beforeId,
      int fromHoursAgo,
      int toHoursAgo,
      int beforeGb,
      int afterGb,
      List<int> byGroupGb,
    ) => GrowthStepInfo(
      beforeId: beforeId,
      beforeMs: nowMs - fromHoursAgo * hourMs,
      afterMs: nowMs - toHoursAgo * hourMs,
      beforeTotal: beforeGb * gb,
      afterTotal: afterGb * gb,
      byGroup: Int64List.fromList([for (final g in byGroupGb) g * gb]),
    );
    AnalysisInfo analysis(int id, int hoursAgo, int totalGb) => AnalysisInfo(
      id: id,
      atMs: nowMs - hoursAgo * hourMs,
      totalBytes: totalGb * gb,
    );
    StorageChangesInfo changes(int beforeHoursAgo, int beforeGb, int grewGb) =>
        StorageChangesInfo(
          scans: 3,
          beforeMs: nowMs - beforeHoursAgo * hourMs,
          afterMs: nowMs - hourMs,
          beforeTotal: beforeGb * gb,
          afterTotal: 312 * gb,
          changes: [
            StorageChangeInfo(
              path: '/home/me/Downloads',
              before: 1 * gb,
              after: (1 + grewGb) * gb,
              delta: grewGb * gb,
              isCache: false,
            ),
          ],
        );
    source
      ..analysed = {'/': nowMs - hourMs}
      ..driveChangesOf = {'/': changes(48, 300, 12)}
      ..analysesOf = {
        '/': [analysis(3, 1, 312), analysis(2, 24, 305), analysis(1, 48, 300)],
      }
      ..changesFromOf = {2: changes(24, 305, 7), 1: changes(48, 300, 12)}
      ..growthOf = {
        '/': GrowthInfo(
          groups: ['/home/me/Downloads', '/var/lib/docker'],
          steps: [
            growthStep(1, 48, 24, 300, 305, [5, 0, 0]),
            growthStep(2, 24, 1, 305, 312, [7, -2, 2]),
          ],
        ),
      }
      ..folderHistoryOf = {
        '/home/me/Downloads': [
          FolderSizeAt(atMs: nowMs - 48 * hourMs, bytes: 1 * gb),
          FolderSizeAt(atMs: nowMs - 24 * hourMs, bytes: 6 * gb),
          FolderSizeAt(atMs: nowMs - hourMs, bytes: 13 * gb),
        ],
      };
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('storage-history-open-/')));
    await tester.pumpAndSettle();
    expect(find.text('Changes on /'), findsOneWidget);
    // New files come first; without any yet, it says when they appear.
    expect(find.byKey(const Key('storage-files-empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('storage-history-tab-folders')));
    await tester.pumpAndSettle();
    // The previous analysis first.
    expect(source.changesFromAsked, [2]);
    expect(find.textContaining('+7.0 GB in total'), findsOneWidget);

    // Above it, when and where the drive grew: over all steps first…
    final caption = find.byKey(const Key('storage-growth-caption'));
    String captionText() => tester.widget<Text>(caption).data!;
    expect(captionText(), startsWith('Since '));
    expect(captionText(), endsWith('+12.0 GB'));
    Finder legend(int i, String text) => find.descendant(
      of: find.byKey(Key('storage-growth-legend-$i')),
      matching: find.text(text),
    );
    expect(legend(0, 'Downloads'), findsOneWidget);
    expect(legend(0, '+12.0 GB'), findsOneWidget);
    expect(legend(1, '−2.0 GB'), findsOneWidget);
    // …then for the step tapped: the newest.
    final chart = find.byKey(const Key('storage-growth-chart'));
    await tester.ensureVisible(chart);
    await tester.tapAt(tester.getRect(chart).centerRight - const Offset(8, 0));
    await tester.pump();
    expect(captionText(), endsWith('+7.0 GB'));
    expect(legend(0, '+7.0 GB'), findsOneWidget);
    expect(legend(2, '+2.0 GB'), findsOneWidget);

    // Any earlier one can be chosen.
    await tester.tap(find.byKey(const Key('storage-history-before')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('300.0 GB').last);
    await tester.pumpAndSettle();
    expect(source.changesFromAsked, [2, 1]);
    expect(find.textContaining('+12.0 GB in total'), findsOneWidget);

    // A folder's history says when it grew most.
    await tester.tap(
      find.byKey(const Key('storage-history-row-/home/me/Downloads')),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final timeline = find.byKey(const Key('storage-folder-timeline'));
    expect(timeline, findsOneWidget);
    // It grows open and scrolls itself into view.
    expect(tester.getRect(timeline).bottom, lessThanOrEqualTo(900));
    expect(
      find.text('Grew most (+7.0 GB) between Dec 7 12:00 and Dec 8 11:00'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('storage-history-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-growth-/')), findsOneWidget);
  });

  testWidgets('lists new files by relevance, by day or by size', (
    tester,
  ) async {
    RecentFileInfo file(
      String path,
      int mb,
      int hoursAgo, {
      bool exists = true,
    }) => RecentFileInfo(
      path: path,
      bytes: mb << 20,
      changedMs: nowMs - hoursAgo * hourMs,
      exists: exists,
      isCache: path.contains('.cache'),
    );
    source
      ..analysed = {'/': nowMs - hourMs}
      ..analysesOf = {
        '/': [AnalysisInfo(id: 1, atMs: nowMs - hourMs, totalBytes: 300 * gb)],
      }
      ..recentFilesOf = {
        '/': [
          file('/home/me/.cache/app/blob.bin', 20, 1),
          file('/home/me/Downloads/old.mp4', 900, 40, exists: false),
          file('/home/me/Downloads/game.iso', 8000, 30),
        ],
      };
    await pumpPage(tester);
    // One analysis is enough for the new files.
    await tester.tap(find.byKey(const Key('storage-history-open-/')));
    await tester.pumpAndSettle();
    List<String> order() => [
      for (final e in tester.widgetList(find.byType(RecentFileRow)))
        (e as RecentFileRow).file.path.split('/').last,
    ];
    // A big file from yesterday before a small one from today.
    expect(order(), ['game.iso', 'old.mp4', 'blob.bin']);
    expect(find.text('3 files · 8.7 GB'), findsOneWidget);
    expect(find.text('deleted'), findsOneWidget);
    expect(find.text('cache'), findsOneWidget);

    await tester.tap(find.byKey(const Key('storage-files-sort-newest')));
    await tester.pumpAndSettle();
    expect(order(), ['blob.bin', 'game.iso', 'old.mp4']);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);

    await tester.tap(find.byKey(const Key('storage-files-sort-largest')));
    await tester.pumpAndSettle();
    expect(order(), ['game.iso', 'old.mp4', 'blob.bin']);

    // Its folder opens in the file manager.
    await tester.tap(
      find.byKey(const Key('storage-file-/home/me/Downloads/game.iso')),
    );
    await tester.pumpAndSettle();
    expect(actions.calls, ['reveal /home/me/Downloads']);
  });

  test('a file\'s folder, also at a drive root', () {
    expect(parentOf('/home/me/a.iso'), '/home/me');
    expect(parentOf('/a.iso'), '/');
    expect(parentOf(r'C:\a.iso'), r'C:\');
    expect(parentOf(r'C:\Users\me\a.iso'), r'C:\Users\me');
  });

  testWidgets('a stored analysis opens without reading the drive again', (
    tester,
  ) async {
    source
      ..analysed = {'/': nowMs - hourMs}
      ..analysesOf = {
        '/': [
          AnalysisInfo(id: 7, atMs: nowMs - hourMs, totalBytes: 312 * gb),
          AnalysisInfo(id: 5, atMs: nowMs - 25 * hourMs, totalBytes: 300 * gb),
        ],
      };
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('storage-show-/')));
    await tester.pumpAndSettle();
    expect(source.scans, isEmpty, reason: 'nothing read again');
    expect(source.opened, [7]);
    expect(find.byKey(const Key('storage-stored-note')), findsOneWidget);
    expect(
      find.textContaining('Saved analysis from Dec 8 11:00'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('storage-trail')), findsOneWidget);

    // Every stored analysis can be chosen.
    await tester.tap(find.byKey(const Key('storage-analysis-pick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dec 7 11:00 · 300.0 GB').last);
    await tester.pumpAndSettle();
    expect(source.opened, [7, 5]);
    expect(
      find.textContaining('Saved analysis from Dec 7 11:00'),
      findsOneWidget,
    );
  });

  testWidgets('a fresh analysis lists the stored ones, itself the newest', (
    tester,
  ) async {
    source.analysesOf = {
      '/': [AnalysisInfo(id: 9, atMs: nowMs, totalBytes: 312 * gb)],
    };
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    expect(find.byKey(const Key('storage-stored-note')), findsNothing);
    expect(find.text('Dec 8 12:00 · 312.0 GB (newest)'), findsOneWidget);
  });

  testWidgets('an unchanged drive says so', (tester) async {
    source.spaceOf = {
      '/': [spacePoint(100, 300), spacePoint(1, 300)],
    };
    await pumpPage(tester);
    expect(find.textContaining('Unchanged since'), findsOneWidget);
  });

  testWidgets('shows progress, then the largest folders first', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    expect(source.scans, ['/']);
    expect(find.byKey(const Key('storage-scanning')), findsOneWidget);
    final card = tester.getSize(find.byKey(const Key('storage-scanning')));

    source.running!.add(
      update(
        ScanUpdateKind.progress,
        files: 12345,
        bytes: 3 * 1024 * mb,
        current: '/usr/share/doc',
      ),
    );
    await tester.pump();
    expect(find.text('Reading folders… 12,345 files, 3.0 GB'), findsOneWidget);
    expect(find.text('/usr/share/doc'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('storage-scanning'))),
      card,
      reason: 'the card keeps its size',
    );

    await finish(tester);
    expect(find.text('1,000.0 MB in 120 files · read in 3 s'), findsOneWidget);
    expect(
      find.text('2 folders could not be read (no permission).'),
      findsOneWidget,
    );
    final projects = tester.getTopLeft(
      find.byKey(const Key('storage-folder-projects')),
    );
    final music = tester.getTopLeft(
      find.byKey(const Key('storage-folder-music')),
    );
    expect(projects.dy, lessThan(music.dy));
    // The files directly in the folder come last.
    expect(
      tester.getTopLeft(find.byKey(const Key('storage-files-here'))).dy,
      greaterThan(music.dy),
    );
  });

  testWidgets('drills down and back up', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);

    await tester.tap(find.byKey(const Key('storage-folder-projects')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('storage-folder-app')));
    await tester.pumpAndSettle();
    expect(find.text('500.0 MB · 90 files'), findsOneWidget);
    // Breadcrumbs lead back.
    expect(
      find.descendant(
        of: find.byKey(const Key('storage-trail')),
        matching: find.text('projects'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('storage-up')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-folder-lib')), findsOneWidget);
    await tester.tap(find.text('/data'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-folder-music')), findsOneWidget);
    final up = tester.widget<IconButton>(find.byKey(const Key('storage-up')));
    expect(up.onPressed, isNull, reason: 'already at the top');
  });

  testWidgets('a folder opened far down the page starts at its top', (
    tester,
  ) async {
    // A short window, so the folder rows are below the summary and map.
    await pumpPage(tester, size: const Size(1200, 500));
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);

    final row = find.byKey(const Key('storage-folder-projects'));
    await tester.scrollUntilVisible(
      row,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    double offset() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(offset(), greaterThan(100), reason: 'scrolled down');
    await tester.tap(row);
    await tester.pumpAndSettle();
    // Back at the top: the breadcrumbs show where one is now.
    expect(offset(), 0);
    final trail = find.byKey(const Key('storage-trail'));
    expect(tester.getRect(trail).top, greaterThanOrEqualTo(0));
    expect(
      find.descendant(of: trail, matching: find.text('projects')),
      findsOneWidget,
    );
  });

  testWidgets('a map of the folder opens what is clicked', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);

    final map = find.byKey(const Key('storage-treemap'));
    expect(map, findsOneWidget);
    expect(find.textContaining('Each rectangle is a folder'), findsOneWidget);
    // The largest folder sits top left; its name runs along the top.
    final corner = tester.getTopLeft(map) + const Offset(8, 6);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: corner);
    await mouse.moveTo(corner + const Offset(1, 0));
    await tester.pump();
    expect(find.textContaining('/data/projects · '), findsOneWidget);

    await tester.tapAt(corner);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-folder-app')), findsOneWidget);
  });

  testWidgets('lists the largest files and opens their folder', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Largest files'));
    await tester.pumpAndSettle();
    expect(find.text('video.mp4'), findsOneWidget);
    expect(find.text('/data/music/album.flac'), findsOneWidget);
    await tester.tap(find.byTooltip('Open in file manager').first);
    await tester.pumpAndSettle();
    expect(actions.calls, ['reveal /data/projects/app/video.mp4']);
  });

  testWidgets('suggests what can be cleaned up, and explains each item', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Clean up'));
    await tester.pumpAndSettle();
    expect(find.text('Up to 560.0 MB can be freed here'), findsOneWidget);
    expect(find.text('Build output of “old-game”'), findsOneWidget);
    expect(
      find.text(
        "The target folder of a project that hasn't changed for 120 days.",
      ),
      findsOneWidget,
    );
    expect(find.text('Firefox cache'), findsOneWidget);
    // Needs rights the app doesn't have: no button, but a reason.
    expect(find.byKey(const Key('cleanup-clean-3')), findsNothing);
    expect(find.text('Needs administrator rights.'), findsOneWidget);
  });

  testWidgets('cleans only after confirming, and shows the result in place', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Clean up'));
    await tester.pumpAndSettle();

    final button = find.byKey(const Key('cleanup-clean-0'));
    final card = tester.getSize(find.byKey(const Key('cleanup-0')));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Move to the recycle bin?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(source.cleans, isEmpty, reason: 'cancelled');

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cleanup-confirm-ok')));
    await tester.pumpAndSettle();
    expect(source.cleans, [0]);
    expect(
      find.text('Moved to the recycle bin. Empty it to free the space.'),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const Key('cleanup-0'))),
      card,
      reason: 'nothing jumps',
    );

    // Emptying the recycle bin warns that it's for good.
    await tester.ensureVisible(find.byKey(const Key('cleanup-clean-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cleanup-clean-2')));
    await tester.pumpAndSettle();
    expect(find.text('Empty the recycle bin?'), findsOneWidget);
    expect(find.textContaining("can't be undone"), findsWidgets);
  });

  testWidgets('says when files in use stayed', (tester) async {
    source.cleanStatus = CleanStatus.partly;
    await pumpPage(tester, locale: const Locale('de'));
    await tester.tap(find.text('Analysieren').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Aufräumen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cleanup-clean-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cleanup-confirm-ok')));
    await tester.pumpAndSettle();
    expect(
      find.text('10 verschoben; 3 werden benutzt und sind geblieben.'),
      findsOneWidget,
    );
  });

  testWidgets('says when there is nothing to clean up', (tester) async {
    source.suggestions = [];
    await pumpPage(tester, size: const Size(360, 800));
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Clean up'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cleanup-nothing')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('can be stopped, and says the result is incomplete', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await tester.tap(find.byKey(const Key('storage-cancel')));
    expect(source.cancels, 1);
    await finish(tester, cancelled: true);
    expect(find.byKey(const Key('storage-cancelled')), findsOneWidget);
  });

  testWidgets('a chosen folder is analysed; errors are explained', (
    tester,
  ) async {
    await pumpPage(tester, picked: '/home/me/file.txt');
    await tester.tap(find.byKey(const Key('storage-choose-folder')));
    await tester.pump();
    await tester.pump();
    expect(source.scans, ['/home/me/file.txt']);
    source.running!.add(update(ScanUpdateKind.notAFolder));
    await tester.pumpAndSettle();
    expect(find.text('That is a file, not a folder.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('storage-new')));
    await tester.pumpAndSettle();
    expect(find.text('Analyse'), findsNWidgets(2));
  });

  testWidgets('going back from a result does not wait for slow drives', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    // A sleeping disk: reading the drives takes a while.
    final gate = source.volumesGate = Completer<void>();
    final reads = source.volumeReads;
    await tester.tap(find.byKey(const Key('storage-new')));
    await tester.pump();
    expect(source.volumeReads, reads + 1);
    // The chooser is there at once, with the drives known before.
    expect(find.byKey(const Key('storage-choose-folder')), findsOneWidget);
    expect(find.text('Analyse'), findsNWidgets(2));
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Analyse'), findsNWidgets(2));
  });

  testWidgets('a replaced result is not shown stale', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    source.generation = 2; // another scan replaced it
    await tester.tap(find.byKey(const Key('storage-folder-projects')));
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer available'), findsOneWidget);
  });

  testWidgets('shows what grew since the previous analysis', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Changes'));
    await tester.pumpAndSettle();
    expect(find.text('Since Dec 1, 2026 09:30: +400.0 MB'), findsOneWidget);
    expect(find.text('600.0 MB then, 1,000.0 MB now'), findsOneWidget);
    // Largest growth first; caches, new and removed folders are marked.
    final rows = find.byType(LinearProgressIndicator);
    expect(rows, findsNWidgets(3));
    expect(find.text('thumbnails'), findsOneWidget);
    expect(find.text('+300.0 MB'), findsOneWidget);
    expect(find.text('cache'), findsOneWidget);
    expect(find.text('new'), findsOneWidget);
    expect(find.text('gone'), findsOneWidget);
    expect(find.text('−100.0 MB'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('thumbnails')).dy,
      lessThan(tester.getTopLeft(find.text('old')).dy),
    );
    // A removed folder can't be opened.
    expect(find.byTooltip('Open in file manager'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Open in file manager').first);
    await tester.pumpAndSettle();
    expect(actions.calls, ['reveal /data/.cache/thumbnails']);
  });

  testWidgets('the first analysis of a folder says what comes later', (
    tester,
  ) async {
    source.changesInfo = StorageChangesInfo(
      scans: 1,
      afterMs: 0,
      beforeTotal: 0,
      afterTotal: 1000 * mb,
      changes: const [],
    );
    await pumpPage(tester, locale: const Locale('de'));
    await tester.tap(find.text('Analysieren').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Verlauf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-changes-first')), findsOneWidget);
  });

  testWidgets('without a history, changes are explained as unavailable', (
    tester,
  ) async {
    source.changesInfo = null;
    await pumpPage(tester);
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    await finish(tester);
    await tester.tap(find.text('Changes'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('storage-changes-unavailable')),
      findsOneWidget,
    );
  });

  testWidgets('fits a phone in German', (tester) async {
    await pumpPage(
      tester,
      locale: const Locale('de'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Analysieren').first);
    await tester.pump();
    await finish(tester);
    expect(tester.takeException(), isNull);
    expect(
      find.text('1.000,0 MB in 120 Dateien · gelesen in 3 s'),
      findsOneWidget,
    );
    await tester.tap(find.text('Verlauf'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('thumbnails'), findsOneWidget);
  });

  testWidgets('an analysis goes on while another page is shown', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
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
          storageSource: source,
        ),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Storage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Analyse').first);
    await tester.pump();
    // To the overview (which has no live panel) and back.
    await tester.tap(find.byTooltip('Overview'));
    await tester.pumpAndSettle();
    expect(source.cancels, 0);
    await finish(tester);
    await tester.tap(find.byTooltip('Storage'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('storage-summary')), findsOneWidget);
  });

  testWidgets('a phone reaches the other pages through "More"', (tester) async {
    final stream = StreamController<SystemSample>();
    final controller = MonitorController(stream.stream);
    addTearDown(() async {
      controller.dispose();
      await stream.close();
    });
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        HomeShell(
          controller: controller,
          sampleInterval: const Duration(seconds: 1),
          onSampleIntervalChanged: (_) {},
          storageSource: source,
        ),
        locale: const Locale('de'),
      ),
    );
    stream.add(sample(t: 0, processes: [process(1, 'init')]));
    await tester.pumpAndSettle();
    expect(source.volumeReads, 0, reason: 'not read while hidden');
    expect(find.text('Mehr'), findsOneWidget);
    expect(find.text('Speicher'), findsNothing);
    await tester.tap(find.byKey(const Key('nav-more')));
    await tester.pumpAndSettle();
    expect(find.text('Gesperrte Dateien'), findsOneWidget);
    await tester.tap(find.text('Speicher'));
    await tester.pumpAndSettle();
    expect(source.volumeReads, 1);
    expect(find.text('Was belegt den Speicherplatz?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('time span, analysis and file order stay in place (L1)', (
    tester,
  ) async {
    source
      ..spaceOf = {
        '/': [spacePoint(200, 290), spacePoint(100, 300), spacePoint(2, 312)],
      }
      ..analysed = {'/': nowMs - hourMs}
      ..analysesOf = {
        '/': [AnalysisInfo(id: 1, atMs: nowMs - hourMs, totalBytes: 300 * gb)],
      }
      ..recentFilesOf = {
        '/': [
          RecentFileInfo(
            path: '/home/me/Downloads/game.iso',
            bytes: 8 * gb,
            changedMs: nowMs - 30 * hourMs,
            exists: true,
            isCache: false,
          ),
        ],
      };
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('storage-history-open-/')));
    await tester.pumpAndSettle();
    await expectStableSegments(
      tester,
      find.byKey(const Key('storage-history-tabs')),
    );
    await expectStableSegments(
      tester,
      find.byKey(const Key('storage-files-sort')),
    );
    await tester.tap(find.byKey(const Key('storage-history-back')));
    await tester.pumpAndSettle();
    for (final key in ['storage-space-range', 'storage-auto-scan']) {
      final toggle = find.byKey(Key(key));
      await tester.scrollUntilVisible(toggle, 200);
      await tester.pumpAndSettle();
      await expectStableSegments(tester, toggle);
    }
  });
}
