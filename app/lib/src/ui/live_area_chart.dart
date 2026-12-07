import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// One point of a [LiveAreaChart]: a timestamp and a percentage (0–100).
@immutable
class ChartPoint {
  const ChartPoint(this.timestampMs, this.value);

  final int timestampMs;
  final double value;
}

/// A single-series live area chart with a fixed 0–100 % y-axis and a time
/// x-axis spanning [window].
///
/// The newest point sits at the right edge; older points scroll left. The
/// x position follows each point's timestamp, so the chart keeps covering
/// the same time span when the sampling interval changes. Hovering shows a
/// crosshair and a tooltip with the exact value.
class LiveAreaChart extends StatefulWidget {
  const LiveAreaChart({
    super.key,
    required this.points,
    required this.window,
    required this.color,
    this.tooltipBuilder,
  });

  /// Points ordered from oldest to newest.
  final List<ChartPoint> points;
  final Duration window;
  final Color color;

  /// Text for the tooltip at [index] in [points]. Defaults to the
  /// formatted time and percentage.
  final String Function(int index)? tooltipBuilder;

  @override
  State<LiveAreaChart> createState() => _LiveAreaChartState();
}

class _LiveAreaChartState extends State<LiveAreaChart> {
  double? _hoverX;

  static const _insets = EdgeInsets.fromLTRB(40, 8, 8, 20);

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final spanSeconds = widget.window.inSeconds;
    final points = widget.points;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final geometry = _ChartGeometry(
          size,
          _insets,
          window: widget.window,
          newestMs: points.isEmpty ? 0 : points.last.timestampMs,
        );
        final hoverIndex = _hoverX == null
            ? null
            : geometry.indexAt(_hoverX!, points);

        return MouseRegion(
          onHover: (e) => setState(() => _hoverX = e.localPosition.dx),
          onExit: (_) => setState(() => _hoverX = null),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Semantics(
                label: l10n.chartSemanticsLabel(spanSeconds),
                value: points.isEmpty
                    ? null
                    : formatPercent(points.last.value, locale),
                child: CustomPaint(
                  size: size,
                  painter: _AreaChartPainter(
                    points: points,
                    geometry: geometry,
                    color: widget.color,
                    colors: colors,
                    hoverIndex: hoverIndex,
                    startLabel: l10n.secondsAgo(spanSeconds),
                    endLabel: l10n.now,
                    yLabel: (p) => formatPercent(p.toDouble(), locale),
                    textStyle: Theme.of(context).textTheme.labelSmall!,
                  ),
                ),
              ),
              if (hoverIndex != null)
                _Tooltip(
                  anchor: geometry.pointFor(points[hoverIndex]),
                  bounds: size,
                  colors: colors,
                  text:
                      widget.tooltipBuilder?.call(hoverIndex) ??
                      formatPercent(points[hoverIndex].value, locale),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Maps points to pixel positions: the newest timestamp is the right edge,
/// `newest - window` the left edge.
class _ChartGeometry {
  _ChartGeometry(
    this.size,
    EdgeInsets insets, {
    required this.window,
    required this.newestMs,
  }) : plot = Rect.fromLTRB(
         insets.left,
         insets.top,
         math.max(insets.left, size.width - insets.right),
         math.max(insets.top, size.height - insets.bottom),
       );

  final Size size;
  final Rect plot;
  final Duration window;
  final int newestMs;

  double xFor(int timestampMs) {
    final windowMs = window.inMilliseconds;
    if (windowMs <= 0) return plot.right;
    return plot.right - (newestMs - timestampMs) / windowMs * plot.width;
  }

  double yFor(double percent) =>
      plot.bottom - (percent.clamp(0, 100) / 100) * plot.height;

  Offset pointFor(ChartPoint p) => Offset(xFor(p.timestampMs), yFor(p.value));

  /// Index of the point closest to [x] horizontally.
  int? indexAt(double x, List<ChartPoint> points) {
    if (points.isEmpty) return null;
    var best = points.length - 1;
    var bestDistance = double.infinity;
    for (var i = points.length - 1; i >= 0; i--) {
      final d = (xFor(points[i].timestampMs) - x).abs();
      if (d < bestDistance) {
        bestDistance = d;
        best = i;
      } else if (xFor(points[i].timestampMs) < x) {
        break; // Points only get further away from here on.
      }
    }
    return best;
  }
}

class _AreaChartPainter extends CustomPainter {
  _AreaChartPainter({
    required this.points,
    required this.geometry,
    required this.color,
    required this.colors,
    required this.hoverIndex,
    required this.startLabel,
    required this.endLabel,
    required this.yLabel,
    required this.textStyle,
  });

  final List<ChartPoint> points;
  final _ChartGeometry geometry;
  final Color color;
  final ChartColors colors;
  final int? hoverIndex;
  final String startLabel;
  final String endLabel;
  final String Function(int percent) yLabel;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = geometry.plot;
    final labelStyle = textStyle.copyWith(color: colors.textSecondary);

    // Recessive grid with y labels.
    final gridPaint = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    for (final percent in const [0, 25, 50, 75, 100]) {
      final y = geometry.yFor(percent.toDouble());
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _drawText(
        canvas,
        yLabel(percent),
        labelStyle,
        Offset(plot.left - 6, y),
        Alignment.centerRight,
      );
    }
    _drawText(
      canvas,
      startLabel,
      labelStyle,
      Offset(plot.left, plot.bottom + 4),
      Alignment.topLeft,
    );
    _drawText(
      canvas,
      endLabel,
      labelStyle,
      Offset(plot.right, plot.bottom + 4),
      Alignment.topRight,
    );

    if (points.isEmpty) return;

    final n = points.length;
    final line = Path();
    for (var i = 0; i < n; i++) {
      final p = geometry.pointFor(points[i]);
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }

    canvas.save();
    canvas.clipRect(plot.inflate(2));
    final area = Path.from(line)
      ..lineTo(geometry.xFor(points.last.timestampMs), plot.bottom)
      ..lineTo(geometry.xFor(points.first.timestampMs), plot.bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.35),
            color.withValues(alpha: 0.04),
          ],
        ).createShader(plot),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();

    final marked = hoverIndex ?? n - 1;
    final p = geometry.pointFor(points[marked]);
    if (hoverIndex != null) {
      canvas.drawLine(
        Offset(p.dx, plot.top),
        Offset(p.dx, plot.bottom),
        Paint()
          ..color = colors.textSecondary
          ..strokeWidth = 1,
      );
    }
    // Marker with a surface ring so it separates from the line.
    canvas.drawCircle(p, 6, Paint()..color = colors.surface);
    canvas.drawCircle(p, 4, Paint()..color = color);
  }

  void _drawText(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset at,
    Alignment align,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = at.dx - tp.width * (align.x + 1) / 2;
    final dy = at.dy - tp.height * (align.y + 1) / 2;
    tp.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(_AreaChartPainter old) =>
      !identical(old.points, points) ||
      old.hoverIndex != hoverIndex ||
      old.color != color ||
      old.colors != colors ||
      old.geometry.size != geometry.size ||
      old.startLabel != startLabel ||
      old.endLabel != endLabel;
}

class _Tooltip extends StatelessWidget {
  const _Tooltip({
    required this.anchor,
    required this.bounds,
    required this.colors,
    required this.text,
  });

  final Offset anchor;
  final Size bounds;
  final ChartColors colors;
  final String text;

  static const _width = 140.0;

  @override
  Widget build(BuildContext context) {
    // Prefer the left side of the crosshair, flip right near the left edge.
    var left = anchor.dx - _width - 12;
    if (left < 0) left = anchor.dx + 12;
    left = left.clamp(0.0, math.max(0.0, bounds.width - _width)).toDouble();
    final top = (anchor.dy - 20)
        .clamp(0.0, math.max(0.0, bounds.height - 40))
        .toDouble();

    return Positioned(
      left: left,
      top: top,
      width: _width,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.grid),
            borderRadius: BorderRadius.circular(6),
            boxShadow: const [
              BoxShadow(blurRadius: 8, color: Color(0x33000000)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}
