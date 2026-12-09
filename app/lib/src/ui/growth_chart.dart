import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// When a drive grew, by how much and where: one bar per step from one
/// stored analysis to the next, split by the folders that changed the most
/// – growth above the line, freed space below. Pointing at (or tapping) a
/// bar shows that step in the caption and the legend.
class GrowthChart extends StatefulWidget {
  const GrowthChart({super.key, required this.growth, this.height = 140});

  final GrowthInfo growth;
  final double height;

  @override
  State<GrowthChart> createState() => _GrowthChartState();
}

class _GrowthChartState extends State<GrowthChart> {
  int? _hovered;
  int? _selected;

  int? get _active => _hovered ?? _selected;

  /// Per step: the change per group, then the rest.
  late List<List<int>> _parts = _partsOf(widget.growth);

  static List<List<int>> _partsOf(GrowthInfo growth) => [
    for (final s in growth.steps) [for (final v in s.byGroup) v.toInt()],
  ];

  @override
  void didUpdateWidget(GrowthChart old) {
    super.didUpdateWidget(old);
    if (!identical(old.growth, widget.growth)) {
      _parts = _partsOf(widget.growth);
      _hovered = null;
      _selected = null;
    }
  }

  /// The folder's name, for the legend.
  static String _name(String path) {
    final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String signed(int b) =>
        b < 0 ? '−${formatBytes(-b, locale)}' : '+${formatBytes(b, locale)}';

    final growth = widget.growth;
    final steps = growth.steps;
    final parts = _parts;
    final palette = [
      colors.cpu,
      colors.memory,
      colors.disk,
      colors.network,
      colors.gpu,
    ];
    final rest = colors.textSecondary.withValues(alpha: 0.45);
    final colorOf = [
      for (var i = 0; i < growth.groups.length; i++)
        palette[i % palette.length],
      rest,
    ];

    final active = _active;
    final values = List<int>.filled(growth.groups.length + 1, 0);
    if (active != null) {
      for (final (i, v) in parts[active].indexed) {
        values[i] = v;
      }
    } else {
      for (final p in parts) {
        for (final (i, v) in p.indexed) {
          values[i] += v;
        }
      }
    }
    final caption = active != null
        ? l10n.storageGrowthStep(
            formatDateTime(steps[active].beforeMs, locale),
            formatDateTime(steps[active].afterMs, locale),
            signed(steps[active].afterTotal - steps[active].beforeTotal),
          )
        : l10n.storageGrowthOverall(
            formatDateTime(steps.first.beforeMs, locale),
            signed(steps.last.afterTotal - steps.first.beforeTotal),
          );

    void pick(double dx, double width, {required bool tap}) {
      final i = (dx / width * steps.length).floor().clamp(0, steps.length - 1);
      setState(() {
        if (tap) {
          _selected = _selected == i ? null : i;
        } else {
          _hovered = i;
        }
      });
    }

    return Column(
      key: const Key('storage-growth'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.storageGrowthTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: 2),
        Text(l10n.storageGrowthHint, style: secondary),
        const SizedBox(height: 8),
        // One line, always: pointing at the bars moves nothing.
        SizedBox(
          height: 20,
          child: Text(
            caption,
            key: const Key('storage-growth-caption'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) => Semantics(
              label: l10n.storageGrowthLabel,
              child: MouseRegion(
                onHover: (e) =>
                    pick(e.localPosition.dx, box.maxWidth, tap: false),
                onExit: (_) => setState(() => _hovered = null),
                child: GestureDetector(
                  onTapDown: (e) =>
                      pick(e.localPosition.dx, box.maxWidth, tap: true),
                  child: CustomPaint(
                    key: const Key('storage-growth-chart'),
                    size: Size(box.maxWidth, widget.height),
                    painter: _GrowthPainter(
                      parts: parts,
                      colors: colorOf,
                      grid: colors.grid,
                      active: active,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              formatDateTime(steps.first.beforeMs, locale),
              style: secondary,
            ),
            const Spacer(),
            Text(formatDateTime(steps.last.afterMs, locale), style: secondary),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (var i = 0; i <= growth.groups.length; i++)
              Tooltip(
                message: i < growth.groups.length
                    ? growth.groups[i]
                    : l10n.storageGrowthRest,
                child: Row(
                  key: Key('storage-growth-legend-$i'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: colorOf[i],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      i < growth.groups.length
                          ? _name(growth.groups[i])
                          : l10n.storageGrowthRest,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      values[i] == 0 ? '–' : signed(values[i]),
                      style: secondary,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _GrowthPainter extends CustomPainter {
  _GrowthPainter({
    required this.parts,
    required this.colors,
    required this.grid,
    required this.active,
  });

  /// Per step: the change per group, then the rest.
  final List<List<int>> parts;

  /// One per group, then the rest.
  final List<Color> colors;
  final Color grid;
  final int? active;

  @override
  void paint(Canvas canvas, Size size) {
    var up = 0;
    var down = 0;
    for (final s in parts) {
      up = math.max(up, s.where((v) => v > 0).fold(0, (a, b) => a + b));
      down = math.max(down, s.where((v) => v < 0).fold(0, (a, b) => a - b));
    }
    const pad = 2.0;
    final range = math.max(1, up + down);
    final scale = (size.height - 2 * pad) / range;
    final zero = up + down == 0 ? size.height / 2 : pad + up * scale;

    final slot = size.width / parts.length;
    final width = (slot * 0.6).clamp(3.0, 28.0);
    for (final (i, s) in parts.indexed) {
      final x = i * slot + (slot - width) / 2;
      final dim = active != null && active != i;
      var above = zero;
      var below = zero;
      for (final (g, v) in s.indexed) {
        if (v == 0) continue;
        final h = v.abs() * scale;
        final Rect r;
        if (v > 0) {
          r = Rect.fromLTRB(x, above - h, x + width, above);
          above -= h;
        } else {
          r = Rect.fromLTRB(x, below, x + width, below + h);
          below += h;
        }
        // A 2 px gap between parts, where there is room for it.
        final shrunk = r.height > 4
            ? Rect.fromLTRB(r.left, r.top + 1, r.right, r.bottom - 1)
            : r;
        final color = colors[math.min(g, colors.length - 1)];
        canvas.drawRRect(
          RRect.fromRectAndRadius(shrunk, const Radius.circular(2)),
          Paint()..color = dim ? color.withValues(alpha: 0.35) : color,
        );
      }
    }
    canvas.drawLine(
      Offset(0, zero),
      Offset(size.width, zero),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_GrowthPainter old) =>
      !identical(old.parts, parts) ||
      old.active != active ||
      old.grid != grid ||
      !_sameColors(old.colors, colors);

  static bool _sameColors(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
