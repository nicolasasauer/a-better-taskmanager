import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'l10n/generated/app_localizations.dart';
import 'src/model/system_log.dart';
import 'src/rust/api/monitor.dart';
import 'src/rust/api/storage.dart' as storage;
import 'src/model/events.dart';
import 'src/rust/frb_generated.dart';
import 'src/model/app_settings.dart';
import 'src/model/autostart.dart';
import 'src/model/history.dart';
import 'src/model/app_color_slots.dart';
import 'src/model/mcp.dart';
import 'src/model/monitor_controller.dart';
import 'src/model/update_check.dart';
import 'src/model/window_mode.dart';
import 'src/ui/about.dart' show repositoryUrl;
import 'src/ui/app_theme.dart';
import 'src/ui/dashboard_page.dart';
import 'src/ui/home_shell.dart';
import 'src/ui/process_colors.dart';
import 'src/ui/shown_listenable_builder.dart';
import 'src/ui/theme_reveal.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerFontLicenses();
  await RustLib.init();
  final settings = await AppSettings.load();
  // Apps keep their colours across restarts.
  ProcessColors.slots = AppColorSlots(
    slotCount: ProcessColors.light.length,
    stored: settings.appColors,
    onChanged: (encoded) => settings.appColors = encoded,
  );
  final stored = settings.sampleInterval;
  final initial = Duration(
    milliseconds: setSampleInterval(
      intervalMs:
          (sampleIntervalOptions.contains(stored)
                  ? stored!
                  : recommendedSampleInterval)
              .inMilliseconds,
    ),
  );
  // Opened before sampling starts, so the first samples are recorded too.
  final history = await RustHistoryService.open(settings.historyRetention);
  // Background work on the drives starts with the app, not with the page.
  if (!Platform.isAndroid) {
    final every = settings.autoScan.hours;
    if (every > 0) storage.setAutoScan(everyHours: every);
    if (settings.watchFiles) unawaited(storage.setFileWatch(enabled: true));
  }
  runApp(
    TaskManagerApp(
      samples: watchSystem(),
      fileActivity: Platform.isAndroid ? null : _fileActivity,
      settings: settings,
      history: history,
      initialSampleInterval: initial,
      setSampleInterval: (d) => Duration(
        milliseconds: setSampleInterval(intervalMs: d.inMilliseconds),
      ),
    ),
  );
}

/// What the live file watch noticed since the last call, as events.
Future<List<MonitorEvent>> _fileActivity() async => [
  for (final a in await storage.takeFileActivity())
    MonitorEvent(
      a.atMs,
      a.kind == 'cacheGrew' ? EventKind.cacheGrew : EventKind.bigFile,
      path: a.path,
      bytes: a.bytes,
    ),
];

class TaskManagerApp extends StatefulWidget {
  const TaskManagerApp({
    super.key,
    required this.samples,
    required this.initialSampleInterval,
    required this.setSampleInterval,
    this.settings,
    this.history,
    this.fileActivity,
  });

  final Stream<SystemSample> samples;

  /// Fetches what the live file watch noticed, if it runs.
  final Future<List<MonitorEvent>> Function()? fileActivity;

  /// The user's stored choices; kept in memory only if not given.
  final AppSettings? settings;

  /// The history on disk, if there is one.
  final HistoryService? history;
  final Duration initialSampleInterval;

  /// Applies a new sampling interval and returns the one actually used.
  final Duration Function(Duration requested) setSampleInterval;

  @override
  State<TaskManagerApp> createState() => _TaskManagerAppState();
}

class _TaskManagerAppState extends State<TaskManagerApp> {
  // Sampling keeps its interval while the window is minimised or hidden:
  // the history is recorded from these samples, so slowing them down would
  // leave it coarser exactly while nobody watches. Flutter draws no frames
  // while the window is hidden, so the charts cost nothing then.
  late Duration _sampleInterval = widget.initialSampleInterval;
  late final MonitorController _controller = MonitorController(
    widget.samples,
    onEvents: widget.history?.recordEvents,
  );
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late ThemeMode _themeMode = _settings.themeMode;
  final _reveal = GlobalKey<ThemeRevealState>();

  /// Whether the toggle switched the theme last: [ThemeReveal] shows the
  /// change (or, without animations, it is immediate), so the theme itself
  /// doesn't blend. A change of the system's mode still blends.
  bool _toggled = false;

  /// Switches between light and dark, revealed from [origin].
  void _toggleTheme(Offset origin) {
    final dark = switch (_themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    _reveal.currentState?.capture(origin);
    setState(() {
      _toggled = true;
      _themeMode = dark ? ThemeMode.light : ThemeMode.dark;
      _settings.themeMode = _themeMode;
    });
  }

  Timer? _fileTimer;

  /// Looks for new releases where nothing else updates the app: not in the
  /// Store's package (it updates itself) and not in development builds.
  late final _updates = UpdateChecker(
    settings: _settings,
    source: GitHubReleaseSource(Uri.parse(repositoryUrl).path.substring(1)),
    currentVersion: () async => (await PackageInfo.fromPlatform()).version,
    supported: kReleaseMode && !isStoreInstall(),
  );
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    // A little after the start, so it never competes with the first frames;
    // then hourly, for an app left running for days (the checker asks
    // GitHub at most once a day).
    _updateTimer = Timer(const Duration(seconds: 5), () {
      _updates.checkIfDue();
      _updateTimer = Timer.periodic(
        const Duration(hours: 1),
        (_) => _updates.checkIfDue(),
      );
    });
    final fetch = widget.fileActivity;
    if (fetch != null) {
      // One check at a time (a saturated disk can make one slow), and a
      // failed check only skips this round.
      var busy = false;
      _fileTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        if (busy) return;
        busy = true;
        try {
          final found = await fetch();
          if (mounted) _controller.addEvents(found);
        } catch (e) {
          debugPrint('File activity: $e');
        } finally {
          busy = false;
        }
      });
    }
  }

  @override
  void dispose() {
    _fileTimer?.cancel();
    _updateTimer?.cancel();
    _updates.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ThemeReveal(
      key: _reveal,
      child: MaterialApp(
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        // Lets lists behind a dialog hold still (ShownListenableBuilder).
        navigatorObservers: [DialogObserver()],
        themeMode: _themeMode,
        themeAnimationDuration: _toggled
            ? Duration.zero
            : kThemeAnimationDuration,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        home: HomeShell(
          controller: _controller,
          settings: _settings,
          history: widget.history,
          sampleInterval: _sampleInterval,
          onSampleIntervalChanged: (requested) => setState(() {
            _sampleInterval = widget.setSampleInterval(requested);
            _settings.sampleInterval = _sampleInterval;
          }),
          onToggleTheme: _toggleTheme,
          themeMode: _themeMode,
          onThemeModeChanged: (mode) => setState(() {
            _toggled = false;
            _themeMode = mode;
            _settings.themeMode = mode;
          }),
          // An assistant runs the server on the computer the app runs on.
          mcpSource: Platform.isAndroid ? null : const RustMcpSource(),
          autostartSource: Platform.isWindows || Platform.isLinux
              ? const RustAutostartSource()
              : null,
          // The Windows event log and the systemd journal.
          systemLogSource: Platform.isWindows || Platform.isLinux
              ? const RustSystemLogSource()
              : null,
          updateChecker: _updates.supported ? _updates : null,
          // The runners of Windows and Linux can change their window.
          windowMode: Platform.isWindows || Platform.isLinux
              ? const NativeWindowMode()
              : null,
        ),
      ),
    );
  }
}

/// The bundled fonts' licences, shown with the others in the About dialog.
void _registerFontLicenses() {
  for (final (family, file) in [
    ('Inter', 'assets/fonts/Inter-OFL.txt'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono-OFL.txt'),
  ]) {
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString(file));
    });
  }
}
