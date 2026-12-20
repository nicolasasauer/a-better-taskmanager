import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/app_stacks.dart';
import '../model/devices.dart';
import '../model/monitor_controller.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'design.dart';

/// A single-series area chart over time: the x-axis spans [window] and ends
/// at [endMs] (the newest point by default, so the chart scrolls live).
///
/// The y-axis is 0–100 % by default, or scales to the data when
/// [autoScale] is set (e.g. for bytes per second). The x position follows
/// each point's timestamp, so the chart keeps covering the same time span
/// when the sampling interval changes. Hovering shows a crosshair and a
/// tooltip; clicking selects a moment ([onSelect], marked by [selectedMs]).
/// With more points than pixels, each pixel shows the maximum of its points,
/// so short spikes stay visible in long time spans.
///
/// Dragging across the chart selects a time span to zoom into ([onZoom]);
/// Ctrl + mouse wheel zooms in and out around the pointer ([onZoomAt]); the
/// mouse wheel alone moves the time axis back and forth ([onPan]).
/// Hovering near an event marker adds the event ([markerLabel]) to the
/// tooltip.
///
/// A [mirrored] chart has its zero line in the middle: [lines] with
/// negative values (e.g. upload) run below it, the others above it.
class LiveAreaChart extends StatefulWidget {
  const LiveAreaChart({
    super.key,
    required this.points,
    required this.window,
    required this.color,
    this.endMs,
    this.autoScale = false,
    this.mirrored = false,
    this.ceiling = niceCeiling,
    this.valueLabel,
    this.axisLabel,
    this.tooltipBuilder,
    this.tooltipTitle,
    this.tooltipRows,
    this.hoverDetail,
    this.startLabel,
    this.endLabel,
    this.selectedMs,
    this.onSelect,
    this.markers = const [],
    this.highlightedMarkers = const [],
    this.pointedMs,
    this.markerLabel,
    this.peaks = const [],
    this.onZoom,
    this.onZoomAt,
    this.onPan,
    this.onMouseInside,
    this.onHoverMoment,
    this.onPin,
    this.showTooltip = true,
    this.lineStyle = ChartLineStyle.smooth,
    this.lines = const [],
    this.focus,
    this.stack,
    this.mirrorStack,
    this.onHoverApp,
    this.newest,
    this.newestTick,
    this.faintPoints = const [],
    this.lineHidden = false,
  });

  /// PROTOTYPE: a fine series drawn thin and faint over the stack.
  final List<ChartPoint> faintPoints;

  /// PROTOTYPE: [points] are not drawn as a line (the stack alone).
  final bool lineHidden;

  /// Points ordered from oldest to newest.
  final List<ChartPoint> points;

  /// The newest reading now, for charts rebuilt less often than samples
  /// arrive (long spans, see `redrawInterval`): its marker is repainted on
  /// every [newestTick] without rebuilding the chart, so it shows the
  /// current reading at the sampling rate. It sits at the right edge: the
  /// chart is rebuilt before the newest point has moved by a pixel. Not
  /// used for [lines] or while hovering.
  final ChartPoint? Function()? newest;
  final Listenable? newestTick;

  /// Visible time span.
  final Duration window;
  final Color color;

  /// Timestamp at the right edge; defaults to the newest point.
  final int? endMs;

  /// Scale the y-axis to the visible data instead of 0–100 %.
  final bool autoScale;

  /// Put zero in the middle, with as much room below it as above, for
  /// [lines] with negative values. [axisLabel] gets the signed values.
  final bool mirrored;

  /// Rounds the largest visible value up to the axis maximum when
  /// [autoScale] is set, e.g. [niceBytesCeiling] for byte values.
  final double Function(double max) ceiling;

  /// Formats a value for the y-axis and the default tooltip. Defaults to a
  /// percentage.
  final String Function(double value)? valueLabel;

  /// Formats the y-axis labels. Defaults to [valueLabel].
  final String Function(double value)? axisLabel;

  /// Text for the tooltip of [point]. Defaults to [valueLabel].
  final String Function(ChartPoint point)? tooltipBuilder;

  /// The resource the tooltip is about, with its colour, above its time:
  /// the tooltip then reads as the details' other cells do when pinned.
  final (String, Color)? tooltipTitle;

  /// One row per line at a moment (device, sample of its line and value),
  /// shown as a table under the tooltip's text; `null` or empty for none.
  final List<ChartTooltipRow>? Function(int timestampMs)? tooltipRows;

  /// More for the tooltip at a moment, under its text, e.g. the processes
  /// that were busiest then; `null` for none.
  final Widget? Function(int timestampMs)? hoverDetail;

  /// Labels under the left and right end of the x-axis. Default to "x s ago"
  /// and "now".
  final String? startLabel;
  final String? endLabel;

  /// A selected moment, drawn as a vertical line.
  final int? selectedMs;

  /// Timestamps of events, drawn as thin dashed lines.
  final List<int> markers;

  /// Timestamps of the events to point out (e.g. those of the event track's
  /// row under the pointer), drawn solid and stronger than [markers].
  final List<int> highlightedMarkers;

  /// The moment pointed at elsewhere (another chart, the disk flow), drawn
  /// as a thin line while the pointer isn't on this chart, so every chart
  /// shows the same moment. Repaints on its own, without a rebuild.
  final ValueListenable<int?>? pointedMs;

  /// The highest value of each span, for downsampled history where
  /// [points] are averages: drawn as a thin line above the area.
  final List<ChartPoint> peaks;

  /// Called with the timestamp of the point under the pointer on click.
  final ValueChanged<int>? onSelect;

  /// Text for the event(s) at a marker's timestamp, shown in the tooltip
  /// while the pointer is near the marker.
  final String Function(int timestampMs)? markerLabel;

  /// Called with the time span dragged across, oldest first.
  final void Function(int fromMs, int toMs)? onZoom;

  /// Called on Ctrl + mouse wheel with the time under the pointer and the
  /// factor to scale the visible span by (below 1 zooms in).
  final void Function(int anchorMs, double factor)? onZoomAt;

  /// Called on the mouse wheel (without Ctrl) with how far to move the time
  /// axis, in milliseconds: negative goes back in time. Returns whether the
  /// charts moved; at either end of the history they don't, and the wheel
  /// is left to the page (see [chartWheel]).
  final bool Function(int deltaMs)? onPan;

  /// Called with `true` when a mouse enters the chart and `false` when it
  /// leaves (not for touch), so the caller can hold the view still while
  /// the user looks at it.
  final ValueChanged<bool>? onMouseInside;

  /// Called with the timestamp of the point under the pointer when it
  /// changes, and with `null` when the pointer leaves, so other views can
  /// show the same moment.
  final ValueChanged<int?>? onHoverMoment;

  /// Called on a click, before [onSelect], with the tooltip as it was: the
  /// details can open in its place, as if the tooltip stayed put and grew.
  final ValueChanged<ChartTooltipPin>? onPin;

  /// Shows the tooltip while hovering; off while the details of a clicked
  /// moment float in its place.
  final bool showTooltip;

  /// How the points are joined.
  final ChartLineStyle lineStyle;

  /// One line per device, drawn instead of [points] (which still decide
  /// hover, selection and the tooltip); empty draws [points] as an area.
  final List<ChartLine> lines;

  /// The highlighted app's share, drawn wide on top while everything else
  /// steps back (muted towards grey); `null` for no highlight.
  final ChartLine? focus;

  /// The load split by app, drawn as stacked areas under [points] (then
  /// drawn as a line only: the total, which the apps can stay below).
  final ChartStack? stack;

  /// A second stack below the zero line of a [mirrored] chart (made with
  /// a negative scale), e.g. the apps' upload under their download.
  final ChartStack? mirrorStack;

  /// Called with the app whose area is under the pointer when it changes,
  /// and with `null` over "Other", outside the areas or when the pointer
  /// leaves, so all charts can highlight it.
  final ValueChanged<String?>? onHoverApp;

  @override
  State<LiveAreaChart> createState() => _LiveAreaChartState();
}

/// How close (in pixels) the pointer must be to an event marker to show it.
const markerHitWidth = 6.0;

/// The shortest time between two hover updates of a chart: about 30 a
/// second. Faster is not seen in a tooltip, but each update draws the whole
/// window again – at a mouse's rate of 60 to 144 and more a second, the app
/// was a noticeable GPU load of its own while the pointer moved over a chart.
const chartHoverInterval = Duration(milliseconds: 33);

/// A drag shorter than this (in pixels) is no time span.
const minZoomDrag = 8.0;

/// Wheel events closer together than this belong to one turn of the wheel.
const chartWheelGap = Duration(milliseconds: 500);

/// What the mouse wheel does over a chart (here and in the per-core charts).
///
/// With Ctrl it zooms in or out around the pointer ([zoomAt], at the moment
/// [anchorMs]). Without it, it moves the time axis ([pan]): turning the
/// wheel up goes back in time, down towards now; a sideways scroll (a tilt
/// wheel, or Shift + wheel) moves the same way. A wheel that moves the
/// chart is taken from the page, so the page doesn't scroll along.
///
/// As in a browser, one turn of the wheel stays with what it started on: a
/// turn that scrolls the page keeps scrolling it when a chart slides under
/// the pointer, and one that moves a chart doesn't scroll the page once
/// the chart reaches now or its oldest data. A turn that starts on a chart
/// that can't move that way scrolls the page, so the page stays usable
/// with the pointer over a chart.
void chartWheel(
  PointerSignalEvent event, {
  required int Function() anchorMs,
  required double width,
  required int spanMs,
  void Function(int anchorMs, double factor)? zoomAt,
  bool Function(int deltaMs)? pan,
}) {
  if (event is! PointerScrollEvent) return;
  final delta = event.scrollDelta;
  if (HardwareKeyboard.instance.isControlPressed) {
    if (zoomAt == null || delta.dy == 0) return;
    final at = anchorMs();
    _ChartWheel.claim(event, () => zoomAt(at, delta.dy > 0 ? 1.25 : 0.8));
    return;
  }
  final along = delta.dx != 0 ? delta.dx : delta.dy;
  if (pan == null || along == 0 || width <= 0 || spanMs <= 0) return;
  final turn = _ChartWheel.turnOf(event);
  // The page is scrolling: let it go on.
  if (turn == false) return;
  // As far as the wheel would scroll a page, as a share of the chart.
  final moved = pan((along / width * spanMs).round());
  if (moved || turn == true) _ChartWheel.claim(event, () {});
}

/// Remembers which way the last wheel event went: to a chart or the page.
abstract final class _ChartWheel {
  static bool _listening = false;
  static Duration? _lastAt;
  static bool _lastToChart = false;
  static PointerEvent? _claimed;

  /// Takes [event] from the page and runs [action] for it.
  static void claim(PointerSignalEvent event, VoidCallback action) {
    _listen();
    // Each widget gets its own copy of the event; compare the original.
    _claimed = event.original ?? event;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => action(),
    );
  }

  /// `true` while a turn of the wheel moves a chart, `false` while it
  /// scrolls something else, `null` when [event] starts a new turn.
  static bool? turnOf(PointerScrollEvent event) {
    _listen();
    final last = _lastAt;
    if (last == null ||
        event.timeStamp < last ||
        event.timeStamp - last > chartWheelGap) {
      return null;
    }
    return _lastToChart;
  }

  /// Every wheel event passes here after the widgets under the pointer had
  /// it, so the page's scrolling is seen too.
  static void _listen() {
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
      if (event is! PointerScrollEvent) return;
      _lastAt = event.timeStamp;
      _lastToChart = identical(event.original ?? event, _claimed);
      _claimed = null;
    });
  }
}

class _LiveAreaChartState extends State<LiveAreaChart> {
  double? _hoverX;

  /// The app last reported to [LiveAreaChart.onHoverApp].
  String? _hoverApp;

  void _reportApp(String? app) {
    if (app == _hoverApp) return;
    _hoverApp = app;
    widget.onHoverApp?.call(app);
  }

  /// The moment last reported to [LiveAreaChart.onHoverMoment].
  int? _hoverMs;

  /// Where the tooltip was last laid out, in the chart's coordinates, and
  /// whether left of its moment.
  (Rect, bool, String, List<ChartTooltipRow>)? _tooltip;

  /// Runs while hover updates wait; the latest move waiting in [_pending].
  Timer? _hoverPause;
  (double, _ChartGeometry, List<ChartPoint>, double?)? _pending;

  void _hoverAt(
    double? x,
    _ChartGeometry geometry,
    List<ChartPoint> points, {
    double? y,
  }) {
    if (x == null) {
      // Leaving shows at once.
      _hoverPause?.cancel();
      _hoverPause = null;
      _pending = null;
    } else if (_hoverPause != null) {
      _pending = (x, geometry, points, y);
      return;
    } else {
      _hoverPause = Timer(chartHoverInterval, _hoverPaused);
    }
    _applyHover(x, geometry, points, y: y);
  }

  void _hoverPaused() {
    _hoverPause = null;
    final pending = _pending;
    _pending = null;
    if (pending == null || !mounted) return;
    final (x, geometry, points, y) = pending;
    _hoverAt(x, geometry, points, y: y);
  }

  @override
  void dispose() {
    _hoverPause?.cancel();
    super.dispose();
  }

  void _applyHover(
    double? x,
    _ChartGeometry geometry,
    List<ChartPoint> points, {
    double? y,
  }) {
    // Redraw only when what is shown changes: the moment or the marker
    // under the pointer. Other moves would draw the same frame again.
    final before = _hoverX == null
        ? null
        : _pointedAt(_hoverX!, geometry, points);
    final after = x == null ? null : _pointedAt(x, geometry, points);
    _hoverX = x;
    if (before != after) setState(() {});
    if (x == null) _tooltip = null;
    final stack = widget.stack;
    final below = widget.mirrorStack;
    String? appAt(double x, double y) {
      final ms = geometry.msFor(x), value = geometry.valueFor(y);
      final style = widget.lineStyle;
      return stack?.appAt(ms, value, style) ?? below?.appAt(ms, value, style);
    }

    _reportApp(x == null || y == null ? null : appAt(x, y));
    final i = x == null ? null : geometry.indexAt(x, points);
    final ms = i == null ? null : points[i].timestampMs;
    if (ms == _hoverMs) return;
    _hoverMs = ms;
    widget.onHoverMoment?.call(ms);
  }

  /// The point and the marker (the one nearest, if close enough to mean
  /// it) at [x]: all that the pointer changes in the picture.
  (int?, int?) _pointedAt(
    double x,
    _ChartGeometry geometry,
    List<ChartPoint> points,
  ) {
    int? marker;
    if (widget.markerLabel != null) {
      var best = markerHitWidth;
      for (final ms in widget.markers) {
        final d = (geometry.xFor(ms) - x).abs();
        if (d <= best) {
          best = d;
          marker = ms;
        }
      }
    }
    return (geometry.indexAt(x, points), marker);
  }

  /// Start and current x of a drag that selects a span to zoom into.
  (double, double)? _drag;

  // The left inset fits labels like "500 MB/s", so stacked charts share the
  // same time axis.
  static const _insets = EdgeInsets.fromLTRB(72, 8, 8, 20);

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final spanSeconds = widget.window.inSeconds;
    final all = widget.points;
    final endMs = widget.endMs ?? (all.isEmpty ? 0 : all.last.timestampMs);
    final points = visibleRange(
      all,
      endMs - widget.window.inMilliseconds,
      endMs,
    );
    final peaks = visibleRange(
      widget.peaks,
      endMs - widget.window.inMilliseconds,
      endMs,
    );
    final lines = [
      for (final l in widget.lines)
        ChartLine(
          visibleRange(l.points, endMs - widget.window.inMilliseconds, endMs),
          l.color,
          dash: l.dash,
          fill: l.fill,
          background: l.background,
        ),
    ];
    final focus = switch (widget.focus) {
      final f? => ChartLine(
        visibleRange(f.points, endMs - widget.window.inMilliseconds, endMs),
        f.color,
      ),
      null => null,
    };
    final valueLabel =
        widget.valueLabel ?? (double v) => formatPercent(v, locale);
    final stack = widget.stack;
    final maxValue = widget.autoScale
        ? widget.ceiling(
            math.max(
              [
                ...points,
                ...peaks,
                for (final l in lines) ...l.points,
                ...?focus?.points,
              ].fold(
                0.0,
                (m, p) => p.value.isNaN ? m : math.max(m, p.value.abs()),
              ),
              math.max(
                stack?.highest(endMs - widget.window.inMilliseconds, endMs) ??
                    0,
                widget.mirrorStack?.highest(
                      endMs - widget.window.inMilliseconds,
                      endMs,
                    ) ??
                    0,
              ),
            ),
          )
        : 100.0;
    final axisLabel = widget.axisLabel ?? valueLabel;
    final labelStyle = Theme.of(context).textTheme.labelSmall!;
    final minValue = widget.mirrored ? -maxValue : 0.0;
    // Make room for the widest y-axis label.
    final labelWidth = [maxValue, maxValue / 2, if (widget.mirrored) minValue]
        .map((v) {
          final tp = TextPainter(
            text: TextSpan(text: axisLabel(v), style: labelStyle),
            textDirection: TextDirection.ltr,
          )..layout();
          return tp.width;
        })
        .reduce(math.max);
    final insets = _insets.copyWith(
      left: math.max(_insets.left, labelWidth + 10),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final geometry = _ChartGeometry(
          size,
          insets,
          window: widget.window,
          newestMs: endMs,
          maxValue: maxValue,
          minValue: minValue,
        );
        final drag = _drag;
        final (hoverIndex, hoverMarker) = _hoverX == null || drag != null
            ? (null, null)
            : _pointedAt(_hoverX!, geometry, points);
        final liveMarker =
            widget.newest != null &&
            widget.newestTick != null &&
            lines.isEmpty &&
            points.isNotEmpty &&
            hoverIndex == null &&
            drag == null;
        var tooltip = hoverIndex == null
            ? null
            : widget.tooltipBuilder?.call(points[hoverIndex]) ??
                  valueLabel(points[hoverIndex].value);
        if (tooltip != null && hoverMarker != null) {
          tooltip = '$tooltip\n${widget.markerLabel!(hoverMarker)}';
        }
        final detail = hoverIndex == null
            ? null
            : widget.hoverDetail?.call(points[hoverIndex].timestampMs);
        final rows = hoverIndex == null
            ? null
            : widget.tooltipRows?.call(points[hoverIndex].timestampMs);

        final select = widget.onSelect;
        final zoom = widget.onZoom;
        final zoomAt = widget.onZoomAt;
        double clampX(double x) =>
            x.clamp(geometry.plot.left, geometry.plot.right).toDouble();
        return Listener(
          onPointerSignal: zoomAt == null && widget.onPan == null
              ? null
              : (event) => chartWheel(
                  event,
                  anchorMs: () =>
                      geometry.msFor(clampX(event.localPosition.dx)),
                  width: geometry.plot.width,
                  spanMs: widget.window.inMilliseconds,
                  zoomAt: zoomAt,
                  pan: widget.onPan,
                ),
          child: MouseRegion(
            onEnter: (e) {
              if (e.kind == PointerDeviceKind.mouse) {
                widget.onMouseInside?.call(true);
              }
            },
            onHover: (e) => _hoverAt(
              e.localPosition.dx,
              geometry,
              points,
              y: e.localPosition.dy,
            ),
            onExit: (e) {
              _hoverAt(null, geometry, points);
              if (e.kind == PointerDeviceKind.mouse) {
                widget.onMouseInside?.call(false);
              }
            },
            cursor: select == null
                ? MouseCursor.defer
                : SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // The span starts where the button went down.
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: select == null
                  ? null
                  : (d) {
                      final i = geometry.indexAt(d.localPosition.dx, points);
                      if (i == null) return;
                      final box = context.findRenderObject();
                      if (_tooltip
                          case (final rect, final left, final text, final rows)
                          when widget.showTooltip && box is RenderBox) {
                        widget.onPin?.call(
                          ChartTooltipPin(
                            title: widget.tooltipTitle,
                            rect: rect.shift(box.localToGlobal(Offset.zero)),
                            leftOfMoment: left,
                            text: text,
                            rows: rows,
                          ),
                        );
                      }
                      select(points[i].timestampMs);
                    },
              onHorizontalDragStart: zoom == null
                  ? null
                  : (d) {
                      final x = clampX(d.localPosition.dx);
                      setState(() => _drag = (x, x));
                    },
              onHorizontalDragUpdate: zoom == null
                  ? null
                  : (d) => setState(
                      () => _drag = (_drag!.$1, clampX(d.localPosition.dx)),
                    ),
              onHorizontalDragEnd: zoom == null
                  ? null
                  : (_) {
                      final (a, b) = _drag!;
                      setState(() => _drag = null);
                      if ((a - b).abs() < minZoomDrag) return;
                      zoom(
                        geometry.msFor(math.min(a, b)),
                        geometry.msFor(math.max(a, b)),
                      );
                    },
              onHorizontalDragCancel: zoom == null
                  ? null
                  : () => setState(() => _drag = null),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Semantics(
                    label: l10n.chartSemanticsLabel(spanSeconds),
                    value: points.isEmpty
                        ? null
                        : valueLabel(points.last.value),
                    child: CustomPaint(
                      size: size,
                      painter: _AreaChartPainter(
                        markNewest: !liveMarker,
                        points: points,
                        peaks: peaks,
                        faint: widget.faintPoints,
                        lineHidden: widget.lineHidden,
                        lines: lines,
                        focus: focus,
                        stack: stack,
                        mirrorStack: widget.mirrorStack,
                        geometry: geometry,
                        lineStyle: widget.lineStyle,
                        color: widget.color,
                        colors: colors,
                        hoverIndex: hoverIndex,
                        hoverMarkerX: hoverMarker == null
                            ? null
                            : geometry.xFor(hoverMarker),
                        dragSpan: drag,
                        selectedX: widget.selectedMs == null
                            ? null
                            : geometry.xFor(widget.selectedMs!),
                        markerXs: [
                          for (final ms in widget.markers) geometry.xFor(ms),
                        ],
                        highlightXs: [
                          for (final ms in widget.highlightedMarkers)
                            geometry.xFor(ms),
                        ],
                        startLabel:
                            widget.startLabel ?? l10n.secondsAgo(spanSeconds),
                        endLabel: widget.endLabel ?? l10n.now,
                        yLabel: axisLabel,
                        textStyle: labelStyle,
                      ),
                    ),
                  ),
                  if (liveMarker)
                    IgnorePointer(
                      child: CustomPaint(
                        key: const Key('chart-newest'),
                        size: size,
                        painter: _NewestPainter(
                          newest: widget.newest!,
                          tick: widget.newestTick!,
                          geometry: geometry,
                          drawnTo: _lastDrawn(points, geometry),
                          color:
                              widget.focus == null &&
                                  !(stack?.hasHighlight ?? false)
                              ? widget.color
                              : Color.lerp(
                                  widget.color,
                                  colors.textSecondary,
                                  0.65,
                                )!.withValues(alpha: 0.7),
                          surface: colors.surface,
                        ),
                      ),
                    ),
                  if (widget.pointedMs case final pointed?
                      when hoverIndex == null)
                    IgnorePointer(
                      child: CustomPaint(
                        key: const Key('chart-pointed'),
                        size: size,
                        painter: _PointedPainter(
                          pointed: pointed,
                          geometry: geometry,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  if (hoverIndex != null && widget.showTooltip)
                    _Tooltip(
                      title: widget.tooltipTitle,
                      onPlaced: (rect, left) =>
                          _tooltip = (rect, left, tooltip!, rows ?? const []),
                      anchor: geometry.pointFor(points[hoverIndex]),
                      bounds: size,
                      colors: colors,
                      wide:
                          hoverMarker != null ||
                          lines.length > 1 ||
                          (rows?.isNotEmpty ?? false) ||
                          detail != null,
                      text: tooltip!,
                      rows: rows ?? const [],
                      detail: detail,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The points with timestamps in [fromMs, toMs], plus one neighbour on each
/// side so the line runs into the edges. [points] must be sorted by time.
List<ChartPoint> visibleRange(List<ChartPoint> points, int fromMs, int toMs) {
  int lowerBound(int ms) {
    var lo = 0;
    var hi = points.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (points[mid].timestampMs < ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  final start = math.max(0, lowerBound(fromMs) - 1);
  final end = math.min(points.length, lowerBound(toMs + 1) + 1);
  return start == 0 && end == points.length
      ? points
      : points.sublist(start, math.max(start, end));
}

/// Rounds [value] up to a "nice" axis maximum (1, 2 or 5 × 10ⁿ), at least 1.
double niceCeiling(double value) {
  if (!value.isFinite || value <= 1) return 1;
  final magnitude = math.pow(10, (math.log(value) / math.ln10).floor());
  for (final step in const [1, 2, 5, 10]) {
    final candidate = step * magnitude;
    if (candidate >= value) return candidate.toDouble();
  }
  return 10.0 * magnitude;
}

/// Like [niceCeiling], but in binary byte units, so that axis labels such as
/// `500 MB` come out round with [formatBytes].
double niceBytesCeiling(double value) {
  // At least 1 KiB, so an idle chart doesn't show "1 B/s" twice on its axis.
  if (!value.isFinite || value < 1024) return 1024;
  var unit = 1.0;
  while (value / unit >= 1024) {
    unit *= 1024;
  }
  final scaled = niceCeiling(value / unit);
  return (scaled >= 1024 ? 1024 : scaled) * unit;
}

/// Maps points to pixel positions: the newest timestamp is the right edge,
/// `newest - window` the left edge.
class _ChartGeometry {
  _ChartGeometry(
    this.size,
    EdgeInsets insets, {
    required this.window,
    required this.newestMs,
    required this.maxValue,
    this.minValue = 0,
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
  final double maxValue;

  /// The value at the bottom: 0, or `-maxValue` for a mirrored chart.
  final double minValue;

  double get _range => maxValue - minValue;

  double xFor(int timestampMs) {
    final windowMs = window.inMilliseconds;
    if (windowMs <= 0) return plot.right;
    return plot.right - (newestMs - timestampMs) / windowMs * plot.width;
  }

  double yFor(double value) =>
      plot.bottom - ((value - minValue) / _range).clamp(0.0, 1.0) * plot.height;

  Offset pointFor(ChartPoint p) => Offset(xFor(p.timestampMs), yFor(p.value));

  /// The value at pixel row [y].
  double valueFor(double y) => plot.height <= 0
      ? 0
      : minValue + (plot.bottom - y) / plot.height * _range;

  /// The timestamp at pixel column [x].
  int msFor(double x) {
    if (plot.width <= 0) return newestMs;
    return newestMs -
        ((plot.right - x) / plot.width * window.inMilliseconds).round();
  }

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
    this.markNewest = true,
    required this.points,
    required this.peaks,
    this.faint = const [],
    this.lineHidden = false,
    required this.lines,
    required this.focus,
    required this.stack,
    this.mirrorStack,
    required this.geometry,
    required this.lineStyle,
    required this.color,
    required this.colors,
    required this.hoverIndex,
    required this.hoverMarkerX,
    required this.dragSpan,
    required this.selectedX,
    required this.markerXs,
    required this.highlightXs,
    required this.startLabel,
    required this.endLabel,
    required this.yLabel,
    required this.textStyle,
  });

  final List<ChartPoint> points;

  /// Whether to mark the newest point; `false` where [_NewestPainter]
  /// does it.
  final bool markNewest;
  final List<ChartPoint> peaks;
  final List<ChartPoint> faint;
  final bool lineHidden;
  final List<ChartLine> lines;
  final ChartLine? focus;
  final ChartStack? stack;
  final ChartStack? mirrorStack;
  final _ChartGeometry geometry;
  final ChartLineStyle lineStyle;
  final Color color;
  final ChartColors colors;
  final int? hoverIndex;
  final double? hoverMarkerX;
  final (double, double)? dragSpan;
  final double? selectedX;
  final List<double> markerXs;
  final List<double> highlightXs;
  final String startLabel;
  final String endLabel;
  final String Function(double value) yLabel;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = geometry.plot;
    final labelStyle = textStyle.copyWith(color: colors.textSecondary);

    // Recessive grid with y labels.
    final gridPaint = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final mirrored = geometry.minValue < 0;
    for (final fraction in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final value =
          geometry.minValue +
          fraction * (geometry.maxValue - geometry.minValue);
      final y = geometry.yFor(value);
      // A mirrored chart's zero line divides the two directions: stronger.
      canvas.drawLine(
        Offset(plot.left, y),
        Offset(plot.right, y),
        mirrored && fraction == 0.5
            ? (Paint()
                ..color = colors.textSecondary.withValues(alpha: 0.6)
                ..strokeWidth = 1)
            : gridPaint,
      );
      if (fraction == 0.25 || fraction == 0.75) continue;
      _drawText(
        canvas,
        yLabel(value),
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

    // Event markers: dashed and recessive, so they don't compete with the
    // data, with a small notch at the top to find them.
    final markerPaint = Paint()
      ..color = colors.textSecondary.withValues(alpha: 0.7)
      ..strokeWidth = 1;
    for (final x in markerXs) {
      if (x < plot.left || x > plot.right) continue;
      for (var y = plot.top; y < plot.bottom; y += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 3, plot.bottom)),
          markerPaint,
        );
      }
      canvas.drawPath(
        Path()
          ..moveTo(x - 4, plot.top - 4)
          ..lineTo(x + 4, plot.top - 4)
          ..lineTo(x, plot.top + 1)
          ..close(),
        markerPaint..style = PaintingStyle.fill,
      );
      markerPaint.style = PaintingStyle.stroke;
    }
    // Pointed-out events (a row of the event track under the pointer):
    // solid, in the text colour, so they stand out from the dashed ones.
    final highlightPaint = Paint()
      ..color = colors.textPrimary.withValues(alpha: 0.8)
      ..strokeWidth = 1.5;
    for (final x in highlightXs) {
      if (x < plot.left || x > plot.right) continue;
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        highlightPaint,
      );
    }
    // The marker under the pointer, solid, so it's clear which one the
    // tooltip explains.
    final hoverMarker = hoverMarkerX;
    if (hoverMarker != null) {
      canvas.drawLine(
        Offset(hoverMarker, plot.top),
        Offset(hoverMarker, plot.bottom),
        Paint()
          ..color = colors.textPrimary
          ..strokeWidth = 1.5,
      );
    }

    // The span being dragged across, to zoom into.
    if (dragSpan case (final a, final b)) {
      final span = Rect.fromLTRB(
        math.min(a, b),
        plot.top,
        math.max(a, b),
        plot.bottom,
      );
      canvas.drawRect(
        span,
        Paint()..color = colors.textPrimary.withValues(alpha: 0.08),
      );
      final edge = Paint()
        ..color = colors.textSecondary
        ..strokeWidth = 1;
      canvas.drawLine(span.topLeft, span.bottomLeft, edge);
      canvas.drawLine(span.topRight, span.bottomRight, edge);
    }

    final selected = selectedX;
    if (selected != null && selected >= plot.left && selected <= plot.right) {
      canvas.drawLine(
        Offset(selected, plot.top),
        Offset(selected, plot.bottom),
        Paint()
          ..color = colors.textPrimary
          ..strokeWidth = 2,
      );
    }

    _paintStack(canvas, stack);
    _paintStack(canvas, mirrorStack);
    if (lines.isNotEmpty) {
      _paintLines(canvas);
      _paintFocus(canvas);
      return;
    }
    if (points.isEmpty) return;
    // With an app highlighted, the total steps back.
    final color = _muted(this.color);
    final stacked = stack != null && !stack!.isEmpty;

    final n = points.length;
    final line = _lineThrough(points, plot.width);

    canvas.save();
    canvas.clipRect(plot.inflate(2));
    final area = Path.from(line)
      ..lineTo(geometry.xFor(points.last.timestampMs), plot.bottom)
      ..lineTo(geometry.xFor(points.first.timestampMs), plot.bottom)
      ..close();
    // Over stacked apps the total is a line only: the apps fill the area.
    if (!stacked) {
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
    }
    if (faint.isNotEmpty) {
      canvas.drawPath(
        _lineThrough(faint, plot.width),
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (!lineHidden) {
      canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    if (peaks.isNotEmpty) {
      // Thinner and lighter than the average, so the two never read as
      // separate series of their own; the legend names it.
      canvas.drawPath(
        _lineThrough(peaks, plot.width),
        Paint()
          ..color = color.withValues(alpha: 0.75)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();

    if (hoverIndex == null && (!markNewest || lineHidden)) {
      _paintFocus(canvas);
      return;
    }
    // Without hover, the newest point inside the chart (when zoomed, the
    // points run on past the right edge).
    var marked = hoverIndex ?? n - 1;
    while (hoverIndex == null &&
        marked > 0 &&
        geometry.xFor(points[marked].timestampMs) > plot.right + 0.5) {
      marked--;
    }
    final p = geometry.pointFor(points[marked]);
    if (p.dx < plot.left - 0.5 || p.dx > plot.right + 0.5) return;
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
    _paintFocus(canvas);
  }

  /// [c] as it shows behind a highlighted app: towards grey and lighter.
  Color _muted(Color c) => focus == null && !(stack?.hasHighlight ?? false)
      ? c
      : Color.lerp(c, colors.textSecondary, 0.65)!.withValues(alpha: 0.7);

  /// The apps' areas, stacked bottom up, each with a thin edge on top so
  /// neighbours stay apart without colour alone. With an app highlighted,
  /// its area is strong and the others step back.
  void _paintStack(Canvas canvas, ChartStack? stack) {
    if (stack == null || stack.isEmpty) return;
    final plot = geometry.plot;
    final (start, end) = stack.visible(
      geometry.newestMs - geometry.window.inMilliseconds,
      geometry.newestMs,
    );
    if (end - start < 1) return;
    final xs = [
      for (var j = start; j < end; j++) geometry.xFor(stack.timestampsMs[j]),
    ];
    final highlighted = stack.highlightedLayers;
    canvas.save();
    canvas.clipRect(plot);
    // Each edge in the chart's line style, like the total drawn over the
    // stack, so the two meet at every moment; the lower edge of an area is
    // the upper edge of the one below, traced back.
    List<Offset> edgeOf(Float64List? top) => [
      for (var j = start; j < end; j++)
        Offset(xs[j - start], geometry.yFor(top?[j] ?? 0)),
    ];
    var below = edgeOf(null);
    for (var i = 0; i < stack.tops.length; i++) {
      final top = edgeOf(stack.tops[i]);
      final edge = chartLine(top, lineStyle);
      final path = Path.from(edge)..lineTo(below.last.dx, below.last.dy);
      continueChartLine(path, below, lineStyle, backwards: true);
      path.close();
      below = top;
      final base = stack.colors[i];
      if (stack.hasUnattributed && i == stack.tops.length - 1) {
        // No app's load: faint, with a dashed edge.
        canvas.drawPath(
          path,
          Paint()
            ..color = base.withValues(alpha: highlighted.isEmpty ? 0.15 : 0.08),
        );
        canvas.drawPath(
          dashed(edge, const [3, 3]),
          Paint()
            ..color = base.withValues(alpha: 0.6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        continue;
      }
      final strong = highlighted.isEmpty || highlighted.contains(i);
      final fill = strong
          ? base.withValues(alpha: highlighted.contains(i) ? 0.8 : 0.5)
          : Color.lerp(base, colors.textSecondary, 0.7)!.withValues(alpha: 0.3);
      canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(
        edge,
        Paint()
          ..color = strong ? base : fill
          ..style = PaintingStyle.stroke
          ..strokeWidth = highlighted.contains(i) ? 2 : 1
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  /// The highlighted app's line, wide and with a ring of the surface around
  /// it so it stays visible on the area below; a dot at the hovered moment
  /// (or the newest point).
  void _paintFocus(Canvas canvas) {
    final focus = this.focus;
    if (focus == null || focus.points.isEmpty) return;
    // An app with its own area is highlighted there.
    if (stack?.highlightedLayer != null) return;
    final plot = geometry.plot;
    final path = _lineThrough(focus.points, plot.width);
    canvas.save();
    canvas.clipRect(plot.inflate(3));
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.surface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = focus.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    final at = hoverIndex == null
        ? geometry.newestMs
        : points[hoverIndex!].timestampMs;
    final p = nearest(focus.points, at, (p) => p.timestampMs);
    if (p == null || p.value.isNaN || (p.timestampMs - at).abs() > 5000) {
      return;
    }
    final o = geometry.pointFor(p);
    if (o.dx < plot.left - 0.5 || o.dx > plot.right + 0.5) return;
    canvas.drawCircle(o, 5, Paint()..color = colors.surface);
    canvas.drawCircle(o, 3.5, Paint()..color = focus.color);
  }

  /// One line per device; at the hovered moment (or the newest), a dot on
  /// each.
  void _paintLines(Canvas canvas) {
    final plot = geometry.plot;
    canvas.save();
    canvas.clipRect(plot.inflate(2));
    // Background areas first, then filled lines, so no area covers a line.
    final zero = geometry.yFor(0);
    for (final background in [true, false]) {
      for (final l in lines) {
        if (l.background != background || l.points.isEmpty) continue;
        if (!l.fill && !l.background) continue;
        final path = _areaThrough(l.points, plot.width, zero);
        canvas.drawPath(
          path,
          Paint()
            ..color = _muted(l.color)
                .withValues(alpha: background ? 0.10 : 0.18),
        );
      }
    }
    for (final l in lines) {
      if (l.points.isEmpty || l.background) continue;
      final paint = Paint()
        ..color = _muted(l.color)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = _lineThrough(l.points, plot.width);
      canvas.drawPath(l.dash == null ? path : dashed(path, l.dash!), paint);
    }
    canvas.restore();
    final at = hoverIndex == null ? null : points[hoverIndex!].timestampMs;
    if (at != null) {
      final x = geometry.xFor(at);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = colors.textSecondary
          ..strokeWidth = 1,
      );
    }
    for (final l in lines) {
      if (l.background) continue;
      final p = at == null
          ? (l.points.isEmpty ? null : l.points.last)
          : nearest(l.points, at, (p) => p.timestampMs);
      if (p == null || p.value.isNaN) continue;
      // No dot for a line that ended earlier (an unplugged device) or has
      // no point near the hovered moment.
      final ms = at ?? geometry.newestMs;
      if ((p.timestampMs - ms).abs() > 5000) continue;
      final o = geometry.pointFor(p);
      if (o.dx < plot.left - 0.5 || o.dx > plot.right + 0.5) continue;
      canvas.drawCircle(o, 5, Paint()..color = colors.surface);
      canvas.drawCircle(o, 3.5, Paint()..color = _muted(l.color));
    }
  }

  /// A line through [points]; with more points than pixels, one vertex per
  /// pixel column at the column's maximum, so spikes survive.
  /// Where values are missing (NaN: e.g. a process that wasn't running)
  /// the line breaks off; a lone point between two gaps gets a short tick,
  /// so a moment of activity stays visible.
  Path _lineThrough(List<ChartPoint> points, double width) {
    final runs = chartRuns(points);
    if (runs.length == 1) {
      return chartLine(downsample(points, geometry.pointFor, width), lineStyle);
    }
    final path = Path();
    for (final run in runs) {
      final offsets = downsample(run, geometry.pointFor, width);
      if (offsets.length == 1) {
        final o = offsets.single;
        path
          ..moveTo(o.dx - 1, o.dy)
          ..lineTo(o.dx + 1, o.dy);
      } else {
        path.addPath(chartLine(offsets, lineStyle), Offset.zero);
      }
    }
    return path;
  }

  /// The area between the line through [points] and [zero], closed per run
  /// of values, so gaps stay empty.
  Path _areaThrough(List<ChartPoint> points, double width, double zero) {
    final path = Path();
    for (final run in chartRuns(points)) {
      if (run.length < 2) continue;
      path.addPath(
        _lineThrough(run, width)
          ..lineTo(geometry.xFor(run.last.timestampMs), zero)
          ..lineTo(geometry.xFor(run.first.timestampMs), zero)
          ..close(),
        Offset.zero,
      );
    }
    return path;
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
      !identical(old.peaks, peaks) ||
      !identical(old.faint, faint) ||
      old.lineHidden != lineHidden ||
      !listEquals(old.lines, lines) ||
      old.focus != focus ||
      old.stack != stack ||
      old.mirrorStack != mirrorStack ||
      old.hoverIndex != hoverIndex ||
      old.markNewest != markNewest ||
      old.hoverMarkerX != hoverMarkerX ||
      old.dragSpan != dragSpan ||
      old.selectedX != selectedX ||
      !listEquals(old.markerXs, markerXs) ||
      !listEquals(old.highlightXs, highlightXs) ||
      old.geometry.newestMs != geometry.newestMs ||
      old.geometry.window != geometry.window ||
      old.geometry.maxValue != geometry.maxValue ||
      old.geometry.minValue != geometry.minValue ||
      old.color != color ||
      old.colors != colors ||
      old.geometry.size != geometry.size ||
      old.startLabel != startLabel ||
      old.endLabel != endLabel;
}

class _Tooltip extends StatelessWidget {
  const _Tooltip({
    this.title,
    this.onPlaced,
    required this.anchor,
    required this.bounds,
    required this.colors,
    required this.text,
    this.wide = false,
    this.rows = const [],
    this.detail,
  });

  final Offset anchor;
  final Size bounds;
  final ChartColors colors;
  final String text;
  final (String, Color)? title;

  /// Told where the tooltip is laid out, see [_TooltipLayout.onPlaced].
  final void Function(Rect rect, bool leftOfAnchor)? onPlaced;

  /// Shown under [text] as a table.
  final List<ChartTooltipRow> rows;

  /// Room for an event's description or a [detail].
  final bool wide;

  /// Shown under [text].
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    // Two values a row (down and up) need more room.
    final width = math.min(
      rows.any((r) => r.values.length > 1)
          ? 320.0
          : wide
          ? 240.0
          : 140.0,
      bounds.width,
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: _TooltipLayout(anchor, width, onPlaced: onPlaced),
          child: DecoratedBox(
            key: const Key('chart-tooltip'),
            decoration: chartTooltipDecoration(context),
            child: Padding(
              padding: chartTooltipPadding,
              child: ChartTooltipContent(
                title: title,
                text: text,
                rows: rows,
                detail: detail,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A chart's tooltip as it was when the chart was clicked: where it was on
/// screen, on which side of the moment, and what it said.
class ChartTooltipPin {
  const ChartTooltipPin({
    this.title,
    required this.rect,
    required this.leftOfMoment,
    required this.text,
    this.rows = const [],
  });

  /// The chart's resource and colour (see [LiveAreaChart.tooltipTitle]).
  final (String, Color)? title;

  /// In global coordinates.
  final Rect rect;
  final bool leftOfMoment;
  final String text;
  final List<ChartTooltipRow> rows;
}

/// The surface of a chart's tooltip, also for the details pinned in its
/// place.
BoxDecoration chartTooltipDecoration(BuildContext context) {
  final colors = ChartColors.of(context);
  return BoxDecoration(
    color: colors.surface,
    border: Border.all(color: colors.grid),
    borderRadius: Radii.medium,
    boxShadow: Elevation.floating(Theme.of(context).brightness),
  );
}

/// The space between a tooltip's edge and its text.
const chartTooltipPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);

/// What a chart's tooltip says: [text], the [rows] as a table, and a
/// [detail] under a line.
class ChartTooltipContent extends StatelessWidget {
  const ChartTooltipContent({
    super.key,
    this.title,
    required this.text,
    this.rows = const [],
    this.detail,
  });

  final String text;
  final (String, Color)? title;
  final List<ChartTooltipRow> rows;
  final Widget? detail;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final detail = this.detail;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _headline(context, text, title),
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _table(context, rows),
          ),
        if (detail != null) ...[
          Divider(height: 10, thickness: 1, color: colors.grid),
          detail,
        ],
      ],
    );
  }
}

/// A tooltip's [text]: where its first line is "time · value · …", the
/// value stands out large under the time, so the total is read at a
/// glance; the rest of the text as it is.
Widget _headline(BuildContext context, String text, [(String, Color)? title]) {
  final lines = text.split('\n');
  final parts = lines.first.split(' · ');
  if (parts.length < 2) {
    if (title == null) {
      final theme = Theme.of(context).textTheme;
      return Text(
        text,
        style: theme.bodySmall?.copyWith(
          color: ChartColors.of(context).textPrimary,
        ),
      );
    }
    return ChartHeadline(title: title.$1, color: title.$2, value: text);
  }
  return ChartHeadline(
    title: title?.$1,
    color: title?.$2,
    caption: parts.first,
    value: parts[1],
    rest: [
      if (parts.length > 2) ' · ${parts.skip(2).join(' · ')}',
      for (final line in lines.skip(1)) '\n$line',
    ].join(),
  );
}

/// The head of a chart's tooltip and of each cell beside it when pinned,
/// all alike: the resource's colour and name (and the [caption], such as
/// the time) small, its [value] large below, so the totals are read at a
/// glance and side by side; [rest] small after the value.
class ChartHeadline extends StatelessWidget {
  const ChartHeadline({
    super.key,
    this.title,
    this.color,
    this.caption,
    this.value,
    this.rest = '',
    this.leading,
    this.trailing,
  });

  final String? title;
  final Color? color;
  final String? caption;
  final String? value;
  final String rest;

  /// At the start and the end of the first line, such as a close button.
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final colors = ChartColors.of(context);
    final small = theme.bodySmall?.copyWith(color: colors.textPrimary);
    final big = theme.titleMedium?.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.2,
    );
    final title = this.title;
    final color = this.color;
    final first = [?title, ?caption].join(' · ');
    final head = Row(
      children: [
        ?leading,
        if (color != null) ...[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (title != null)
                  TextSpan(
                    text: title,
                    style: small?.copyWith(fontWeight: FontWeight.w600),
                  ),
                if (caption case final c?)
                  TextSpan(text: title == null ? c : ' · $c'),
              ],
            ),
            style: small,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: first,
          ),
        ),
        ?trailing,
      ],
    );
    final value = this.value;
    if (value == null && rest.isEmpty) return head;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: 20, child: head),
        Text.rich(
          TextSpan(
            children: [
              if (value != null) TextSpan(text: value, style: big),
              if (rest.isNotEmpty) TextSpan(text: rest, style: small),
            ],
          ),
        ),
      ],
    );
  }
}

/// The rows as a table: a sample of each line, its name, and its values in
/// right-aligned columns.
Widget _table(BuildContext context, List<ChartTooltipRow> rows) {
  final style = Theme.of(context).textTheme.bodySmall;
  final muted = ChartColors.of(context).textSecondary;
  final columns = rows.fold(0, (n, r) => math.max(n, r.values.length));
  return Table(
    key: const Key('chart-tooltip-rows'),
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    columnWidths: {
      0: const FixedColumnWidth(22),
      1: const FlexColumnWidth(),
      for (var c = 0; c < columns; c++) c + 2: const IntrinsicColumnWidth(),
    },
    children: [
      for (final r in rows)
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6, top: 1, bottom: 1),
              child: r.line == null
                  ? const SizedBox(height: 10)
                  : CustomPaint(
                      size: const Size(16, 10),
                      painter: ChartLineSample(r.line!),
                    ),
            ),
            Text(
              r.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: r.line == null ? style?.copyWith(color: muted) : style,
            ),
            for (var c = 0; c < columns; c++)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  c < r.values.length ? r.values[c] : '',
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  style: style?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: r.line == null ? muted : null,
                  ),
                ),
              ),
          ],
        ),
    ],
  );
}

/// One line of a chart at a moment, for the tooltip's table.
class ChartTooltipRow {
  ChartTooltipRow(this.label, String value, {this.line, String? second})
    : values = [value, ?second];

  final String label;

  /// One value, or two in their own columns (such as down and up).
  final List<String> values;

  /// The line it belongs to, drawn as a sample; `null` for a note such as
  /// "2 more at 0".
  final ChartLine? line;
}

/// Places the tooltip beside the crosshair at [anchor] – left of it, or
/// right near the left edge – and keeps it inside the chart where it fits
/// (a tooltip taller than the chart runs over its lower edge).
class _TooltipLayout extends SingleChildLayoutDelegate {
  _TooltipLayout(this.anchor, this.width, {this.onPlaced});

  final Offset anchor;
  final double width;

  /// Told where the tooltip went and whether left of [anchor], so a click
  /// can open the details in its place.
  final void Function(Rect rect, bool leftOfAnchor)? onPlaced;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth: width, maxWidth: width);

  @override
  Offset getPositionForChild(Size size, Size child) {
    var left = anchor.dx - child.width - 12;
    if (left < 0) left = anchor.dx + 12;
    left = left.clamp(0.0, math.max(0.0, size.width - child.width)).toDouble();
    // Inside the chart where it fits; a tooltip taller than the chart ends
    // at its bottom and reaches up over the card's head instead, as what
    // follows below the chart would cover its end.
    final lowest = size.height - child.height;
    final top = lowest < 0
        ? lowest
        : (anchor.dy - 20).clamp(0.0, lowest).toDouble();
    onPlaced?.call(
      Offset(left, top) & child,
      left + child.width / 2 < anchor.dx,
    );
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_TooltipLayout old) =>
      old.anchor != anchor || old.width != width;
}

/// Where the line through [points] ends inside the chart: the newest point
/// not past the right edge.
Offset? _lastDrawn(List<ChartPoint> points, _ChartGeometry geometry) {
  for (var i = points.length - 1; i >= 0; i--) {
    final o = geometry.pointFor(points[i]);
    if (o.dx <= geometry.plot.right + 0.5) {
      return o.dx < geometry.plot.left - 0.5 ? null : o;
    }
  }
  return null;
}

/// The marker of the newest reading, repainted on every [tick] without
/// rebuilding the chart (see [LiveAreaChart.newest]). A short line joins it
/// to where the chart's line ends, so the two never look apart.
/// The moment pointed at in another view: a thin vertical line across the
/// plot, when it lies in the span shown.
class _PointedPainter extends CustomPainter {
  _PointedPainter({
    required this.pointed,
    required this.geometry,
    required this.color,
  }) : super(repaint: pointed);

  final ValueListenable<int?> pointed;
  final _ChartGeometry geometry;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ms = pointed.value;
    if (ms == null) return;
    final plot = geometry.plot;
    final x = geometry.xFor(ms);
    if (x < plot.left || x > plot.right) return;
    canvas.drawLine(
      Offset(x, plot.top),
      Offset(x, plot.bottom),
      Paint()
        ..color = color.withValues(alpha: 0.8)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_PointedPainter old) =>
      old.pointed != pointed ||
      old.geometry.plot != geometry.plot ||
      old.geometry.newestMs != geometry.newestMs ||
      old.geometry.window != geometry.window ||
      old.color != color;
}

class _NewestPainter extends CustomPainter {
  _NewestPainter({
    required this.newest,
    required Listenable tick,
    required this.geometry,
    required this.drawnTo,
    required this.color,
    required this.surface,
  }) : super(repaint: tick);

  final ChartPoint? Function() newest;
  final _ChartGeometry geometry;
  final Offset? drawnTo;
  final Color color;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final p = newest();
    final plot = geometry.plot;
    final Offset at;
    if (p == null || p.timestampMs <= geometry.newestMs) {
      // Nothing newer than the chart: mark where its line ends.
      if (drawnTo == null) return;
      at = drawnTo!;
    } else {
      at = Offset(
        math.min(geometry.xFor(p.timestampMs), plot.right),
        geometry.yFor(p.value),
      );
      final from = drawnTo;
      if (from != null) {
        canvas.drawLine(
          from,
          at,
          Paint()
            ..color = color
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    if (at.dx < plot.left - 0.5) return;
    canvas.drawCircle(at, 6, Paint()..color = surface);
    canvas.drawCircle(at, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_NewestPainter old) =>
      old.geometry.newestMs != geometry.newestMs ||
      old.geometry.window != geometry.window ||
      old.geometry.maxValue != geometry.maxValue ||
      old.geometry.size != geometry.size ||
      old.drawnTo != drawnTo ||
      old.color != color ||
      old.surface != surface;
}

/// [points] as offsets, at most two per pixel column of [width]: where
/// there are more points than columns, each column keeps its lowest and its
/// highest point (in time order), so short peaks and dips don't vanish.
@visibleForTesting
List<Offset> downsample(
  List<ChartPoint> points,
  Offset Function(ChartPoint) at,
  double width,
) {
  if (points.length <= width) return [for (final p in points) at(p)];
  final out = <Offset>[];
  int? column;
  late Offset low, high;
  late int lowIndex, highIndex;
  void flush() {
    if (column == null) return;
    if (lowIndex == highIndex) {
      out.add(low);
    } else {
      out
        ..add(lowIndex < highIndex ? low : high)
        ..add(lowIndex < highIndex ? high : low);
    }
  }

  for (final (i, p) in points.indexed) {
    final o = at(p);
    final x = o.dx.floor();
    if (x != column) {
      flush();
      column = x;
      low = high = o;
      lowIndex = highIndex = i;
    } else if (o.dy > low.dy) {
      // Screen coordinates: a lower value is further down.
      low = o;
      lowIndex = i;
    } else if (o.dy < high.dy) {
      high = o;
      highIndex = i;
    }
  }
  flush();
  return out;
}

/// The path through [points] (left to right) in [style]. A smooth line is
/// a monotone cubic curve: it passes through every point and never goes
/// above or below its neighbours, so it doesn't show values that weren't
/// measured.
Path chartLine(List<Offset> points, ChartLineStyle style) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  continueChartLine(path, points, style);
  return path;
}

/// Adds the line through [points] in [style] to [path], which must already
/// stand at the first of them – or, [backwards], at the last: then the same
/// line is traced from right to left, so the lower edge of a stacked area
/// follows the upper edge of the area below exactly.
void continueChartLine(
  Path path,
  List<Offset> points,
  ChartLineStyle style, {
  bool backwards = false,
}) {
  final n = points.length;
  if (n < 2) return;
  switch (style) {
    case ChartLineStyle.straight:
      if (backwards) {
        for (var i = n - 2; i >= 0; i--) {
          path.lineTo(points[i].dx, points[i].dy);
        }
      } else {
        for (final p in points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
      }
    case ChartLineStyle.step:
      if (backwards) {
        for (var i = n - 1; i >= 1; i--) {
          path
            ..lineTo(points[i].dx, points[i - 1].dy)
            ..lineTo(points[i - 1].dx, points[i - 1].dy);
        }
      } else {
        for (var i = 1; i < n; i++) {
          path
            ..lineTo(points[i].dx, points[i - 1].dy)
            ..lineTo(points[i].dx, points[i].dy);
        }
      }
    case ChartLineStyle.smooth:
      final tangents = monotoneTangents(points);
      void segment(int i) {
        final a = points[i], b = points[i + 1];
        final third = (b.dx - a.dx) / 3;
        final to = backwards ? a : b;
        if (third <= 0) {
          path.lineTo(to.dx, to.dy);
          return;
        }
        final c1 = Offset(a.dx + third, a.dy + third * tangents[i]);
        final c2 = Offset(b.dx - third, b.dy - third * tangents[i + 1]);
        final (first, second) = backwards ? (c2, c1) : (c1, c2);
        path.cubicTo(first.dx, first.dy, second.dx, second.dy, to.dx, to.dy);
      }
      if (backwards) {
        for (var i = n - 2; i >= 0; i--) {
          segment(i);
        }
      } else {
        for (var i = 0; i < n - 1; i++) {
          segment(i);
        }
      }
  }
}

/// [points] split where a value is missing (NaN, e.g. a process that
/// wasn't running): the runs of points to join, oldest first.
List<List<ChartPoint>> chartRuns(List<ChartPoint> points) {
  if (!points.any((p) => p.value.isNaN)) return [points];
  final runs = <List<ChartPoint>>[];
  var run = <ChartPoint>[];
  for (final p in points) {
    if (p.value.isNaN) {
      if (run.isNotEmpty) runs.add(run);
      run = <ChartPoint>[];
    } else {
      run.add(p);
    }
  }
  if (run.isNotEmpty) runs.add(run);
  return runs;
}

/// The slope at each of [points] for a monotone cubic curve
/// (Fritsch–Carlson, as in Steffen 1990): zero at every peak and dip, and
/// never steep enough to overshoot a neighbour.
@visibleForTesting
List<double> monotoneTangents(List<Offset> points) {
  final n = points.length;
  if (n < 2) return List.filled(n, 0);
  double slope(int i) {
    final dx = points[i + 1].dx - points[i].dx;
    return dx <= 0 ? 0 : (points[i + 1].dy - points[i].dy) / dx;
  }

  final m = List<double>.filled(n, 0);
  for (var i = 1; i < n - 1; i++) {
    final h0 = points[i].dx - points[i - 1].dx;
    final h1 = points[i + 1].dx - points[i].dx;
    final s0 = slope(i - 1), s1 = slope(i);
    if (h0 <= 0 || h1 <= 0 || s0 * s1 <= 0) continue;
    final p = (s0 * h1 + s1 * h0) / (h0 + h1);
    m[i] = s0.sign * 2 * math.min(math.min(s0.abs(), s1.abs()), 0.5 * p.abs());
  }
  // The ends: as steep as their segment allows without overshooting.
  double end(double s, double inner) {
    final t = (3 * s - inner) / 2;
    return t * s <= 0 ? 0 : (t.abs() > 3 * s.abs() ? 3 * s : t);
  }

  m[0] = end(slope(0), m[1]);
  m[n - 1] = end(slope(n - 2), m[n - 2]);
  return m;
}

/// One device's line in a chart with several.
@immutable
class ChartLine {
  const ChartLine(
    this.points,
    this.color, {
    this.dash,
    this.fill = false,
    this.background = false,
  });

  final List<ChartPoint> points;
  final Color color;

  /// Fill the area between the line and zero lightly in its colour.
  final bool fill;

  /// Only a faint area down to zero, behind the other lines, without a
  /// line or dot of its own: context such as the sum of all devices.
  final bool background;

  /// Lengths of dashes and gaps; `null` draws it solid. Tells the lines
  /// apart without relying on colour alone.
  final List<double>? dash;

  @override
  bool operator ==(Object other) =>
      other is ChartLine &&
      identical(other.points, points) &&
      other.color == color &&
      other.fill == fill &&
      other.background == background &&
      listEquals(other.dash, dash);

  @override
  int get hashCode =>
      Object.hash(points.length, color, dash?.length, fill, background);
}

/// Stands for "Other" (all apps not shown on their own) where an app is
/// highlighted: pointing at its area or its legend entry highlights it.
const otherAppsKey = '\u0000other';

/// Areas stacked on each other: the apps of an [AppStack] (bottom first)
/// with "Other" on top, in chart units (e.g. memory in percent of the RAM).
@immutable
class ChartStack {
  const ChartStack._(
    this.source,
    this.timestampsMs,
    this.apps,
    this.colors,
    this.tops,
    this.highlighted,
    this.marked,
    this.tolerance,
    this.below,
    this.hasUnattributed,
  );

  /// [stack] scaled by [scale] into chart units, each app in its fixed
  /// colour ([colorOf]) and "Other" in [otherColor]; [highlighted] (an app
  /// name) is drawn strong and the other areas step back.
  factory ChartStack.of(
    AppStack stack, {
    required Color Function(String app) colorOf,
    required Color otherColor,
    Color? unattributedColor,
    double scale = 1,
    String? highlighted,
    Iterable<String> marked = const [],
    int tolerance = 5000,
  }) {
    final n = stack.timestampsMs.length;
    final tops = <Float64List>[];
    var sum = Float64List(n);
    final unattributed = stack.unattributed;
    for (final layer in [...stack.values, stack.other, ?unattributed]) {
      final top = Float64List(n);
      for (var j = 0; j < n; j++) {
        top[j] = sum[j] + layer[j] * scale;
      }
      tops.add(top);
      sum = top;
    }
    return ChartStack._(
      stack,
      stack.timestampsMs,
      [...stack.names, null, if (unattributed != null) null],
      [
        for (final name in stack.names) colorOf(name),
        otherColor,
        if (unattributed != null) unattributedColor ?? otherColor,
      ],
      tops,
      highlighted?.toLowerCase(),
      {for (final m in marked) m.toLowerCase()},
      tolerance,
      scale < 0,
      unattributed != null,
    );
  }

  /// What the stack was made from, for its tooltip.
  final AppStack source;

  final Int64List timestampsMs;

  /// The app of each layer, bottom first; `null` for "Other".
  final List<String?> apps;
  final List<Color> colors;

  /// The upper edge of each layer, one value per moment.
  final List<Float64List> tops;

  /// The highlighted app (lower case), if any.
  final String? highlighted;

  /// The apps marked to stay highlighted (lower case; "Other" as
  /// [otherAppsKey]).
  final Set<String> marked;

  /// Whether any area stands out: one pointed at or marked.
  bool get hasHighlight => highlighted != null || marked.isNotEmpty;

  /// The layers that stand out: the [highlighted] one and the [marked].
  Set<int> get highlightedLayers => {
    ?highlightedLayer,
    for (var i = 0; i < apps.length; i++)
      if (_isMarked(i)) i,
  };

  bool _isMarked(int layer) {
    if (marked.isEmpty) return false;
    if (layer == otherLayer) return marked.contains(otherAppsKey);
    final app = apps[layer];
    return app != null && marked.contains(app.toLowerCase());
  }

  /// How far (in milliseconds) a moment of the stack may lie from a
  /// pointed-at time to count for it.
  final int tolerance;

  /// The stack grows down from the zero line (a negative scale).
  final bool below;

  /// The top layer is the load no process accounts for: drawn faint, with
  /// a dashed edge, as it is no app.
  final bool hasUnattributed;

  /// The upper edge of the apps and "Other", without the unattributed
  /// load on top.
  Float64List get processTops =>
      tops[hasUnattributed ? tops.length - 2 : tops.length - 1];

  bool get isEmpty => timestampsMs.isEmpty;

  /// The layer of "Other": below the unattributed load, if any.
  int get otherLayer => apps.length - (hasUnattributed ? 2 : 1);

  /// The layer of the [highlighted] app (or "Other", [otherAppsKey]), if
  /// it has one.
  int? get highlightedLayer {
    final h = highlighted;
    if (h == null) return null;
    if (h == otherAppsKey) return otherLayer;
    final key = h.toLowerCase();
    for (var i = 0; i < apps.length; i++) {
      if (apps[i]?.toLowerCase() == key) return i;
    }
    return null;
  }

  /// The moments to draw for [fromMs] to [toMs]: those inside and one on
  /// each side, as `[start, end)`.
  (int, int) visible(int fromMs, int toMs) {
    int lowerBound(int ms) {
      var lo = 0;
      var hi = timestampsMs.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (timestampsMs[mid] < ms) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    return (
      math.max(0, lowerBound(fromMs) - 1),
      math.min(timestampsMs.length, lowerBound(toMs + 1) + 1),
    );
  }

  /// How far the stack reaches from zero at its highest moment from
  /// [fromMs] to [toMs] (down, for a stack below the zero line).
  double highest(int fromMs, int toMs) {
    if (tops.isEmpty) return 0;
    final (start, end) = visible(fromMs, toMs);
    var max = 0.0;
    for (var j = start; j < end; j++) {
      max = math.max(max, tops.last[j].abs());
    }
    return max;
  }

  /// The app whose area holds [value] at [atMs], as the areas are drawn
  /// in [style] (between two moments too, so the area under the pointer is
  /// the one named): [otherAppsKey] over "Other", `null` over the
  /// unattributed load, above the stack or without a moment near.
  String? appAt(
    int atMs,
    double value, [
    ChartLineStyle style = ChartLineStyle.straight,
  ]) {
    final i = source.indexAt(atMs, tolerance: tolerance);
    if (i == null || value == 0 || (value < 0) != below) return null;
    for (var layer = 0; layer < tops.length; layer++) {
      if (value.abs() <= edgeAt(layer, atMs, style).abs()) {
        return layer == otherLayer ? otherAppsKey : apps[layer];
      }
    }
    return null;
  }

  /// The upper edge of [layer] at [atMs], as drawn in [style].
  double edgeAt(int layer, int atMs, ChartLineStyle style) {
    final top = tops[layer];
    final n = timestampsMs.length;
    // The moments around [atMs]: [j] at or before it, [j] + 1 after.
    var lo = 0, hi = n;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (timestampsMs[mid] <= atMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final j = lo - 1;
    if (j < 0) return top[0];
    if (j >= n - 1) return top[n - 1];
    final t0 = timestampsMs[j], t1 = timestampsMs[j + 1];
    final t = t1 <= t0 ? 0.0 : (atMs - t0) / (t1 - t0);
    final a = top[j], b = top[j + 1];
    switch (style) {
      case ChartLineStyle.step:
        // Held until the next moment.
        return a;
      case ChartLineStyle.straight:
        return a + (b - a) * t;
      case ChartLineStyle.smooth:
        // The same curve the painter draws: monotone tangents from the
        // neighbours, as a cubic between the two moments.
        final from = math.max(0, j - 1), to = math.min(n - 1, j + 2);
        final tangents = monotoneTangents([
          for (var k = from; k <= to; k++)
            Offset(timestampsMs[k].toDouble(), top[k]),
        ]);
        final third = (t1 - t0) / 3;
        final c1 = a + third * tangents[j - from];
        final c2 = b - third * tangents[j + 1 - from];
        final u = 1 - t;
        return u * u * u * a +
            3 * u * u * t * c1 +
            3 * u * t * t * c2 +
            t * t * t * b;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ChartStack &&
      identical(other.source, source) &&
      other.highlighted == highlighted &&
      setEquals(other.marked, marked) &&
      listEquals(other.colors, colors);

  @override
  int get hashCode =>
      Object.hash(identityHashCode(source), highlighted, marked.length);
}

/// [path] cut into dashes and gaps of [pattern] lengths.
Path dashed(Path path, List<double> pattern) {
  final out = Path();
  for (final metric in path.computeMetrics()) {
    var distance = 0.0;
    var i = 0;
    while (distance < metric.length) {
      final length = pattern[i % pattern.length];
      if (i.isEven) {
        out.addPath(
          metric.extractPath(distance, distance + length),
          Offset.zero,
        );
      }
      distance += length;
      i++;
    }
  }
  return out;
}

class ChartLineSample extends CustomPainter {
  ChartLineSample(this.line);

  final ChartLine line;

  @override
  void paint(Canvas canvas, Size size) {
    // A background area as a faint block, as it looks in the chart.
    if (line.background) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          const Radius.circular(2),
        ),
        Paint()..color = line.color.withValues(alpha: 0.28),
      );
      return;
    }
    final y = size.height / 2;
    final path = Path()
      ..moveTo(0, y)
      ..lineTo(size.width, y);
    canvas.drawPath(
      line.dash == null ? path : dashed(path, line.dash!),
      Paint()
        ..color = line.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(ChartLineSample old) => old.line != line;
}

/// The height of the charts below it: the overview makes them taller where
/// a resource's charts have the window to themselves.
class ChartHeight extends InheritedWidget {
  const ChartHeight({super.key, required this.height, required super.child});

  final double height;

  /// The usual height of a chart.
  static const normal = 180.0;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChartHeight>()?.height ??
      normal;

  @override
  bool updateShouldNotify(ChartHeight old) => old.height != height;
}
