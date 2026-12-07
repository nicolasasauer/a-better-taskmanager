import 'package:material_ui/material_ui.dart';

import 'src/rust/api/monitor.dart';
import 'src/rust/frb_generated.dart';
import 'src/ui/chart_colors.dart';
import 'src/ui/dashboard_page.dart';

const sampleInterval = Duration(milliseconds: 500);

Future<void> main() async {
  await RustLib.init();
  runApp(
    TaskManagerApp(
      samples: watchSystem(intervalMs: sampleInterval.inMilliseconds),
    ),
  );
}

class TaskManagerApp extends StatelessWidget {
  const TaskManagerApp({super.key, required this.samples});

  final Stream<SystemSample> samples;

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
      title: 'a better taskmanager',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: _theme(Brightness.light, ChartColors.light),
      darkTheme: _theme(Brightness.dark, ChartColors.dark),
      home: DashboardPage(samples: samples, sampleInterval: sampleInterval),
    );
  }
}
