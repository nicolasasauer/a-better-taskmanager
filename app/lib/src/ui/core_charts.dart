import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../rust/api/monitor.dart' show SystemSample;
import '../util/format.dart';
import 'chart_colors.dart';

/// One small chart per logical processor over the same span, like the
/// Windows Task Manager's "logical processors" view: name and value above,
/// 0–100 % below. Pointing at one chart shows the same moment in all.
class CoreCharts extends StatefulWidget {
  const CoreCharts({
    super.key,
    required this.samples,
    required this.window,
    required this.endMs,
    required this.color,
  });

  /// Sorted by time; each with the usage of every core.
  final List<SystemSample> samples;
  final Duration window;
  final int endMs;
  final Color color;

  /// Height of each chart.
  static const chartHeight = 44.0;

  @override
  State<CoreCharts> createState() => _CoreChartsState();
}

class _CoreChartsState extends State<CoreCharts> {
  /// The moment pointed at; `null` for the newest.
  int? _hoverMs;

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
        const gap = 10.0;
        final columns = math.max(
          1,
          math.min(cores, ((box.maxWidth + gap) / (140 + gap)).floor()),
        );
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        void hover(Offset local) {
          final ms =
              fromMs +
              (local.dx / width).clamp(0.0, 1.0) * widget.window.inMilliseconds;
          setState(() => _hoverMs = ms.round());
        }

        return Semantics(
          label: l10n.perCoreChartsLabel(cores),
          child: Wrap(
            key: const Key('core-charts'),
            spacing: gap,
            runSpacing: 8,
            children: [
              for (var i = 0; i < cores; i++)
                SizedBox(
                  width: width,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.coreLabel(i),
                              style: text.labelSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            formatPercent(
                              i < current.cpuPerCore.length
                                  ? current.cpuPerCore[i]
                                  : 0,
                              locale,
                            ),
                            key: Key('core-value-$i'),
                            style: text.labelSmall?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      MouseRegion(
                        onHover: (e) => hover(e.localPosition),
                        onExit: (_) => setState(() => _hoverMs = null),
                        child: GestureDetector(
                          onTapDown: (e) => hover(e.localPosition),
                          child: CustomPaint(
                            key: Key('core-chart-$i'),
                            size: Size(width, CoreCharts.chartHeight),
                            painter: _CorePainter(
                              samples: shown,
                              core: i,
                              fromMs: fromMs,
                              windowMs: widget.window.inMilliseconds,
                              color: widget.color,
                              grid: colors.grid,
                              hoverMs: _hoverMs,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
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
  });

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
    canvas.drawRRect(
      frame,
      Paint()
        ..color = grid
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    double x(int ms) => (ms - fromMs) / windowMs * size.width;
    double y(double v) =>
        size.height - (v / 100).clamp(0.0, 1.0) * (size.height - 2) - 1;
    final line = Path();
    var first = true;
    double? startX;
    double lastX = 0;
    // At most one point per pixel column keeps long spans cheap.
    final step = math.max(1, samples.length ~/ math.max(1, size.width.round()));
    for (var i = 0; i < samples.length; i += step) {
      final s = samples[i];
      if (core >= s.cpuPerCore.length) continue;
      final px = x(s.timestampMs).clamp(0.0, size.width);
      final py = y(s.cpuPerCore[core]);
      if (first) {
        line.moveTo(px, py);
        startX = px;
        first = false;
      } else {
        line.lineTo(px, py);
      }
      lastX = px;
    }
    if (startX == null) return;
    canvas.save();
    canvas.clipRRect(frame);
    final area = Path.from(line)
      ..lineTo(lastX, size.height)
      ..lineTo(startX, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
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
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CorePainter old) =>
      !identical(old.samples, samples) ||
      old.fromMs != fromMs ||
      old.hoverMs != hoverMs ||
      old.color != color;
}
