import 'package:material_ui/material_ui.dart';

import 'l10n/generated/app_localizations.dart';
import 'src/rust/api/monitor.dart';
import 'src/rust/frb_generated.dart';
import 'src/model/app_settings.dart';
import 'src/model/history.dart';
import 'src/model/monitor_controller.dart';
import 'src/ui/chart_colors.dart';
import 'src/ui/dashboard_page.dart';
import 'src/ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final settings = await AppSettings.load();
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
  runApp(
    TaskManagerApp(
      samples: watchSystem(),
      settings: settings,
      history: history,
      initialSampleInterval: initial,
      setSampleInterval: (d) => Duration(
        milliseconds: setSampleInterval(intervalMs: d.inMilliseconds),
      ),
    ),
  );
}

class TaskManagerApp extends StatefulWidget {
  const TaskManagerApp({
    super.key,
    required this.samples,
    required this.initialSampleInterval,
    required this.setSampleInterval,
    this.settings,
    this.history,
  });

  final Stream<SystemSample> samples;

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
  late Duration _sampleInterval = widget.initialSampleInterval;
  late final MonitorController _controller = MonitorController(
    widget.samples,
    onEvents: widget.history?.recordEvents,
  );
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static ThemeData _theme(Brightness brightness, ChartColors chart) =>
      ThemeData(
        colorSchemeSeed: const Color(0xFF338CED),
        brightness: brightness,
        extensions: [chart],
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: chart.grid),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: _theme(Brightness.light, ChartColors.light),
      darkTheme: _theme(Brightness.dark, ChartColors.dark),
      home: HomeShell(
        controller: _controller,
        settings: _settings,
        history: widget.history,
        sampleInterval: _sampleInterval,
        onSampleIntervalChanged: (requested) => setState(() {
          _sampleInterval = widget.setSampleInterval(requested);
          _settings.sampleInterval = _sampleInterval;
        }),
      ),
    );
  }
}
