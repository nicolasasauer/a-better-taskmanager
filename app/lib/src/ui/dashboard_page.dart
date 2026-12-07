import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/time_window.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'live_area_chart.dart';

/// Sampling intervals offered to the user.
const sampleIntervalOptions = [
  Duration(milliseconds: 100),
  Duration(milliseconds: 250),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
];

/// The interval we recommend (and use by default).
const recommendedSampleInterval = Duration(milliseconds: 100);

/// Overview of system-wide CPU and memory usage with a fixed time window
/// of history.
class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.samples,
    required this.sampleInterval,
    required this.onSampleIntervalChanged,
    this.window = const Duration(seconds: 60),
  });

  final Stream<SystemSample> samples;

  /// Interval the samples currently arrive at.
  final Duration sampleInterval;
  final ValueChanged<Duration> onSampleIntervalChanged;

  /// Time span the charts cover.
  final Duration window;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late final TimeWindow<SystemSample> _history = TimeWindow(
    window: widget.window,
    timestampMsOf: (s) => s.timestampMs,
  );
  StreamSubscription<SystemSample>? _subscription;
  Object? _error;

  // Cached per sample so the chart painters only repaint on new data.
  List<SystemSample> _samples = const [];
  List<ChartPoint> _cpu = const [];
  List<ChartPoint> _memory = const [];
  List<double> _smoothedCores = const [];

  @override
  void initState() {
    super.initState();
    _subscription = widget.samples.listen(
      (sample) => setState(() => _onSample(sample)),
      onError: (Object e) => setState(() => _error = e),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _onSample(SystemSample sample) {
    _history.add(sample);
    _samples = _history.toList();
    _cpu = [for (final s in _samples) ChartPoint(s.timestampMs, s.cpuTotal)];
    _memory = [
      for (final s in _samples) ChartPoint(s.timestampMs, _memoryPercent(s)),
    ];
    _smoothedCores = _smooth(_smoothedCores, sample.cpuPerCore);
  }

  /// Exponential smoothing of per-core values. Per-core readings at short
  /// intervals are coarse (few OS clock ticks per sample), so they are
  /// smoothed over roughly 300 ms regardless of the interval.
  List<double> _smooth(List<double> previous, List<double> current) {
    if (previous.length != current.length) return List.of(current);
    final ms = widget.sampleInterval.inMilliseconds;
    final alpha = ms / (ms + 300);
    return [
      for (var i = 0; i < current.length; i++)
        previous[i] + alpha * (current[i] - previous[i]),
    ];
  }

  static double _memoryPercent(SystemSample s) => s.memoryTotalBytes == 0
      ? 0
      : s.memoryUsedBytes / s.memoryTotalBytes * 100;

  String _ago(AppLocalizations l10n, int timestampMs) {
    final newest = _samples.isEmpty ? timestampMs : _samples.last.timestampMs;
    final seconds = ((newest - timestampMs) / 1000).round();
    return seconds == 0 ? l10n.now : l10n.secondsAgo(seconds);
  }

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final latest = _history.latest;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          _SampleIntervalMenu(
            current: widget.sampleInterval,
            onSelected: widget.onSampleIntervalChanged,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _error != null
          ? _ErrorView(error: _error!)
          : latest == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _StatTile(
                      key: const Key('stat-cpu'),
                      label: l10n.cpu,
                      value: formatPercent(latest.cpuTotal, locale),
                      color: colors.cpu,
                    ),
                    _StatTile(
                      key: const Key('stat-memory'),
                      label: l10n.memory,
                      value: formatPercent(_memoryPercent(latest), locale),
                      detail: l10n.memoryUsedOfTotal(
                        formatBytes(latest.memoryUsedBytes, locale),
                        formatBytes(latest.memoryTotalBytes, locale),
                      ),
                      color: colors.memory,
                    ),
                    _StatTile(
                      key: const Key('stat-processes'),
                      label: l10n.processes,
                      value: '${latest.processCount}',
                    ),
                    _StatTile(
                      label: l10n.logicalCores,
                      value: '${latest.cpuPerCore.length}',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _ChartCard(
                  title: l10n.cpuUsageTitle,
                  child: LiveAreaChart(
                    points: _cpu,
                    window: widget.window,
                    color: colors.cpu,
                    tooltipBuilder: (i) => l10n.tooltipValue(
                      _ago(l10n, _cpu[i].timestampMs),
                      formatPercent(_cpu[i].value, locale),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _ChartCard(
                  title: l10n.memoryUsageTitle,
                  child: LiveAreaChart(
                    points: _memory,
                    window: widget.window,
                    color: colors.memory,
                    tooltipBuilder: (i) => l10n.tooltipValue(
                      _ago(l10n, _samples[i].timestampMs),
                      formatBytes(_samples[i].memoryUsedBytes, locale),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _CoreGrid(perCore: _smoothedCores, color: colors.cpu),
              ],
            ),
    );
  }
}

/// App-bar menu to pick the sampling interval.
class _SampleIntervalMenu extends StatelessWidget {
  const _SampleIntervalMenu({required this.current, required this.onSelected});

  final Duration current;
  final ValueChanged<Duration> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<Duration>(
      key: const Key('sample-interval-menu'),
      tooltip: l10n.sampleIntervalTooltip,
      initialValue: current,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final option in sampleIntervalOptions)
          PopupMenuItem(
            value: option,
            child: Text(
              option == recommendedSampleInterval
                  ? '${l10n.sampleIntervalOption(option.inMilliseconds)} '
                        '(${l10n.sampleIntervalRecommended})'
                  : l10n.sampleIntervalOption(option.inMilliseconds),
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: false,
          child: Text(
            l10n.sampleIntervalTaskManagerHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.speed),
            const SizedBox(width: 4),
            Text('${current.inMilliseconds} ms'),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.color,
  });

  final String label;
  final String value;
  final String? detail;

  /// Identity marker linking the tile to its chart.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: const BoxConstraints.tightFor(width: 200)
          .copyWith(minHeight: 110, maxHeight: double.infinity),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (color != null) ...[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: text.labelMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(value, style: text.headlineMedium),
              if (detail != null) Text(detail!, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SizedBox(height: 180, child: child),
          ],
        ),
      ),
    );
  }
}

/// Per-core usage as small meters, all in the CPU hue.
class _CoreGrid extends StatelessWidget {
  const _CoreGrid({required this.perCore, required this.color});

  final List<double> perCore;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.perCoreTitle, style: text.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (var i = 0; i < perCore.length; i++)
                  SizedBox(
                    width: 150,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            l10n.coreLabel(i),
                            style: text.labelSmall,
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (perCore[i] / 100).clamp(0, 1),
                              minHeight: 8,
                              color: color,
                              backgroundColor: colors.grid,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            formatPercent(perCore[i], locale),
                            textAlign: TextAlign.right,
                            style: text.labelSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(AppLocalizations.of(context).errorReadingSystemData),
            const SizedBox(height: 4),
            Text('$error', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
