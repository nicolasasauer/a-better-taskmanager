// The scripted demo machine behind the screenshots in docs/: eight minutes
// on a 16-thread Windows PC with 32 GB – a browser with video, an editor, a
// Rust build that keeps most cores busy (3:20–5:30), an antivirus scan
// (5:20–6:40) and a backup to another drive that is still running at the
// end (from 6:40). Used by readme_screenshots_test.dart and
// design_review_test.dart.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/model/app_settings.dart';
import 'package:a_better_taskmanager/src/model/capabilities.dart';
import 'package:a_better_taskmanager/src/model/connections.dart';
import 'package:a_better_taskmanager/src/model/services.dart';
import 'package:a_better_taskmanager/src/model/startup.dart';
import 'package:a_better_taskmanager/src/model/storage.dart';
import 'package:a_better_taskmanager/src/model/update_check.dart';
import 'package:a_better_taskmanager/src/model/window_mode.dart';
import 'package:a_better_taskmanager/src/model/monitor_controller.dart';
import 'package:a_better_taskmanager/src/model/process_actions.dart';
import 'package:a_better_taskmanager/src/model/process_arrangement.dart';
import 'package:a_better_taskmanager/src/model/process_icons.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/app_theme.dart';
import 'package:a_better_taskmanager/src/ui/home_shell.dart';
import 'package:a_better_taskmanager/src/ui/shown_listenable_builder.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'demo_sources.dart';

export 'demo_sources.dart' show DemoSources;

const _cores = 16;
const _gib = 1 << 30;
const _mib = 1 << 20;
const demoSeconds = 480;

/// The demo's wall-clock start, so labels are the same on every run.
final demoStart = DateTime(2026, 12, 8, 14, 2);
final demoStartS = demoStart.millisecondsSinceEpoch ~/ 1000;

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
    : startTimeS = demoStartS - start;
  final int pid;
  final String name;
  final String exe;
  final int? parent;
  final int startTimeS;
  final noise = _Noise(0);
}

/// The scripted machine.
class Demo {
  /// The sensors of second t, if the demo has any.
  SensorsSample Function(int t)? sensors;

  /// The network adapters at second t, in place of the demo's own.
  List<NetworkSample> Function(int t)? networks;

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
      'glasstask.exe',
      r'C:\Program Files\GlassTask\glasstask.exe',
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
      case 'glasstask.exe':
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

  /// Whether processes report their network traffic (like Windows with
  /// administrator rights or the background service).
  bool networkPerProcess = true;

  /// The disk figures per process count all I/O (Windows without
  /// administrator rights or the background service).
  bool diskAllIo = false;

  SystemSample sampleAt(int t, int timestampMs) {
    final processes = <ProcessSample>[];
    // Each process's network traffic, filled in once the totals are known.
    final traffic = <(_Proc, (double, int, int, int, double?))>[];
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
      traffic.add((p, (c, m, r, w, g)));
    }
    cpu = math.min(100, cpu + 1 + _total.next());
    final build = _phase(t, 200, 330, ramp: 12);
    final backup = _phase(t, 400, 520);
    final scan = _phase(t, 320, 400);
    final net = _net.next();
    final download = _phase(t, 204, 228, ramp: 3) * (38 + net * 12) * _mib;
    final upload = backup * (3 + net * 2) * _mib;
    final video = _video.next();
    // Who moves the bytes: cargo fetches crates as the build starts, the
    // video plays in a browser tab, OneDrive uploads the backup.
    (int, int) trafficOf(_Proc p) => switch (p.name) {
      'cargo.exe' => (download.round(), (download * 0.01).round()),
      'firefox.exe' when p.pid == 5411 => (
        (2 * _mib * video + net * 600 * 1024).round(),
        (net * 40 * 1024).round(),
      ),
      'firefox.exe' when p.pid == 5400 => (
        (net * 250 * 1024).round(),
        (net * 60 * 1024).round(),
      ),
      'OneDrive.exe' => (
        (backup * net * 100 * 1024).round(),
        (upload * 0.97).round(),
      ),
      'svchost.exe' => ((net * 150 * 1024).round(), (net * 50 * 1024).round()),
      'Code.exe' when p.pid == 6100 => (
        (net * 50 * 1024).round(),
        (net * 20 * 1024).round(),
      ),
      _ => (0, 0),
    };
    for (final (p, (c, m, r, w, g)) in traffic) {
      final (down, up) = trafficOf(p);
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
          netReceivedBytesPerSec: networkPerProcess ? down : null,
          netSentBytesPerSec: networkPerProcess ? up : null,
        ),
      );
    }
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
      networks:
          networks?.call(t) ??
          [
            NetworkSample(
              name: 'Ethernet',
              isVirtual: false,
              receivedBytesPerSec:
                  (download + net * 400 * 1024 + 2 * _mib * video).round(),
              sentBytesPerSec: (upload + net * 120 * 1024).round(),
            ),
            NetworkSample(
              name: 'Wi-Fi',
              isVirtual: false,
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
      processDiskAllIo: diskAllIo,
      sensors: sensors?.call(t),
    );
  }

  /// The second [t] read [ticks] times, like a fast sampling interval: the
  /// total CPU jumps from reading to reading (bursty, averaging to the
  /// second's value), the process list and the other figures come with the
  /// last reading only, as they do in the app.
  List<SystemSample> ticksAt(int t, int timestampMs, int ticks) {
    final full = sampleAt(t, timestampMs);
    if (ticks <= 1) return [full];
    final random = math.Random(t * 31 + 7);
    // Bursts: most readings near the mean, some far above or below.
    final weights = [
      for (var i = 0; i < ticks; i++)
        math.max(
          0.05,
          1 +
              (random.nextDouble() - 0.5) * 0.6 +
              (random.nextDouble() < 0.12 ? random.nextDouble() * 1.1 : 0),
        ),
    ];
    final mean = weights.reduce((a, b) => a + b) / ticks;
    final stepMs = 1000 ~/ ticks;
    return [
      for (var i = 0; i < ticks; i++)
        if (i == ticks - 1)
          full
        else
          SystemSample(
            timestampMs: timestampMs - (ticks - 1 - i) * stepMs,
            cpuTotal: (full.cpuTotal * weights[i] / mean).clamp(0, 100),
            cpuPerCore: full.cpuPerCore,
            memoryUsedBytes: full.memoryUsedBytes,
            memoryTotalBytes: full.memoryTotalBytes,
            swapUsedBytes: full.swapUsedBytes,
            swapTotalBytes: full.swapTotalBytes,
            processCount: full.processCount,
            processDiskAllIo: diskAllIo,
          ),
    ];
  }
}

/// Answers like Windows would for the demo processes.
class DemoActions implements ProcessActions {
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
class DemoIcons implements ProcessIconSource {
  @override
  Future<Uint8List?> icon(String name, String? exePath) async => null;
}

Future<void> loadFonts() async {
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

/// Pumps the app on the demo machine, plays the eight minutes and settles:
/// [size] in physical pixels at [pixelRatio], [locale], [brightness], the process view.
/// Returns the sample stream to close at the end.
Future<StreamController<SystemSample>> pumpDemo(
  WidgetTester tester, {
  required Brightness brightness,
  Size size = const Size(1440, 900),
  double pixelRatio = 1,
  Locale locale = const Locale('en'),
  ProcessView processView = ProcessView.list,
  DemoSources? sources,
  List<String> comparedApps = const [],
  bool networkPerProcess = true,
  bool diskAllIo = false,
  UpdateChecker Function(AppSettings settings)? updates,
  ProcessIconSource? icons,
  WindowMode? windowMode,
  Duration chartRange = const Duration(minutes: 5),
  int ticksPerSecond = 1,
  int fastSeconds = 0,
  void Function(AppSettings settings)? configure,
  SensorsSample Function(int t)? sensors,
  List<NetworkSample> Function(int t)? networks,
}) async {
  await tester.runAsync(loadFonts);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  final demo = Demo()
    ..networkPerProcess = networkPerProcess
    ..diskAllIo = diskAllIo
    ..sensors = sensors
    ..networks = networks;
  final stream = StreamController<SystemSample>();
  final controller = MonitorController(stream.stream);
  addTearDown(controller.dispose);
  final settings = AppSettings.inMemory()
    ..chartRange = chartRange
    // Single processes by default, so the details open on one browser
    // process.
    ..processView = processView
    ..comparedApps = comparedApps
    ..themeMode = brightness == Brightness.dark
        ? ThemeMode.dark
        : ThemeMode.light;
  configure?.call(settings);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      navigatorObservers: [DialogObserver()],
      theme: appTheme(brightness),
      home: HomeShell(
        controller: controller,
        settings: settings,
        sampleInterval: Duration(
          milliseconds: ticksPerSecond > 1 ? 1000 ~/ ticksPerSecond : 1000,
        ),
        onSampleIntervalChanged: (_) {},
        processActions: DemoActions(),
        processIconSource: icons ?? DemoIcons(),
        onToggleTheme: (_) {},
        connectionSource: sources?.connections ?? const RustConnectionSource(),
        startupSource: sources?.startup ?? const RustStartupSource(),
        serviceSource: sources?.services ?? const RustServiceSource(),
        storageSource: sources?.storage ?? const RustStorageSource(),
        capabilitySource: sources?.capabilities ?? const RustCapabilitySource(),
        systemLogSource: sources?.systemLog,
        autostartSource: sources?.autostart,
        history: sources?.history,
        themeMode: sources == null ? null : ThemeMode.system,
        onThemeModeChanged: sources == null ? null : (_) {},
        updateChecker: updates?.call(settings),
        windowMode: windowMode,
      ),
    ),
  );
  final start = demoStart.millisecondsSinceEpoch;
  for (var t = 0; t <= demoSeconds; t++) {
    final ticks = t > demoSeconds - fastSeconds ? ticksPerSecond : 1;
    for (final sample in demo.ticksAt(t, start + t * 1000, ticks)) {
      stream.add(sample);
      await tester.pump();
    }
  }
  await tester.pumpAndSettle();
  // Decode images (the app icon) before the picture is taken.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await tester.pumpAndSettle();
  return stream;
}

/// Stands in for the runner's window code: the mini view makes the test's
/// window small, the full view gives it back its size.
class DemoWindowMode implements WindowMode {
  DemoWindowMode(this.tester);

  final WidgetTester tester;
  Size? _full;

  @override
  Future<WindowChange?> enterMini(Size size, {Offset? position}) async {
    _full = tester.view.physicalSize;
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    return const WindowChange();
  }

  @override
  Future<WindowChange> exitMini() async {
    if (_full case final full?) tester.view.physicalSize = full;
    return const WindowChange(miniPosition: Offset(1600, 40));
  }

  @override
  Future<void> animate() async {}

  @override
  Future<void> startDrag() async {}
}
