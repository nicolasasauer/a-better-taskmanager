import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/devices.dart' show nearest;
import '../model/monitor_controller.dart';
import '../model/process_history.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';
import 'design.dart';
import 'hold_status.dart';
import 'live_area_chart.dart';
import 'dashboard_page.dart' show chartRangeLabel, minZoomSpan;
import 'live_panel.dart' show livePanelSpan;
import 'process_colors.dart';
import 'shown_listenable_builder.dart';

/// What a process row carries while it is dragged: the app it belongs to.
@immutable
class ProcessDrag {
  const ProcessDrag(this.app);

  /// The program name, as the process list shows it.
  final String app;
}

/// Whether a process row is being dragged anywhere: the comparison then
/// shows where it can be dropped.
final processDragging = ValueNotifier<bool>(false);

/// Lets [child] (a process row) be dragged into the comparison.
///
/// The drag starts with a horizontal move, so a vertical swipe on a touch
/// screen still scrolls the list.
class ProcessDragSource extends StatelessWidget {
  const ProcessDragSource({super.key, required this.app, required this.child});

  final String app;
  final Widget child;

  @override
  Widget build(BuildContext context) => Draggable<ProcessDrag>(
    data: ProcessDrag(app),
    affinity: Axis.horizontal,
    dragAnchorStrategy: pointerDragAnchorStrategy,
    onDragStarted: () => processDragging.value = true,
    onDragEnd: (_) => processDragging.value = false,
    onDraggableCanceled: (_, _) => processDragging.value = false,
    feedback: _DragChip(app: app),
    child: child,
  );
}

/// The small label that follows the pointer while a row is dragged.
class _DragChip extends StatelessWidget {
  const _DragChip({required this.app});

  final String app;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return FractionalTranslation(
      // Above the pointer, not beside or under it, so the drop zone and its
      // text stay visible, also near the window's right edge.
      translation: const Offset(-0.5, -1.4),
      child: Material(
        color: tokens.panel,
        elevation: 6,
        shape: StadiumBorder(side: BorderSide(color: tokens.border)),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.md,
            vertical: Space.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.stacked_line_chart, size: 16),
              const SizedBox(width: Space.iconGap),
              ProcessSwatch(name: app, size: 10),
              const SizedBox(width: Space.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(app, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The metrics a comparison can show, in their order.
List<ProcessMetric> compareMetrics(MonitorController controller) => [
  ProcessMetric.cpu,
  ProcessMetric.memory,
  // Reading and writing apart, side by side, rather than added up: which
  // app writes and which only reads stays visible afterwards.
  ProcessMetric.diskRead,
  ProcessMetric.diskWrite,
  if (controller.latestGpus?.isNotEmpty ?? false) ProcessMetric.gpu,
];

String compareMetricLabel(AppLocalizations l10n, ProcessMetric metric) =>
    switch (metric) {
      ProcessMetric.cpu => l10n.cpu,
      ProcessMetric.memory => l10n.memory,
      ProcessMetric.disk => l10n.disk,
      ProcessMetric.swap => l10n.columnSwap,
      ProcessMetric.gpu => l10n.gpu,
      ProcessMetric.netReceived => l10n.networkReceived,
      ProcessMetric.netSent => l10n.networkSent,
      ProcessMetric.diskRead => l10n.compareDiskRead,
      ProcessMetric.diskWrite => l10n.compareDiskWrite,
    };

/// Formats a value of [metric]: percent, bytes or bytes per second.
String Function(double) compareFormat(
  AppLocalizations l10n,
  String locale,
  ProcessMetric metric,
) => switch (metric) {
  ProcessMetric.cpu || ProcessMetric.gpu => (v) => formatPercent(v, locale),
  ProcessMetric.memory ||
  ProcessMetric.swap => (v) => formatBytes(v.round(), locale),
  ProcessMetric.disk ||
  ProcessMetric.diskRead ||
  ProcessMetric.diskWrite ||
  ProcessMetric.netReceived ||
  ProcessMetric.netSent => (v) => l10n.perSecond(
    formatBytes(v.round(), locale),
  ),
};

/// The axis maximum for [metric]: round steps up to 100 % for shares, in
/// byte units for the rest.
double Function(double) compareCeiling(ProcessMetric metric) =>
    switch (metric) {
      ProcessMetric.cpu ||
      ProcessMetric.gpu => (v) => math.min(100, niceCeiling(v)),
      _ => niceBytesCeiling,
    };

/// The other half of disk read and write, whose charts share one scale so
/// their heights can be compared; `null` for any other metric.
ProcessMetric? compareScalePartner(ProcessMetric metric) => switch (metric) {
  ProcessMetric.diskRead => ProcessMetric.diskWrite,
  ProcessMetric.diskWrite => ProcessMetric.diskRead,
  _ => null,
};

/// [compareCeiling], for disk read and write raised to the highest value
/// the other one shows from [fromMs] to [toMs], so both charts end at the
/// same value.
double Function(double) compareSharedCeiling(
  MonitorController controller,
  List<String> apps,
  ProcessMetric metric,
  int fromMs,
  int toMs,
) {
  final ceiling = compareCeiling(metric);
  final partner = compareScalePartner(metric);
  if (partner == null) return ceiling;
  var other = 0.0;
  for (final app in apps) {
    for (final p in visibleRange(
      controller.processHistory.seriesOfApp(app, partner, gaps: true),
      fromMs,
      toMs,
    )) {
      if (!p.value.isNaN && p.value > other) other = p.value;
    }
  }
  return (v) => ceiling(math.max(v, other));
}

/// Dash patterns that keep the lines apart without colour alone.
const _dashes = <List<double>?>[
  null,
  [6, 4],
  [2, 3],
  [9, 3, 2, 3],
  [4, 2],
  [12, 4],
];

/// One line per compared app: its processes added up, in the app's colour.
List<(String, ChartLine)> compareLines(
  BuildContext context,
  MonitorController controller,
  List<String> apps,
  ProcessMetric metric,
) => [
  for (final (i, app) in apps.indexed)
    (
      app,
      ChartLine(
        // Where the app wasn't running, the line breaks off instead of
        // showing it as idle.
        controller.processHistory.seriesOfApp(app, metric, gaps: true),
        ProcessColors.of(context, app),
        dash: _dashes[i % _dashes.length],
        // Filled lightly, as the overview's charts.
        fill: true,
      ),
    ),
];

/// The comparison in the live panel: processes dragged in from the process
/// list, each a line in one small chart per resource. A click on a chart
/// opens the comparison large ([showCompareDialog]).
class CompareSection extends StatelessWidget {
  const CompareSection({
    super.key,
    required this.controller,
    this.hintWhenEmpty = true,
  });

  final MonitorController controller;

  /// Whether it shows while empty and no row is dragged.
  final bool hintWhenEmpty;

  void _add(BuildContext context, String app) {
    if (controller.addToCompare(app)) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.compareFull(MonitorController.maxComparedApps)),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    return DragTarget<ProcessDrag>(
      onAcceptWithDetails: (d) => _add(context, d.data.app),
      builder: (context, candidates, _) => ListenableBuilder(
        listenable: Listenable.merge([
          controller.comparedApps,
          processDragging,
        ]),
        builder: (context, _) {
          final apps = controller.comparedApps.value;
          final over = candidates.isNotEmpty;
          final dragging = processDragging.value || over;
          if (apps.isEmpty && !dragging && !hintWhenEmpty) {
            return const SizedBox.shrink();
          }
          // The border is always there (transparent when idle), so the
          // section doesn't move when a drag starts.
          return Container(
            key: const Key('compare-section'),
            margin: const EdgeInsets.fromLTRB(Space.sm, Space.sm, Space.sm, 0),
            padding: const EdgeInsets.fromLTRB(
              Space.sm,
              Space.xs,
              Space.xs,
              Space.sm,
            ),
            decoration: BoxDecoration(
              color: over
                  ? theme.colorScheme.primary.withValues(alpha: 0.10)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(
                width: 1.5,
                color: dragging ? theme.colorScheme.primary : tokens.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.compareTitle,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      key: const Key('compare-open'),
                      tooltip: l10n.compareOpen,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.open_in_full, size: 18),
                      onPressed: () =>
                          showCompareDialog(context, controller: controller),
                    ),
                  ],
                ),
                if (apps.isEmpty)
                  _EmptyDrop(dragging: dragging)
                else ...[
                  for (final app in apps)
                    _AppLegendRow(
                      app: app,
                      onRemove: () => controller.removeFromCompare(app),
                    ),
                  if (dragging &&
                      apps.length < MonitorController.maxComparedApps)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.xs),
                      child: Text(
                        l10n.compareDropMore,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ShownListenableBuilder(
                    listenable: controller,
                    builder: (context) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final metric in compareMetrics(controller))
                          _SmallCompareChart(
                            key: Key('compare-chart-${metric.name}'),
                            controller: controller,
                            apps: apps,
                            metric: metric,
                            onTap: () => showCompareDialog(
                              context,
                              controller: controller,
                              metric: metric,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// What the empty comparison says: drop processes here.
class _EmptyDrop extends StatelessWidget {
  const _EmptyDrop({required this.dragging});

  final bool dragging;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = dragging
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(right: Space.xs, bottom: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.move_to_inbox_outlined, size: 20, color: color),
          const SizedBox(width: Space.iconGap),
          Expanded(
            child: Text(
              dragging ? l10n.compareDropHere : l10n.compareEmpty,
              key: const Key('compare-empty'),
              style: theme.textTheme.bodySmall?.copyWith(color: color),
              // Two texts of about the same length: nothing jumps.
              maxLines: 4,
            ),
          ),
        ],
      ),
    );
  }
}

/// An app in the comparison: its colour, its line's pattern and its name,
/// with a button that takes it out.
class _AppLegendRow extends StatelessWidget {
  const _AppLegendRow({required this.app, required this.onRemove});

  final String app;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          ProcessSwatch(name: app, size: 10),
          const SizedBox(width: Space.iconGap),
          Expanded(
            child: Text(
              app,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          IconButton(
            key: Key('compare-remove-$app'),
            tooltip: l10n.compareRemove(app),
            visualDensity: VisualDensity.compact,
            iconSize: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            icon: const Icon(Icons.close),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

/// One resource of the comparison in the live panel: a line per app over
/// the last minute. It stands still while the mouse is on it.
class _SmallCompareChart extends StatefulWidget {
  const _SmallCompareChart({
    super.key,
    required this.controller,
    required this.apps,
    required this.metric,
    required this.onTap,
  });

  final MonitorController controller;
  final List<String> apps;
  final ProcessMetric metric;
  final VoidCallback onTap;

  @override
  State<_SmallCompareChart> createState() => _SmallCompareChartState();
}

class _SmallCompareChartState extends State<_SmallCompareChart> {
  /// The right edge held while the mouse is on the chart.
  int? _heldMs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final lines = compareLines(
      context,
      widget.controller,
      widget.apps,
      widget.metric,
    );
    final newest = widget.controller.latest?.timestampMs ?? 0;
    final end = _heldMs ?? newest;
    final format = compareFormat(l10n, locale, widget.metric);
    final label = compareMetricLabel(l10n, widget.metric);
    final values = [
      for (final (app, line) in lines)
        '$app: ${switch (line.points.lastOrNull?.value) {
          null => '–',
          final v when v.isNaN => l10n.compareNotRunning,
          final v => format(v),
        }}',
    ];
    return Semantics(
      button: true,
      label: '$label. ${values.join(', ')}',
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _heldMs = newest),
        onExit: (_) => setState(() => _heldMs = null),
        child: Tooltip(
          message: '${l10n.compareChartHint}\n${values.join('\n')}',
          waitDuration: const Duration(milliseconds: 500),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(Radii.sm),
            child: Padding(
              padding: const EdgeInsets.only(top: Space.sm, right: Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(label, style: theme.textTheme.labelMedium),
                      ),
                      // Always there, so pointing at the chart moves nothing.
                      Opacity(
                        opacity: _heldMs == null ? 0 : 1,
                        child: Icon(
                          Icons.pause,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                          semanticLabel: l10n.compareHeld,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  SizedBox(
                    height: 40,
                    child: CustomPaint(
                      painter: _MultiSparkline(
                        lines: [
                          for (final (_, l) in lines)
                            ChartLine(
                              visibleRange(
                                l.points,
                                end - livePanelSpan.inMilliseconds,
                                end,
                              ),
                              l.color,
                              dash: l.dash,
                            ),
                        ],
                        endMs: end,
                        grid: colors.grid,
                        ceiling: compareSharedCeiling(
                          widget.controller,
                          widget.apps,
                          widget.metric,
                          end - livePanelSpan.inMilliseconds,
                          end,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small lines of the last [livePanelSpan] ending at [endMs], without axes,
/// scaled to the highest of them.
class _MultiSparkline extends CustomPainter {
  _MultiSparkline({
    required this.lines,
    required this.endMs,
    required this.grid,
    required this.ceiling,
  });

  final List<ChartLine> lines;
  final int endMs;
  final Color grid;
  final double Function(double) ceiling;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = grid,
    );
    final highest = lines
        .expand((l) => l.points)
        .fold(0.0, (m, p) => p.value.isNaN ? m : math.max(m, p.value));
    final maxValue = ceiling(highest);
    final span = livePanelSpan.inMilliseconds;
    double x(int ms) => size.width - (endMs - ms) / span * size.width;
    double y(double v) =>
        size.height - 1 - (v / maxValue).clamp(0.0, 1.0) * (size.height - 3);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final line in lines) {
      // Broken off where the app wasn't running.
      final path = Path();
      for (final run in chartRuns(line.points)) {
        if (run.length < 2) continue;
        path.moveTo(x(run.first.timestampMs), y(run.first.value));
        for (final p in run.skip(1)) {
          path.lineTo(x(p.timestampMs), y(p.value));
        }
      }
      final paint = Paint()
        ..color = line.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round;
      final dash = line.dash;
      canvas.drawPath(dash == null ? path : _dashed(path, dash), paint);
    }
    canvas.restore();
  }

  static Path _dashed(Path source, List<double> pattern) {
    final out = Path();
    for (final metric in source.computeMetrics()) {
      var distance = 0.0;
      var i = 0;
      while (distance < metric.length) {
        final length = pattern[i % pattern.length];
        if (i.isEven) {
          out.addPath(
            metric.extractPath(distance, distance + length),
            Offset.zero,
          );
        }
        distance += length;
        i++;
      }
    }
    return out;
  }

  @override
  bool shouldRepaint(_MultiSparkline old) =>
      old.endMs != endMs ||
      old.grid != grid ||
      old.lines.length != lines.length ||
      [
        for (var i = 0; i < lines.length; i++)
          !identical(old.lines[i].points, lines[i].points) ||
              old.lines[i].color != lines[i].color,
      ].any((changed) => changed);
}

/// Spans the large comparison offers; the process history keeps 15 minutes.
const compareSpans = [
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
];

/// Opens the comparison large: one chart per resource with a line per app,
/// values in the tooltip, standing still while the mouse is on a chart.
/// [metric] is scrolled into view.
Future<void> showCompareDialog(
  BuildContext context, {
  required MonitorController controller,
  ProcessMetric? metric,
}) => showDialog<void>(
  context: context,
  builder: (context) {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 700;
    final body = _CompareView(controller: controller, initial: metric);
    if (narrow) return Dialog.fullscreen(child: body);
    return Dialog(
      insetPadding: const EdgeInsets.all(Space.xl),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(1100, size.width - 2 * Space.xl),
        height: size.height - 2 * Space.xl,
        child: body,
      ),
    );
  },
);

class _CompareView extends StatefulWidget {
  const _CompareView({required this.controller, this.initial});

  final MonitorController controller;
  final ProcessMetric? initial;

  @override
  State<_CompareView> createState() => _CompareViewState();
}

class _CompareViewState extends State<_CompareView> {
  Duration _span = compareSpans.first;

  /// The right edge held while the mouse is on a chart; `null` is live.
  int? _heldMs;

  /// The span zoomed into with Ctrl + wheel or a drag; `null` is [_span].
  Duration? _zoom;

  /// The right edge moved to with the wheel; `null` follows now.
  int? _endMs;

  Duration get _shown => _zoom ?? _span;

  /// The moment under the mouse in one chart, marked in all the others at
  /// once, so the same time can be read across them.
  final _pointedMs = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _pointedMs.dispose();
    super.dispose();
  }

  /// As in the overview's charts: zooms to [fromMs]..[toMs], at least
  /// [minZoomSpan], at most the span chosen.
  void _zoomTo(int fromMs, int toMs) {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    final full = _span.inMilliseconds;
    final mid = fromMs + (toMs - fromMs) ~/ 2;
    final span = (toMs - fromMs).clamp(minZoomSpan.inMilliseconds, full);
    setState(() {
      _zoom = span >= full ? null : Duration(milliseconds: span);
      final end = math.min(newest, mid + span ~/ 2);
      _endMs = end >= newest ? null : end;
    });
  }

  /// Ctrl + wheel: zooms by [factor] around [anchorMs]; zoomed fully out is
  /// the span chosen, live again.
  void _zoomAt(int anchorMs, double factor) {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    final end = _endMs ?? _heldMs ?? newest;
    final from = end - _shown.inMilliseconds;
    final newFrom = anchorMs - ((anchorMs - from) * factor).round();
    final newTo = anchorMs + ((end - anchorMs) * factor).round();
    if (newTo - newFrom >= _span.inMilliseconds) {
      if (_zoom != null || _endMs != null) {
        setState(() {
          _zoom = null;
          _endMs = null;
        });
      }
      return;
    }
    _zoomTo(newFrom, newTo);
  }

  /// The wheel: moves the time axis by [deltaMs]; at now it follows now
  /// again. Returns whether it moved.
  bool _panBy(int deltaMs) {
    final newest = controller.latest?.timestampMs;
    final samples = controller.samples;
    if (newest == null || deltaMs == 0 || samples.isEmpty) return false;
    final span = _shown.inMilliseconds;
    final first = math.min(samples.first.timestampMs + span, newest);
    final end = (_endMs ?? _heldMs ?? newest).clamp(first, newest);
    final to = (end + deltaMs).clamp(first, newest);
    if (to == end) return false;
    setState(() {
      if (to == newest) {
        _endMs = null;
        if (_heldMs != null) _heldMs = newest;
      } else {
        _endMs = to;
      }
    });
    return true;
  }

  final _keys = {for (final m in ProcessMetric.values) m: GlobalKey()};

  MonitorController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _keys[initial]?.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(target, alignment: 0.1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md,
            Space.sm,
            Space.xs,
          ),
          child: Row(
            children: [
              const Icon(Icons.stacked_line_chart),
              const SizedBox(width: Space.iconGap),
              Expanded(
                child: Text(
                  l10n.compareDialogTitle,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton(
                key: const Key('compare-close'),
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge([controller, controller.comparedApps]),
            builder: (context, _) => _content(context),
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final apps = controller.comparedApps.value;
    final newest = controller.latest?.timestampMs ?? 0;
    final clock = DateFormat.Hms(locale);
    String time(int ms) =>
        clock.format(DateTime.fromMillisecondsSinceEpoch(ms));
    final heldAt = _endMs ?? _heldMs;
    final held = heldAt != null;
    // The apps, the span and the status stay in view; the charts scroll.
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final app in apps)
                InputChip(
                  key: Key('compare-chip-$app'),
                  avatar: ProcessSwatch(name: app, size: 10),
                  label: Text(app),
                  deleteButtonTooltipMessage: l10n.compareRemove(app),
                  onDeleted: () => controller.removeFromCompare(app),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              SegmentedToggle<Duration>(
                key: const Key('compare-span'),
                options: [
                  for (final s in compareSpans)
                    ToggleOption(s, chartRangeLabel(l10n, s)),
                ],
                selected: _span,
                onChanged: (s) => setState(() {
                  _span = s;
                  _zoom = null;
                  _endMs = null;
                }),
              ),
              const SizedBox(width: Space.md),
              // One status line whose text changes: nothing moves.
              Expanded(
                child: HoldStatus(
                  key: const Key('compare-status'),
                  held: held,
                  heldText: held ? l10n.compareHeldAt(time(heldAt)) : '',
                  liveText: l10n.liveStatus,
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: apps.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Text(
                    l10n.compareDialogEmpty,
                    key: const Key('compare-dialog-empty'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              // All charts on one screen: they share the dialog's height,
              // two side by side where it is wide. Only where they would
              // get too small does the list scroll.
              : LayoutBuilder(
                  builder: (context, box) {
                    final metrics = compareMetrics(controller);
                    const gap = Space.lg;
                    final width = box.maxWidth - 2 * Space.lg;
                    final columns = width >= 820 && metrics.length > 2 ? 2 : 1;
                    final rows = (metrics.length / columns).ceil();
                    final cellWidth = (width - gap * (columns - 1)) / columns;
                    final chartHeight =
                        ((box.maxHeight - Space.lg) / rows - _titleHeight - gap)
                            .clamp(_minChartHeight, 320.0);
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        Space.lg,
                        0,
                        Space.lg,
                        Space.lg,
                      ),
                      child: Wrap(
                        spacing: gap,
                        children: [
                          for (final metric in metrics)
                            SizedBox(
                              width: cellWidth,
                              child: _largeChart(
                                context,
                                metric,
                                apps,
                                newest,
                                time,
                                chartHeight,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// A chart's title above it, with its gap.
  static const _titleHeight = 26.0;

  /// Below this the charts are too flat to read: the list scrolls instead.
  static const _minChartHeight = 110.0;

  Widget _largeChart(
    BuildContext context,
    ProcessMetric metric,
    List<String> apps,
    int newest,
    String Function(int) time,
    double height,
  ) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final lines = compareLines(context, controller, apps, metric);
    final format = compareFormat(l10n, locale, metric);
    // Every app's series has a point per process list, so any of them
    // gives the moments to point at – one without gaps, so the tooltip
    // always has a value to sit at.
    final base = controller.processHistory.seriesOfApp(apps.first, metric);
    final shownEnd = _endMs ?? _heldMs ?? newest;
    return Padding(
      key: _keys[metric],
      padding: const EdgeInsets.only(bottom: Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            compareMetricLabel(l10n, metric),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: Space.xs),
          SizedBox(
            height: height,
            child: LiveAreaChart(
              key: Key('compare-large-${metric.name}'),
              points: base,
              lines: [for (final (_, l) in lines) l],
              window: _shown,
              endMs: shownEnd,
              // While held, the right edge is no longer "now".
              endLabel: switch (_endMs ?? _heldMs) {
                final end? => time(end),
                null => null,
              },
              // As the overview's charts: Ctrl + wheel or a drag zooms,
              // the wheel moves the time axis.
              onZoom: _zoomTo,
              onZoomAt: _zoomAt,
              onPan: _panBy,
              color: lines.first.$2.color,
              autoScale: true,
              ceiling: compareSharedCeiling(
                controller,
                apps,
                metric,
                shownEnd - _shown.inMilliseconds,
                shownEnd,
              ),
              valueLabel: format,
              onMouseInside: (inside) =>
                  setState(() => _heldMs = inside ? newest : null),
              pointedMs: _pointedMs,
              onHoverMoment: (ms) => _pointedMs.value = ms,
              tooltipBuilder: (p) => time(p.timestampMs),
              tooltipRows: (ms) => [
                for (final (app, line) in lines)
                  ChartTooltipRow(app, switch (nearest(
                    line.points,
                    ms,
                    (p) => p.timestampMs,
                  )) {
                    final p? when p.value.isNaN => l10n.compareNotRunning,
                    final p? => format(p.value),
                    null => '–',
                  }, line: line),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
