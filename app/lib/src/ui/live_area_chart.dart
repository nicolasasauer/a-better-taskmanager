import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'chart_colors.dart';

/// A single-series live area chart with a fixed 0–100 % y-axis.
///
/// The newest value sits at the right edge; older values scroll left.
/// Hovering shows a crosshair and a tooltip with the exact value.
class LiveAreaChart extends StatefulWidget {
  const LiveAreaChart({
    super.key,
    required this.values,
    required this.capacity,
    required this.color,
    required this.sampleInterval,
    this.tooltipBuilder,
  });

  /// Percent values (0–100), oldest first.
  final List<double> values;

  /// Number of samples the x-axis spans.
  final int capacity;
  final Color color;
  final Duration sampleInterval;

  /// Text for the tooltip at [index] in [values]. Defaults to `NN %`.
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
    final spanSeconds =
        (widget.sampleInterval.inMilliseconds * (widget.capacity - 1)) ~/ 1000;

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final geometry = _ChartGeometry(size, _insets, widget.capacity);
        final hoverIndex = _hoverX == null
            ? null
            : geometry.indexAt(_hoverX!, widget.values.length);

        return MouseRegion(
          onHover: (e) => setState(() => _hoverX = e.localPosition.dx),
          onExit: (_) => setState(() => _hoverX = null),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Semantics(
                label: 'Verlauf der letzten $spanSeconds Sekunden',
                value: widget.values.isEmpty
                    ? null
                    : '${widget.values.last.round()} Prozent',
                child: CustomPaint(
                  size: size,
                  painter: _AreaChartPainter(
                    values: widget.values,
                    geometry: geometry,
                    color: widget.color,
                    colors: colors,
                    hoverIndex: hoverIndex,
                    spanLabel: 'vor $spanSeconds s',
                    textStyle: Theme.of(context).textTheme.labelSmall!,
                  ),
                ),
              ),
              if (hoverIndex != null)
                _Tooltip(
                  anchor: geometry.pointFor(
                    hoverIndex,
                    widget.values.length,
                    widget.values[hoverIndex],
                  ),
                  bounds: size,
                  colors: colors,
                  text:
                      widget.tooltipBuilder?.call(hoverIndex) ??
                      '${widget.values[hoverIndex].round()} %',
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Maps samples to pixel positions.
class _ChartGeometry {
  _ChartGeometry(this.size, EdgeInsets insets, this.capacity)
    : plot = Rect.fromLTRB(
        insets.left,
        insets.top,
        math.max(insets.left, size.width - insets.right),
        math.max(insets.top, size.height - insets.bottom),
      );

  final Size size;
  final Rect plot;
  final int capacity;

  double get _step => capacity <= 1 ? 0 : plot.width / (capacity - 1);

  /// Values are right-aligned: the newest sample sits at the right edge.
  double xFor(int index, int count) => plot.right - (count - 1 - index) * _step;

  double yFor(double percent) =>
      plot.bottom - (percent.clamp(0, 100) / 100) * plot.height;

  Offset pointFor(int index, int count, double percent) =>
      Offset(xFor(index, count), yFor(percent));

  int? indexAt(double x, int count) {
    if (count == 0 || _step == 0) return count == 0 ? null : count - 1;
    final fromRight = ((plot.right - x) / _step).round();
    final index = count - 1 - fromRight;
    return index.clamp(0, count - 1);
  }
}

class _AreaChartPainter extends CustomPainter {
  _AreaChartPainter({
    required this.values,
    required this.geometry,
    required this.color,
    required this.colors,
    required this.hoverIndex,
    required this.spanLabel,
    required this.textStyle,
  });

  final List<double> values;
  final _ChartGeometry geometry;
  final Color color;
  final ChartColors colors;
  final int? hoverIndex;
  final String spanLabel;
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
        '$percent %',
        labelStyle,
        Offset(plot.left - 6, y),
        Alignment.centerRight,
      );
    }
    _drawText(
      canvas,
      spanLabel,
      labelStyle,
      Offset(plot.left, plot.bottom + 4),
      Alignment.topLeft,
    );
    _drawText(
      canvas,
      'jetzt',
      labelStyle,
      Offset(plot.right, plot.bottom + 4),
      Alignment.topRight,
    );

    if (values.isEmpty) return;

    final n = values.length;
    final line = Path();
    for (var i = 0; i < n; i++) {
      final p = geometry.pointFor(i, n, values[i]);
      i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
    }

    canvas.save();
    canvas.clipRect(plot.inflate(2));
    final area = Path.from(line)
      ..lineTo(geometry.xFor(n - 1, n), plot.bottom)
      ..lineTo(geometry.xFor(0, n), plot.bottom)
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
    final p = geometry.pointFor(marked, n, values[marked]);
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
      !identical(old.values, values) ||
      old.hoverIndex != hoverIndex ||
      old.color != color ||
      old.colors != colors ||
      old.geometry.size != geometry.size;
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
