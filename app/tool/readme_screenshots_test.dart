// Renders the screenshots in docs/screenshots/ from a scripted demo, so they
// show what the app is for instead of random curves:
//
//   cd app && flutter test tool/readme_screenshots_test.dart --update-goldens
//
// Not part of `flutter test` (which only runs test/). The demo is eight
// minutes on a 16-thread Windows PC with 32 GB: a browser with video, an
// editor, a Rust build that downloads its crates and then keeps most cores
// busy (3:20–5:30), an antivirus scan (5:20–6:40) and a backup to another
// drive that is still running at the end (from 6:40).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/app_theme.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/process_details_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _cores = 16;
const _gib = 1 << 30;
const _mib = 1 << 20;
const _seconds = 480;

/// The demo's wall-clock start, so labels are the same on every run.
final _demoStart = DateTime(2026, 12, 8, 14, 2);
final _demoStartS = _demoStart.millisecondsSinceEpoch ~/ 1000;

/// 0 → 1 → 0 over [from, to] with soft edges, for a workload's intensity.
double _phase(int t, int from, int to, {int ramp = 8}) {
  if (t < from || t > to) return 0;
  final up = ((t - from) / ramp).clamp(0.0, 1.0);
  final down = ((to - t) / ramp).clamp(0.0, 1.0);
  return math.min(up, down);
}

/// Smooth pseudo-random noise in 0..1, the same on every run.
class _Noise {
  _Noise(int seed) : _random = math.Random(seed);
  final math.Random _random;
  double _value = 0.5;
  double next() => _value = (_value * 0.8 + _random.nextDouble() * 0.2);
}

class _Proc {
  _Proc(this.pid, this.name, this.exe, {this.parent, int start = 0})
    : startTimeS = _demoStartS - start;
  final int pid;
  final String name;
  final String exe;
  final int? parent;
  final int startTimeS;
  final noise = _Noise(0);
}

/// The scripted machine.
class _Demo {
  final _procs = <_Proc>[
    _Proc(4, 'System', r'C:\Windows\System32\ntoskrnl.exe', start: 90000),
    _Proc(812, 'svchost.exe', r'C:\Windows\System32\svchost.exe', parent: 700),
    _Proc(1100, 'dwm.exe', r'C:\Windows\System32\dwm.exe', parent: 700),
    _Proc(3120, 'explorer.exe', r'C:\Windows\explorer.exe', parent: 3000),
    _Proc(
      2210,
      'MsMpEng.exe',
      r'C:\ProgramData\Microsoft\Windows Defender\Platform\MsMpEng.exe',
      parent: 700,
    ),
    _Proc(
      2650,
      'SearchIndexer.exe',
      r'C:\Windows\System32\SearchIndexer.exe',
      parent: 700,
    ),
    _Proc(
      5400,
      'firefox.exe',
      r'C:\Program Files\Mozilla Firefox\firefox.exe',
      parent: 3120,
      start: 5400,
    ),
    for (var i = 0; i < 5; i++)
      _Proc(
        5410 + i,
        'firefox.exe',
        r'C:\Program Files\Mozilla Firefox\firefox.exe',
        parent: 5400,
        start: 5300 - i * 400,
      ),
    _Proc(
      6100,
      'Code.exe',
      r'C:\Users\demo\AppData\Local\Programs\Microsoft VS Code\Code.exe',
      parent: 3120,
      start: 3600,
    ),
    _Proc(
      6120,
      'Code.exe',
      r'C:\Users\demo\AppData\Local\Programs\Microsoft VS Code\Code.exe',
      parent: 6100,
      start: 3590,
    ),
    _Proc(
      6300,
      'OneDrive.exe',
      r'C:\Program Files\Microsoft OneDrive\OneDrive.exe',
      parent: 3120,
      start: 80000,
    ),
    _Proc(
      7000,
      'a-better-taskmanager.exe',
      r'C:\Program Files\a-better-taskmanager\a-better-taskmanager.exe',
      parent: 3120,
      start: 600,
    ),
    _Proc(
      7400,
      'cargo.exe',
      r'C:\Users\demo\.cargo\bin\cargo.exe',
      parent: 6120,
      start: -200,
    ),
    for (var i = 0; i < 6; i++)
      _Proc(
        7410 + i,
        'rustc.exe',
        r'C:\Users\demo\.rustup\toolchains\stable\bin\rustc.exe',
        parent: 7400,
        start: -201 - i,
      ),
    _Proc(
      8100,
      'robocopy.exe',
      r'C:\Windows\System32\Robocopy.exe',
      parent: 3120,
      start: -400,
    ),
  ];

  final _total = _Noise(11);
  final _net = _Noise(12);
  final _video = _Noise(13);

  bool _alive(_Proc p, int t) => switch (p.name) {
    'cargo.exe' || 'rustc.exe' => t >= 200 && t <= 330,
    'robocopy.exe' => t >= 400,
    _ => true,
  };

  /// Per-process load at second [t]: cpu %, memory, read/s, write/s, gpu %.
  (double, int, int, int, double?) _load(_Proc p, int t) {
    final n = p.noise.next();
    final build = _phase(t, 200, 330, ramp: 12);
    final scan = _phase(t, 320, 400);
    final backup = _phase(t, 400, 520);
    switch (p.name) {
      case 'System':
        return (
          0.4 + n * 0.6 + backup * 2,
          160 * _mib,
          (backup * 6 * _mib).round(),
          0,
          null,
        );
      case 'svchost.exe':
        return (0.2 + n * 0.5, 90 * _mib, 0, (n * 200 * 1024).round(), null);
      case 'dwm.exe':
        return (1.2 + n * 1.5, 210 * _mib, 0, 0, 4 + n * 4);
      case 'explorer.exe':
        return (0.3 + n * 0.4, 260 * _mib, 0, 0, null);
      case 'MsMpEng.exe':
        return (
          0.3 + scan * (9 + n * 6) + build * 3,
          (310 + scan * 180).round() * _mib,
          (scan * (140 + n * 60) * _mib + build * 20 * _mib).round(),
          0,
          null,
        );
      case 'SearchIndexer.exe':
        return (0.1 + n * 0.3, 70 * _mib, (n * 300 * 1024).round(), 0, null);
      case 'firefox.exe':
        final main = p.pid == 5400;
        final video = p.pid == 5411;
        return (
          main ? 2.5 + n * 3 : (video ? 3 + _video.next() * 2 : n * 1.2),
          (main ? 820 : (video ? 640 : 260 + (p.pid % 7) * 55)) * _mib,
          0,
          main ? (n * 900 * 1024).round() : 0,
          video ? 11 + n * 5 : null,
        );
      case 'Code.exe':
        return (
          p.pid == 6100 ? 0.8 + n * 1.5 : 0.4 + build * 2,
          (p.pid == 6100 ? 540 : 1100) * _mib,
          0,
          0,
          null,
        );
      case 'OneDrive.exe':
        return (0.2 + backup * 2, 150 * _mib, 0, 0, null);
      case 'a-better-taskmanager.exe':
        return (0.6 + n * 0.4, 180 * _mib, 0, 0, 1 + n);
      case 'cargo.exe':
        return (0.5 + n, 120 * _mib, 0, (build * 4 * _mib).round(), null);
      case 'rustc.exe':
        return (
          build * (8 + n * 4),
          ((300 + n * 500) * build).round() * _mib + 40 * _mib,
          (build * 15 * _mib * n).round(),
          (build * 25 * _mib * n).round(),
          null,
        );
      case 'robocopy.exe':
        return (
          backup * (2 + n * 2),
          30 * _mib,
          (backup * (180 + n * 70) * _mib).round(),
          (backup * (180 + n * 70) * _mib).round(),
          null,
        );
    }
    return (0, 0, 0, 0, null);
  }

  SystemSample sampleAt(int t, int timestampMs) {
    final processes = <ProcessSample>[];
    var cpu = 0.0;
    var memory = 9.2 * _gib;
    var read = 0;
    var write = 0;
    for (final p in _procs) {
      if (!_alive(p, t)) continue;
      final (c, m, r, w, g) = _load(p, t);
      cpu += c;
      memory += m;
      read += r;
      write += w;
      processes.add(
        ProcessSample(
          pid: p.pid,
          parentPid: p.parent,
          name: p.name,
          exePath: p.exe,
          cpuPercent: c,
          memoryBytes: m,
          diskReadBytesPerSec: r,
          diskWriteBytesPerSec: w,
          gpuPercent: g,
          startTimeS: p.startTimeS,
          swapBytes: p.name == 'firefox.exe' ? 40 * _mib : 2 * _mib,
        ),
      );
    }
    cpu = math.min(100, cpu + 1 + _total.next());
    final build = _phase(t, 200, 330, ramp: 12);
    final backup = _phase(t, 400, 520);
    final scan = _phase(t, 320, 400);
    final net = _net.next();
    final download = _phase(t, 204, 228, ramp: 3) * (38 + net * 12) * _mib;
    final upload = backup * (3 + net * 2) * _mib;
    final perCore = Float32List.fromList([
      for (var i = 0; i < _cores; i++)
        (cpu * (0.7 + 0.6 * ((i * 7 + t) % 5) / 4)).clamp(0, 100).toDouble(),
    ]);
    return SystemSample(
      timestampMs: timestampMs,
      cpuTotal: cpu,
      cpuPerCore: perCore,
      memoryUsedBytes: memory.round(),
      memoryTotalBytes: 32 * _gib,
      swapUsedBytes: (2.1 * _gib + build * 0.6 * _gib).round(),
      swapTotalBytes: 8 * _gib,
      processCount: 212 + processes.length,
      processes: processes,
      paging: PagingSample(
        pageInBytesPerSec: (build * 4 * _mib * net).round(),
        pageOutBytesPerSec: (build * 2 * _mib * net).round(),
        commitUsedBytes: (memory + 3.4 * _gib).round(),
        commitLimitBytes: 40 * _gib,
      ),
      drives: [
        DriveSample(
          name: 'C:',
          model: 'NVMe SSD 1 TB',
          activePercent: math.min(
            100,
            2 + read / (12 * _mib) + scan * 20 + build * 15,
          ),
          readBytesPerSec: read,
          writeBytesPerSec: (write * 0.3).round(),
        ),
        DriveSample(
          name: 'D:',
          model: 'SATA SSD 2 TB',
          activePercent: backup * (70 + net * 25),
          readBytesPerSec: 0,
          writeBytesPerSec: (backup * (180 + net * 70) * _mib).round(),
        ),
        // A USB stick, plugged in for a while: its own line.
        if (t >= 240 && t < 380)
          DriveSample(
            name: 'E:',
            model: 'USB Flash Drive 64 GB',
            activePercent: _phase(t, 250, 300, ramp: 4) * (85 + net * 15),
            readBytesPerSec: (_phase(t, 250, 300, ramp: 4) * 28 * _mib).round(),
            writeBytesPerSec: 0,
          ),
      ],
      networks: [
        NetworkSample(
          name: 'Ethernet',
          receivedBytesPerSec:
              (download + net * 400 * 1024 + 2 * _mib * _video.next()).round(),
          sentBytesPerSec: (upload + net * 120 * 1024).round(),
        ),
        NetworkSample(
          name: 'Wi-Fi',
          receivedBytesPerSec: (net * 900 * 1024).round(),
          sentBytesPerSec: (net * 200 * 1024).round(),
        ),
      ],
      gpus: [
        GpuSample(
          id: 'gpu0',
          name: 'Graphics adapter',
          engines: [
            GpuEngineSample(
              engine: GpuEngineType.graphics,
              percent: 6 + net * 8,
            ),
            GpuEngineSample(
              engine: GpuEngineType.videoDecode,
              percent: 14 + net * 6,
            ),
            GpuEngineSample(engine: GpuEngineType.copy, percent: net * 3),
          ],
          dedicatedUsedBytes: (2.3 * _gib).round(),
          dedicatedTotalBytes: 8 * _gib,
          sharedUsedBytes: 400 * _mib,
          sharedTotalBytes: 16 * _gib,
        ),
      ],
    );
  }
}

/// Answers like Windows would for the demo processes.
class _DemoActions implements ProcessActions {
  @override
  Future<ProcessInfoResult> details(ProcessSample p) async => ProcessInfoResult(
    status: ActionStatus.done,
    info: ProcessInfo(
      pid: p.pid,
      parentPid: p.parentPid,
      name: p.name,
      exePath: p.exePath,
      commandLine: [
        p.exePath ?? p.name,
        '-contentproc',
        '--channel=5400.7',
        'tab',
      ],
      workingDir: r'C:\Program Files\Mozilla Firefox',
      user: r'DEMO-PC\demo',
      startTimeS: p.startTimeS,
      state: ProcessRunState.running,
      threads: 38,
      handles: 1214,
      company: 'Mozilla Corporation',
      description: 'Firefox',
      version: '146.0.1',
      signature: FileSignature.valid,
      signer: 'Mozilla Corporation',
    ),
  );

  @override
  Future<List<int>?> affinity(ProcessSample p) async => [
    for (var i = 0; i < _cores; i++) i,
  ];

  // Like Windows without the elevated service.
  @override
  Future<List<ThreadCpuSample>?> threadCpus(ProcessSample p) async => null;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No program icons (the placeholder shows), so the screenshots carry no
/// third-party logos.
class _DemoIcons implements ProcessIconSource {
  @override
  Future<Uint8List?> icon(String name, String? exePath) async => null;
}

Future<void> _loadFonts() async {
  // The Material fonts ship with Flutter; the engine's test binary sits in
  // the same cache.
  var dir = File(Platform.resolvedExecutable).parent;
  while (!Directory('${dir.path}/artifacts/material_fonts').existsSync()) {
    if (dir.parent.path == dir.path) {
      throw StateError('Material fonts not found');
    }
    dir = dir.parent;
  }
  final fonts = '${dir.path}/artifacts/material_fonts';
  ByteData bytes(String file) =>
      ByteData.sublistView(File('$fonts/$file').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final f in [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Italic.ttf',
  ]) {
    roboto.addFont(Future.value(bytes(f)));
  }
  await roboto.load();
  // The app's own fonts, from its assets.
  ByteData asset(String file) =>
      ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync());
  for (final (family, files) in [
    (
      'Inter',
      [
        'Inter-Regular.ttf',
        'Inter-Medium.ttf',
        'Inter-SemiBold.ttf',
        'Inter-Bold.ttf',
      ],
    ),
    (
      'JetBrains Mono',
      ['JetBrainsMono-Regular.ttf', 'JetBrainsMono-Medium.ttf'],
    ),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(asset(f)));
    }
    await loader.load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(bytes('MaterialIcons-Regular.otf')))).load();
}

/// Opens the details of a browser process from the process list.
Future<void> _openDetails(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
  await tester.pumpAndSettle();
  final row = find.byKey(const Key('row-p:5411'));
  await tester.tap(row);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(ProcessDetailsSheet), findsOne);
}

void main() {
  Future<void> shoot(
    WidgetTester tester, {
    required String file,
    required Brightness brightness,
    Size size = const Size(1440, 900),
    double pixelRatio = 1,
    String folder = 'docs/screenshots',
    Locale locale = const Locale('en'),
    ProcessView processView = ProcessView.list,
    Future<void> Function(WidgetTester tester)? then,
  }) async {
    await tester.runAsync(_loadFonts);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = pixelRatio;
      addTearDown(tester.view.reset);
      final demo = _Demo();
      final stream = StreamController<SystemSample>();
      final controller = MonitorController(stream.stream);
      addTearDown(controller.dispose);
      final settings = AppSettings.inMemory()
        ..chartRange = const Duration(minutes: 5)
        // Single processes by default, so the details open on one browser
        // process.
        ..processView = processView
        ..themeMode = brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          debugShowCheckedModeBanner: false,
          theme: appTheme(brightness),
          home: HomeShell(
            controller: controller,
            settings: settings,
            sampleInterval: const Duration(seconds: 1),
            onSampleIntervalChanged: (_) {},
            processActions: _DemoActions(),
            processIconSource: _DemoIcons(),
            onToggleTheme: (_) {},
          ),
        ),
      );
      final start = _demoStart.millisecondsSinceEpoch;
      for (var t = 0; t <= _seconds; t++) {
        stream.add(demo.sampleAt(t, start + t * 1000));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      // Decode images (the app icon) before the picture is taken.
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await tester.pumpAndSettle();
      await then?.call(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../../$folder/$file.png'),
      );
      await stream.close();
    } finally {
      // Reset inside the test: the binding checks it before tear-down.
      debugDefaultTargetPlatformOverride = null;
    }
  }

  testWidgets('overview, dark', (tester) async {
    await shoot(tester, file: 'overview-dark', brightness: Brightness.dark);
  });

  testWidgets('overview, light', (tester) async {
    await shoot(tester, file: 'overview-light', brightness: Brightness.light);
  });

  testWidgets('processes with details', (tester) async {
    await shoot(
      tester,
      file: 'process-details',
      brightness: Brightness.light,
      then: _openDetails,
    );
  });

  testWidgets('phone, German, dark', (tester) async {
    await shoot(
      tester,
      file: 'phone-de-dark',
      brightness: Brightness.dark,
      size: const Size(400, 860),
      locale: const Locale('de'),
    );
  });

  // Microsoft Store screenshots: 1920 × 1080 at 125 % scaling, as on a
  // typical laptop, in both languages.
  group('store', () {
    for (final (lang, locale) in [
      ('en', const Locale('en')),
      ('de', const Locale('de')),
    ]) {
      Future<void> store(
        WidgetTester tester,
        String name,
        Brightness brightness, {
        ProcessView processView = ProcessView.list,
        Future<void> Function(WidgetTester tester)? then,
      }) => shoot(
        tester,
        file: '$lang/$name',
        folder: 'store/screenshots',
        brightness: brightness,
        size: const Size(1920, 1080),
        pixelRatio: 1.25,
        locale: locale,
        processView: processView,
        then: then,
      );

      testWidgets('$lang the moment it got slow', (tester) async {
        await store(
          tester,
          '1-moment-dark',
          Brightness.dark,
          then: _selectBuild,
        );
      });
      testWidgets('$lang apps', (tester) async {
        await store(
          tester,
          '2-apps-light',
          Brightness.light,
          processView: ProcessView.apps,
          then: _openProcesses,
        );
      });
      testWidgets('$lang process details', (tester) async {
        await store(
          tester,
          '3-process-details',
          Brightness.dark,
          then: _openDetails,
        );
      });
      testWidgets('$lang overview, light', (tester) async {
        await store(tester, '4-overview-light', Brightness.light);
      });
    }
  });
}

/// Clicks the CPU chart in the middle of the build, so the busiest processes
/// of that moment show.
Future<void> _selectBuild(WidgetTester tester) async {
  final chart = tester.getRect(find.byKey(const Key('chart-cpu')));
  // The chart shows the last five minutes (180–480 s); the build peaks
  // around 270 s. Left of the plot are the axis labels.
  const plotLeft = 100.0, plotRight = 25.0;
  final x = chart.left + plotLeft + (chart.width - plotLeft - plotRight) * 0.3;
  await tester.tapAt(Offset(x, chart.center.dy));
  await tester.pumpAndSettle();
}

/// Opens the process list.
Future<void> _openProcesses(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.list_alt_outlined).first);
  await tester.pumpAndSettle();
}
