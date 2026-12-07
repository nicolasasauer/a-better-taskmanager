import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/monitor_controller.dart';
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
/// of history. Shown inside [HomeShell], which provides the app bar.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildBody(context),
    );
  }

  String _ago(AppLocalizations l10n, int timestampMs) {
    final samples = controller.samples;
    final newest = samples.isEmpty ? timestampMs : samples.last.timestampMs;
    final seconds = ((newest - timestampMs) / 1000).round();
    return seconds == 0 ? l10n.now : l10n.secondsAgo(seconds);
  }

  Widget _buildBody(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final latest = controller.latest;
    final error = controller.error;
    final cpu = controller.cpu;
    final memory = controller.memory;
    final samples = controller.samples;

    if (error != null) return ErrorView(error: error);
    if (latest == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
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
              value: formatPercent(
                MonitorController.memoryPercent(latest),
                locale,
              ),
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
            points: cpu,
            window: controller.window,
            color: colors.cpu,
            tooltipBuilder: (i) => l10n.tooltipValue(
              _ago(l10n, cpu[i].timestampMs),
              formatPercent(cpu[i].value, locale),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _ChartCard(
          title: l10n.memoryUsageTitle,
          child: LiveAreaChart(
            points: memory,
            window: controller.window,
            color: colors.memory,
            tooltipBuilder: (i) => l10n.tooltipValue(
              _ago(l10n, samples[i].timestampMs),
              formatBytes(samples[i].memoryUsedBytes, locale),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _CoreGrid(perCore: controller.smoothedCores, color: colors.cpu),
      ],
    );
  }
}

/// App-bar menu to pick the sampling interval.
class SampleIntervalMenu extends StatelessWidget {
  const SampleIntervalMenu({
    super.key,
    required this.current,
    required this.onSelected,
  });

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

/// Full-page message shown when system data can't be read.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error});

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
