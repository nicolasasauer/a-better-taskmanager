import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        GestureBinding,
        PointerDeviceKind,
        PointerScrollEvent;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../rust/api/monitor.dart' show SystemSample;
import '../util/format.dart';
import 'chart_colors.dart';
import 'live_area_chart.dart' show ChartHeight, minZoomDrag;

/// One chart per logical processor over the same span, in a grid about as
/// many columns as rows, so the charts stay large: name and value above,
/// 0–100 % below. The line is the average over a few seconds, the light
/// area behind it the peaks, so short spikes stay visible without the line
/// jittering. Pointing at one chart shows the same moment in all.
///
/// As in the other charts, dragging across a chart selects a time span to
/// zoom into ([onZoom]), shown in all of them while dragging, and
/// Ctrl + mouse wheel zooms around the pointer ([onZoomAt]).
class CoreCharts extends StatefulWidget {
  const CoreCharts({
    super.key,
    required this.samples,
    required this.window,
    required this.endMs,
    required this.color,
    this.height,
    this.onMouseInside,
    this.onZoom,
    this.onZoomAt,
  });

  /// Called with the time span dragged across, oldest first.
  final void Function(int fromMs, int toMs)? onZoom;

  /// Called on Ctrl + mouse wheel with the moment under the pointer and the
  /// factor to scale the span by (below 1 zooms in).
  final void Function(int anchorMs, double factor)? onZoomAt;

  /// Called with `true` when a mouse enters a chart and `false` when it
  /// leaves (not for touch), so the caller holds the view still while the
  /// user looks at it, as in the other charts: the moment pointed at stays
  /// under the pointer instead of moving away with the data.
  final ValueChanged<bool>? onMouseInside;

  /// Sorted by time; each with the usage of every core.
  final List<SystemSample> samples;
  final Duration window;
  final int endMs;
  final Color color;

  /// Room for the whole grid; each chart gets its share, within
  /// [minChartHeight] and [maxChartHeight].
  /// `null` for the [ChartHeight] around it.
  final double? height;

  static const minChartHeight = 44.0;
  static const maxChartHeight = 160.0;

  /// Usage from which a core counts as full, and is marked.
  static const fullPercent = 90.0;

  /// Columns for [cores] charts in [width]: about as many as rows, where
  /// possible a number that divides them into full rows.
  static int columnsFor(int cores, double width, {double gap = 12}) {
    final fit = math.max(1, ((width + gap) / (160 + gap)).floor());
    final square = math.sqrt(cores).ceil();
    var columns = square;
    for (var c = square; c <= square * 2 && c <= cores; c++) {
      if (cores % c == 0) {
        columns = c;
        break;
      }
    }
    return math.max(1, math.min(fit, math.min(columns, cores)));
  }

  @override
  State<CoreCharts> createState() => _CoreChartsState();
}

class _CoreChartsState extends State<CoreCharts> {
  /// The moment pointed at; `null` for the newest.
  int? _hoverMs;

  /// Start and current x of a drag across a chart, in that chart's
  /// coordinates (all charts have the same width).
  (double, double)? _drag;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final fromMs = widget.endMs - widget.window.inMilliseconds;
    final shown = [
      for (final s in widget.samples)
        if (s.timestampMs >= fromMs - 1000 && s.timestampMs <= widget.endMs) s,
    ];
    final cores = shown.isEmpty ? 0 : shown.last.cpuPerCore.length;
    if (cores == 0) return const SizedBox.shrink();

    // The sample at the moment pointed at (or the newest).
    SystemSample at(int? ms) {
      if (ms == null) return shown.last;
      var best = shown.first;
      for (final s in shown) {
        if ((s.timestampMs - ms).abs() < (best.timestampMs - ms).abs()) {
          best = s;
        }
      }
      return best;
    }

    final current = at(_hoverMs);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        const runGap = 10.0;
        const labelHeight = 18.0;
        final columns = CoreCharts.columnsFor(cores, box.maxWidth, gap: gap);
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        final rows = (cores / columns).ceil();
        final chartHeight =
            (((widget.height ?? ChartHeight.of(context)) -
                        rows * (labelHeight + 2) -
                        (rows - 1) * runGap) /
                    rows)
                .clamp(CoreCharts.minChartHeight, CoreCharts.maxChartHeight);
        void hover(Offset local) {
          final ms =
              fromMs +
              (local.dx / width).clamp(0.0, 1.0) * widget.window.inMilliseconds;
          setState(() => _hoverMs = ms.round());
        }

        int msAt(double x) =>
            (fromMs +
                    (x / width).clamp(0.0, 1.0) * widget.window.inMilliseconds)
                .round();
        double clampX(double x) => x.clamp(0.0, width).toDouble();
        final zoom = widget.onZoom;
        final zoomAt = widget.onZoomAt;
        final drag = _drag;

        // Around all charts, so the view isn't let go between two of them.
        return MouseRegion(
          onEnter: (e) {
            if (e.kind == PointerDeviceKind.mouse) {
              widget.onMouseInside?.call(true);
            }
          },
          onExit: (e) {
            if (e.kind == PointerDeviceKind.mouse) {
              widget.onMouseInside?.call(false);
            }
          },
          child: Semantics(
            label: l10n.perCoreChartsLabel(cores),
            child: Wrap(
              key: const Key('core-charts'),
              spacing: gap,
              runSpacing: runGap,
              children: [
                for (var i = 0; i < cores; i++)
                  if (i < current.cpuPerCore.length
                          ? current.cpuPerCore[i]
                          : 0.0
                      case final value)
                    SizedBox(
                      width: width,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: labelHeight,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    l10n.coreLabel(i),
                                    style: text.labelMedium?.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                // A full core in the chart's colour, so it
                                // stands out among the others.
                                Text(
                                  formatPercent(value, locale),
                                  key: Key('core-value-$i'),
                                  style: text.labelMedium?.copyWith(
                                    fontWeight: value >= CoreCharts.fullPercent
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: value >= CoreCharts.fullPercent
                                        ? widget.color
                                        : null,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          Listener(
                            onPointerSignal: zoomAt == null
                                ? null
                                : (event) {
                                    if (event is! PointerScrollEvent ||
                                        !HardwareKeyboard
                                            .instance
                                            .isControlPressed ||
                                        event.scrollDelta.dy == 0) {
                                      return;
                                    }
                                    // Claim the wheel, so the page doesn't
                                    // scroll as well.
                                    GestureBinding
                                        .instance
                                        .pointerSignalResolver
                                        .register(
                                          event,
                                          (_) => zoomAt(
                                            msAt(event.localPosition.dx),
                                            event.scrollDelta.dy > 0
                                                ? 1.25
                                                : 0.8,
                                          ),
                                        );
                                  },
                            child: MouseRegion(
                              onHover: (e) => hover(e.localPosition),
                              onExit: (_) => setState(() => _hoverMs = null),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                // The span starts where the button went down.
                                dragStartBehavior: DragStartBehavior.down,
                                onTapDown: (e) => hover(e.localPosition),
                                onHorizontalDragStart: zoom == null
                                    ? null
                                    : (d) {
                                        final x = clampX(d.localPosition.dx);
                                        setState(() => _drag = (x, x));
                                      },
                                onHorizontalDragUpdate: zoom == null
                                    ? null
                                    : (d) {
                                        hover(d.localPosition);
                                        setState(
                                          () => _drag = (
                                            _drag!.$1,
                                            clampX(d.localPosition.dx),
                                          ),
                                        );
                                      },
                                onHorizontalDragEnd: zoom == null
                                    ? null
                                    : (_) {
                                        final (a, b) = _drag!;
                                        setState(() => _drag = null);
                                        if ((a - b).abs() < minZoomDrag) {
                                          return;
                                        }
                                        zoom(
                                          msAt(math.min(a, b)),
                                          msAt(math.max(a, b)),
                                        );
                                      },
                                onHorizontalDragCancel: zoom == null
                                    ? null
                                    : () => setState(() => _drag = null),
                                child: CustomPaint(
                                  key: Key('core-chart-$i'),
                                  size: Size(width, chartHeight),
                                  painter: _CorePainter(
                                    full: value >= CoreCharts.fullPercent,
                                    samples: shown,
                                    core: i,
                                    fromMs: fromMs,
                                    windowMs: widget.window.inMilliseconds,
                                    color: widget.color,
                                    grid: colors.grid,
                                    hoverMs: drag == null ? _hoverMs : null,
                                    dragSpan: drag,
                                    band: colors.textPrimary,
                                    bandEdge: colors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CorePainter extends CustomPainter {
  _CorePainter({
    required this.samples,
    required this.core,
    required this.fromMs,
    required this.windowMs,
    required this.color,
    required this.grid,
    required this.hoverMs,
    this.full = false,
    this.dragSpan,
    this.band = const Color(0xFF000000),
    this.bandEdge = const Color(0xFF000000),
  });

  /// The span being dragged across to zoom into, as x from and to.
  final (double, double)? dragSpan;
  final Color band;
  final Color bandEdge;

  /// The core is full now: its frame is drawn in [color].
  final bool full;
  final List<SystemSample> samples;
  final int core;
  final int fromMs;
  final int windowMs;
  final Color color;
  final Color grid;
  final int? hoverMs;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(4),
    );
    double x(int ms) => (ms - fromMs) / windowMs * size.width;
    double y(double v) =>
        size.height - (v / 100).clamp(0.0, 1.0) * (size.height - 2) - 1;
    final points = columnUsage(
      samples,
      core,
      windowMs: windowMs,
      columns: size.width.round(),
    );
    canvas.save();
    canvas.clipRRect(frame);
    // 50 %, for comparing the charts at a glance.
    canvas.drawLine(
      Offset(0, y(50)),
      Offset(size.width, y(50)),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    if (points.isNotEmpty) {
      final startX = x(points.first.$1).clamp(0.0, size.width);
      final endX = x(points.last.$1).clamp(0.0, size.width);
      Path through(double Function((int, double, double)) value) {
        final path = Path();
        for (final (i, p) in points.indexed) {
          final px = x(p.$1).clamp(0.0, size.width);
          if (i == 0) {
            path.moveTo(px, y(value(p)));
          } else {
            path.lineTo(px, y(value(p)));
          }
        }
        return path;
      }

      // The peaks as a light area, the average as the line.
      final peaks = through((p) => p.$3)
        ..lineTo(endX, size.height)
        ..lineTo(startX, size.height)
        ..close();
      canvas.drawPath(peaks, Paint()..color = color.withValues(alpha: 0.16));
      final average = through((p) => p.$2);
      canvas.drawPath(
        Path.from(average)
          ..lineTo(endX, size.height)
          ..lineTo(startX, size.height)
          ..close(),
        Paint()..color = color.withValues(alpha: 0.14),
      );
      canvas.drawPath(
        average,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final hover = hoverMs;
    if (hover != null) {
      final hx = x(hover);
      canvas.drawLine(
        Offset(hx, 0),
        Offset(hx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.7)
          ..strokeWidth = 1,
      );
    }
    // The span being dragged across, to zoom into.
    if (dragSpan case (final a, final b)) {
      final span = Rect.fromLTRB(
        math.min(a, b),
        0,
        math.max(a, b),
        size.height,
      );
      canvas.drawRect(span, Paint()..color = band.withValues(alpha: 0.08));
      final edge = Paint()
        ..color = bandEdge
        ..strokeWidth = 1;
      canvas.drawLine(span.topLeft, span.bottomLeft, edge);
      canvas.drawLine(span.topRight, span.bottomRight, edge);
    }
    canvas.restore();
    canvas.drawRRect(
      frame,
      Paint()
        ..color = full ? color : grid
        ..style = PaintingStyle.stroke
        ..strokeWidth = full ? 1.5 : 1,
    );
  }

  @override
  bool shouldRepaint(_CorePainter old) =>
      !identical(old.samples, samples) ||
      old.fromMs != fromMs ||
      old.hoverMs != hoverMs ||
      old.dragSpan != dragSpan ||
      old.full != full ||
      old.color != color;
}

/// The usage of [core] in [samples] as (time, average, peak), one point
/// per column of a chart [columns] wide that spans [windowMs], and at
/// least [windowMs] / 120 long (2.5 s of five minutes), so the line is
/// calm; the peak keeps each spike. The point is at the column's middle.
///
/// The columns are fixed in time rather than counted from the oldest
/// sample, so a column keeps its value as the chart moves on; picking every
/// n-th sample instead changes which samples are drawn with each new one,
/// and the lines flicker.
List<(int, double, double)> columnUsage(
  List<SystemSample> samples,
  int core, {
  required int windowMs,
  required int columns,
}) {
  final bucketMs = math.max(
    1,
    math.max(windowMs ~/ math.max(1, columns), windowMs ~/ 120),
  );
  final points = <(int, double, double)>[];
  int? bucket;
  var peak = 0.0;
  var sum = 0.0;
  var count = 0;
  void close() {
    if (bucket != null && count > 0) {
      points.add((bucket * bucketMs + bucketMs ~/ 2, sum / count, peak));
    }
  }

  for (final s in samples) {
    if (core >= s.cpuPerCore.length) continue;
    final b = s.timestampMs ~/ bucketMs;
    final v = s.cpuPerCore[core];
    if (b == bucket) {
      peak = math.max(peak, v);
      sum += v;
      count++;
      continue;
    }
    close();
    bucket = b;
    peak = v;
    sum = v;
    count = 1;
  }
  close();
  return points;
}
