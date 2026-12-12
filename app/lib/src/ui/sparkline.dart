import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../model/monitor_controller.dart';

/// A small line of the last moments of a series, without axes: the trend
/// behind a number.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.points,
    required this.color,
    this.max,
    this.window = const Duration(minutes: 2),
    this.markMs,
  });

  /// Sorted by time; only the last [window] is drawn.
  final List<ChartPoint> points;
  final Color color;

  /// Top of the scale; `null` scales to the highest value shown.
  final double? max;
  final Duration window;

  /// A moment to mark with a line, e.g. the one the charts show.
  final int? markMs;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(double.infinity, 22),
      painter: _SparklinePainter(points, color, max, window, markMs),
    ),
  );
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(
    this.points,
    this.color,
    this.max,
    this.window,
    this.markMs,
  );

  final List<ChartPoint> points;
  final Color color;
  final double? max;
  final Duration window;
  final int? markMs;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final endMs = points.last.timestampMs;
    final fromMs = endMs - window.inMilliseconds;
    final shown = [
      for (final p in points)
        if (p.timestampMs >= fromMs) p,
    ];
    if (shown.length < 2) return;
    final top =
        max ?? math.max(1.0, shown.map((p) => p.value).reduce(math.max) * 1.15);
    Offset at(ChartPoint p) => Offset(
      (p.timestampMs - fromMs) / window.inMilliseconds * size.width,
      size.height - (p.value / top).clamp(0.0, 1.0) * (size.height - 1.5),
    );
    final line = Path();
    for (final (i, p) in shown.indexed) {
      final o = at(p);
      i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
    }
    final area = Path.from(line)
      ..lineTo(at(shown.last).dx, size.height)
      ..lineTo(at(shown.first).dx, size.height)
      ..close();
    canvas
      ..drawPath(area, Paint()..color = color.withValues(alpha: 0.14))
      ..drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeJoin = StrokeJoin.round,
      );
    if (markMs case final mark? when mark >= fromMs && mark <= endMs) {
      final x = (mark - fromMs) / window.inMilliseconds * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = color
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      !identical(old.points, points) ||
      old.points.length != points.length ||
      old.color != color ||
      old.max != max ||
      old.markMs != markMs;
}
