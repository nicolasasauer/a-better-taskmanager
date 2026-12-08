import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// How full a drive was over a span of time: its used space as a line, and
/// one caption line that tells the change (or, while pointing, the value).
class SpaceChart extends StatefulWidget {
  const SpaceChart({
    super.key,
    required this.points,
    required this.fromMs,
    required this.toMs,
  });

  /// Oldest first; the first may lie before [fromMs].
  final List<SpacePointInfo> points;
  final int fromMs;
  final int toMs;

  @override
  State<SpaceChart> createState() => _SpaceChartState();
}

class _SpaceChartState extends State<SpaceChart> {
  /// The point under the pointer.
  SpacePointInfo? _hovered;

  static const _height = 48.0;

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
    String when(int ms) => widget.toMs - widget.fromMs > 2 * 86400000
        ? formatDateTime(ms, locale)
        : formatDayTime(ms, locale);
    final first = points.first;
    final last = points.last;
    final since = math.max(first.atMs, widget.fromMs);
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
    final minSpan = math.max(last.totalBytes ~/ 50, 1);
    if (hi - lo < minSpan) {
      final mid = (hi + lo) ~/ 2;
      lo = math.max(0, mid - minSpan ~/ 2);
      hi = lo + minSpan;
    }
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.textSecondary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: l10n.storageSpaceSemantics(
            formatBytes(used.first, locale),
            formatBytes(used.last, locale),
            when(since),
          ),
          child: SizedBox(
            height: _height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      void hover(Offset at) {
                        final ms =
                            widget.fromMs +
                            (at.dx /
                                    box.maxWidth *
                                    (widget.toMs - widget.fromMs))
                                .round();
                        final p = _at(ms);
                        if (p != _hovered) setState(() => _hovered = p);
                      }

                      return MouseRegion(
                        key: const Key('storage-space-chart'),
                        onHover: (e) => hover(e.localPosition),
                        onExit: (_) => setState(() => _hovered = null),
                        child: GestureDetector(
                          onTapDown: (e) => hover(e.localPosition),
                          child: CustomPaint(
                            size: Size(box.maxWidth, _height),
                            painter: _SpacePainter(
                              points: points,
                              fromMs: widget.fromMs,
                              toMs: widget.toMs,
                              lo: lo,
                              hi: hi,
                              line: colors.disk,
                              grid: colors.grid,
                              marker: colors.textPrimary,
                              hovered: hovered,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                // The scale: fixed width, so the line never shifts.
                SizedBox(
                  width: 64,
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          formatBytes(hi, locale),
                          style: labelStyle,
                          maxLines: 1,
                        ),
                        Text(
                          formatBytes(lo, locale),
                          style: labelStyle,
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        // Always one line, so pointing at the chart moves nothing.
        Text(
          text,
          key: const Key('storage-space-caption'),
          style: caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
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

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas
      ..drawLine(const Offset(0, 0.5), Offset(size.width, 0.5), gridPaint)
      ..drawLine(
        Offset(0, size.height - 0.5),
        Offset(size.width, size.height - 0.5),
        gridPaint,
      );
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
      ..drawPath(area, Paint()..color = line.withValues(alpha: 0.14))
      ..drawPath(
        path,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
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
      old.hovered != hovered ||
      old.line != line;
}
