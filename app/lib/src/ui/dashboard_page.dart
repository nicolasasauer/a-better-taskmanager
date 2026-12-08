import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/devices.dart';
import '../model/events.dart';
import '../model/memory_pressure.dart';
import '../model/monitor_controller.dart';
import '../model/process_history.dart';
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

/// Time spans the charts can show.
const chartRanges = [
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
];

/// Overview of system-wide usage with a timeline: pick a time span, pause
/// and scroll back, and click a moment to see which processes were busy.
/// Shown inside [HomeShell], which provides the app bar.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.controller, this.settings});

  final MonitorController controller;

  /// Where the chart time span is remembered.
  final AppSettings? settings;

  @override
  State<DashboardPage> createState() => DashboardPageState();
}

class DashboardPageState extends State<DashboardPage> {
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late Duration _range = chartRanges.contains(_settings.chartRange)
      ? _settings.chartRange!
      : chartRanges.first;

  /// Right edge of the charts while paused; `null` means live.
  int? _endMs;

  /// Moment the user clicked on, for the top-processes panel.
  int? _selectedMs;

  /// Which chart the moment was picked in; the details appear right below
  /// it, so the clicked chart doesn't move away from the pointer.
  _Chart? _selectedChart;

  MonitorController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _pressureTile(BuildContext context, SystemSample latest) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final windows = Theme.of(context).platform == TargetPlatform.windows;
    final pressure = controller.memoryPressure;
    final (icon, color, label, hint) = switch (pressure) {
      MemoryPressure.relaxed => (
        Icons.check_circle,
        StatusColors.good,
        l10n.pressureRelaxed,
        l10n.pressureRelaxedHint,
      ),
      MemoryPressure.tight => (
        Icons.warning_rounded,
        StatusColors.warning,
        l10n.pressureTight,
        l10n.pressureTightHint,
      ),
      MemoryPressure.swapping => (
        Icons.error,
        StatusColors.critical,
        l10n.pressureSwapping,
        l10n.pressureSwappingHint,
      ),
    };
    // Keep number and unit together when the narrow tile wraps.
    String bytes(int b) => formatBytes(b, locale).replaceAll(' ', '\u00a0');
    final swap = latest.swapTotalBytes <= 0
        ? (windows ? l10n.noPageFile : l10n.noSwap)
        : (windows ? l10n.pageFileUsage : l10n.swapUsage)(
            bytes(latest.swapUsedBytes),
            bytes(latest.swapTotalBytes),
          );
    final paging = controller.latestPaging;
    final commitUsed = paging?.commitUsedBytes;
    final commitLimit = paging?.commitLimitBytes;
    final hasCommit = commitUsed != null && commitLimit != null;
    return _StatTile(
      key: const Key('stat-pressure'),
      label: l10n.memoryPressure,
      value: label,
      valueIcon: Icon(icon, color: color),
      compact: true,
      detail: [
        swap,
        if (hasCommit) l10n.commitUsage(bytes(commitUsed), bytes(commitLimit)),
      ].join('\n'),
      tooltip: hasCommit ? '$hint\n\n${l10n.commitHint}' : hint,
    );
  }

  Widget _networkTile(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final adapters = controller.latestNetworks;
    String rate(int v) => l10n.perSecond(formatBytes(v, locale));
    final total = adapters == null ? null : NetworkPoint.of(0, adapters);
    return _StatTile(
      key: const Key('stat-network'),
      label: l10n.network,
      value: total == null ? '–' : rate(total.totalBytesPerSec),
      compact: true,
      color: colors.network,
      detail: switch (adapters) {
        null => null,
        [] => l10n.noNetworkAdapters,
        _ =>
          '${l10n.networkDown(rate(total!.receivedBytesPerSec))}\n'
              '${l10n.networkUp(rate(total.sentBytesPerSec))}',
      },
    );
  }

  Widget _gpuTile(BuildContext context, List<GpuSample>? gpus) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final usage = gpus == null ? null : GpuPoint.of(0, gpus)?.percent;
    // VRAM of the card with the most of it (the discrete one, if any).
    GpuSample? primary;
    for (final g in gpus ?? const <GpuSample>[]) {
      if ((g.dedicatedTotalBytes ?? -1) >
          (primary?.dedicatedTotalBytes ?? -1)) {
        primary = g;
      }
    }
    final used = primary?.dedicatedUsedBytes;
    final total = primary?.dedicatedTotalBytes;
    return _StatTile(
      key: const Key('stat-gpu'),
      label: l10n.gpu,
      value: usage == null ? '–' : formatPercent(usage, locale),
      color: ChartColors.of(context).gpu,
      detail: used != null && total != null
          ? l10n.gpuVram(formatBytes(used, locale), formatBytes(total, locale))
          : gpus != null && usage == null
          ? l10n.gpuNoEngineData
          : null,
      tooltip: l10n.gpuUsageHint,
    );
  }

  /// Pauses the charts at the newest sample, or goes back to live.
  void togglePause() {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    setState(() => _endMs = _endMs == null ? newest : null);
  }

  Widget _buildBody(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final latest = controller.latest;
    final error = controller.error;

    if (error != null) return ErrorView(error: error);
    if (latest == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final samples = controller.samples;
    final oldestMs = samples.first.timestampMs;
    final newestMs = latest.timestampMs;
    final rangeMs = _range.inMilliseconds;
    final live = _endMs == null;
    final endMs = (_endMs ?? newestMs).clamp(oldestMs, newestMs);
    String clock(int ms) => formatClockTime(ms, locale);
    final events = [
      for (final e in controller.events)
        if (e.timestampMs >= endMs - rangeMs && e.timestampMs <= endMs) e,
    ];
    final markers = [for (final e in events) e.timestampMs];
    final startLabel = live
        ? (_range.inMinutes < 2
              ? l10n.secondsAgo(_range.inSeconds)
              : l10n.minutesAgo(_range.inMinutes))
        : clock(endMs - rangeMs);
    final endLabel = live ? l10n.now : clock(endMs);
    Widget chart(
      _Chart which,
      List<ChartPoint> points,
      Color color, {
      bool autoScale = false,
      double Function(double)? ceiling,
      String Function(double)? valueLabel,
      String Function(double)? axisLabel,
      String Function(ChartPoint)? tooltipValue,
    }) => LiveAreaChart(
      points: points,
      window: _range,
      endMs: endMs,
      color: color,
      autoScale: autoScale,
      ceiling: ceiling ?? niceCeiling,
      valueLabel: valueLabel,
      axisLabel: axisLabel,
      startLabel: startLabel,
      endLabel: endLabel,
      selectedMs: _selectedMs,
      markers: markers,
      onSelect: (ms) => setState(() {
        _selectedMs = ms;
        _selectedChart = which;
      }),
      tooltipBuilder: (p) => [
        l10n.tooltipValue(
          clock(p.timestampMs),
          tooltipValue?.call(p) ??
              (valueLabel ?? (v) => formatPercent(v, locale))(p.value),
        ),
        // Events at this moment explain the markers.
        for (final e in events)
          if ((e.timestampMs - p.timestampMs).abs() <= 500)
            eventText(l10n, locale, e),
      ].join('\n'),
    );

    String rate(double v) => l10n.perSecond(formatBytes(v.round(), locale));

    List<Widget> details(_Chart which) =>
        _selectedMs == null || _selectedChart != which
        ? const []
        : [
            const SizedBox(height: 8),
            _TopProcessesCard(
              history: controller.processHistory,
              timestampMs: _selectedMs!,
              onClose: () => setState(() => _selectedMs = null),
            ),
          ];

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
              detail: l10n.logicalCoresCount(latest.cpuPerCore.length),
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
            _pressureTile(context, latest),
            _networkTile(context),
            if (controller.latestGpus?.isNotEmpty ?? true)
              _gpuTile(context, controller.latestGpus),
            _StatTile(
              key: const Key('stat-processes'),
              label: l10n.processes,
              value: '${latest.processCount}',
            ),
          ],
        ),
        const SizedBox(height: 16),
        _TimelineBar(
          range: _range,
          onRange: (r) => setState(() {
            _range = r;
            _settings.chartRange = r;
          }),
          live: live,
          pausedAt: live ? null : clock(endMs),
          onTogglePause: togglePause,
          // Always shown, so pausing doesn't shift the layout; dragging it
          // pauses and scrolls back through the stored history.
          slider: Slider(
            key: const Key('timeline-slider'),
            min: (oldestMs + rangeMs).toDouble(),
            max: math.max(oldestMs + rangeMs, newestMs).toDouble(),
            value: endMs
                .clamp(
                  oldestMs + rangeMs,
                  math.max(oldestMs + rangeMs, newestMs),
                )
                .toDouble(),
            label: clock(endMs),
            semanticFormatterCallback: (v) => clock(v.round()),
            onChanged: newestMs - oldestMs <= rangeMs
                ? null
                : (v) => setState(() => _endMs = v.round()),
          ),
        ),
        const SizedBox(height: 16),
        _EventsCard(
          events: events,
          onShow: (e) => setState(() {
            // Pause with the event in the middle (or at the newest data),
            // and show the busiest processes of that moment.
            _endMs = math.min(newestMs, e.timestampMs + rangeMs ~/ 2);
            _selectedMs = e.timestampMs;
            _selectedChart = _Chart.cpu;
          }),
        ),
        const SizedBox(height: 16),
        _ChartCard(
          title: l10n.cpuUsageTitle,
          child: chart(_Chart.cpu, controller.cpu, colors.cpu),
        ),
        ...details(_Chart.cpu),
        const SizedBox(height: 16),
        _ChartCard(
          title: l10n.memoryUsageTitle,
          child: chart(
            _Chart.memory,
            controller.memory,
            colors.memory,
            tooltipValue: (p) => formatBytes(
              (p.value / 100 * latest.memoryTotalBytes).round(),
              locale,
            ),
          ),
        ),
        ...details(_Chart.memory),
        if (controller.latestPaging == null ||
            controller.latestPaging!.pageOutBytesPerSec != null) ...[
          const SizedBox(height: 16),
          _ChartCard(
            title: l10n.pagingTitle,
            child: chart(
              _Chart.paging,
              controller.pagingChart,
              colors.memory,
              autoScale: true,
              ceiling: niceBytesCeiling,
              valueLabel: rate,
              axisLabel: (v) =>
                  l10n.perSecond(formatBytes(v.round(), locale, decimals: 0)),
              tooltipValue: (p) {
                final paging = controller.pagingAt(p.timestampMs);
                return paging == null
                    ? rate(p.value)
                    : l10n.pagingTooltip(
                        rate(paging.outBytesPerSec.toDouble()),
                        rate(paging.inBytesPerSec.toDouble()),
                      );
              },
            ),
          ),
          ...details(_Chart.paging),
        ],
        if (controller.latestDrives?.isNotEmpty ?? true) ...[
          const SizedBox(height: 16),
          _ChartCard(
            title: l10n.diskActiveTitle,
            tooltip: l10n.diskActiveHint,
            child: chart(
              _Chart.diskActive,
              controller.driveChart,
              colors.disk,
              tooltipValue: (p) => l10n.diskActiveTooltip(
                formatPercent(p.value, locale),
                switch (controller.driveAt(p.timestampMs)?.busiest) {
                  final d? => driveLabel(l10n, d),
                  null => l10n.drivesIdle,
                },
              ),
            ),
          ),
          ...details(_Chart.diskActive),
          if (controller.latestDrives case final drives?) ...[
            const SizedBox(height: 8),
            _DrivesCard(drives: drives, color: colors.disk),
          ],
        ],
        const SizedBox(height: 16),
        _ChartCard(
          title: l10n.diskActivityTitle,
          child: chart(
            _Chart.disk,
            controller.disk,
            colors.disk,
            autoScale: true,
            ceiling: niceBytesCeiling,
            valueLabel: rate,
            axisLabel: (v) =>
                l10n.perSecond(formatBytes(v.round(), locale, decimals: 0)),
          ),
        ),
        ...details(_Chart.disk),
        if (controller.latestNetworks?.isNotEmpty ?? true) ...[
          const SizedBox(height: 16),
          _ChartCard(
            title: l10n.networkTitle,
            child: chart(
              _Chart.network,
              controller.networkChart,
              colors.network,
              autoScale: true,
              ceiling: niceBytesCeiling,
              valueLabel: rate,
              axisLabel: (v) =>
                  l10n.perSecond(formatBytes(v.round(), locale, decimals: 0)),
              tooltipValue: (p) {
                final n = controller.networkAt(p.timestampMs);
                return n == null
                    ? rate(p.value)
                    : '${l10n.networkDown(rate(n.receivedBytesPerSec.toDouble()))}'
                          ' · ${l10n.networkUp(rate(n.sentBytesPerSec.toDouble()))}';
              },
            ),
          ),
          ...details(_Chart.network),
        ],
        if (controller.latestGpus?.isNotEmpty ?? true) ...[
          if (controller.latestGpus?.any((g) => g.engines.isNotEmpty) ??
              true) ...[
            const SizedBox(height: 16),
            _ChartCard(
              title: l10n.gpuUsageTitle,
              tooltip: l10n.gpuUsageHint,
              child: chart(
                _Chart.gpu,
                controller.gpuChart,
                colors.gpu,
                tooltipValue: (p) {
                  final percent = formatPercent(p.value, locale);
                  final gpu = controller.gpuAt(p.timestampMs)?.busiest;
                  final engine = gpu == null ? null : busiestEngine(gpu);
                  return gpu == null || engine == null
                      ? '$percent · ${l10n.gpusIdle}'
                      : l10n.gpuTooltip(
                          percent,
                          gpu.name,
                          gpuEngineLabel(l10n, engine.engine),
                        );
                },
              ),
            ),
            ...details(_Chart.gpu),
          ],
          if (controller.latestGpus case final gpus?) ...[
            const SizedBox(height: 8),
            _GpusCard(gpus: gpus, color: colors.gpu),
          ],
        ],
        const SizedBox(height: 16),
        _CoreGrid(perCore: controller.smoothedCores, color: colors.cpu),
      ],
    );
  }
}

enum _Chart { cpu, memory, paging, diskActive, disk, network, gpu }

/// Time span selector, pause/live toggle and (while paused) a slider to
/// scroll back through the history.
class _TimelineBar extends StatelessWidget {
  const _TimelineBar({
    required this.range,
    required this.onRange,
    required this.live,
    required this.pausedAt,
    required this.onTogglePause,
    required this.slider,
  });

  final Duration range;
  final ValueChanged<Duration> onRange;
  final bool live;

  /// Wall-clock time of the right chart edge while paused.
  final String? pausedAt;
  final VoidCallback onTogglePause;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final controls = [
      SegmentedButton<Duration>(
        key: const Key('chart-range'),
        showSelectedIcon: false,
        segments: [
          for (final r in chartRanges)
            ButtonSegment(
              value: r,
              label: Text(l10n.timeRangeMinutes(r.inMinutes)),
            ),
        ],
        selected: {range},
        onSelectionChanged: (s) => onRange(s.single),
      ),
      const SizedBox(width: 12, height: 8),
      Tooltip(
        message: l10n.pauseShortcutHint,
        child: FilledButton.tonalIcon(
          key: const Key('pause-toggle'),
          onPressed: onTogglePause,
          icon: Icon(live ? Icons.pause : Icons.play_arrow),
          // Sized for the longer label, so the slider beside it doesn't
          // move when the label changes.
          label: IndexedStack(
            index: live ? 0 : 1,
            alignment: AlignmentDirectional.centerStart,
            children: [Text(l10n.pause), Text(l10n.backToLive)],
          ),
        ),
      ),
    ];
    // One status line whose text changes, so pausing doesn't move the
    // charts below.
    final status = Row(
      children: [
        Icon(
          live ? Icons.touch_app_outlined : Icons.pause_circle_outline,
          size: 18,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            pausedAt == null ? l10n.selectMomentHint : l10n.pausedAt(pausedAt!),
            key: pausedAt == null ? null : const Key('paused-banner'),
            // Same size in both states, so the charts below stay put.
            style: pausedAt == null
                ? text.bodySmall
                : text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                children: [
                  ...controls,
                  const SizedBox(width: 12),
                  Expanded(child: slider),
                ],
              )
            else ...[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: controls,
              ),
              slider,
            ],
            const SizedBox(height: 4),
            status,
          ],
        );
      },
    );
  }
}

/// The busiest processes at a selected moment, per resource.
class _TopProcessesCard extends StatelessWidget {
  const _TopProcessesCard({
    required this.history,
    required this.timestampMs,
    required this.onClose,
  });

  final ProcessHistory history;
  final int timestampMs;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;

    Widget column(
      String title,
      Color color,
      ProcessMetric metric,
      String Function(double) format,
    ) {
      final top = history.topAt(timestampMs, metric)?.$2 ?? const [];
      return SizedBox(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
                Text(title, style: text.labelLarge),
              ],
            ),
            const SizedBox(height: 4),
            if (top.isEmpty) Text(l10n.noBusyProcesses, style: text.bodySmall),
            for (final c in top)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium,
                      ),
                    ),
                    Text(format(c.value), style: text.bodyMedium),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Card(
      key: const Key('top-processes'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.topProcessesAt(formatClockTime(timestampMs, locale)),
                    style: text.titleMedium,
                  ),
                ),
                IconButton(
                  key: const Key('close-top-processes'),
                  tooltip: l10n.close,
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Wrap(
              spacing: 24,
              runSpacing: 12,
              children: [
                column(
                  l10n.cpu,
                  colors.cpu,
                  ProcessMetric.cpu,
                  (v) => formatPercentPrecise(v, locale),
                ),
                column(
                  l10n.memory,
                  colors.memory,
                  ProcessMetric.memory,
                  (v) => formatBytes(v.round(), locale),
                ),
                column(
                  l10n.columnDisk,
                  colors.disk,
                  ProcessMetric.disk,
                  (v) => l10n.perSecond(formatBytes(v.round(), locale)),
                ),
              ],
            ),
          ],
        ),
      ),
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
    this.valueIcon,
    this.compact = false,
    this.tooltip,
  });

  final String label;
  final String value;
  final String? detail;

  /// Identity marker linking the tile to its chart.
  final Color? color;

  /// Shown before the value, e.g. a status icon.
  final Widget? valueIcon;

  /// A smaller value style, for words instead of numbers.
  final bool compact;

  /// Plain-language explanation, shown on hover or long press.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final valueStyle = compact ? text.titleLarge : text.headlineMedium;
    final tile = ConstrainedBox(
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
              Row(
                children: [
                  if (valueIcon != null) ...[
                    valueIcon!,
                    const SizedBox(width: 6),
                  ],
                  Flexible(child: Text(value, style: valueStyle)),
                ],
              ),
              if (detail != null) Text(detail!, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
    return tooltip == null
        ? tile
        : Tooltip(
            message: tooltip,
            constraints: const BoxConstraints(maxWidth: 320),
            child: tile,
          );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child, this.tooltip});

  final String title;
  final Widget child;

  /// Explanation behind an info icon next to the title.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (tooltip != null) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: tooltip,
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: const Icon(Icons.info_outline, size: 18),
                  ),
                ],
              ],
            ),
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

/// Display name of a drive: "Disk 0 (C:)" on Windows, the model (or device
/// name) on Linux.
String driveLabel(AppLocalizations l10n, DriveSample d) {
  if (windowsDriveName(d.name) case (final number, final letters)) {
    return letters.isEmpty
        ? l10n.driveNumber(number)
        : l10n.driveNumberLetters(number, letters);
  }
  return d.model ?? d.name;
}

/// Current activity of every physical drive.
class _DrivesCard extends StatelessWidget {
  const _DrivesCard({required this.drives, required this.color});

  final List<DriveSample> drives;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    String rate(int v) => l10n.perSecond(formatBytes(v, locale));
    return Card(
      key: const Key('drives'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.drivesTitle, style: text.titleSmall),
            for (final d in drives) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      driveLabel(l10n, d),
                      style: text.bodyMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (d.model != null && windowsDriveName(d.name) == null)
                    Text(d.name, style: text.bodySmall),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: d.activePercent / 100,
                  minHeight: 6,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.driveActivity(
                  formatPercent(d.activePercent, locale),
                  rate(d.readBytesPerSec),
                  rate(d.writeBytesPerSec),
                ),
                style: text.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String gpuEngineLabel(AppLocalizations l10n, GpuEngineType type) =>
    switch (type) {
      GpuEngineType.graphics => l10n.gpuEngineGraphics,
      GpuEngineType.compute => l10n.gpuEngineCompute,
      GpuEngineType.copy => l10n.gpuEngineCopy,
      GpuEngineType.video => l10n.gpuEngineVideo,
      GpuEngineType.videoDecode => l10n.gpuEngineVideoDecode,
      GpuEngineType.videoEncode => l10n.gpuEngineVideoEncode,
      GpuEngineType.videoProcessing => l10n.gpuEngineVideoProcessing,
      GpuEngineType.other => l10n.gpuEngineOther,
    };

/// Every graphics card: usage per kind of engine and memory.
class _GpusCard extends StatelessWidget {
  const _GpusCard({required this.gpus, required this.color});

  final List<GpuSample> gpus;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = text.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String bytes(int v) => formatBytes(v, locale);
    String? memory(int? used, int? total, bool dedicated) {
      if (used == null) return null;
      if (total == null) {
        return dedicated
            ? l10n.gpuDedicatedUsed(bytes(used))
            : l10n.gpuSharedUsed(bytes(used));
      }
      return dedicated
          ? l10n.gpuDedicatedOfTotal(bytes(used), bytes(total))
          : l10n.gpuSharedOfTotal(bytes(used), bytes(total));
    }

    return Card(
      key: const Key('gpus'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.gpusTitle, style: text.titleSmall),
            for (final g in gpus) ...[
              const SizedBox(height: 8),
              Text(
                g.name,
                style: text.bodyMedium,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              if (g.engines.isEmpty)
                Text(l10n.gpuNoEngineData, style: muted)
              else
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    for (final e in g.engines)
                      SizedBox(
                        width: 150,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    gpuEngineLabel(l10n, e.engine),
                                    style: text.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  formatPercent(e.percent, locale),
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: e.percent / 100,
                                minHeight: 6,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              for (final line in [
                memory(g.dedicatedUsedBytes, g.dedicatedTotalBytes, true),
                memory(g.sharedUsedBytes, g.sharedTotalBytes, false),
              ].nonNulls) ...[
                const SizedBox(height: 4),
                Tooltip(
                  message: l10n.gpuMemoryHint,
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(line, style: text.bodySmall),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

IconData eventIcon(EventKind kind) => switch (kind) {
  EventKind.cpuSpike => Icons.speed,
  EventKind.diskBusy => Icons.storage,
  EventKind.swapping => Icons.swap_vert,
  EventKind.processStarted => Icons.play_circle_outline,
  EventKind.processEnded => Icons.stop_circle_outlined,
  EventKind.antivirusScan => Icons.shield_outlined,
  EventKind.systemUpdate => Icons.system_update_alt,
  EventKind.searchIndexing => Icons.manage_search,
  EventKind.maintenance => Icons.build_outlined,
  EventKind.crashReport => Icons.report_outlined,
};

String eventText(AppLocalizations l10n, String locale, MonitorEvent e) {
  final process = e.process ?? '?';
  return switch (e.kind) {
    EventKind.cpuSpike => l10n.eventCpuSpike(
      formatPercent(e.percent ?? 0, locale),
      process,
    ),
    EventKind.diskBusy => l10n.eventDiskBusy(
      e.drive == null ? '?' : driveLabel(l10n, e.drive!),
    ),
    EventKind.swapping => l10n.eventSwapping,
    EventKind.processStarted => l10n.eventProcessStarted(process),
    EventKind.processEnded => l10n.eventProcessEnded(process),
    EventKind.antivirusScan => l10n.eventAntivirusScan(process),
    EventKind.systemUpdate => l10n.eventSystemUpdate(process),
    EventKind.searchIndexing => l10n.eventSearchIndexing(process),
    EventKind.maintenance => l10n.eventMaintenance(process),
    EventKind.crashReport => l10n.eventCrashReport(process),
  };
}

/// Notable moments in the time span shown, newest first. Always the same
/// height, so the charts below don't move when events come and go.
class _EventsCard extends StatefulWidget {
  const _EventsCard({required this.events, required this.onShow});

  final List<MonitorEvent> events;
  final ValueChanged<MonitorEvent> onShow;

  @override
  State<_EventsCard> createState() => _EventsCardState();
}

class _EventsCardState extends State<_EventsCard> {
  static const _rowHeight = 36.0;
  static const _rows = 4;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.events;
    final onShow = widget.onShow;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurfaceVariant;
    final newestFirst = events.reversed.toList();
    return Card(
      key: const Key('events'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(l10n.eventsTitle, style: text.titleMedium),
                const SizedBox(width: 6),
                Tooltip(
                  message: l10n.eventsHint,
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: const Icon(Icons.info_outline, size: 18),
                ),
                const Spacer(),
                Text(
                  l10n.eventsCount(events.length),
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: _rowHeight * _rows,
              child: newestFirst.isEmpty
                  ? Center(
                      child: Text(
                        l10n.eventsNone,
                        style: text.bodyMedium?.copyWith(color: muted),
                      ),
                    )
                  : Scrollbar(
                      controller: _scroll,
                      // Visible when there are more events than rows.
                      thumbVisibility: newestFirst.length > _rows,
                      child: ListView.builder(
                        controller: _scroll,
                        key: const Key('event-list'),
                        itemCount: newestFirst.length,
                        itemExtent: _rowHeight,
                        itemBuilder: (context, i) {
                          final e = newestFirst[i];
                          final crash = e.kind == EventKind.crashReport;
                          return Tooltip(
                            // The full text (rows can be cut off on narrow
                            // screens) and what a click does.
                            message:
                                '${eventText(l10n, locale, e)}\n'
                                '${l10n.eventShowHint}',
                            waitDuration: const Duration(milliseconds: 600),
                            child: InkWell(
                              key: Key('event-$i'),
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => onShow(e),
                              child: Row(
                                children: [
                                  const SizedBox(width: 4),
                                  Icon(
                                    eventIcon(e.kind),
                                    size: 18,
                                    color: crash
                                        ? StatusColors.critical
                                        : muted,
                                  ),
                                  const SizedBox(width: 10),
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      formatClockTime(e.timestampMs, locale),
                                      style: text.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      eventText(l10n, locale, e),
                                      style: text.bodyMedium,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  // Room for the scrollbar.
                                  const SizedBox(width: 12),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
