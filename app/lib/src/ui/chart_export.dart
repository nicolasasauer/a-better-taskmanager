import 'package:file_selector/file_selector.dart' as picker;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_stacks.dart';
import '../model/devices.dart';
import '../model/export.dart';
import '../model/history.dart';
import '../model/monitor_controller.dart';
import '../model/process_history.dart' show ProcessMetric;
import '../model/stored_history.dart';
import '../model/table_export.dart';
import '../rust/api/history.dart' show HistoryAppPoints, HistoryDeviceSeries;
import 'dashboard_page.dart' show OverviewChart;
import 'design.dart';
import 'export_dialog.dart';

/// The lines of chart [which] for an export, in their own units: live
/// from [controller], or from [window] (a stored span, read again at the
/// export's resolution). What the chart draws, with the apps of a stacked
/// chart and each device of a chart with a line per device.
List<ExportSeries> chartExportSeries(
  OverviewChart which, {
  required MonitorController controller,
  required int fromMs,
  required int toMs,
  StoredWindow? window,
}) {
  final w = window;
  ExportSeries total(
    String name,
    String unit,
    String description,
    List<ChartPoint> live,
    StoredSeries? stored, {
    double scale = 1,
  }) => w == null
      ? ExportSeries(name, unit, description, live, scale: scale)
      : ExportSeries(
          name,
          unit,
          description,
          stored?.average ?? const [],
          peaks: stored?.peak ?? const [],
          scale: scale,
        );

  List<ExportSeries> devices(
    String name,
    String unit,
    String description,
    List<DeviceSeries> series,
  ) => [
    for (final s in series)
      ExportSeries(
        name,
        unit,
        description,
        s.points,
        peaks: s.peaks,
      ).about(deviceLabel(s.key)),
  ];

  List<ExportSeries> apps(
    String name,
    String unit,
    String description,
    AppStack stack,
  ) {
    if (stack.isEmpty) return const [];
    List<ChartPoint> line(List<double> values) => [
      for (final (i, t) in stack.timestampsMs.indexed) ChartPoint(t, values[i]),
    ];
    return [
      for (final (i, app) in stack.names.indexed)
        ExportSeries(name, unit, description, line(stack.values[i])).about(app),
      ExportSeries(
        name,
        unit,
        '$description; all other apps added up',
        line(stack.other),
      ).about('other apps'),
    ];
  }

  AppStack appStack(ProcessMetric metric) =>
      w?.appStack(metric) ??
      controller.processHistory.appStack(metric, fromMs, toMs);

  const appHint = 'the processes of one program added up';
  final memoryTotal = controller.latest?.memoryTotalBytes ?? 0;
  return switch (which) {
    OverviewChart.cpu => [
      total(
        'cpu',
        'percent',
        'CPU usage of the whole machine, 0-100',
        controller.cpu,
        w?.cpu,
      ),
      ...apps(
        'app_cpu',
        'percent',
        "An app's share of the machine's CPU capacity, 0-100 ($appHint)",
        appStack(ProcessMetric.cpu),
      ),
    ],
    OverviewChart.memory => [
      total(
        'memory_used',
        'percent',
        'Memory in use, percent of the installed memory',
        controller.memory,
        w?.memory,
      ),
      if (memoryTotal > 0)
        total(
          'memory_used',
          'bytes',
          'Memory in use, in bytes',
          controller.memory,
          w?.memory,
          scale: memoryTotal / 100,
        ),
      ...apps(
        'app_memory',
        'bytes',
        "An app's memory in RAM, in bytes ($appHint)",
        appStack(ProcessMetric.memory),
      ),
    ],
    OverviewChart.paging => [
      total(
        'page_out',
        'bytes_per_sec',
        'Rate at which memory was written to swap / the page file',
        controller.pagingChart,
        w?.paging,
      ),
    ],
    OverviewChart.swap => [
      total(
        'swap_used',
        'bytes',
        'Swap / page file in use, in bytes',
        controller.swap,
        w?.swap,
      ),
    ],
    OverviewChart.diskActive => [
      total(
        'disk_active',
        'percent',
        'Active time of the busiest drive, 0-100',
        controller.driveChart,
        w?.diskActive,
      ),
      ...devices(
        'drive_active',
        'percent',
        "A drive's active time, 0-100",
        w?.drives ?? controller.driveSeries,
      ),
    ],
    OverviewChart.disk => [
      total(
        'disk',
        'bytes_per_sec',
        'Read + write rate over all drives',
        controller.disk,
        w?.disk,
      ),
      ...apps(
        'app_disk',
        'bytes_per_sec',
        "An app's read + write rate ($appHint)",
        appStack(ProcessMetric.disk),
      ),
    ],
    OverviewChart.network => () {
      final directions = w?.adapterDirections ?? controller.networkDirections;
      final (received, sent) =
          w?.networkStacks() ??
          controller.processHistory.networkStacks(fromMs, toMs);
      return [
        total(
          'network',
          'bytes_per_sec',
          'Received + sent rate over all physical network adapters',
          controller.networkChart,
          w?.network,
        ),
        if (directions.isEmpty)
          ...devices(
            'adapter',
            'bytes_per_sec',
            "An adapter's received + sent rate",
            w?.adapters ?? controller.networkSeries,
          )
        else ...[
          ...devices(
            'adapter_received',
            'bytes_per_sec',
            "An adapter's download rate",
            directions.received,
          ),
          ...devices(
            'adapter_sent',
            'bytes_per_sec',
            "An adapter's upload rate",
            directions.sent,
          ),
        ],
        ...apps(
          'app_received',
          'bytes_per_sec',
          "An app's download rate ($appHint)",
          received,
        ),
        ...apps(
          'app_sent',
          'bytes_per_sec',
          "An app's upload rate ($appHint)",
          sent,
        ),
      ];
    }(),
    OverviewChart.gpu => [
      total(
        'gpu',
        'percent',
        'Usage of the busiest GPU, 0-100',
        controller.gpuChart,
        w?.gpu,
      ),
      ...devices(
        'gpu_engine',
        'percent',
        "A GPU engine type's usage (its busiest engine), 0-100",
        w?.gpuEngines ?? controller.gpuEngineSeries,
      ),
      ...apps(
        'app_gpu',
        'percent',
        "An app's GPU usage, 0-100 ($appHint)",
        appStack(ProcessMetric.gpu),
      ),
    ],
    OverviewChart.temperature => devices(
      'temperature',
      'celsius',
      "The hottest sensor of a chip, in °C",
      w?.temperatures ?? controller.temperatureSeries,
    ),
    OverviewChart.clock => devices(
      'cpu_clock',
      'mhz',
      'CPU clock: the average over all cores and the fastest core',
      w?.clock ?? controller.clockSeries,
    ),
    OverviewChart.fans => devices(
      'fan',
      'rpm',
      "A fan's speed",
      w?.fans ?? controller.fanSeries,
    ),
    OverviewChart.battery => [
      ...devices(
        'battery_charge',
        'percent',
        "A battery's charge, 0-100",
        w?.batteryCharge ?? controller.batterySeries,
      ),
      if (w != null)
        ...devices(
          'battery_power',
          'watts',
          'Power into (positive) or out of (negative) a battery',
          w.batteryPower,
        ),
    ],
  };
}

/// A device's key as it ends a column name: a GPU engine's id and engine
/// apart, the devices folded into one line as "other".
String deviceLabel(String key) =>
    key == otherDevicesKey ? 'other' : key.replaceAll('\u0000', ' ');

/// Reads the span from [fromMs] to [toMs] of the history again, at the
/// resolution an export wants: every stored sample, at most one a second.
Future<StoredWindow> readExportWindow(
  HistoryService history, {
  required int fromMs,
  required int toMs,
}) async {
  final spans = ((toMs - fromMs) ~/ 1000).clamp(1, 86400);
  final (points, devices, apps) = await (
    history.points(fromMs, toMs, spans),
    history
        .devices(fromMs, toMs, spans)
        .catchError((Object _) => <HistoryDeviceSeries>[]),
    history
        .appPoints(fromMs, toMs, spans)
        .catchError((Object _) => <HistoryAppPoints>[]),
  ).wait;
  return StoredWindow(
    fromMs: fromMs,
    toMs: toMs,
    points: points,
    devices: devices,
    apps: apps,
  );
}

/// Asks for the format and where to save the data of the chart [title]
/// between [from] and [to], and writes it; a snack bar says where it went.
/// [table] makes the table (it may read the history again).
Future<void> showChartExportDialog(
  BuildContext context, {
  required String title,
  required String chart,
  required DateTime from,
  required DateTime to,
  required Future<ExportTable> Function() table,
  ExportPathPicker pickPath = pickExportPathWithSystemDialog,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final result = await showDialog<ExportResult>(
    context: context,
    builder: (context) => _ChartExportDialog(
      title: title,
      chart: chart,
      from: from,
      to: to,
      table: table,
      pickPath: pickPath,
    ),
  );
  if (result == null) return;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          l10n.exportDone(
            result.rows,
            result.path.split(RegExp(r'[/\\]')).last,
          ),
        ),
      ),
    );
}

class _ChartExportDialog extends StatefulWidget {
  const _ChartExportDialog({
    required this.title,
    required this.chart,
    required this.from,
    required this.to,
    required this.table,
    required this.pickPath,
  });

  final String title;
  final String chart;
  final DateTime from;
  final DateTime to;
  final Future<ExportTable> Function() table;
  final ExportPathPicker pickPath;

  @override
  State<_ChartExportDialog> createState() => _ChartExportDialogState();
}

class _ChartExportDialogState extends State<_ChartExportDialog> {
  ExportFormat _format = ExportFormat.csv;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final name = exportRangeFileName(
        'chart-${widget.chart}',
        _format,
        from: widget.from,
        to: widget.to,
      );
      var path = await widget.pickPath(name, _format);
      if (path == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (!path.toLowerCase().endsWith('.${_format.extension}')) {
        path = '$path.${_format.extension}';
      }
      final table = await widget.table();
      final rows = await table.write(path, _format);
      if (mounted) Navigator.of(context).pop(ExportResult(path, rows));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.exportFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return ExportDialogFrame(
      title: l10n.chartExportTitle(widget.title),
      intro: l10n.chartExportIntro(
        exportSpanLabel(widget.from, widget.to, locale),
      ),
      format: _format,
      onFormat: (f) => setState(() => _format = f),
      busy: _busy,
      error: _error,
      saveKey: const Key('chart-export-save'),
      onSave: _save,
    );
  }
}

/// "17.12.2026 14:27 – 14:32" in local time: the span an export covers.
String exportSpanLabel(DateTime from, DateTime to, String locale) {
  String two(int v) => v.toString().padLeft(2, '0');
  String time(DateTime t) => '${two(t.hour)}:${two(t.minute)}';
  String date(DateTime t) => locale.startsWith('de')
      ? '${t.day}.${t.month}.${t.year}'
      : '${t.year}-${two(t.month)}-${two(t.day)}';
  final sameDay =
      from.year == to.year && from.month == to.month && from.day == to.day;
  return sameDay
      ? '${date(from)} ${time(from)} – ${time(to)}'
      : '${date(from)} ${time(from)} – ${date(to)} ${time(to)}';
}

/// Picks the folder an export of everything goes to; `null` if cancelled.
typedef ExportFolderPicker = Future<String?> Function();

Future<String?> pickExportFolderWithSystemDialog() =>
    picker.getDirectoryPath(confirmButtonText: null);

/// The parts every export dialog shares: a title, what is exported, the
/// format with its hint, an error, Cancel and Save. Nothing moves when the
/// format changes or an error shows up below it.
class ExportDialogFrame extends StatelessWidget {
  const ExportDialogFrame({
    super.key,
    required this.title,
    required this.intro,
    required this.format,
    required this.onFormat,
    required this.busy,
    required this.onSave,
    this.saveKey,
    this.details,
    this.error,
  });

  final String title;
  final String intro;
  final Widget? details;
  final ExportFormat format;
  final ValueChanged<ExportFormat> onFormat;
  final bool busy;
  final String? error;
  final Key? saveKey;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        // The dialog's own margins (2 × 40) and padding (2 × 24) aside.
        width: (MediaQuery.sizeOf(context).width - 128).clamp(0, 460),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(intro, style: theme.textTheme.bodyMedium),
            if (details != null) ...[
              const SizedBox(height: Space.md),
              details!,
            ],
            const SizedBox(height: Space.md),
            Row(
              children: [
                Expanded(child: Text(l10n.exportFormat)),
                SegmentedButton<ExportFormat>(
                  key: const Key('export-format'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ExportFormat.csv, label: Text('CSV')),
                    ButtonSegment(
                      value: ExportFormat.json,
                      label: Text('JSON'),
                    ),
                  ],
                  selected: {format},
                  onSelectionChanged: busy ? null : (s) => onFormat(s.single),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    format == ExportFormat.csv
                        ? l10n.exportCsvHint
                        : l10n.exportJsonHint,
                    style: muted,
                  ),
                ),
              ],
            ),
            if (error != null) ...[
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      error!,
                      key: const Key('export-error'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          key: saveKey,
          onPressed: busy ? null : onSave,
          icon: busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_alt),
          label: Text(l10n.exportSave),
        ),
      ],
    );
  }
}
