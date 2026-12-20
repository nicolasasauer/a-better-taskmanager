import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'live_area_chart.dart' show chartWheel, minZoomDrag;

/// How far back the drives' fill level is shown.
enum SpaceRange {
  day(Duration(days: 1)),
  week(Duration(days: 7)),
  month(Duration(days: 30)),
  year(Duration(days: 365)),

  /// Everything kept, from the first value on (up to ten years).
  all(null);

  const SpaceRange(this.length);
  final Duration? length;

  /// Where the range starts, ending at [nowMs]; 0 for [all], which the
  /// core and [SpaceChart] read as "from the first value".
  int fromAt(int nowMs) => length == null ? 0 : nowMs - length!.inMilliseconds;
}

/// How full a drive was over a span of time: its used space as a line, and
/// one caption line that tells the change (or, while pointing, the value).
///
/// [detailed] draws a grid with a scale on both axes, for the large view;
/// there dragging across the chart selects a span to zoom into ([onZoom]),
/// Ctrl + wheel zooms around the pointer ([onZoomAt]) and the wheel moves
/// through time ([onPan]), as over the overview's charts.
class SpaceChart extends StatefulWidget {
  const SpaceChart({
    super.key,
    required this.points,
    required this.fromMs,
    required this.toMs,
    this.height = 48,
    this.detailed = false,
    this.onOpen,
    this.onZoom,
    this.onZoomAt,
    this.onPan,
  });

  /// Oldest first; the first may lie before [fromMs].
  final List<SpacePointInfo> points;

  /// Where the time axis starts; 0 or less: at the first point.
  final int fromMs;
  final int toMs;

  /// The chart's own height, without the caption (and the time axis).
  final double height;
  final bool detailed;

  /// Opens the large view; shown as a button at the end of the caption.
  final VoidCallback? onOpen;

  /// Called with the time span dragged across, oldest first.
  final void Function(int fromMs, int toMs)? onZoom;

  /// Ctrl + wheel: zoom by the factor around the time under the pointer.
  final void Function(int anchorMs, double factor)? onZoomAt;

  /// The wheel: move the shown span by the milliseconds; whether it moved.
  final bool Function(int deltaMs)? onPan;

  @override
  State<SpaceChart> createState() => _SpaceChartState();
}

class _SpaceChartState extends State<SpaceChart> {
  /// The point under the pointer.
  SpacePointInfo? _hovered;

  /// Start and current x of a drag that selects a span to zoom into.
  (double, double)? _drag;

  /// The width of the time axis's labels in the detailed chart.
  static const _scaleWidth = 64.0;

  int get _fromMs => widget.fromMs <= 0 && widget.points.isNotEmpty
      ? math.min(widget.points.first.atMs, widget.toMs - 1)
      : widget.fromMs;

  /// The value at [ms]: the last one noted at or before it.
  SpacePointInfo? _at(int ms) {
    SpacePointInfo? found;
    for (final p in widget.points) {
      if (p.atMs > ms) break;
      found = p;
    }
    return found ?? (widget.points.isEmpty ? null : widget.points.first);
  }

  @override
  void didUpdateWidget(SpaceChart old) {
    super.didUpdateWidget(old);
    // A point of the old series is no value of the new one.
    if (!identical(old.points, widget.points) && _hovered != null) {
      _hovered = _at(_hovered!.atMs);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final points = widget.points;
    if (points.isEmpty) {
      // In the middle of the space the chart will take.
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          l10n.storageSpaceCollecting,
          key: const Key('storage-space-collecting'),
          style: caption,
        ),
      );
    }
    final spanMs = widget.toMs - _fromMs;
    String when(int ms) => spanMs > 300 * 86400000
        // Over a year: with the year, e.g. `Feb 25, 2026, 23:41`.
        ? DateFormat.yMMMd(locale)
              .add_Hm()
              .format(DateTime.fromMillisecondsSinceEpoch(ms))
        : spanMs > 2 * 86400000
        ? formatDateTime(ms, locale)
        : formatDayTime(ms, locale);
    final first = points.first;
    final last = points.last;
    final since = math.max(first.atMs, _fromMs);
    final used = [for (final p in points) p.totalBytes - p.freeBytes];
    final change = used.last - used.first;
    final hovered = _hovered;
    final text = hovered != null
        ? l10n.storageSpaceAt(
            when(hovered.atMs),
            formatBytes(hovered.totalBytes - hovered.freeBytes, locale),
          )
        : points.length < 2
        ? l10n.storageSpaceCollecting
        : change.abs() < 64 * 1024 * 1024
        ? l10n.storageSpaceSteady(when(since))
        : l10n.storageSpaceChange(
            '${change > 0 ? '+' : '−'}${formatBytes(change.abs(), locale)}',
            when(since),
          );

    var lo = used.reduce(math.min);
    var hi = used.reduce(math.max);
    // At least 2 % of the drive tall, so noise doesn't look like a cliff.
    final minSpan = math.max(
      last.totalBytes ~/ (widget.detailed ? 200 : 50),
      1,
    );
    if (hi - lo < minSpan) {
      final mid = (hi + lo) ~/ 2;
      lo = math.max(0, mid - minSpan ~/ 2);
      hi = lo + minSpan;
    }
    // Shares of the height with a grid line (and a label in detailed
    // mode).
    var levels = const [0.0, 1.0];
    // Decimals of the detailed scale: none for whole steps (520 GB).
    var decimals = 1;
    if (widget.detailed) {
      // Round steps (1, 2, 2.5 or 5 times a power of ten, in bytes of the
      // unit shown), about four of them, with room above and below.
      final step = _niceStep((hi - lo) / 4);
      lo = math.max(0, ((lo - step * 0.3) / step).floor() * step).round();
      hi = (((hi + step * 0.3) / step).ceil() * step).round();
      final n = ((hi - lo) / step).round();
      levels = [for (var i = 0; i <= n; i++) i / n];
      final unit = math.pow(1024, byteUnitOf(step)).toDouble();
      if ((step / unit - (step / unit).round()).abs() < 1e-9) decimals = 0;
    }
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.textSecondary,
    );
    final height = widget.height;
    double yOf(double share) => height - 1 - share * (height - 3);

    final chart = LayoutBuilder(
      builder: (context, box) {
        int msAt(double x) =>
            _fromMs +
            (x.clamp(0.0, box.maxWidth) / box.maxWidth * spanMs).round();
        void hover(Offset at) {
          final p = _at(msAt(at.dx));
          if (p != _hovered) setState(() => _hovered = p);
        }

        double clampX(double x) => x.clamp(0.0, box.maxWidth).toDouble();
        final zoom = widget.onZoom;
        final zoomAt = widget.onZoomAt;
        final pan = widget.onPan;
        return Listener(
          onPointerSignal: zoomAt == null && pan == null
              ? null
              : (event) => chartWheel(
                  event,
                  anchorMs: () => msAt(event.localPosition.dx),
                  width: box.maxWidth,
                  spanMs: spanMs,
                  zoomAt: zoomAt,
                  pan: pan,
                ),
          child: MouseRegion(
            key: const Key('storage-space-chart'),
            onHover: (e) => hover(e.localPosition),
            onExit: (_) => setState(() => _hovered = null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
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
                        () => _drag = (_drag!.$1, clampX(d.localPosition.dx)),
                      );
                    },
              onHorizontalDragEnd: zoom == null
                  ? null
                  : (_) {
                      final (a, b) = _drag!;
                      setState(() => _drag = null);
                      if ((a - b).abs() < minZoomDrag) return;
                      zoom(msAt(math.min(a, b)), msAt(math.max(a, b)));
                    },
              onHorizontalDragCancel: zoom == null
                  ? null
                  : () => setState(() => _drag = null),
              child: CustomPaint(
                size: Size(box.maxWidth, height),
                painter: _SpacePainter(
                  points: points,
                  fromMs: _fromMs,
                  toMs: widget.toMs,
                  lo: lo,
                  hi: hi,
                  line: colors.disk,
                  grid: colors.grid,
                  marker: colors.textPrimary,
                  hovered: hovered,
                  levels: levels,
                  verticals: !widget.detailed
                      ? 0
                      : box.maxWidth < 460
                      ? 2
                      : 4,
                  drag: _drag,
                ),
              ),
            ),
          ),
        );
      },
    );

    // The scale: fixed width, so the line never shifts.
    final scale = SizedBox(
      width: _scaleWidth,
      child: ExcludeSemantics(
        child: widget.detailed
            ? Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final s in levels)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: (yOf(s) - 7).clamp(-2.0, height - 12),
                      child: Text(
                        formatBytes(
                          lo + ((hi - lo) * s).round(),
                          locale,
                          decimals: decimals,
                        ),
                        style: labelStyle,
                        maxLines: 1,
                      ),
                    ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(formatBytes(hi, locale), style: labelStyle, maxLines: 1),
                  Text(formatBytes(lo, locale), style: labelStyle, maxLines: 1),
                ],
              ),
      ),
    );

    // The detailed chart's time axis: five moments, from start to end.
    String tick(int ms) => spanMs <= 26 * 3600000
        ? formatTimeOfDay(ms, locale)
        : spanMs <= 8 * 86400000
        ? formatDayTime(ms, locale)
        : spanMs <= 300 * 86400000
        ? formatShortDate(ms, locale)
        // Over a year the month and the year, e.g. `Jun 2025`.
        : DateFormat.yMMM(locale)
              .format(DateTime.fromMillisecondsSinceEpoch(ms));
    final timeAxis = widget.detailed
        ? Padding(
            padding: const EdgeInsetsDirectional.only(end: _scaleWidth + 8),
            child: SizedBox(
              key: const Key('storage-space-time-axis'),
              height: 18,
              child: ExcludeSemantics(
                // Five moments where there is room, else three.
                child: LayoutBuilder(
                  builder: (context, box) {
                    final parts = box.maxWidth < 460 ? 2 : 4;
                    return Stack(
                      children: [
                        for (var i = 0; i <= parts; i++)
                          Align(
                            alignment: Alignment(-1 + 2 * i / parts, 0),
                            child: Text(
                              tick(_fromMs + spanMs * i ~/ parts),
                              style: labelStyle,
                              maxLines: 1,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          )
        : null;

    final open = widget.onOpen;
    final captionText = Text(
      text,
      key: const Key('storage-space-caption'),
      style: widget.detailed ? theme.textTheme.bodyMedium : caption,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.detailed) ...[
          // Above the chart, where the eye is: one line, always.
          SizedBox(height: 22, child: captionText),
          const SizedBox(height: 8),
        ],
        Semantics(
          label: l10n.storageSpaceSemantics(
            formatBytes(used.first, locale),
            formatBytes(used.last, locale),
            when(since),
          ),
          child: SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: chart),
                const SizedBox(width: 8),
                scale,
              ],
            ),
          ),
        ),
        ?timeAxis,
        if (!widget.detailed) ...[
          const SizedBox(height: 4),
          // Always one line, so pointing at the chart moves nothing.
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Expanded(child: captionText),
                if (open != null)
                  IconButton(
                    key: const Key('storage-space-open'),
                    tooltip: l10n.storageSpaceOpen,
                    onPressed: open,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 24,
                    ),
                    iconSize: 16,
                    icon: const Icon(Icons.open_in_full),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A round step near [raw] bytes: 1, 2, 2.5 or 5 times a power of ten of
/// the unit (GB, MB…) the labels show, so they read 520 GB, 530 GB…
double _niceStep(double raw) {
  if (raw <= 0) return 1;
  final unit = math.pow(1024, byteUnitOf(raw)).toDouble();
  final value = raw / unit;
  final magnitude = math.pow(10, (math.log(value) / math.ln10).floor());
  for (final f in const [1.0, 2.0, 2.5, 5.0]) {
    if (f * magnitude >= value) return f * magnitude * unit;
  }
  return 10 * magnitude * unit;
}

class _SpacePainter extends CustomPainter {
  _SpacePainter({
    required this.points,
    required this.fromMs,
    required this.toMs,
    required this.lo,
    required this.hi,
    required this.line,
    required this.grid,
    required this.marker,
    required this.hovered,
    required this.levels,
    required this.verticals,
    required this.drag,
  });

  final List<SpacePointInfo> points;
  final int fromMs;
  final int toMs;
  final int lo;
  final int hi;
  final Color line;
  final Color grid;
  final Color marker;
  final SpacePointInfo? hovered;

  /// Shares of the height with a grid line.
  final List<double> levels;

  /// Vertical grid lines between the ends of the time axis, plus one.
  final int verticals;

  /// The span being dragged across, to zoom into.
  final (double, double)? drag;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final s in levels) {
      final gy = s == 0
          ? size.height - 0.5
          : s == 1
          ? 0.5
          : size.height - 1 - s * (size.height - 3);
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), gridPaint);
    }
    for (var i = 1; i < verticals; i++) {
      final gx = size.width * i / verticals;
      canvas.drawLine(Offset(gx, 0), Offset(gx, size.height), gridPaint);
    }
    if (points.isEmpty) return;
    final span = math.max(toMs - fromMs, 1);
    double x(int ms) => ((ms - fromMs) / span).clamp(0.0, 1.0) * size.width;
    double y(SpacePointInfo p) {
      final used = p.totalBytes - p.freeBytes;
      final share = ((used - lo) / math.max(hi - lo, 1)).clamp(0.0, 1.0);
      return size.height - 1 - share * (size.height - 3);
    }

    // A value holds until the next one is noted: steps, not slopes, and
    // the last one runs on to now.
    var prevY = y(points.first);
    final path = Path()..moveTo(x(points.first.atMs), prevY);
    for (final p in points.skip(1)) {
      path
        ..lineTo(x(p.atMs), prevY)
        ..lineTo(x(p.atMs), prevY = y(p));
    }
    path.lineTo(size.width, y(points.last));
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(x(points.first.atMs), size.height)
      ..close();
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawPath(area, Paint()..color = line.withValues(alpha: 0.14))
      ..drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
    if (drag case (final a, final b)) {
      final r = Rect.fromLTRB(math.min(a, b), 0, math.max(a, b), size.height);
      canvas.drawRect(r, Paint()..color = marker.withValues(alpha: 0.08));
      final edge = Paint()
        ..color = marker.withValues(alpha: 0.5)
        ..strokeWidth = 1;
      canvas
        ..drawLine(r.topLeft, r.bottomLeft, edge)
        ..drawLine(r.topRight, r.bottomRight, edge);
    }
    final h = hovered;
    if (h != null) {
      final hx = x(math.max(h.atMs, fromMs));
      canvas
        ..drawLine(
          Offset(hx, 0),
          Offset(hx, size.height),
          Paint()
            ..color = marker.withValues(alpha: 0.5)
            ..strokeWidth = 1,
        )
        ..drawCircle(Offset(hx, y(h)), 4, Paint()..color = line)
        ..drawCircle(
          Offset(hx, y(h)),
          4,
          Paint()
            ..color = marker
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }
  }

  @override
  bool shouldRepaint(_SpacePainter old) =>
      !identical(old.points, points) ||
      old.fromMs != fromMs ||
      old.toMs != toMs ||
      old.lo != lo ||
      old.hi != hi ||
      old.hovered != hovered ||
      old.drag != drag ||
      old.line != line ||
      old.grid != grid;
}
