import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/disk_flow.dart';
import '../model/own_process.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'design.dart';

/// The disk traffic of a moment as flows: which drives deliver data to
/// which programs (left), and which programs write to which drives (right).
/// Band width is the data rate. Hovering a program highlights its bands;
/// clicking it opens its details.
///
/// A new [flow] doesn't replace the old one at once: bands and boxes glide
/// to their new size and place and the figures count over, in a fraction of
/// a second, so what changed can be followed.
class DiskFlowCard extends StatefulWidget {
  const DiskFlowCard({
    super.key,
    required this.flow,
    this.onOpenProcess,
    this.time,
  });

  final DiskFlow flow;

  /// Opens the details of the program with this process ID.
  final ValueChanged<int>? onOpenProcess;

  /// The moment shown, formatted; `null` for now.
  final String? time;

  /// How long the change to a new flow takes: short, as the flow changes
  /// every second.
  static const transition = Motion.normal;

  @override
  State<DiskFlowCard> createState() => _DiskFlowCardState();
}

class _DiskFlowCardState extends State<DiskFlowCard>
    with SingleTickerProviderStateMixin {
  String? _hovered;
  _Layout? _layout;

  /// The width last laid out at, and whether that was compact.
  double? _width;
  bool _compact = false;

  /// The flow as drawn when the change began, and the one it goes to.
  _Scene? _from;
  _Scene? _to;

  late final _animation = AnimationController(
    vsync: this,
    duration: DiskFlowCard.transition,
  );

  @override
  void didUpdateWidget(DiskFlowCard old) {
    super.didUpdateWidget(old);
    final width = _width;
    final to = _to;
    if (width == null || to == null) return;
    final next = _Scene.of(_layoutFor(widget.flow, width, _compact));
    if (next.same(to)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _from = null;
      _to = next;
      return;
    }
    // From wherever the last change has got to.
    _from = _current;
    _to = next;
    _animation.forward(from: 0);
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  /// The flow as drawn now.
  _Scene get _current {
    final from = _from;
    final to = _to!;
    if (from == null || !_animation.isAnimating) return to;
    return _Scene.lerp(
      from,
      to,
      Curves.easeOutCubic.transform(_animation.value),
    );
  }

  static _Layout _layoutFor(DiskFlow flow, double width, bool compact) =>
      _Layout(
        flow,
        // Wide windows would stretch the bands into long, flat lines: at
        // most this wide, centred.
        Size(math.min(width, maxWidth), _height(flow.processes.length)),
        compact: compact,
      );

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
      FlowNodeKind.paging => l10n.diskFlowPaging(platformOs),
      FlowNodeKind.ownScan => l10n.diskFlowOwnScan,
      FlowNodeKind.process when isOwnProcess(n.label, processId: n.pid) =>
        l10n.ownProcessName(n.label),
      // A program's processes as one, counted as in the process list.
      _ when n.count > 1 => '${n.label} (${n.count})',
      _ => n.label,
    };
    final time = widget.time;

    return Card(
      key: const Key('disk-flow'),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final heading = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        time == null
                            ? l10n.diskFlowTitle
                            : l10n.diskFlowAt(time),
                        key: const Key('disk-flow-title'),
                        style: text.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: Space.iconGap),
                    Tooltip(
                      message: l10n.diskFlowHint,
                      child: Icon(
                        Icons.info_outline,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
                final totals = Text(
                  l10n.diskFlowTotals(
                    rate(flow.readBytesPerSec),
                    rate(flow.writeBytesPerSec),
                  ),
                  style: muted?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
                // Narrow: the totals below, always, so the title can
                // change (now, or a moment) without anything moving.
                if (constraints.maxWidth < compactWidth) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      const SizedBox(height: Space.xxs),
                      totals,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: Space.lg),
                    totals,
                  ],
                );
              },
            ),
            const SizedBox(height: Space.sm),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < compactWidth;
                final layout = _layoutFor(flow, constraints.maxWidth, compact);
                _layout = layout;
                if (_width != constraints.maxWidth ||
                    _compact != compact ||
                    _to == null) {
                  // A new width: no change to show, just the flow.
                  _width = constraints.maxWidth;
                  _compact = compact;
                  _from = null;
                  _to = _Scene.of(layout);
                }
                return AnimatedBuilder(
                  animation: _animation,
                  builder: (context, _) {
                    final scene = _current;
                    // Idle, and nothing left to fade out.
                    if (flow.isEmpty && scene.isEmpty) {
                      return SizedBox(
                        height: 48,
                        child: Center(
                          child: Text(l10n.diskFlowIdle, style: muted),
                        ),
                      );
                    }
                    final hovered = _hovered;
                    final hoveredPid = hovered == null
                        ? null
                        : _to?.middle[hovered]?.node.pid;
                    return Align(
                      alignment: Alignment.topCenter,
                      child: MouseRegion(
                        onHover: (e) => _hover(layout.keyAt(e.localPosition)),
                        onExit: (_) => _hover(null),
                        cursor:
                            hoveredPid != null && widget.onOpenProcess != null
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: GestureDetector(
                          onTapUp: (e) {
                            final key = _layout?.keyAt(e.localPosition);
                            final pid = key == null
                                ? null
                                : _to?.middle[key]?.node.pid;
                            if (pid != null) widget.onOpenProcess?.call(pid);
                          },
                          child: Semantics(
                            label: time == null
                                ? l10n.diskFlowTitle
                                : l10n.diskFlowAt(time),
                            value: [
                              for (final p in flow.processes)
                                '${name(p)}: ${_readWrite(l10n, p, rate)}',
                            ].join('; '),
                            // While it shrinks, what is still fading out
                            // stays inside the card.
                            child: ClipRect(
                              child: CustomPaint(
                                size: scene.size,
                                painter: _FlowPainter(
                                  scene: scene,
                                  hovered: hovered,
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
                      ),
                    );
                  },
                );
              },
            ),
            if (flow.estimated) ...[
              const SizedBox(height: Space.iconGap),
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
    final traffic = n.writeBytesPerSec < 1
        ? l10n.diskFlowReads1(read)
        : n.readBytesPerSec < 1
        ? l10n.diskFlowWrites1(write)
        : l10n.diskFlowReadWrite(read, write);
    if (n.estimated) return l10n.diskFlowEstimate(traffic);
    if (n.scanning) return l10n.diskFlowScanning(traffic);
    return traffic;
  }

  /// The widest the flow is drawn.
  static const maxWidth = 1100.0;

  /// Narrower than this, the flow is drawn compact.
  static const compactWidth = 640.0;

  static double _height(int nodes) => math.max(160, 30.0 + nodes * 40);

  void _hover(String? key) {
    if (key != _hovered) setState(() => _hovered = key);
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

  /// The key of the program at [p], see [_Scene.processKey].
  String? keyAt(Offset p) => switch (processAt(p)) {
    final i? => _Scene.processKey(flow.processes[i]),
    null => null,
  };
}

/// A drive or program as drawn: where, and its figures.
@immutable
class _Node {
  const _Node(this.rect, this.node, [this.opacity = 1]);

  final Rect rect;
  final FlowNode node;
  final double opacity;
}

/// A band as drawn: from where to where, how thick, and for which program.
@immutable
class _Band {
  const _Band(
    this.from,
    this.to,
    this.thickness,
    this.process, {
    required this.unattributed,
    this.opacity = 1,
  });

  final Offset from;
  final Offset to;
  final double thickness;

  /// The key of the program it belongs to.
  final String process;
  final bool unattributed;
  final double opacity;
}

/// Everything drawn of a flow, by key, so that two flows can be blended:
/// what both have glides from one to the other, what only one has fades
/// (and a band grows from or shrinks to nothing).
@immutable
class _Scene {
  const _Scene({
    required this.size,
    required this.left,
    required this.middle,
    required this.right,
    required this.bands,
    required this.estimated,
  });

  factory _Scene.of(_Layout layout) {
    final flow = layout.flow;
    final left = <String, _Node>{
      for (final (i, d) in flow.readDrives.indexed)
        d.label: _Node(layout.left[i], d),
    };
    final right = <String, _Node>{
      for (final (i, d) in flow.writeDrives.indexed)
        d.label: _Node(layout.right[i], d),
    };
    final middle = <String, _Node>{
      for (final (i, p) in flow.processes.indexed)
        processKey(p): _Node(layout.middle[i], p),
    };
    final bands = <String, _Band>{};
    // Where each band leaves and enters its node, stacked.
    final leftOut = [for (final r in layout.left) r.top];
    final middleIn = [for (final r in layout.middle) r.top];
    final middleOut = [for (final r in layout.middle) r.top];
    final rightIn = [for (final r in layout.right) r.top];
    for (final l in flow.reads) {
      final h = layout.thickness(l.bytesPerSec);
      final p = flow.processes[l.to];
      final key = processKey(p);
      bands['r:${flow.readDrives[l.from].label}>$key'] = _Band(
        Offset(layout.left[l.from].right, leftOut[l.from]),
        Offset(layout.middle[l.to].left, middleIn[l.to]),
        h,
        key,
        unattributed: _grey(p),
      );
      leftOut[l.from] += h;
      middleIn[l.to] += h;
    }
    for (final l in flow.writes) {
      final h = layout.thickness(l.bytesPerSec);
      final p = flow.processes[l.from];
      final key = processKey(p);
      bands['w:$key>${flow.writeDrives[l.to].label}'] = _Band(
        Offset(layout.middle[l.from].right, middleOut[l.from]),
        Offset(layout.right[l.to].left, rightIn[l.to]),
        h,
        key,
        unattributed: _grey(p),
      );
      middleOut[l.from] += h;
      rightIn[l.to] += h;
    }
    return _Scene(
      size: layout.size,
      left: left,
      middle: middle,
      right: right,
      bands: bands,
      estimated: flow.estimated,
    );
  }

  final Size size;
  final Map<String, _Node> left;
  final Map<String, _Node> middle;
  final Map<String, _Node> right;
  final Map<String, _Band> bands;
  final bool estimated;

  bool get isEmpty => bands.isEmpty;

  /// Whether [p]'s bands are drawn grey: traffic of no program.
  static bool _grey(FlowNode p) =>
      p.kind == FlowNodeKind.unattributed || p.kind == FlowNodeKind.paging;

  /// What tells a program's node apart from the others' in every flow.
  static String processKey(FlowNode p) => '${p.kind.name}:${p.label}';

  /// Whether [other] draws the same, so there is nothing to change.
  bool same(_Scene other) {
    bool nodes(Map<String, _Node> a, Map<String, _Node> b) =>
        a.length == b.length &&
        a.entries.every((e) {
          final o = b[e.key];
          return o != null &&
              o.rect == e.value.rect &&
              o.node.readBytesPerSec == e.value.node.readBytesPerSec &&
              o.node.writeBytesPerSec == e.value.node.writeBytesPerSec &&
              o.node.activePercent == e.value.node.activePercent &&
              o.node.count == e.value.node.count &&
              o.node.scanning == e.value.node.scanning &&
              o.node.pid == e.value.node.pid;
        });
    return size == other.size &&
        estimated == other.estimated &&
        nodes(left, other.left) &&
        nodes(middle, other.middle) &&
        nodes(right, other.right) &&
        bands.length == other.bands.length &&
        bands.entries.every((e) {
          final o = other.bands[e.key];
          return o != null &&
              o.from == e.value.from &&
              o.to == e.value.to &&
              o.thickness == e.value.thickness;
        });
  }

  /// [a] blended into [b], [t] from 0 (all [a]) to 1 (all [b]).
  static _Scene lerp(_Scene a, _Scene b, double t) {
    double mix(double x, double y) => x + (y - x) * t;
    final fadeOut = (1 - 2 * t).clamp(0.0, 1.0);
    final fadeIn = (2 * t - 1).clamp(0.0, 1.0);
    double? mixOrNull(double? x, double? y) =>
        x == null || y == null ? y ?? x : mix(x, y);
    Map<String, _Node> nodes(Map<String, _Node> x, Map<String, _Node> y) => {
      for (final key in {...x.keys, ...y.keys})
        key: switch ((x[key], y[key])) {
          (final p?, final q?) => _Node(
            Rect.lerp(p.rect, q.rect, t)!,
            FlowNode(
              kind: q.node.kind,
              label: q.node.label,
              readBytesPerSec: mix(
                p.node.readBytesPerSec,
                q.node.readBytesPerSec,
              ),
              writeBytesPerSec: mix(
                p.node.writeBytesPerSec,
                q.node.writeBytesPerSec,
              ),
              pid: q.node.pid,
              activePercent: mixOrNull(
                p.node.activePercent,
                q.node.activePercent,
              ),
              model: q.node.model,
              count: q.node.count,
              scanning: q.node.scanning,
            ),
            mix(p.opacity, q.opacity),
          ),
          // Gone ones are out in the first half, new ones come in the
          // second, so their names don't run into each other.
          (final p?, null) => _Node(p.rect, p.node, p.opacity * fadeOut),
          (null, final q?) => _Node(q.rect, q.node, q.opacity * fadeIn),
          _ => throw StateError('unreachable'),
        },
    };
    return _Scene(
      size: Size.lerp(a.size, b.size, t)!,
      left: nodes(a.left, b.left),
      middle: nodes(a.middle, b.middle),
      right: nodes(a.right, b.right),
      bands: {
        for (final key in {...a.bands.keys, ...b.bands.keys})
          key: switch ((a.bands[key], b.bands[key])) {
            (final p?, final q?) => _Band(
              Offset.lerp(p.from, q.from, t)!,
              Offset.lerp(p.to, q.to, t)!,
              mix(p.thickness, q.thickness),
              q.process,
              unattributed: q.unattributed,
              opacity: mix(p.opacity, q.opacity),
            ),
            // Gone: thins out where it was.
            (final p?, null) => _Band(
              p.from,
              p.to,
              p.thickness * (1 - t),
              p.process,
              unattributed: p.unattributed,
              opacity: p.opacity * (1 - t),
            ),
            // New: grows where it will be.
            (null, final q?) => _Band(
              q.from,
              q.to,
              q.thickness * t,
              q.process,
              unattributed: q.unattributed,
              opacity: q.opacity * t,
            ),
            _ => throw StateError('unreachable'),
          },
      },
      estimated: b.estimated,
    );
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.scene,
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

  final _Scene scene;

  /// The key of the program under the pointer.
  final String? hovered;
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
    final leftBar = scene.left.values.firstOrNull?.rect.left;
    final rightBar = scene.right.values.firstOrNull?.rect.left;
    // Headings above the drive columns.
    if (leftBar != null) {
      _text(
        canvas,
        readHeading,
        muted,
        Offset(leftBar + 8, 0),
        Alignment.topRight,
        leftBar,
      );
    }
    if (rightBar != null) {
      _text(
        canvas,
        writeHeading,
        muted,
        Offset(rightBar, 0),
        Alignment.topLeft,
        size.width - rightBar,
      );
    }

    for (final b in scene.bands.values) {
      if (b.thickness <= 0.05 || b.opacity <= 0.01) continue;
      _band(canvas, b.from, b.to, b.thickness, _bandColor(b));
    }

    // Drives: a bar, and beside it the name, rate and how busy it is.
    void drive(_Node n, bool leftSide) {
      if (n.opacity <= 0.01) return;
      final d = n.node;
      final r = n.rect;
      final value = leftSide ? d.readBytesPerSec : d.writeBytesPerSec;
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(2)),
        Paint()..color = colors.disk.withValues(alpha: n.opacity),
      );
      final room = leftSide ? r.left - 8 : size.width - r.right - 8;
      final x = leftSide ? r.left - 6 : r.right + 6;
      final align = leftSide ? Alignment.topRight : Alignment.topLeft;
      final y = r.center.dy - 14;
      _text(
        canvas,
        d.label,
        _fade(label, n.opacity),
        Offset(x, y),
        align,
        room,
      );
      _text(
        canvas,
        size.width < _DiskFlowCardState.compactWidth
            ? rate(value)
            : '${rate(value)} · ${busy(d)}',
        _fade(muted, n.opacity),
        Offset(x, y + 15),
        align,
        room,
      );
    }

    for (final n in scene.left.values) {
      drive(n, true);
    }
    for (final n in scene.right.values) {
      drive(n, false);
    }

    // Programs: a box with the name and what it read and wrote.
    for (final MapEntry(key: key, value: n) in scene.middle.entries) {
      if (n.opacity <= 0.01) continue;
      final p = n.node;
      final r = n.rect;
      final faded = hovered != null && hovered != key;
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
      canvas.drawRRect(
        rr,
        Paint()
          ..color = nodeFill.withValues(alpha: (faded ? 0.5 : 1) * n.opacity),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hovered == key ? 1.5 : 1
          ..color = (hovered == key ? colors.textPrimary : outline).withValues(
            alpha: n.opacity,
          ),
      );
      final italic =
          p.kind == FlowNodeKind.unattributed || p.kind == FlowNodeKind.ownScan;
      _text(
        canvas,
        name(p),
        _fade(
          label.copyWith(fontStyle: italic ? FontStyle.italic : null),
          n.opacity,
        ),
        Offset(r.left + 8, r.center.dy - 14),
        Alignment.topLeft,
        r.width - 16,
      );
      _text(
        canvas,
        readWrite(p),
        _fade(muted, n.opacity),
        Offset(r.left + 8, r.center.dy + 1),
        Alignment.topLeft,
        r.width - 16,
      );
    }
  }

  static TextStyle _fade(TextStyle style, double opacity) => opacity >= 1
      ? style
      : style.copyWith(
          color: (style.color ?? const Color(0xFF000000)).withValues(
            alpha: (style.color?.a ?? 1) * opacity,
          ),
        );

  Color _bandColor(_Band b) {
    final base = b.unattributed ? colors.textSecondary : colors.disk;
    final alpha = hovered == null
        ? (scene.estimated ? 0.22 : 0.32)
        : (hovered == b.process ? 0.55 : 0.08);
    return base.withValues(alpha: alpha * b.opacity);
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
      !identical(old.scene, scene) ||
      old.hovered != hovered ||
      old.colors != colors ||
      old.label != label;
}
