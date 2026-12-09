import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/disk_flow.dart';
import '../model/own_process.dart';
import '../util/format.dart';
import 'chart_colors.dart';

/// The disk traffic of this moment as flows: which drives deliver data to
/// which programs (left), and which programs write to which drives (right).
/// Band width is the data rate. Hovering a program highlights its bands;
/// clicking it opens its details.
class DiskFlowCard extends StatefulWidget {
  const DiskFlowCard({super.key, required this.flow, this.onOpenProcess});

  final DiskFlow flow;

  /// Opens the details of the program with this process ID.
  final ValueChanged<int>? onOpenProcess;

  @override
  State<DiskFlowCard> createState() => _DiskFlowCardState();
}

class _DiskFlowCardState extends State<DiskFlowCard> {
  int? _hovered;
  _Layout? _layout;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = ChartColors.of(context);
    final flow = widget.flow;
    final muted = text.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String rate(double v) => l10n.perSecond(formatBytes(v.round(), locale));
    String name(FlowNode n) => switch (n.kind) {
      FlowNodeKind.others => l10n.diskFlowOthers,
      FlowNodeKind.unattributed => l10n.unattributedDisk,
      FlowNodeKind.process when isOwnProcess(n.label, processId: n.pid) =>
        l10n.ownProcessName(n.label),
      // A program's processes as one, counted as in the process list.
      _ when n.count > 1 => '${n.label} (${n.count})',
      _ => n.label,
    };

    return Card(
      key: const Key('disk-flow'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(l10n.diskFlowTitle, style: text.titleSmall),
                const SizedBox(width: 6),
                Tooltip(
                  message: l10n.diskFlowHint,
                  child: Icon(
                    Icons.info_outline,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  l10n.diskFlowTotals(
                    rate(flow.readBytesPerSec),
                    rate(flow.writeBytesPerSec),
                  ),
                  style: muted,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (flow.isEmpty)
              SizedBox(
                height: 48,
                child: Center(child: Text(l10n.diskFlowIdle, style: muted)),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  // Wide windows would stretch the bands into long, flat
                  // lines: at most this wide, centred.
                  final size = Size(
                    math.min(constraints.maxWidth, maxWidth),
                    _height(flow.processes.length),
                  );
                  final layout = _Layout(
                    flow,
                    size,
                    compact: constraints.maxWidth < 640,
                  );
                  _layout = layout;
                  return Align(
                    alignment: Alignment.topCenter,
                    child: MouseRegion(
                      onHover: (e) => _hover(layout.processAt(e.localPosition)),
                      onExit: (_) => _hover(null),
                      cursor:
                          _hovered != null &&
                              flow.processes[_hovered!].pid != null &&
                              widget.onOpenProcess != null
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: GestureDetector(
                        onTapUp: (e) {
                          final i = _layout?.processAt(e.localPosition);
                          final pid = i == null ? null : flow.processes[i].pid;
                          if (pid != null) widget.onOpenProcess?.call(pid);
                        },
                        child: Semantics(
                          label: l10n.diskFlowTitle,
                          value: [
                            for (final p in flow.processes)
                              '${name(p)}: ${_readWrite(l10n, p, rate)}',
                          ].join('; '),
                          child: CustomPaint(
                            size: size,
                            painter: _FlowPainter(
                              layout: layout,
                              hovered: _hovered,
                              colors: colors,
                              outline: theme.colorScheme.outlineVariant,
                              nodeFill:
                                  theme.colorScheme.surfaceContainerHighest,
                              label: text.bodySmall!.copyWith(
                                color: theme.colorScheme.onSurface,
                              ),
                              muted: muted!,
                              name: name,
                              rate: rate,
                              readWrite: (n) => _readWrite(l10n, n, rate),
                              busy: (n) => l10n.diskFlowBusy(
                                formatPercent(n.activePercent ?? 0, locale),
                              ),
                              readHeading: l10n.diskFlowReads,
                              writeHeading: l10n.diskFlowWrites,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            if (flow.estimated) ...[
              const SizedBox(height: 6),
              Text(l10n.diskFlowEstimated, style: muted),
            ],
          ],
        ),
      ),
    );
  }

  /// What [n] reads and writes, leaving out a direction without traffic.
  static String _readWrite(
    AppLocalizations l10n,
    FlowNode n,
    String Function(double) rate,
  ) {
    final read = rate(n.readBytesPerSec);
    final write = rate(n.writeBytesPerSec);
    if (n.writeBytesPerSec < 1) return l10n.diskFlowReads1(read);
    if (n.readBytesPerSec < 1) return l10n.diskFlowWrites1(write);
    return l10n.diskFlowReadWrite(read, write);
  }

  /// The widest the flow is drawn.
  static const maxWidth = 1100.0;

  static double _height(int nodes) => math.max(160, 30.0 + nodes * 40);

  void _hover(int? i) {
    if (i != _hovered) setState(() => _hovered = i);
  }
}

/// Where everything goes, shared by painting and hit testing.
class _Layout {
  _Layout(this.flow, this.size, {required this.compact}) {
    final labelW = compact ? 84.0 : 200.0;
    const barW = 8.0;
    const top = 22.0; // the column headings
    final nodeW = compact ? 150.0 : 250.0;
    leftBar = labelW + 6;
    rightBar = size.width - labelW - 6 - barW;
    final mid = size.width / 2;
    middleLeft = mid - nodeW / 2;
    middleRight = mid + nodeW / 2;

    const gap = 8.0;
    const minNode = 30.0; // room for two lines of text
    final height = size.height - top;
    final readTotal = flow.readBytesPerSec;
    final writeTotal = flow.writeBytesPerSec;
    final middleTotal = flow.processes.fold(
      0.0,
      (s, p) => s + math.max(p.readBytesPerSec, p.writeBytesPerSec),
    );
    final n = flow.processes.length;
    // Pixels per byte/s, so the fullest column fits.
    final usable = height - gap * math.max(0, n - 1) - minNode * n;
    scale = math.max(
      0,
      usable /
          math.max(1, [readTotal, writeTotal, middleTotal].reduce(math.max)),
    );

    var y = top;
    for (final p in flow.processes) {
      final h = math.max(
        minNode,
        scale * math.max(p.readBytesPerSec, p.writeBytesPerSec),
      );
      middle.add(Rect.fromLTWH(middleLeft, y, middleRight - middleLeft, h));
      y += h + gap;
    }
    void column(List<FlowNode> drives, double x, bool read, List<Rect> out) {
      // Each drive as tall as the bands that meet it, each band at least
      // [minBand] thick.
      final heights = [
        for (final (j, d) in drives.indexed)
          math.max(
            math.max(
              minBand,
              scale * (read ? d.readBytesPerSec : d.writeBytesPerSec),
            ),
            [
              for (final l in read ? flow.reads : flow.writes)
                if ((read ? l.from : l.to) == j) thickness(l.bytesPerSec),
            ].fold(0.0, (a, b) => a + b),
          ),
      ];
      // Each drive's name and figures take two lines: at least that much
      // room per drive, so thin ones don't write over each other.
      double step(double v) => math.max(v + gap, minNode + gap);
      final h =
          heights.fold(0.0, (a, v) => a + step(v)) - (drives.isEmpty ? 0 : gap);
      // Centred against the programs.
      var y = top + math.max(0.0, (middleHeight - h) / 2);
      for (final v in heights) {
        out.add(Rect.fromLTWH(x, y, barW, v));
        y += step(v);
      }
    }

    column(flow.readDrives, leftBar, true, left);
    column(flow.writeDrives, rightBar, false, right);
  }

  final DiskFlow flow;
  final Size size;
  final bool compact;
  late final double leftBar, rightBar, middleLeft, middleRight, scale;

  /// The thinnest band drawn: reads and writes share one scale, so a
  /// little traffic beside a lot would otherwise be a hairline.
  static const minBand = 2.0;

  /// How thick a band of [bytesPerSec] is drawn.
  double thickness(double bytesPerSec) =>
      math.max(minBand, scale * bytesPerSec);
  final left = <Rect>[];
  final right = <Rect>[];
  final middle = <Rect>[];

  double get middleHeight =>
      middle.isEmpty ? 0 : middle.last.bottom - middle.first.top;

  int? processAt(Offset p) {
    for (final (i, r) in middle.indexed) {
      if (r.inflate(2).contains(p)) return i;
    }
    return null;
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.layout,
    required this.hovered,
    required this.colors,
    required this.outline,
    required this.nodeFill,
    required this.label,
    required this.muted,
    required this.name,
    required this.rate,
    required this.readWrite,
    required this.busy,
    required this.readHeading,
    required this.writeHeading,
  });

  final _Layout layout;
  final int? hovered;
  final ChartColors colors;
  final Color outline;
  final Color nodeFill;
  final TextStyle label;
  final TextStyle muted;
  final String Function(FlowNode) name;
  final String Function(double) rate;
  final String Function(FlowNode) readWrite;
  final String Function(FlowNode) busy;
  final String readHeading;
  final String writeHeading;

  @override
  void paint(Canvas canvas, Size size) {
    final flow = layout.flow;
    // Headings above the drive columns.
    _text(
      canvas,
      readHeading,
      muted,
      Offset(layout.leftBar + 8, 0),
      Alignment.topRight,
      layout.leftBar,
    );
    _text(
      canvas,
      writeHeading,
      muted,
      Offset(layout.rightBar, 0),
      Alignment.topLeft,
      size.width - layout.rightBar,
    );

    // Bands: where each one leaves and enters its node, stacked.
    final leftOut = [for (final r in layout.left) r.top];
    final middleIn = [for (final r in layout.middle) r.top];
    final middleOut = [for (final r in layout.middle) r.top];
    final rightIn = [for (final r in layout.right) r.top];
    for (final l in flow.reads) {
      final h = layout.thickness(l.bytesPerSec);
      final a = layout.left[l.from];
      final b = layout.middle[l.to];
      _band(
        canvas,
        Offset(a.right, leftOut[l.from]),
        Offset(b.left, middleIn[l.to]),
        h,
        _bandColor(flow.processes[l.to], l.to),
      );
      leftOut[l.from] += h;
      middleIn[l.to] += h;
    }
    for (final l in flow.writes) {
      final h = layout.thickness(l.bytesPerSec);
      final a = layout.middle[l.from];
      final b = layout.right[l.to];
      _band(
        canvas,
        Offset(a.right, middleOut[l.from]),
        Offset(b.left, rightIn[l.to]),
        h,
        _bandColor(flow.processes[l.from], l.from),
      );
      middleOut[l.from] += h;
      rightIn[l.to] += h;
    }

    // Drives: a bar, and beside it the name, rate and how busy it is.
    void drive(FlowNode d, Rect r, bool leftSide, double value) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(2)),
        Paint()..color = colors.disk,
      );
      final room = leftSide ? r.left - 8 : size.width - r.right - 8;
      final x = leftSide ? r.left - 6 : r.right + 6;
      final align = leftSide ? Alignment.topRight : Alignment.topLeft;
      final y = r.center.dy - 14;
      _text(canvas, d.label, label, Offset(x, y), align, room);
      _text(
        canvas,
        layout.compact ? rate(value) : '${rate(value)} · ${busy(d)}',
        muted,
        Offset(x, y + 15),
        align,
        room,
      );
    }

    for (final (i, d) in flow.readDrives.indexed) {
      drive(d, layout.left[i], true, d.readBytesPerSec);
    }
    for (final (i, d) in flow.writeDrives.indexed) {
      drive(d, layout.right[i], false, d.writeBytesPerSec);
    }

    // Programs: a box with the name and what it read and wrote.
    for (final (i, p) in flow.processes.indexed) {
      final r = layout.middle[i];
      final faded = hovered != null && hovered != i;
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
      canvas.drawRRect(
        rr,
        Paint()..color = nodeFill.withValues(alpha: faded ? 0.5 : 1),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hovered == i ? 1.5 : 1
          ..color = hovered == i ? colors.textPrimary : outline,
      );
      final italic = p.kind == FlowNodeKind.unattributed;
      _text(
        canvas,
        name(p),
        label.copyWith(fontStyle: italic ? FontStyle.italic : null),
        Offset(r.left + 8, r.center.dy - 14),
        Alignment.topLeft,
        r.width - 16,
      );
      _text(
        canvas,
        readWrite(p),
        muted,
        Offset(r.left + 8, r.center.dy + 1),
        Alignment.topLeft,
        r.width - 16,
      );
    }
  }

  Color _bandColor(FlowNode p, int i) {
    final base = p.kind == FlowNodeKind.unattributed
        ? colors.textSecondary
        : colors.disk;
    final alpha = hovered == null
        ? (layout.flow.estimated ? 0.22 : 0.32)
        : (hovered == i ? 0.55 : 0.08);
    return base.withValues(alpha: alpha);
  }

  void _band(Canvas canvas, Offset from, Offset to, double h, Color color) {
    final mid = (from.dx + to.dx) / 2;
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..cubicTo(mid, from.dy, mid, to.dy, to.dx, to.dy)
      ..lineTo(to.dx, to.dy + h)
      ..cubicTo(mid, to.dy + h, mid, from.dy + h, from.dx, from.dy + h)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _text(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset at,
    Alignment align,
    double maxWidth,
  ) {
    if (maxWidth <= 4) return;
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final dx = align.x > 0 ? at.dx - tp.width : at.dx;
    tp.paint(canvas, Offset(dx, at.dy));
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      !identical(old.layout.flow, layout.flow) ||
      old.layout.size != layout.size ||
      old.hovered != hovered ||
      old.colors != colors ||
      old.label != label;
}
