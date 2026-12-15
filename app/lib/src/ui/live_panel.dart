import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/devices.dart';
import '../model/monitor_controller.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'compare_panel.dart';
import 'dashboard_page.dart';
import 'live_area_chart.dart';
import 'design.dart';
import 'shown_listenable_builder.dart';

/// Width of the live panel.
const livePanelWidth = 232.0;

/// Window width from which the live panel fits beside a page.
const livePanelMinWindowWidth = 1100.0;

/// How far back the small charts reach.
const livePanelSpan = Duration(seconds: 60);

/// A narrow column beside the pages with the current usage and a small
/// chart of the last minute per resource, so it stays in view while
/// working elsewhere in the app. A click opens the resource's chart on the
/// overview.
class LivePanel extends StatelessWidget {
  const LivePanel({
    super.key,
    required this.controller,
    required this.onOpen,
    required this.onHide,
    this.compareHint = false,
  });

  final MonitorController controller;

  /// Whether the empty comparison says how to fill it (on the process
  /// list, where rows can be dragged into it); elsewhere it shows only once
  /// it holds something.
  final bool compareHint;
  final ValueChanged<OverviewChart> onOpen;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SizedBox(
      width: livePanelWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              Space.lg,
              Space.sm,
              Space.xs,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.livePanelTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  key: const Key('live-panel-hide'),
                  tooltip: l10n.livePanelHide,
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: onHide,
                ),
              ],
            ),
          ),
          Expanded(
            // Holds still while not seen, e.g. behind the comparison.
            child: ShownListenableBuilder(
              listenable: controller,
              builder: _entries,
            ),
          ),
        ],
      ),
    );
  }

  Widget _entries(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final latest = controller.latest;
    if (latest == null) return const SizedBox.shrink();
    String rate(num v) => l10n.perSecond(formatBytes(v.round(), locale));
    final drives = controller.latestDrives;
    final drive = drives == null ? null : DrivePoint.of(0, drives);
    final network = controller.latestNetworks;
    final net = network == null ? null : NetworkPoint.of(0, network);
    final gpus = controller.latestGpus;
    final gpu = gpus == null ? null : GpuPoint.of(0, gpus);
    final disk = controller.disk;
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.sm),
      children: [
        _LiveEntry(
          key: const Key('live-cpu'),
          label: l10n.cpu,
          value: formatPercent(latest.cpuTotal, locale),
          color: colors.cpu,
          points: controller.cpu,
          onTap: () => onOpen(OverviewChart.cpu),
        ),
        _LiveEntry(
          key: const Key('live-memory'),
          label: l10n.memory,
          value: formatPercent(MonitorController.memoryPercent(latest), locale),
          detail: l10n.memoryUsedOfTotal(
            formatBytes(latest.memoryUsedBytes, locale),
            formatBytes(latest.memoryTotalBytes, locale),
          ),
          color: colors.memory,
          points: controller.memory,
          onTap: () => onOpen(OverviewChart.memory),
        ),
        if (drives?.isNotEmpty ?? true)
          _LiveEntry(
            key: const Key('live-disk'),
            label: l10n.disk,
            value: drive == null
                ? '–'
                : formatPercent(drive.activePercent, locale),
            detail: disk.isEmpty ? null : rate(disk.last.value),
            color: colors.disk,
            points: controller.driveChart,
            onTap: () => onOpen(OverviewChart.diskActive),
          ),
        if (network?.isNotEmpty ?? true)
          _LiveEntry(
            key: const Key('live-network'),
            label: l10n.network,
            value: net == null ? '–' : rate(net.totalBytesPerSec),
            color: colors.network,
            points: controller.networkChart,
            autoScale: true,
            onTap: () => onOpen(OverviewChart.network),
          ),
        if ((gpus?.isNotEmpty ?? true) && (gpus == null || gpu != null))
          _LiveEntry(
            key: const Key('live-gpu'),
            label: l10n.gpu,
            value: gpu == null ? '–' : formatPercent(gpu.percent, locale),
            color: colors.gpu,
            points: controller.gpuChart,
            onTap: () => onOpen(OverviewChart.gpu),
          ),
        CompareSection(controller: controller, hintWhenEmpty: compareHint),
      ],
    );
  }
}

class _LiveEntry extends StatelessWidget {
  const _LiveEntry({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    required this.points,
    required this.onTap,
    this.detail,
    this.autoScale = false,
  });

  final String label;
  final String value;
  final String? detail;
  final Color color;
  final List<ChartPoint> points;
  final bool autoScale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final text = theme.textTheme;
    final newest = points.isEmpty ? 0 : points.last.timestampMs;
    final visible = visibleRange(
      points,
      newest - livePanelSpan.inMilliseconds,
      newest,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.sm,
          Space.lg,
          Space.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                const SizedBox(width: Space.iconGap),
                Expanded(
                  child: Text(
                    label,
                    style: text.labelMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  value,
                  style: text.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            SizedBox(
              height: 36,
              child: CustomPaint(
                painter: _Sparkline(
                  points: visible,
                  newestMs: newest,
                  color: color,
                  grid: colors.grid,
                  autoScale: autoScale,
                ),
              ),
            ),
            // Always a line, so values appearing don't move the entries.
            Text(
              detail ?? '',
              style: text.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

/// A small area chart of the last [livePanelSpan], without axes.
class _Sparkline extends CustomPainter {
  _Sparkline({
    required this.points,
    required this.newestMs,
    required this.color,
    required this.grid,
    required this.autoScale,
  });

  final List<ChartPoint> points;
  final int newestMs;
  final Color color;
  final Color grid;
  final bool autoScale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = grid,
    );
    if (points.length < 2) return;
    final maxValue = autoScale
        ? niceBytesCeiling(points.fold(0.0, (m, p) => math.max(m, p.value)))
        : 100.0;
    final span = livePanelSpan.inMilliseconds;
    double x(int ms) => size.width - (newestMs - ms) / span * size.width;
    double y(double v) =>
        size.height - (v / maxValue).clamp(0.0, 1.0) * (size.height - 2);
    final line = Path()
      ..moveTo(x(points.first.timestampMs), y(points.first.value));
    for (final p in points.skip(1)) {
      line.lineTo(x(p.timestampMs), y(p.value));
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      Path.from(line)
        ..lineTo(x(points.last.timestampMs), size.height)
        ..lineTo(x(points.first.timestampMs), size.height)
        ..close(),
      Paint()..color = color.withValues(alpha: 0.18),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sparkline old) =>
      !identical(old.points, points) ||
      old.newestMs != newestMs ||
      old.color != color ||
      old.grid != grid;
}
