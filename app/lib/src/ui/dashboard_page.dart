import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/app_stacks.dart';
import '../model/devices.dart';
import '../model/disk_flow.dart';
import '../model/event_track.dart';
import '../model/events.dart';
import '../model/history.dart';
import '../model/memory_pressure.dart';
import '../model/monitor_controller.dart';
import '../model/network_traffic.dart';
import '../model/own_process.dart';
import '../model/own_scans.dart';
import '../model/process_history.dart';
import '../model/sensors.dart';
import '../model/status_summary.dart';
import '../model/stored_history.dart';
import '../model/system_log.dart';
import '../model/table_export.dart';
import '../rust/api/history.dart';
import '../rust/api/monitor.dart';
import '../rust/api/status.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'chart_export.dart';
import 'core_charts.dart';
import 'disk_flow_card.dart';
import 'app_theme.dart';
import 'design.dart';
import 'event_track.dart';
import 'live_area_chart.dart';
import 'motion.dart';
import 'network_apps.dart';
import 'process_colors.dart';
import 'sensors_view.dart';
import 'sparkline.dart';
import 'status_headline.dart';
import 'system_log_panel.dart';
import 'update_gate.dart';

/// Sampling intervals offered to the user.
const sampleIntervalOptions = [
  Duration(milliseconds: 100),
  Duration(milliseconds: 250),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
];

/// The interval we recommend (and use by default).
const recommendedSampleInterval = Duration(milliseconds: 100);

/// Time spans the charts can show from memory, live.
const chartRanges = [
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
];

/// Longer time spans, read from the history on disk.
const storedChartRanges = [
  Duration(hours: 1),
  Duration(hours: 24),
  Duration(days: 7),
];

/// The shortest span one can zoom into: 20 readings at the fastest
/// interval (100 ms), so single readings can be told apart.
const minZoomSpan = Duration(seconds: 2);

/// Points per chart read from the history: about one per pixel column.
const maxStoredPoints = 720;

/// How far apart the history keeps process lists (`PROCESS_STEP` in the
/// core): a stored moment's processes are looked for at least this far.
const storedProcessStepMs = 3000;

/// Label of a time span, e.g. "5 min", "1 h", "7 days".
String chartRangeLabel(AppLocalizations l10n, Duration r) => r.inDays >= 2
    ? l10n.timeRangeDays(r.inDays)
    : r.inHours >= 1
    ? l10n.timeRangeHours(r.inHours)
    : l10n.timeRangeMinutes(r.inMinutes);

/// Overview of system-wide usage with a timeline: pick a time span, pause
/// and scroll back, and click a moment to see which processes were busy.
/// Shown inside [HomeShell], which provides the app bar.
class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
    required this.controller,
    this.settings,
    this.history,
    this.onOpenProcesses,
    this.onOpenCapabilities,
    this.onOpenProcess,
    this.summarizeStatus,
    this.systemLog,
    this.hasBattery,
  });

  final MonitorController controller;

  /// Whether the computer has a battery (`null`: unknown); a desktop's
  /// sensors card then doesn't list the battery as missing.
  final bool? hasBattery;

  /// The system log, shown beside or below the charts; `null` for none.
  final SystemLogSource? systemLog;

  /// Decides the status line; the Rust core if not given.
  final StatusSummarizer? summarizeStatus;

  /// Opens the details of a running process (from the busiest processes
  /// of a moment).
  final ValueChanged<ProcessSample>? onOpenProcess;

  /// Opens the process list (from the processes tile).
  final VoidCallback? onOpenProcesses;

  /// Opens "What works on this computer" (e.g. why sensors are missing).
  final VoidCallback? onOpenCapabilities;

  /// The history on disk, for the longer time spans.
  final HistoryService? history;

  /// Where the chart time span is remembered.
  final AppSettings? settings;

  @override
  State<DashboardPage> createState() => DashboardPageState();
}

class DashboardPageState extends State<DashboardPage> {
  late final _gate = UpdateGate(
    widget.controller,
    clockMs: () => widget.controller.latest?.timestampMs,
  );

  @override
  void dispose() {
    _gate.dispose();
    _logFeed?.dispose();
    _chartPointMs.dispose();
    super.dispose();
  }

  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();

  /// The system log of the span shown, if there is a source.
  late final SystemLogFeed? _logFeed = switch (widget.systemLog) {
    final source? => SystemLogFeed(source)..filter = _settings.systemLogFilter,
    null => null,
  };

  /// The moment pointed at in any chart, for the system log.
  final _chartPointMs = ValueNotifier<int?>(null);

  /// The moment of the system log entry pointed at, marked in the charts.
  int? _logPointMs;

  /// The moment of the event list's entry under the mouse: its marker is
  /// drawn stronger in the charts, so it is clear which line it is.
  int? _eventPointMs;

  /// Keeps the status line calm (see [StatusTracker]).
  late final _status = StatusTracker(summarize: widget.summarizeStatus);

  /// What is shown below the key figures: the summary or one resource.
  late OverviewSection _section = _settings.overviewSection;

  /// Shows [section] below the key figures, and remembers it.
  void _setSection(OverviewSection section) {
    setState(() {
      _section = section;
      _settings.overviewSection = section;
      // A moment picked in a chart that is no longer shown.
      if (_selectedChart case final c? when !_shows(section, c)) {
        _clearMoment();
      }
    });
  }

  /// A tile's tap: its resource, or back to the summary when that is
  /// already shown.
  void _toggleSection(OverviewSection section) =>
      _setSection(_section == section ? OverviewSection.summary : section);

  /// The CPU clock's chart is shown under the CPU's. It's rarely needed,
  /// so by default the CPU chart only names the clock, and a click on it
  /// shows the chart.
  bool _clockShown = false;

  void _toggleClock() => setState(() {
    _clockShown = !_clockShown;
    if (!_clockShown && _selectedChart == OverviewChart.clock) _clearMoment();
  });
  late Duration _range = _ranges.contains(_settings.chartRange)
      ? _settings.chartRange!
      : chartRanges.first;

  HistoryService? get _history =>
      widget.history?.error == null ? widget.history : null;

  List<Duration> get _ranges => [
    ...chartRanges,
    if (_history != null) ...storedChartRanges,
  ];

  /// Whether the charts show the history on disk instead of memory.
  bool get _stored => storedChartRanges.contains(_range);

  /// The stored data shown, and the `(range, end)` last asked for.
  StoredWindow? _window;
  (Duration, int)? _requested;

  /// Stored processes at the selected moment; `null` while loading.
  List<HistoryProcess>? _storedTop;

  /// Stored processes at moments the pointer was over, by (moment, span
  /// read around it), for the charts' tooltips.
  final _hoverTops = <(int, int), List<HistoryProcess>>{};

  /// The moment being read for a tooltip, and the one the pointer is over
  /// now (read next): one read at a time, the latest wins.
  (int, int)? _hoverReading;
  (int, int)? _hoverWanted;

  /// The stored processes at [ms] for a tooltip; `null` while they are read
  /// (the tooltip is rebuilt once they are there).
  /// Disk traffic at [ms] that no process accounts for, if it is worth
  /// showing: at least 1 MB/s and a fifth of all traffic. Live, from the
  /// drives and process lists in memory; in a stored span, the stored drive
  /// total ([drives]) minus the stored processes ([top]).
  double? _unattributedDisk(
    int ms,
    List<ProcessContribution>? top, {
    required bool stored,
    required List<ChartPoint>? drives,
  }) {
    final double total;
    final double rest;
    if (stored) {
      if (top == null || drives == null) return null;
      final all = _valueAt(drives, ms);
      if (all == null) return null;
      total = all;
      rest = all - top.fold(0.0, (sum, c) => sum + c.value);
    } else {
      final r = controller.unattributedDiskAt(ms);
      if (r == null) return null;
      rest = r.toDouble();
      total = rest + (top ?? const []).fold(0.0, (sum, c) => sum + c.value);
    }
    return rest >= 1 << 20 && rest >= total / 5 ? rest : null;
  }

  /// CPU load at [ms] that the visible processes don't explain – protected
  /// system processes (Windows Update, the virus scanner) and short-lived
  /// ones – if it is worth showing: at least 5 points and a fifth of it.
  /// The mean of [points] (sorted by time) after [fromMs] up to [toMs],
  /// divided by [scale]; the point nearest [toMs] where none lies between.
  static double? _averageOver(
    List<ChartPoint> points,
    int fromMs,
    int toMs,
    double scale,
  ) {
    if (points.isEmpty) return null;
    var lo = 0, hi = points.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (points[mid].timestampMs <= fromMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    var sum = 0.0;
    var count = 0;
    for (var i = lo; i < points.length && points[i].timestampMs <= toMs; i++) {
      if (points[i].value.isNaN) continue;
      sum += points[i].value;
      count++;
    }
    if (count > 0) return sum / count / scale;
    final p = nearest(points, toMs, (p) => p.timestampMs);
    if (p == null || (p.timestampMs - toMs).abs() > toMs - fromMs) return null;
    return p.value / scale;
  }

  double? _unattributedCpu(
    int ms,
    List<ProcessContribution>? top, {
    required List<ChartPoint>? stored,
  }) {
    if (top == null) return null;
    final total = _valueAt(stored ?? controller.cpu, ms);
    if (total == null) return null;
    final rest = total - top.fold(0.0, (sum, c) => sum + c.value);
    return rest >= 5 && rest >= total / 5 ? rest : null;
  }

  List<HistoryProcess>? _storedTopAt(int ms) {
    final key = (
      ms,
      math.max(storedProcessStepMs, _span.inMilliseconds ~/ maxStoredPoints),
    );
    final known = _hoverTops[key];
    if (known != null) return known;
    _hoverWanted = key;
    if (_hoverReading == null) _readHoverTop(key);
    return null;
  }

  void _readHoverTop((int, int) key) {
    final history = _history;
    if (history == null) return;
    _hoverReading = key;
    unawaited(
      history
          .processesAt(key.$1, Duration(milliseconds: key.$2))
          .then((list) => list, onError: (Object _) => const <HistoryProcess>[])
          .then((list) {
            if (!mounted) return;
            if (_hoverTops.length >= 300) _hoverTops.clear();
            setState(() {
              _hoverTops[key] = list;
              _hoverReading = null;
            });
            final wanted = _hoverWanted;
            if (wanted != null && !_hoverTops.containsKey(wanted)) {
              _readHoverTop(wanted);
            }
          }),
    );
  }

  /// Right edge of the charts while paused; `null` means live.
  int? _endMs;

  /// Whether the pause came from picking a moment (a click in a chart or on
  /// an event) rather than from the pause button, the slider or a zoom:
  /// closing the moment's details then goes back to live, so the charts
  /// don't stand still once nothing is looked at any more.
  bool _pausedByMoment = false;

  /// Counts the times the charts stayed paused while the user may have
  /// stopped looking (a moment's details closed): the live button pulses
  /// again each time.
  int _pauseReminder = 0;

  /// Closes the selected moment; back to live if the pause came from it.
  void _clearMoment() {
    if (_selectedMs == null) return;
    _selectedMs = null;
    if (_pausedByMoment) {
      _pausedByMoment = false;
      _endMs = null;
      _zoom = null;
    } else if (_endMs != null) {
      _pauseReminder++;
    }
  }

  /// Right edge held while the mouse is over a chart (and not paused), so
  /// the data doesn't move away under the pointer; back to live when it
  /// leaves.
  int? _heldMs;

  /// The event track's row under the pointer: its events are pointed out
  /// in the charts.
  EventRow? _trackRow;

  /// Span zoomed into, shorter than [_range]; `null` shows the whole range.
  /// Only while paused.
  Duration? _zoom;

  /// The time span the charts show.
  Duration get _span => _zoom ?? _range;

  /// Moment the user clicked on, for the top-processes panel.
  int? _selectedMs;

  /// Which chart the moment was picked in; the details appear right below
  /// it, so the clicked chart doesn't move away from the pointer.
  OverviewChart? _selectedChart;

  /// Each chart's position, for the popover of its selected moment.
  final Map<OverviewChart, LayerLink> _links = {};

  /// Where the last click on a chart was, to open the popover there.
  PopoverAnchor? _anchor;

  /// The tooltip a click pinned, and in which chart: the details unfold
  /// from it.
  (OverviewChart, ChartTooltipPin)? _pin;

  /// Each chart's processes at a moment, as its tooltip lists them; for
  /// the details pinned in the tooltip's place.
  final _pinnedDetail =
      <
        OverviewChart,
        Widget? Function(int ms, _PinnedRows? pinned, bool hint)
      >{};

  /// Whether the details of a clicked moment float in a popover (wide
  /// windows) rather than open below the chart.
  bool _popoverLayout = false;

  /// The apps each stacked chart shows on their own, bottom first, so the
  /// next stack keeps them where it can (see [pickTopApps]).
  final _stackTop = <ProcessMetric, List<String>>{};

  /// The last stack drawn per chart, with what it was made from.
  final _chartStacks =
      <
        ProcessMetric,
        (AppStack, String?, bool, double, ChartStack, List<String>, int?, bool)
      >{};

  /// The total averaged over the window of each process list, for the
  /// apps it was made for (see `stackOf`'s `perList`).
  (AppStack, List<ChartPoint>)? _cpuPerList;

  /// The moment pointed at in a disk chart: the disk flow shows it.
  int? _flowHoverMs;

  /// The moment the disk flow stands still at while the mouse is on it, so
  /// its bands don't move away under the pointer.
  int? _flowHeldMs;

  /// The charts stand still because the mouse is on the disk flow (not on
  /// a chart): the status line says so.
  bool _heldByFlow = false;

  /// The mouse came onto the disk flow: it holds the moment it shows, the
  /// charts stand still with it (when live), and every chart marks it.
  void _holdFlow(int ms) {
    setState(() {
      _flowHeldMs = ms;
      if (_endMs == null && _heldMs == null) {
        _heldMs = controller.latest?.timestampMs;
        _heldByFlow = true;
      }
    });
    _chartPointMs.value = ms;
  }

  /// The mouse left the disk flow: back to what was shown before.
  void _releaseFlow() {
    setState(() {
      _flowHeldMs = null;
      if (_heldByFlow) _heldMs = null;
      _heldByFlow = false;
    });
    if (_flowHoverMs == null) _chartPointMs.value = null;
  }

  /// Closes the busiest processes of the selected moment. Returns whether
  /// there was one to close (for Escape).
  bool closeMoment() {
    if (_selectedMs == null) return false;
    setState(_clearMoment);
    return true;
  }

  MonitorController get controller => widget.controller;

  final _chartKeys = {for (final c in OverviewChart.values) c: GlobalKey()};

  /// Scrolls [chart] into view (for the tiles and the live panel). With
  /// [least], at once and only as far as needed to show it whole, so that
  /// what is around it stays: for the mini view, before the page shows.
  void showChart(OverviewChart chart, {bool least = false}) {
    if (!_shows(_section, chart)) _setSection(sectionOf(chart));
    // The page may only just have become visible: wait for its layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _chartKeys[chart]?.currentContext;
      if (target == null || !target.mounted) return;
      final box = target.findRenderObject();
      if (!least || box == null) {
        Scrollable.ensureVisible(
          target,
          duration: Motion.of(context, Motion.slow),
          curve: Curves.easeInOut,
          alignment: 0.05,
        );
        return;
      }
      final position = Scrollable.of(target).position;
      final viewport = RenderAbstractViewport.of(box);
      // At these offsets the chart's top or bottom edge meets the
      // viewport's.
      final top = viewport.getOffsetToReveal(box, 0).offset;
      final bottom = viewport.getOffsetToReveal(box, 1).offset;
      final to = bottom > top
          // Taller than the view: its top.
          ? top
          : position.pixels.clamp(bottom, top);
      final clamped = to.clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      // At once: this happens while the page isn't seen yet.
      position.jumpTo(clamped);
    });
  }

  /// Reads the window ending at `key.$2` from the history; a newer request
  /// supersedes it.
  Future<void> _load((Duration, int) key) async {
    final history = _history;
    if (history == null) return;
    final (range, endMs) = key;
    final fromMs = endMs - range.inMilliseconds;
    try {
      final (points, events, oldest, devices, apps) = await (
        history.points(fromMs, endMs, maxStoredPoints),
        history.events(fromMs, endMs),
        history.oldestMs(),
        // An older database has no devices: the charts fall back to one
        // line per resource.
        history
            .devices(fromMs, endMs, maxStoredPoints)
            .catchError((Object _) => <HistoryDeviceSeries>[]),
        // Without the apps, the charts show the totals only.
        history
            .appPoints(fromMs, endMs, maxStoredPoints)
            .catchError((Object _) => <HistoryAppPoints>[]),
      ).wait;
      if (!mounted || _requested != key) return;
      setState(
        () => _window = StoredWindow(
          fromMs: fromMs,
          toMs: endMs,
          points: points,
          events: events,
          oldestMs: oldest,
          devices: devices,
          apps: apps,
        ),
      );
    } catch (_) {
      // Keep showing what was there; the next refresh tries again.
    }
  }

  /// Exports what [chart] (titled [title]) shows from [fromMs] to [toMs]:
  /// live from memory, a stored span read again from the history at full
  /// resolution (the chart itself shows about one point per pixel).
  Future<void> _exportChart(
    OverviewChart chart,
    String title,
    int fromMs,
    int toMs,
  ) {
    final history = _stored ? _history : null;
    return showChartExportDialog(
      context,
      title: title,
      chart: chartExportName(chart).replaceAll('_', '-'),
      from: DateTime.fromMillisecondsSinceEpoch(fromMs),
      to: DateTime.fromMillisecondsSinceEpoch(toMs),
      table: () async {
        final window = history == null
            ? null
            : await readExportWindow(history, fromMs: fromMs, toMs: toMs);
        return ExportTable.ofChart(
          chartExportName(chart),
          chartExportSeries(
            chart,
            controller: controller,
            fromMs: fromMs,
            toMs: toMs,
            window: window,
          ),
          fromMs: fromMs,
          toMs: toMs,
          exportedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
      },
    );
  }

  /// Selects a moment in [chart]; for stored spans, loads its processes.
  void _select(int ms, OverviewChart chart) {
    setState(() {
      // A click while holding pins the view: it stays when the mouse leaves.
      if (_endMs == null && _heldMs != null) {
        _endMs = _heldMs;
        _pausedByMoment = true;
      }
      _selectedMs = ms;
      _selectedChart = chart;
      _storedTop = null;
    });
    final history = _history;
    if (!_stored || history == null) return;
    final span = math.max(
      storedProcessStepMs,
      _span.inMilliseconds ~/ maxStoredPoints,
    );
    unawaited(
      history
          .processesAt(ms, Duration(milliseconds: span))
          .then((list) {
            if (mounted && _selectedMs == ms) {
              setState(() => _storedTop = list);
            }
          })
          .catchError((Object _) {
            if (mounted && _selectedMs == ms) {
              setState(() => _storedTop = const []);
            }
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Redraw only as often as the charts visibly move, and not while
    // another page is shown.
    _gate
      ..minInterval = redrawInterval(_span)
      ..visible = TickerMode.valuesOf(context).enabled;
    return ListenableBuilder(
      // The settings too: the line style applies at once.
      // The settings too: the line style applies at once; and the
      // highlighted app.
      listenable: Listenable.merge([
        _gate,
        _settings,
        controller.focusedApp,
        controller.hoveredApp,
        controller.markedApps,
      ]),
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _pressureTile(BuildContext context, _TileData data) {
    final latest = data.sample;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final windows = Theme.of(context).platform == TargetPlatform.windows;
    final pressure = data.pressure;
    final (tone, label, hint) = switch (pressure) {
      MemoryPressure.relaxed => (
        Tone.good,
        l10n.pressureRelaxed,
        l10n.pressureRelaxedHint,
      ),
      MemoryPressure.tight => (
        Tone.warning,
        l10n.pressureTight,
        l10n.pressureTightHint,
      ),
      MemoryPressure.swapping => (
        Tone.critical,
        l10n.pressureSwapping,
        l10n.pressureSwappingHint,
      ),
    };
    // Keep number and unit together when the narrow tile wraps.
    String bytes(int b) => formatBytes(b, locale).replaceAll(' ', '\u00a0');
    final swap = latest.swapTotalBytes <= 0
        ? (windows ? l10n.noPageFile : l10n.noSwap)
        : (windows ? l10n.pageFileUsage : l10n.swapUsage)(
            bytes(latest.swapUsedBytes),
            bytes(latest.swapTotalBytes),
          );
    final paging = data.paging;
    final commitUsed = paging?.commitUsedBytes;
    final commitLimit = paging?.commitLimitBytes;
    final hasCommit = commitUsed != null && commitLimit != null;
    return _StatTile(
      key: const Key('stat-pressure'),
      label: l10n.memoryPressure,
      value: label,
      valueIcon: Icon(
        ToneColors.icon(tone),
        size: 20,
        color: ToneColors.of(context, tone),
      ),
      compact: true,
      detail: [
        swap,
        if (hasCommit) l10n.commitUsage(bytes(commitUsed), bytes(commitLimit)),
      ].join('\n'),
      tooltip: hasCommit ? '$hint\n\n${l10n.commitHint}' : hint,
      at: _tileAt(context, data),
      selected: _section == OverviewSection.pressure,
      onTap: () => _toggleSection(OverviewSection.pressure),
    );
  }

  /// The answer to "what is going on?" in one line, with a traffic light:
  /// live, from the last two seconds (decided at most once a second, with
  /// hysteresis in the core); while paused, about the moment picked or the
  /// span shown.
  Widget _statusHeadline(
    BuildContext context, {
    required StatusSpan span,
    required bool stored,
    required StoredWindow? window,
    required String Function(int ms) clock,
  }) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final StatusSummary summary;
    if (span is LiveSpan) {
      summary = _status.live(
        controller.latest?.timestampMs ?? 0,
        () => memoryReadings(controller, span),
      );
    } else if (stored) {
      summary = _status.past(
        (span, identityHashCode(window), identityHashCode(_storedTop)),
        () => window == null
            ? emptyStatusReadings(span)
            : storedReadings(window, span, processes: _storedTop),
      );
    } else {
      summary = _status.past((
        span,
        controller.events.length,
      ), () => memoryReadings(controller, span));
    }
    final past = span is! LiveSpan;
    final text = statusText(
      l10n,
      locale,
      summary,
      past: past,
      clock: clock,
      driveName: (name) => driveLabel(
        l10n,
        controller.lastDrive(name) ??
            DriveSample(
              name: name,
              activePercent: 0,
              readBytesPerSec: 0,
              writeBytesPerSec: 0,
            ),
      ),
    );
    // The first program named, if it still runs (a pid is only the same
    // process with the same name).
    ProcessSample? open;
    for (final c in summary.causes) {
      final w = c.culprit;
      if (w == null) continue;
      for (final p in controller.processes.value ?? const <ProcessSample>[]) {
        if (p.pid == w.pid && p.name == w.name) {
          open = p;
          break;
        }
      }
      break;
    }
    final onOpen = widget.onOpenProcess;
    return StatusHeadline(
      level: summary.level,
      line: text.line,
      full: text.full,
      detail: switch (span) {
        MomentSpan(:final ms) => l10n.statusAtMoment(clock(ms)),
        RangeSpan(:final fromMs, :final toMs) => l10n.statusInRange(
          clock(fromMs),
          clock(toMs),
        ),
        LiveSpan() => switch (summary.level) {
          StatusLevel.calm => l10n.statusCalmDetail,
          StatusLevel.busy => l10n.statusExplainBusy,
          StatusLevel.strained => l10n.statusExplainStrained,
        },
      },
      openLabel: open == null ? null : l10n.statusOpenProcess(open.name),
      onOpen: open == null || onOpen == null ? null : () => onOpen(open!),
    );
  }

  Widget _networkTile(BuildContext context, _TileData data) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final adapters = data.networks;
    String rate(int v) => l10n.perSecond(formatBytes(v, locale));
    final total = adapters == null ? null : NetworkPoint.of(0, adapters);
    return _StatTile(
      key: const Key('stat-network'),
      label: l10n.network,
      value: total == null ? '–' : rate(total.totalBytesPerSec),
      color: colors.network,
      spark: controller.networkChart,
      detail: switch (adapters) {
        null => null,
        [] => l10n.noNetworkAdapters,
        _ =>
          '${l10n.networkDown(rate(total!.receivedBytesPerSec))}\n'
              '${l10n.networkUp(rate(total.sentBytesPerSec))}',
      },
      at: _tileAt(context, data),
      selected: _section == OverviewSection.network,
      onTap: () => _toggleSection(OverviewSection.network),
    );
  }

  Widget _gpuTile(BuildContext context, _TileData data) {
    final gpus = data.gpus;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final usage = gpus == null ? null : GpuPoint.of(0, gpus)?.percent;
    // VRAM of the card with the most of it (the discrete one, if any).
    GpuSample? primary;
    for (final g in gpus ?? const <GpuSample>[]) {
      if ((g.dedicatedTotalBytes ?? -1) >
          (primary?.dedicatedTotalBytes ?? -1)) {
        primary = g;
      }
    }
    final used = primary?.dedicatedUsedBytes;
    final total = primary?.dedicatedTotalBytes;
    return _StatTile(
      key: const Key('stat-gpu'),
      label: l10n.gpu,
      value: usage == null ? '–' : formatPercent(usage, locale),
      color: ChartColors.of(context).gpu,
      spark: controller.gpuChart,
      sparkMax: 100,
      detail: used != null && total != null
          ? l10n.gpuVram(formatBytes(used, locale), formatBytes(total, locale))
          : gpus != null && usage == null
          ? l10n.gpuNoEngineData
          : null,
      tooltip: l10n.gpuUsageHint,
      at: _tileAt(context, data),
      selected: _section == OverviewSection.gpu,
      onTap: () => _toggleSection(OverviewSection.gpu),
    );
  }

  Widget _sensorTile(BuildContext context, _TileData data) {
    final sensors = data.sensors!;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final (value, detail) = sensorTileText(l10n, sensors, locale);
    // The sparkline follows the value: temperature, else clock, else
    // battery, else fans.
    final (spark, sparkMax) = sensors.temperatures.isNotEmpty
        ? (controller.temperatureChart, null)
        : sensors.cpuClock != null
        ? (controller.clockChart, null)
        : sensors.batteries.isNotEmpty
        ? (controller.batteryChart, 100.0)
        : (controller.fanChart, null);
    return _StatTile(
      key: const Key('stat-sensors'),
      label: l10n.sensors,
      value: value,
      detail: detail,
      color: ChartColors.of(context).sensors,
      spark: spark,
      sparkMax: sparkMax,
      tooltip: l10n.sensorsHint,
      at: _tileAt(context, data),
      selected: _section == OverviewSection.sensors,
      onTap: () => _toggleSection(OverviewSection.sensors),
    );
  }

  /// The moment a tile shows, for its heading; `null` while live.
  ({int ms, String time, bool byMouse})? _tileAt(
    BuildContext context,
    _TileData data,
  ) {
    final ms = data.atMs;
    if (ms == null) return null;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return (ms: ms, time: formatClockTime(ms, locale), byMouse: data.byMouse);
  }

  /// Pauses the charts at the newest sample, or goes back to live.
  void togglePause() {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    setState(() {
      _endMs = _endMs == null ? (_heldMs ?? newest) : null;
      _zoom = null;
      _pausedByMoment = false;
    });
  }

  /// Shows the span from [fromMs] to [toMs] (at least [minZoomSpan]);
  /// pauses the charts. A span as long as the range shows the whole range.
  void _zoomTo(int fromMs, int toMs) {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    final full = _range.inMilliseconds;
    final mid = fromMs + (toMs - fromMs) ~/ 2;
    final span = (toMs - fromMs).clamp(minZoomSpan.inMilliseconds, full);
    setState(() {
      _zoom = span >= full ? null : Duration(milliseconds: span);
      _endMs = math.min(newest, mid + span ~/ 2);
      _pausedByMoment = false;
    });
  }

  /// Zooms by [factor] around [anchorMs], keeping it under the pointer.
  void _zoomAt(int anchorMs, double factor) {
    final newest = controller.latest?.timestampMs;
    if (newest == null) return;
    final end = _endMs ?? _heldMs ?? newest;
    final from = end - _span.inMilliseconds;
    final newFrom = anchorMs - ((anchorMs - from) * factor).round();
    final newTo = anchorMs + ((end - anchorMs) * factor).round();
    if (newTo - newFrom >= _range.inMilliseconds) {
      // Zoomed out fully: the whole span chosen above, live again, as
      // zooming out means "show me the overview".
      if (_zoom != null) {
        setState(() {
          _zoom = null;
          _endMs = null;
          _pausedByMoment = false;
        });
      }
      return;
    }
    _zoomTo(newFrom, newTo);
  }

  /// Leaves the zoom, keeping the middle of the zoomed span in view.
  void _resetZoom() {
    final zoom = _zoom;
    final end = _endMs;
    final newest = controller.latest?.timestampMs;
    if (zoom == null || newest == null) return;
    if (end == null) {
      // Live and zoomed: the whole span, still live.
      setState(() => _zoom = null);
      return;
    }
    setState(() {
      _zoom = null;
      _endMs = math.min(
        newest,
        end - zoom.inMilliseconds ~/ 2 + _range.inMilliseconds ~/ 2,
      );
    });
  }

  /// Moves the charts along time by [deltaMs] (negative goes back), within
  /// the history kept; they stand still there. Moved up to now again, they
  /// go back to live (unless zoomed in, which only stands still). Returns
  /// whether they moved.
  bool _panBy(int deltaMs) {
    final newest = controller.latest?.timestampMs;
    if (newest == null || deltaMs == 0 || controller.samples.isEmpty) {
      return false;
    }
    final span = _span.inMilliseconds;
    final oldest = _stored
        ? (_window?.oldestMs ?? newest - span)
        : controller.samples.first.timestampMs;
    final first = math.min(oldest + span, newest);
    final end = (_endMs ?? _heldMs ?? newest).clamp(first, newest);
    final to = (end + deltaMs).clamp(first, newest);
    if (to == end) return false;
    setState(() {
      _pausedByMoment = false;
      // At now: live again, zoomed in or not (a zoomed view then follows
      // now at its zoom).
      if (to == newest) {
        _endMs = null;
        // Still on the chart: held at now.
        if (_heldMs != null) _heldMs = newest;
      } else {
        _endMs = to;
      }
    });
    return true;
  }

  /// The disk flow at [atMs] from the process lists and drive readings in
  /// memory, or now where there is no moment or it is no longer kept.
  Widget _diskFlowCard({
    required List<DriveSample> drives,
    required List<ProcessSample> processes,
    required int? atMs,
    required String Function(int ms) time,
    required ValueChanged<int> onOpenProcess,
  }) {
    final at = atMs == null ? null : controller.processHistory.diskAt(atMs);
    // The list covering a moment is the first taken after it; for a moment
    // older than the lists kept, or newer than the newest, there is none.
    final past =
        at != null && atMs! > at.fromMs - 1000 && atMs <= at.toMs + 5000
        ? at
        : null;
    final pastDrives = past == null
        ? null
        : drivesOver(controller.drive, past.fromMs, past.toMs);
    final shown = past != null && pastDrives != null ? past : null;
    final shownDrives = pastDrives ?? drives;
    // Live: the span of the newest process list.
    final toMs = shown?.toMs ?? controller.latest?.timestampMs ?? 0;
    final fromMs = shown?.fromMs ?? toMs - 1000;
    // What the per-process counters leave out of the drives' traffic: on
    // Windows without the disk events, all paging I/O and the reads of the
    // storage analysis (through the file cache); on Linux, writes to swap.
    final allIo = controller.processDiskAllIo.value;
    final windows = defaultTargetPlatform == TargetPlatform.windows;
    final paging = pagingOver(controller.paging, fromMs, toMs);
    final pagingRead = windows && allIo ? paging?.read ?? 0.0 : 0.0;
    final pagingWrite =
        (windows && allIo) || defaultTargetPlatform == TargetPlatform.linux
        ? paging?.write ?? 0.0
        : 0.0;
    final scanRoot = shown == null
        ? ownScans.running
        : ownScans.rootDuring(fromMs, toMs);
    final OwnScan? ownScan = scanRoot == null
        ? null
        : (
            drive: driveOfPath(scanRoot, [for (final d in shownDrives) d.name]),
            measured: !(windows && allIo),
          );
    return DiskFlowCard(
      flow: shown != null
          ? diskFlowOf(
              drives: shownDrives,
              processes: shown.processes,
              pagingRead: pagingRead,
              pagingWrite: pagingWrite,
              ownScan: ownScan,
            )
          : diskFlow(
              drives: drives,
              processes: processes,
              pagingRead: pagingRead,
              pagingWrite: pagingWrite,
              ownScan: ownScan,
            ),
      time: shown != null ? time(shown.toMs) : null,
      onOpenProcess: onOpenProcess,
    );
  }

  Widget _buildBody(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final latest = controller.latest;
    final error = controller.error;

    if (error != null) return ErrorView(error: error);
    if (latest == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final stored = _stored;
    final window = stored ? _window : null;
    final newestMs = latest.timestampMs;
    final span = _span;
    final rangeMs = span.inMilliseconds;
    // Memory holds the last minutes; the history on disk goes further back.
    final oldestMs = stored
        ? (window?.oldestMs ?? newestMs - rangeMs)
        : controller.samples.first.timestampMs;
    final paused = _endMs != null;
    final held = !paused && _heldMs != null;
    // Labels show clock times while the view stands still.
    final live = !paused && !held;
    var endMs = (_endMs ?? _heldMs ?? newestMs).clamp(oldestMs, newestMs);
    if (stored) {
      // Ask the history again only when the window has moved by a span,
      // and at most every few seconds while live.
      final step = math.max(live ? 5000 : 1000, rangeMs ~/ maxStoredPoints);
      final readTo = endMs ~/ step * step;
      final key = (span, readTo);
      if (_requested != key) {
        _requested = key;
        WidgetsBinding.instance.addPostFrameCallback((_) => _load(key));
      }
      // While live, the charts still end now: the samples in memory carry
      // them on from where the history was read (see [tailed]). Standing
      // still, they end where the history was read.
      if (!live) endMs = readTo;
    }
    // A stored series carried on live from memory, so the charts scroll and
    // their marker shows the current reading at the sampling rate.
    final tailFrom = stored && live ? window?.toMs : null;
    StoredSeries? tailed(StoredSeries? history, List<ChartPoint> live) =>
        history == null || tailFrom == null
        ? history
        : withLiveTail(
            history,
            live,
            cutMs: tailFrom,
            spanMs: rangeMs ~/ maxStoredPoints,
          );
    // The newest reading of each chart's series, asked for on every sample
    // while live: long spans are rebuilt only about once a second (see
    // `redrawInterval`), but their marker and value follow every sample.
    ChartPoint? lastOf(List<ChartPoint> l) => l.isEmpty ? null : l.last;
    ChartPoint? Function()? newestOf(OverviewChart which) => !live
        ? null
        : switch (which) {
            OverviewChart.cpu => () => lastOf(controller.cpu),
            OverviewChart.memory => () => lastOf(controller.memory),
            OverviewChart.diskActive => () => lastOf(controller.driveChart),
            OverviewChart.disk => () => lastOf(controller.disk),
            OverviewChart.network => () => lastOf(controller.networkChart),
            OverviewChart.gpu => () => lastOf(controller.gpuChart),
            // Stored spans chart what was paged out only.
            OverviewChart.paging when stored => () {
              final p = controller.paging.lastOrNull;
              return p == null
                  ? null
                  : ChartPoint(p.timestampMs, p.outBytesPerSec.toDouble());
            },
            OverviewChart.paging => () => lastOf(controller.pagingChart),
            OverviewChart.swap => () => lastOf(controller.swap),
            OverviewChart.temperature => () => lastOf(
              controller.temperatureChart,
            ),
            OverviewChart.clock => () => lastOf(controller.clockChart),
            OverviewChart.fans => () => lastOf(controller.fanChart),
            OverviewChart.battery => () => lastOf(controller.batteryChart),
          };

    // Spans that reach back days show the weekday too.
    String clock(int ms) =>
        stored ? formatDayTime(ms, locale) : formatClockTime(ms, locale);
    final events = [
      for (final e
          in stored
              ? window?.events ?? const <MonitorEvent>[]
              : controller.events)
        if (e.timestampMs >= endMs - rangeMs && e.timestampMs <= endMs) e,
    ];
    // Programs starting and ending only show in the charts while their row
    // of the event track is pointed at: a build starts its compiler again
    // and again, and those markers would hide the data.
    final shown = _settings.eventsShown;
    final hovered = shown == EventsShown.off ? null : _trackRow;
    final highlighted = [
      for (final e in hovered?.events ?? const <MonitorEvent>[]) e.timestampMs,
      ?_logPointMs,
      ?_eventPointMs,
    ];
    final markers = shown == EventsShown.off
        ? const <int>[]
        : [
            for (final e in events)
              if (isImportantEvent(e.kind)) e.timestampMs,
            ...highlighted,
          ];
    final startLabel = live
        ? (_range.inDays >= 2
              ? l10n.daysAgo(_range.inDays)
              : _range.inHours >= 1
              ? l10n.hoursAgo(_range.inHours)
              : _range.inMinutes < 2
              ? l10n.secondsAgo(_range.inSeconds)
              : l10n.minutesAgo(_range.inMinutes))
        : clock(endMs - rangeMs);
    final endLabel = live ? l10n.now : clock(endMs);
    String markerLabel(int ms) => [
      for (final e in events)
        if (e.timestampMs == ms) eventText(l10n, locale, e),
    ].join('\n');
    String processValue(ProcessMetric metric, double v) => switch (metric) {
      ProcessMetric.cpu => formatPercentPrecise(v, locale),
      ProcessMetric.gpu => formatPercent(v, locale),
      ProcessMetric.memory ||
      ProcessMetric.swap => formatBytes(v.round(), locale),
      ProcessMetric.disk ||
      ProcessMetric.diskRead ||
      ProcessMetric.diskWrite ||
      ProcessMetric.netReceived ||
      ProcessMetric.netSent => l10n.perSecond(formatBytes(v.round(), locale)),
    };
    // The same for a list of [values]: one unit for all, that of the
    // largest, so the figures line up.
    String Function(double) processFormat(
      ProcessMetric metric,
      Iterable<double> values,
    ) => switch (metric) {
      ProcessMetric.cpu || ProcessMetric.gpu => (v) => processValue(metric, v),
      ProcessMetric.memory ||
      ProcessMetric.swap => bytesFormatFor(values, locale),
      ProcessMetric.disk ||
      ProcessMetric.diskRead ||
      ProcessMetric.diskWrite ||
      ProcessMetric.netReceived ||
      ProcessMetric.netSent => () {
        final bytes = bytesFormatFor(values, locale);
        return (double v) => l10n.perSecond(bytes(v));
      }(),
    };
    // Holds the view still while the mouse is over a chart.
    void hold(bool inside) => setState(
      () => _heldMs = inside ? controller.latest?.timestampMs : null,
    );

    // The app pointed at in a stacked chart, else the one chosen.
    final highlightedApp = controller.highlightedApp;
    final markedApps = controller.markedApps.value;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // How far a stack's moment may lie from the pointed-at one: live
    // process lists come about once a second; stored spans are at least a
    // minute apart where the history keeps minutes only.
    final stackTolerance = stored
        ? math.max(120000, 2 * rangeMs ~/ maxStoredPoints)
        : 5000;

    // [metric] per app for the span in view, in chart units ([scale]);
    // `null` where no app used any.
    //
    // With [total] (the chart's total line), the load no process accounts
    // for is stacked on top, so the areas reach the line.
    ChartStack? stackOf(
      ProcessMetric metric, {
      double scale = 1,
      List<ChartPoint>? total,
      bool scaleApps = true,
      void Function(List<ChartPoint> perList)? perList,
    }) {
      final previous = _stackTop[metric] ?? const <String>[];
      final apps = stored
          ? window?.appStack(metric, previous: previous) ?? AppStack.empty
          : controller.processHistory.appStack(
              metric,
              endMs - rangeMs,
              endMs,
              previous: previous,
            );
      if (apps.keys.isEmpty) return null;
      _stackTop[metric] = apps.keys;
      if (perList != null && total != null) {
        // The total averaged over the window each list covers (from the
        // list before it to its own time), so the line and the apps run at
        // the same pace: their sum is the line at every moment, and a
        // reading of the total between two lists can't make the areas
        // jitter. Worked out once per set of lists.
        final cached = _cpuPerList;
        final List<ChartPoint> averaged;
        if (cached != null && identical(cached.$1, apps)) {
          averaged = cached.$2;
        } else {
          final ts = apps.timestampsMs;
          averaged = [
            for (var i = 0; i < ts.length; i++)
              if (_averageOver(
                    total,
                    i == 0 ? ts[0] - 1000 : ts[i - 1],
                    ts[i],
                    1,
                  )
                  case final v?)
                ChartPoint(ts[i], v),
          ];
          _cpuPerList = (apps, averaged);
        }
        if (averaged.length < 2) return null;
        perList(averaged);
      }
      final shown = perList == null ? total : _cpuPerList?.$2;
      final cached = _chartStacks[metric];
      if (cached != null &&
          identical(cached.$1, apps) &&
          cached.$2 == highlightedApp &&
          identical(cached.$6, markedApps) &&
          cached.$7 == shown?.lastOrNull?.timestampMs &&
          cached.$8 == (perList != null) &&
          cached.$3 == dark &&
          cached.$4 == scale) {
        return cached.$5;
      }
      final stack = ChartStack.of(
        shown == null
            ? apps
            // Scaled to the line's total (as read on every tick, or
            // averaged per list), so the stack ends at the line instead of
            // being cut through by its spikes.
            : switch (apps.withUnattributed(
                (fromMs, toMs) => _averageOver(shown, fromMs, toMs, scale),
              )) {
                // Memory is read at the moment of each list: its rest stays
                // as it is, between two lists the areas hold.
                final rest when !scaleApps => rest,
                final rest => rest.scaledTo(
                  Int64List.fromList([for (final p in shown) p.timestampMs]),
                  [for (final p in shown) p.value / scale],
                ),
              },
        colorOf: (name) => ProcessColors.forName(name, dark: dark),
        otherColor: colors.textSecondary,
        unattributedColor: colors.textSecondary,
        scale: scale,
        highlighted: highlightedApp,
        marked: markedApps,
        tolerance: stackTolerance,
      );
      _chartStacks[metric] = (
        apps,
        highlightedApp,
        dark,
        scale,
        stack,
        markedApps,
        shown?.lastOrNull?.timestampMs,
        perList != null,
      );
      return stack;
    }

    void hoverApp(String? app) => controller.hoveredApp.value = app;

    // An app's dot in a process list, as its chart draws it: in its own
    // colour where the stack shows it on its own, grey where it is part
    // of "Other", and none where no chart stacks the metric (the colour
    // would stand for nothing).
    Widget? dotOf(ProcessMetric metric, String name) {
      final shown = _stackTop[metric];
      if (shown == null) return null;
      if (shown.any((n) => sameApp(n, name))) return ProcessSwatch(name: name);
      return ProcessSwatch(name: name, color: colors.textSecondary);
    }

    // The busiest processes by [metric] at [ms], as a chart's tooltip lists
    // them; `null` where no process list is kept for that moment.
    // What no listed process explains, per metric.
    String unattributedLabel(ProcessMetric metric) => switch (metric) {
      ProcessMetric.cpu => l10n.unattributedCpu,
      ProcessMetric.memory => l10n.unattributedMemory,
      _ => l10n.unattributedDisk,
    };
    String unattributedHint(ProcessMetric metric) => switch (metric) {
      ProcessMetric.cpu => l10n.unattributedCpuHint(platformOs),
      ProcessMetric.memory => l10n.unattributedMemoryHint(platformOs),
      _ => l10n.unattributedDiskHint,
    };

    Widget? processesAt(
      int ms,
      ProcessMetric metric, {
      _PinnedRows? pinned,
      bool hint = true,
    }) {
      final List<ProcessContribution>? top;
      if (stored) {
        final list = _storedTopAt(ms);
        top = list == null
            ? null
            : _topOf(list, metric, count: _HoverProcesses.all);
      } else {
        final found = controller.processHistory.topAt(
          ms,
          metric,
          count: _HoverProcesses.all,
        );
        // No process list near that moment (older than kept).
        if (found == null || (found.$1 - ms).abs() > 5000) {
          return null;
        }
        top = found.$2;
      }
      return _HoverProcesses(
        title: switch (metric) {
          ProcessMetric.memory => l10n.chartTooltipProcessesMemory,
          ProcessMetric.swap => l10n.chartTooltipProcessesSwap,
          _ => null,
        },
        top: top,
        focused: highlightedApp,
        format: (values) => processFormat(metric, values),
        dot: (name) => dotOf(metric, name),
        unattributed: switch (metric) {
          ProcessMetric.disk => _unattributedDisk(
            ms,
            top,
            stored: stored,
            drives: window?.disk.average,
          ),
          ProcessMetric.cpu => _unattributedCpu(
            ms,
            top,
            stored: stored ? window?.cpu.average : null,
          ),
          _ => null,
        },
        unattributedLabel: unattributedLabel(metric),
        unattributedHint: unattributedHint(metric),
        pinned: pinned,
        hint: hint,
      );
    }

    Widget chart(
      OverviewChart which,
      List<ChartPoint> points,
      Color color, {
      StoredSeries? history,
      bool autoScale = false,
      bool mirrored = false,
      double Function(double)? ceiling,
      String Function(double)? valueLabel,
      String Function(double)? axisLabel,
      String Function(ChartPoint)? tooltipValue,
      List<ChartTooltipRow> Function(int)? rows,
      List<ChartLine> lines = const [],
      ChartStack? stack,
      ChartStack? mirrorStack,
      List<ChartPoint>? stackTotal,
      Widget? Function(int ms, _PinnedRows? pinned, bool hint)? detail,
      ChartPoint? Function()? newest,
    }) {
      history = tailed(history, points);
      final format = valueLabel ?? (v) => formatPercent(v, locale);
      // The processes behind the chart, listed in its tooltip.
      final metric = switch (which) {
        OverviewChart.cpu => ProcessMetric.cpu,
        OverviewChart.memory => ProcessMetric.memory,
        OverviewChart.diskActive || OverviewChart.disk => ProcessMetric.disk,
        OverviewChart.gpu => ProcessMetric.gpu,
        OverviewChart.paging || OverviewChart.swap => ProcessMetric.swap,
        OverviewChart.network ||
        OverviewChart.temperature ||
        OverviewChart.clock ||
        OverviewChart.fans ||
        OverviewChart.battery => null,
      };
      // The highlighted app's share, from the process lists kept in memory
      // (live spans only: stored spans are averages over minutes).
      final focused = highlightedApp;
      final focusMetric = stored || focused == null
          ? null
          : switch (which) {
              OverviewChart.cpu => ProcessMetric.cpu,
              OverviewChart.memory => ProcessMetric.memory,
              OverviewChart.disk => ProcessMetric.disk,
              _ => null,
            };
      ChartLine? focus;
      if (focusMetric != null) {
        var series = controller.processHistory.seriesOfApp(
          focused!,
          focusMetric,
        );
        if (focusMetric == ProcessMetric.memory) {
          // The memory chart is in percent of the RAM.
          final total = latest.memoryTotalBytes;
          series = [
            for (final p in series)
              ChartPoint(p.timestampMs, total <= 0 ? 0 : p.value / total * 100),
          ];
        }
        focus = ChartLine(series, ProcessColors.of(context, focused));
      }
      // The processes in the tooltip; [pinned] once the tooltip is pinned.
      Widget? detailAt(int ms, [_PinnedRows? pinned, bool hint = true]) {
        if (detail != null) return detail(ms, pinned, hint);
        if (metric == null) return null;
        if (stack != null) {
          final i = stack.source.indexAt(ms, tolerance: stackTolerance);
          if (i == null) return null;
          // What the stored or listed processes don't explain: the
          // total line above the areas.
          final sum = stack.processTops[i];
          final total = nearest(
            stackTotal ?? const <ChartPoint>[],
            ms,
            (p) => p.timestampMs,
          )?.value;
          // Never below zero: where the processes add up to more than
          // the total (they are read a moment apart), nothing is left.
          final rest =
              stack.source.unattributed?[i] ??
              math.max(0.0, total == null ? 0.0 : total - sum);
          // Where the chart draws it as an area of its own, the tooltip
          // names it whenever it shows; else only where it is notable.
          final notable = stack.hasUnattributed
              ? rest > 0 &&
                    processValue(metric, rest) != processValue(metric, 0)
              : switch (metric) {
                  ProcessMetric.cpu => rest >= 5 && rest >= total! / 5,
                  ProcessMetric.disk => rest >= 1 << 20 && rest >= total! / 5,
                  _ => false,
                };
          return _StackDetail(
            layers: stack.source.layersAt(i),
            format: (v) => processValue(metric, v),
            formatFor: (values) => processFormat(metric, values),
            highlighted: highlightedApp,
            unattributed: notable ? rest : null,
            unattributedLabel: unattributedLabel(metric),
            pinned: pinned,
            hint: hint,
          );
        }
        return processesAt(ms, metric, pinned: pinned, hint: hint);
      }

      final hasDetail = metric != null || detail != null;
      if (hasDetail) _pinnedDetail[which] = detailAt;
      return LiveAreaChart(
        // The resource named above the time, as each cell beside the
        // tooltip names its own once pinned.
        tooltipTitle: switch (which) {
          OverviewChart.cpu => (l10n.cpu, colors.cpu),
          OverviewChart.memory => (l10n.memory, colors.memory),
          OverviewChart.diskActive ||
          OverviewChart.disk => (l10n.columnDisk, colors.disk),
          OverviewChart.network => (l10n.network, colors.network),
          OverviewChart.gpu => (l10n.gpu, colors.gpu),
          _ => null,
        },
        newest: newest ?? newestOf(which),
        newestTick: controller,
        lines: lines,
        focus: focus,
        stack: stack,
        mirrorStack: mirrorStack,
        onHoverApp: stack == null && mirrorStack == null ? null : hoverApp,
        points: history?.average ?? points,
        peaks: history?.peak ?? const [],
        window: span,
        endMs: endMs,
        color: color,
        lineStyle: _settings.chartLineStyle,
        autoScale: autoScale,
        mirrored: mirrored,
        ceiling: ceiling ?? niceCeiling,
        valueLabel: valueLabel,
        axisLabel: axisLabel,
        startLabel: startLabel,
        endLabel: endLabel,
        selectedMs: _selectedMs,
        markers: markers,
        highlightedMarkers: highlighted,
        // The moment pointed at in another chart or held in the disk flow.
        pointedMs: _chartPointMs,
        markerLabel: markerLabel,
        onSelect: (ms) => _select(ms, which),
        hoverDetail: hasDetail ? detailAt : null,
        onZoom: _zoomTo,
        onZoomAt: _zoomAt,
        onPan: _panBy,
        onMouseInside: hold,
        onHoverMoment: (ms) {
          _chartPointMs.value = ms;
          if (which == OverviewChart.disk ||
              which == OverviewChart.diskActive) {
            setState(() => _flowHoverMs = ms);
          }
        },
        // Wide windows: the details open where the tooltip was, as if it
        // stayed put and grew; and while they show, the chart's tooltip
        // doesn't run on beneath them.
        onPin: (pin) {
          final box = _chartKeys[which]?.currentContext?.findRenderObject();
          if (box is! RenderBox || !box.hasSize) return;
          _anchor = PopoverAnchor.inPlaceOf(
            _links[which] ??= LayerLink(),
            tooltip: pin.rect.shift(-box.localToGlobal(Offset.zero)),
            global: pin.rect,
            leftOfMoment: pin.leftOfMoment,
            screen: MediaQuery.sizeOf(context),
            width: _PinnedMoment.widthFor(pin),
          );
          _pin = (which, pin);
        },
        showTooltip:
            !_popoverLayout || _selectedMs == null || _selectedChart != which,
        tooltipRows: rows,
        // With a row per device, the table says the values: just the time.
        tooltipBuilder: (p) => [
          if (rows != null)
            clock(p.timestampMs)
          else if (history != null)
            l10n.tooltipAveragePeak(
              clock(p.timestampMs),
              format(p.value),
              format(_valueAt(history.peak, p.timestampMs) ?? p.value),
            )
          else
            l10n.tooltipValue(
              clock(p.timestampMs),
              tooltipValue?.call(p) ?? format(p.value),
            ),
        ].join('\n'),
      );
    }

    String rate(double v) => l10n.perSecond(formatBytes(v.round(), locale));

    // Processes still running, by pid; a pid is only the same process if
    // the name matches too (pids are reused).
    final running = {
      for (final p in controller.processes.value ?? const <ProcessSample>[])
        p.pid: p,
    };

    // A process in the pinned details: opens its details while it runs,
    // and highlights it in all charts.
    final pinnedRows = _PinnedRows(
      (name, pids, build, {dot}) {
        final process =
            [
              for (final pid in pids)
                if (running[pid] case final p? when sameApp(p.name, name)) p,
            ].firstOrNull ??
            // A stacked chart names apps only.
            (pids.isEmpty
                ? running.values.where((p) => sameApp(p.name, name)).firstOrNull
                : null);
        final open = widget.onOpenProcess;
        final focusedApp = controller.focusedApp.value;
        return _PinnedRow(
          key: ValueKey('pinned-row-$name'),
          name: name,
          pid: process?.pid,
          focused: focusedApp != null && sameApp(name, focusedApp),
          onFocus: () => controller.toggleFocus(name),
          // Pointing at a row highlights its area in the charts, as the
          // legend does; a click still opens the process.
          onHover: (inside) {
            if (inside) {
              hoverApp(name);
            } else if (controller.hoveredApp.value == name) {
              hoverApp(null);
            }
          },
          onOpen: open == null || process == null ? null : () => open(process),
          build: build,
          dot: dot,
        );
      },
      hint: l10n.pinnedHint,
      hover: (key, inside) {
        if (inside) {
          hoverApp(key);
        } else if (controller.hoveredApp.value == key) {
          hoverApp(null);
        }
      },
    );

    Widget? details(OverviewChart which, {bool floating = false}) {
      final selected = _selectedMs;
      if (selected == null || _selectedChart != which) return null;
      if (_pin case (final chart, final pin) when floating && chart == which) {
        final metric = switch (which) {
          OverviewChart.cpu => ProcessMetric.cpu,
          OverviewChart.memory => ProcessMetric.memory,
          OverviewChart.diskActive || OverviewChart.disk => ProcessMetric.disk,
          OverviewChart.gpu => ProcessMetric.gpu,
          OverviewChart.paging || OverviewChart.swap => ProcessMetric.swap,
          _ => null,
        };
        final windows = Theme.of(context).platform == TargetPlatform.windows;
        // Each resource's total at the moment, as its chart's tooltip
        // shows it.
        String? at(List<ChartPoint> points, String Function(double) format) {
          final p = nearest(points, selected, (p) => p.timestampMs);
          if (p == null || (p.timestampMs - selected).abs() > 5000) {
            return null;
          }
          return format(p.value);
        }

        final memoryBytes = latest.memoryTotalBytes;
        String? valueOf(ProcessMetric m) => switch (m) {
          ProcessMetric.cpu => at(
            window?.cpu.average ?? controller.cpu,
            (v) => formatPercent(v, locale),
          ),
          ProcessMetric.memory => at(
            window?.memory.average ?? controller.memory,
            (v) =>
                '${formatPercent(v, locale)} · '
                '${formatBytes((v / 100 * memoryBytes).round(), locale)}',
          ),
          ProcessMetric.disk => at(
            window?.diskActive.average ?? controller.driveChart,
            (v) => formatPercent(v, locale),
          ),
          ProcessMetric.swap => at(
            window?.swap.average ?? controller.swap,
            (v) => formatBytes(v.round(), locale),
          ),
          _ => null,
        };
        _PinnedSection section(
          ProcessMetric m,
          String title,
          Color color, {
          String? info,
        }) => (
          metric: m,
          title: title,
          color: color,
          value: valueOf(m),
          info: info,
          body:
              processesAt(selected, m, pinned: pinnedRows, hint: false) ??
              Text(
                l10n.noBusyProcesses,
                style: Theme.of(context).textTheme.bodySmall,
              ),
        );
        // A fixed grid: CPU and memory above, disk and what is not in the
        // RAM below, so memory and swap stand one above the other.
        final sections = [
          section(ProcessMetric.cpu, l10n.cpu, colors.cpu),
          section(ProcessMetric.memory, l10n.memory, colors.memory),
          section(ProcessMetric.disk, l10n.columnDisk, colors.disk),
          if (latest.swapTotalBytes > 0)
            section(
              ProcessMetric.swap,
              windows ? l10n.columnNotInRam : l10n.columnSwap,
              colors.memory,
              info: windows ? l10n.notInRamHint : l10n.swapColumnHint,
            ),
        ];
        return _PinnedMoment(
          pin: pin,
          left: _anchor?.left ?? false,
          up: _anchor?.up ?? false,
          clicked: metric,
          // The tooltip keeps what it listed, at the same place, now
          // clickable.
          detail: _pinnedDetail[which]?.call(selected, pinnedRows, true),
          sections: sections,
          onClose: () => setState(_clearMoment),
        );
      }
      final storedTop = _storedTop;
      return _TopProcessesCard(
        floating: floating,
        time: clock(selected),
        loading: stored && storedTop == null,
        // Added up per app, so a build's six compiler processes are one
        // row with their sum (design review M1).
        top: (metric) => groupByApp(
          stored
              ? _topOf(
                  storedTop ?? const [],
                  metric,
                  count: _HoverProcesses.all,
                )
              : controller.processHistory
                        .topAt(selected, metric, count: _HoverProcesses.all)
                        ?.$2 ??
                    const [],
        ),
        showSwap: latest.swapTotalBytes > 0,
        unattributedCpu: stored && storedTop == null
            ? null
            : _unattributedCpu(
                selected,
                stored
                    ? _topOf(
                        storedTop ?? const [],
                        ProcessMetric.cpu,
                        count: _HoverProcesses.all,
                      )
                    : controller.processHistory
                          .topAt(
                            selected,
                            ProcessMetric.cpu,
                            count: _HoverProcesses.all,
                          )
                          ?.$2,
                stored: stored ? window?.cpu.average : null,
              ),
        unattributedDisk: stored && storedTop == null
            ? null
            : _unattributedDisk(
                selected,
                stored
                    ? _topOf(
                        storedTop ?? const [],
                        ProcessMetric.disk,
                        count: _HoverProcesses.all,
                      )
                    : controller.processHistory
                          .topAt(
                            selected,
                            ProcessMetric.disk,
                            count: _HoverProcesses.all,
                          )
                          ?.$2,
                stored: stored,
                drives: window?.disk.average,
              ),
        running: running,
        focused: controller.focusedApp.value,
        onFocus: controller.toggleFocus,
        onOpen: widget.onOpenProcess,
        onClose: () => setState(_clearMoment),
      );
    }

    // In stored spans, each chart names its two lines.
    final legend = stored ? l10n.chartLegendHint : null;
    final drives = controller.latestDrives;
    final gpus = controller.latestGpus;
    final sensors = controller.latestSensors;
    final windows = Theme.of(context).platform == TargetPlatform.windows;
    final hasSwap = latest.swapTotalBytes > 0;
    // Events lead to the chart they are about.
    OverviewChart chartOf(MonitorEvent e) => switch (e.kind) {
      EventKind.swapping ||
      EventKind.swapGrew when hasSwap => OverviewChart.swap,
      EventKind.diskBusy when drives?.isNotEmpty ?? true =>
        OverviewChart.diskActive,
      _ => OverviewChart.cpu,
    };

    // Pause with the event in the middle (or at the newest data), and show
    // the busiest processes of that moment.
    void showEvent(MonitorEvent e) {
      final chart = chartOf(e);
      final end = math.min(newestMs, e.timestampMs + rangeMs ~/ 2);
      // The popover opens at the event's place in its chart (the plot
      // lies between the axis labels and a small right margin).
      final box = _chartKeys[chart]?.currentContext?.findRenderObject();
      final width = box is RenderBox && box.hasSize ? box.size.width : 600.0;
      const plotLeft = 86.0, plotRight = 22.0;
      final fraction = (e.timestampMs - (end - rangeMs)) / rangeMs;
      final x = plotLeft + (width - plotLeft - plotRight) * fraction;
      _anchor = PopoverAnchor(
        link: _links[chart] ??= LayerLink(),
        point: Offset(x, 60),
        left: fraction > 0.55,
      );
      setState(() {
        if (_endMs == null) _pausedByMoment = true;
        _endMs = end;
      });
      _select(e.timestampMs, chart);
      showChart(chart);
    }

    // The running process of a row, newest first: the same pid and name.
    ProcessSample? openable(EventRow row) {
      if (widget.onOpenProcess == null || stored) return null;
      for (final e in row.events.reversed) {
        final p = running[e.pid];
        if (p != null && p.name == e.process) return p;
      }
      return null;
    }

    // Each tile leads to its chart (or, for processes, to the list); they
    // show the moment the charts show, else now.
    List<Widget> tilesFor(_TileData data) {
      final latest = data.sample;
      final drives = data.drives;
      final gpus = data.gpus;
      final sensors = data.sensors;
      final busiestDrive = drives == null ? null : DrivePoint.of(0, drives);
      final at = _tileAt(context, data);
      return <Widget>[
        _StatTile(
          key: const Key('stat-cpu'),
          label: l10n.cpu,
          value: formatPercent(latest.cpuTotal, locale),
          detail: switch (sensors?.cpuClock) {
            final clock? when averageMhz(clock) != null =>
              '${l10n.logicalCoresCount(latest.cpuPerCore.length)} · '
                  '${formatMhz(averageMhz(clock)!, locale)}',
            _ => l10n.logicalCoresCount(latest.cpuPerCore.length),
          },
          color: colors.cpu,
          spark: controller.cpu,
          sparkMax: 100,
          at: at,
          selected: _section == OverviewSection.cpu,
          onTap: () => _toggleSection(OverviewSection.cpu),
        ),
        if (gpus?.isNotEmpty ?? true) _gpuTile(context, data),
        _StatTile(
          key: const Key('stat-memory'),
          label: l10n.memory,
          value: formatPercent(MonitorController.memoryPercent(latest), locale),
          detail: l10n.memoryUsedOfTotal(
            formatBytes(latest.memoryUsedBytes, locale),
            formatBytes(latest.memoryTotalBytes, locale),
          ),
          color: colors.memory,
          spark: controller.memory,
          sparkMax: 100,
          at: at,
          selected: _section == OverviewSection.memory,
          onTap: () => _toggleSection(OverviewSection.memory),
        ),
        _networkTile(context, data),
        if (drives?.isNotEmpty ?? true)
          _StatTile(
            key: const Key('stat-disk'),
            label: l10n.disk,
            value: busiestDrive == null
                ? '–'
                : formatPercent(busiestDrive.activePercent, locale),
            detail: switch (busiestDrive?.busiest) {
              final d? => driveLabel(l10n, d),
              null => drives == null ? null : l10n.drivesIdle,
            },
            color: colors.disk,
            spark: controller.driveChart,
            sparkMax: 100,
            tooltip: l10n.diskActiveHint,
            at: at,
            selected: _section == OverviewSection.disk,
            onTap: () => _toggleSection(OverviewSection.disk),
          ),
        _pressureTile(context, data),
        // The clock is in the CPU's tile; this one only for temperatures,
        // fans or a battery.
        if (sensors != null &&
            (sensors.temperatures.isNotEmpty ||
                sensors.fans.isNotEmpty ||
                sensors.batteries.isNotEmpty))
          _sensorTile(context, data),
        _StatTile(
          key: const Key('stat-processes'),
          label: l10n.processes,
          value: '${latest.processCount}',
          at: at,
          onTap: widget.onOpenProcesses,
        ),
      ];
    }

    // The value at the right edge of the charts, for their headers.
    String? current(
      List<ChartPoint> live,
      StoredSeries? history,
      String Function(double) format,
    ) {
      final points = tailed(history, live)?.average ?? live;
      for (final p in points.reversed) {
        if (p.timestampMs <= endMs) return format(p.value);
      }
      return null;
    }

    // [current] with its format, so the header can follow the newest
    // sample between rebuilds (see [newestOf]).
    (String?, String Function(double))? reading(
      List<ChartPoint> live,
      StoredSeries? history,
      String Function(double) format,
    ) => (current(live, history, format), format);

    String percent(double v) => formatPercent(v, locale);
    String bytes(double v) => formatBytes(v.round(), locale);

    // One line per device: the lines, the legend and a tooltip listing
    // each. Stored spans show each device's average, with its peak in the
    // tooltip.
    (List<ChartLine>, List<_DeviceEntry>, List<ChartTooltipRow> Function(int)?)
    devicesOf(
      List<DeviceSeries> series,
      Color base,
      String Function(String key) label,
      String Function(double) format, {
      String Function(String key)? tooltip,
    }) {
      if (series.isEmpty) return (const [], const [], null);
      // A device without a point this close to the right edge was
      // unplugged (stored spans: a few of their spans).
      // Stored spans hold one-minute summaries, so the newest can be
      // a couple of minutes old.
      final goneAfter = stored
          ? math.max(150000, 3 * rangeMs ~/ maxStoredPoints)
          : 5000;
      final lines = <ChartLine>[];
      final entries = <_DeviceEntry>[];
      for (final (i, s) in series.indexed) {
        final other = s.key == otherDevicesKey;
        final line = deviceLine(
          s.points,
          base,
          i,
          other: colors.textSecondary,
          isOther: other,
          dark: Theme.of(context).brightness == Brightness.dark,
        );
        // A device unplugged before the right edge says so, instead of
        // showing its last value as if it were current.
        final gone =
            s.points.isEmpty || s.points.last.timestampMs < endMs - goneAfter;
        lines.add(line);
        entries.add(
          _DeviceEntry(
            label(s.key),
            line,
            gone && !other
                ? l10n.deviceRemoved
                : current(s.points, null, format),
            tooltip: tooltip?.call(s.key),
            removed: gone && !other,
          ),
        );
      }
      if (series.length == 1) return (const [], entries, null);
      // A table for the tooltip: the busiest first, those that show as
      // zero left out, so the values that matter stand out (and stay in
      // view where the tooltip runs out of room).
      List<ChartTooltipRow> at(int ms) {
        final values = <(int, double, double?)>[
          for (final (i, s) in series.indexed)
            if (nearest(s.points, ms, (p) => p.timestampMs) case final p?
                when (p.timestampMs - ms).abs() <= goneAfter)
              (
                i,
                p.value,
                s.peaks == null
                    ? null
                    : nearest(s.peaks!, ms, (p) => p.timestampMs)?.value,
              ),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        final zero = format(0);
        bool idle((int, double, double?) v) =>
            format(v.$2) == zero && (v.$3 == null || format(v.$3!) == zero);
        return [
          for (final (i, value, peak) in values)
            if (!idle((i, value, peak)))
              ChartTooltipRow(
                entries[i].label,
                peak == null
                    ? format(value)
                    : l10n.valueWithPeak(format(value), format(peak)),
                line: lines[i],
              ),
        ];
      }

      return (lines, entries, at);
    }

    // Live from the controller; stored spans from the history on disk.
    final driveSeries = stored
        ? window?.drives ?? const <DeviceSeries>[]
        : controller.driveSeries;
    final adapterSeries = stored
        ? window?.adapters ?? const <DeviceSeries>[]
        : controller.networkSeries;
    final engineSeries = stored
        ? window?.gpuEngines ?? const <DeviceSeries>[]
        : controller.gpuEngineSeries;
    // What the stored series say about their device (a drive's model, a
    // GPU's name), for devices no longer connected.
    final storedLabels = {
      for (final s in [...driveSeries, ...engineSeries])
        if (s.label != null) s.key: s.label!,
    };
    String? modelOf(String key) =>
        controller.lastDrive(key)?.model ?? storedLabels[key];

    final (driveLines, driveEntries, driveTooltip) = devicesOf(
      driveSeries,
      colors.disk,
      (key) => key == otherDevicesKey
          ? l10n.otherDrives
          : driveLabel(
              l10n,
              controller.lastDrive(key) ??
                  DriveSample(
                    name: key,
                    model: storedLabels[key],
                    activePercent: 0,
                    readBytesPerSec: 0,
                    writeBytesPerSec: 0,
                  ),
            ),
      percent,
      tooltip: (key) => modelOf(key) ?? '',
    );
    var (networkLines, networkEntries, networkTooltip) = devicesOf(
      adapterSeries,
      colors.network,
      (key) => key == otherDevicesKey ? l10n.otherAdapters : key,
      rate,
    );
    // Download above the zero line, upload below it, each adapter in one
    // colour on both sides – so who sends and who receives shows at a
    // glance. History written before the two were stored apart keeps a
    // line per adapter of their sum.
    final directions = stored
        ? window?.adapterDirections ?? AdapterDirections.empty
        : controller.networkDirections;
    final mirrored = !directions.isEmpty;
    final uploadAbove = _settings.networkUploadAbove;
    // One chart per adapter, each with the sum of all behind it.
    final canSplit = directions.received.length > 1;
    final split = mirrored && canSplit && _settings.networkSplit;
    _MirroredAdapters mirroredAdapters({int? only}) => _mirroredAdapters(
      directions,
      colors: colors,
      dark: Theme.of(context).brightness == Brightness.dark,
      label: (key) => key == otherDevicesKey ? l10n.otherAdapters : key,
      rate: rate,
      endMs: endMs,
      goneAfter: stored
          ? math.max(150000, 3 * rangeMs ~/ maxStoredPoints)
          : 5000,
      removed: l10n.deviceRemoved,
      allAdapters: directions.hasVirtual
          ? l10n.networkPhysicalAdapters
          : l10n.networkAllAdapters,
      virtualHint: l10n.networkVirtualHint,
      withPeak: l10n.valueWithPeak,
      uploadAbove: uploadAbove,
      only: only,
    );
    if (mirrored) {
      (networkLines, networkEntries, networkTooltip) = mirroredAdapters();
    }
    final gpuIds = {for (final s in engineSeries) s.key.split('\u0000').first}
      ..remove('');
    final (
      gpuLines,
      gpuEntries,
      gpuTooltip,
    ) = devicesOf(engineSeries, colors.gpu, (key) {
      if (key == otherDevicesKey) return l10n.otherEngines;
      final [id, engine] = key.split('\u0000');
      final type = GpuEngineType.values
          .where((t) => t.name == engine)
          .firstOrNull;
      final label = type == null ? engine : gpuEngineLabel(l10n, type);
      // The card's name only where there are several.
      return gpuIds.length > 1
          ? '${controller.lastGpu(id)?.name ?? storedLabels[key] ?? id} · $label'
          : label;
    }, percent);
    // The titles say what is drawn: one line per device, or (history
    // written before devices were stored) the busiest or the sum.
    final perDrive = driveEntries.isNotEmpty;
    final perAdapter = networkEntries.length > 1;
    final perEngine = gpuEntries.isNotEmpty;

    // Sensors: live from the controller, stored spans from the history.
    final liveSensors = controller.latestSensors;
    final tempSeries = stored
        ? window?.temperatures ?? const <DeviceSeries>[]
        : controller.temperatureSeries;
    final fanSeries = stored
        ? window?.fans ?? const <DeviceSeries>[]
        : controller.fanSeries;
    final clockSeries = stored
        ? window?.clock ?? const <DeviceSeries>[]
        : controller.clockSeries;
    final batterySeries = stored
        ? window?.batteryCharge ?? const <DeviceSeries>[]
        : controller.batterySeries;
    final hasTemperatures =
        (liveSensors?.temperatures.isNotEmpty ?? false) ||
        tempSeries.isNotEmpty;
    final hasFans =
        (liveSensors?.fans.isNotEmpty ?? false) || fanSeries.isNotEmpty;
    final hasClock = liveSensors?.cpuClock != null || clockSeries.isNotEmpty;
    final hasBattery =
        (liveSensors?.batteries.isNotEmpty ?? false) ||
        batterySeries.isNotEmpty;
    // What the readings and the stored series say about a sensor (a
    // drive's model, a fan's label), also once it is gone.
    final sensorLabels = <String, String>{
      for (final s in [...tempSeries, ...fanSeries, ...batterySeries])
        if (s.label != null) s.key: s.label!,
      for (final t in liveSensors?.temperatures ?? const <TemperatureSample>[])
        if (t.model != null) temperatureKey(t.place, t.chip): t.model!,
      for (final f in liveSensors?.fans ?? const <FanSample>[])
        if (f.label.isNotEmpty) f.id: f.label,
      for (final b in liveSensors?.batteries ?? const <BatterySample>[])
        if (b.model != null) b.id: b.model!,
    };
    String celsius(double v) => formatCelsius(v, locale);
    String mhz(double v) => formatMhz(v, locale);
    String rpm(double v) => l10n.rpm(formatCount(v.round(), locale));
    final tempKeys = [for (final s in tempSeries) s.key];
    final (tempLines, tempEntries, tempTooltip) = devicesOf(
      tempSeries,
      colors.sensors,
      (key) => key == otherDevicesKey
          ? l10n.otherSensors
          : temperatureLabel(
              l10n,
              key,
              model: sensorLabels[key],
              keys: tempKeys,
            ),
      celsius,
    );
    final (fanLines, fanEntries, fanTooltip) = devicesOf(
      fanSeries,
      colors.sensors,
      (key) => key == otherDevicesKey
          ? l10n.otherSensors
          : fanLabel(l10n, key, label: sensorLabels[key] ?? ''),
      rpm,
    );
    final (clockLines, clockEntries, clockTooltip) = devicesOf(
      clockSeries,
      colors.sensors,
      (key) => key == clockFastestKey ? l10n.clockFastest : l10n.clockAverage,
      mhz,
    );
    final (batteryLines, batteryEntries, batteryTooltip) = devicesOf(
      batterySeries,
      colors.sensors,
      (key) => sensorLabels[key] ?? l10n.batteryTitle,
      percent,
    );
    // The history keeps what was paged out only, so a stored span is
    // carried on with that part of the samples in memory.
    final pagingLive = stored
        ? [
            for (final p in controller.paging)
              ChartPoint(p.timestampMs, p.outBytesPerSec.toDouble()),
          ]
        : controller.pagingChart;
    final storedClock = stored
        ? storedMaxOf([
            for (final s in clockSeries)
              if (s.key == clockAverageKey) s,
          ])
        : null;
    final storedBattery = stored
        ? storedMaxOf(batterySeries.take(1).toList())
        : null;

    // The apps behind CPU, memory, disk and GPU, stacked (section 2.6 of
    // the concept). Memory is drawn in percent of the RAM.
    final memoryTotal = latest.memoryTotalBytes;
    // Live with the apps shown, the line is averaged over the windows of
    // the process lists, like the apps below it; with the apps put away,
    // it is the total as read on every tick.
    var cpuLine = controller.cpu;
    final cpuStack = stackOf(
      ProcessMetric.cpu,
      total: window?.cpu.average ?? controller.cpu,
      perList: stored || !_settings.cpuByApp || _settings.cpuPerCore
          ? null
          : (averaged) => cpuLine = averaged,
    );
    final memoryStack = memoryTotal <= 0
        ? null
        : stackOf(
            ProcessMetric.memory,
            scale: 100 / memoryTotal,
            // What the processes' memory doesn't explain (the kernel,
            // drivers, compressed memory) as an area of its own, so the
            // areas reach the line.
            total: window?.memory.average ?? controller.memory,
            scaleApps: false,
          );
    final diskStack = stackOf(ProcessMetric.disk);
    final gpuStack = stackOf(ProcessMetric.gpu);

    // The apps' download and upload, stacked on either side of the network
    // chart's zero line with the same apps (those with the most traffic
    // both ways), in the chart's units: download up unless upload is.
    final (netReceivedApps, netSentApps) = stored
        ? window?.networkStacks(
                previous: _stackTop[ProcessMetric.netReceived] ?? const [],
              ) ??
              (AppStack.empty, AppStack.empty)
        : controller.processHistory.networkStacks(
            endMs - rangeMs,
            endMs,
            previous: _stackTop[ProcessMetric.netReceived] ?? const [],
          );
    final netKnown = stored
        ? !netReceivedApps.isEmpty || !netSentApps.isEmpty
        : controller.processHistory.knowsNetwork;
    if (netReceivedApps.keys.isNotEmpty) {
      _stackTop[ProcessMetric.netReceived] = netReceivedApps.keys;
    }
    ChartStack? netStackOf(ProcessMetric metric, AppStack apps, double scale) {
      if (apps.keys.isEmpty && apps.other.every((v) => v <= 0)) return null;
      final cached = _chartStacks[metric];
      if (cached != null &&
          identical(cached.$1, apps) &&
          cached.$2 == highlightedApp &&
          identical(cached.$6, markedApps) &&
          cached.$3 == dark &&
          cached.$4 == scale) {
        return cached.$5;
      }
      final stack = ChartStack.of(
        apps,
        colorOf: (name) => ProcessColors.forName(name, dark: dark),
        otherColor: colors.textSecondary,
        scale: scale,
        highlighted: highlightedApp,
        marked: markedApps,
        tolerance: stackTolerance,
      );
      _chartStacks[metric] = (
        apps,
        highlightedApp,
        dark,
        scale,
        stack,
        markedApps,
        null,
        false,
      );
      return stack;
    }

    final netUploadAbove = _settings.networkUploadAbove;
    final netReceivedStack = netStackOf(
      ProcessMetric.netReceived,
      netReceivedApps,
      netUploadAbove ? -1 : 1,
    );
    final netSentStack = netStackOf(
      ProcessMetric.netSent,
      netSentApps,
      netUploadAbove ? 1 : -1,
    );
    // The GPU chart keeps room for its apps where processes report GPU use,
    // so the legend doesn't come and go with the load.
    final gpuByApp =
        gpuStack != null ||
        (!stored &&
            (controller.processes.value?.any((p) => p.gpuPercent != null) ??
                false));

    Widget chartCard(
      OverviewChart which, {
      required String title,
      required Color color,
      required Widget chart,
      (String?, String Function(double))? value,
      String? tooltip,
      List<_DeviceEntry> devices = const [],
      Widget? action,
      bool fit = false,
      bool byApp = false,
      ChartStack? apps,
      bool appsShown = true,
      ValueChanged<bool>? onAppsShown,
      Widget? footer,
    }) => KeyedSubtree(
      key: _chartKeys[which],
      // Remembers where a click lands, so the moment's details open there.
      child: CompositedTransformTarget(
        link: _links[which] ??= LayerLink(),
        child: Listener(
          onPointerDown: (e) {
            _pin = null;
            _anchor = PopoverAnchor.at(
              _links[which]!,
              e,
              MediaQuery.sizeOf(context),
            );
          },
          child: _ChartCard(
            key: Key('chart-${which.name}'),
            action: action,
            onExport: () => _exportChart(which, title, endMs - rangeMs, endMs),
            fit: fit,
            title: title,
            // With a line per device, the legend names each one's value.
            value: devices.length > 1 ? null : value?.$1,
            liveValue: switch ((newestOf(which), value)) {
              (final newest?, (final text, final format)?)
                  when devices.length <= 1 =>
                () => switch (newest()) {
                  final p? => format(p.value),
                  null => text,
                },
              _ => null,
            },
            valueTick: controller,
            devices: devices,
            tooltip: tooltip,
            legend: legend,
            color: color,
            appLegend: byApp
                ? _AppLegend(
                    stack: apps,
                    highlighted: highlightedApp,
                    marked: markedApps,
                    stored: stored,
                    onHover: hoverApp,
                    onMark: controller.toggleMarked,
                    shown: appsShown,
                    onShown: onAppsShown,
                  )
                : null,
            footer: footer,
            child: chart,
          ),
        ),
      ),
    );

    final perCore = _settings.cpuPerCore;
    final cpuByApp = _settings.cpuByApp;
    // Where the total is read more often than the process lists, the
    // chart with the apps runs at the lists' pace: it says so.
    String? cpuAppsAveraged() {
      final samples = controller.samples;
      if (stored || !cpuByApp || samples.length < 2) return null;
      final sampleMs =
          samples.last.timestampMs - samples[samples.length - 2].timestampMs;
      final span = controller.processHistory.diskTotalAt(
        samples.last.timestampMs,
      );
      final listMs = span == null ? 1000 : span.toMs - span.fromMs;
      if (sampleMs <= 0 || listMs <= sampleMs * 3 / 2) return null;
      return l10n.cpuAppsAveragedHint;
    }

    // The charts in the order they're shown; paging last, as the memory
    // pressure tile already sums it up.
    final clockNow = hasClock
        ? current(controller.clockChart, storedClock, mhz)
        : null;
    final allCharts = <(OverviewChart, Widget)>[
      (
        OverviewChart.cpu,
        chartCard(
          OverviewChart.cpu,
          value: reading(cpuLine, window?.cpu, percent),
          title: l10n.cpuUsageTitle,
          tooltip: perCore && !stored ? null : cpuAppsAveraged(),
          color: colors.cpu,
          fit: perCore && !stored,
          byApp: !(perCore && !stored),
          apps: cpuStack,
          // The apps can be put away for the total line alone; the switch
          // sits in the legend's row, so the chart keeps its size.
          appsShown: cpuByApp,
          onAppsShown: (v) => setState(() => _settings.cpuByApp = v),
          action: _PerCoreSwitch(
            perCore: perCore,
            // Per core is kept for the live span only.
            enabled: !stored,
            onChanged: (v) => setState(() => _settings.cpuPerCore = v),
          ),
          chart: perCore && !stored
              ? CoreCharts(
                  samples: controller.samples,
                  window: span,
                  endMs: endMs,
                  color: colors.cpu,
                  onMouseInside: hold,
                  onZoom: _zoomTo,
                  onZoomAt: _zoomAt,
                  onPan: _panBy,
                )
              : chart(
                  OverviewChart.cpu,
                  cpuLine,
                  colors.cpu,
                  history: window?.cpu ?? (stored ? StoredSeries.empty : null),
                  stack: cpuByApp ? cpuStack : null,
                  stackTotal: cpuLine,
                  newest: identical(cpuLine, controller.cpu)
                      ? null
                      : () => cpuLine.last,
                ),
        ),
      ),
      (
        OverviewChart.memory,
        chartCard(
          OverviewChart.memory,
          value: reading(
            controller.memory,
            window?.memory,
            (v) => bytes(v / 100 * latest.memoryTotalBytes),
          ),
          title: l10n.memoryUsageTitle,
          color: colors.memory,
          byApp: true,
          apps: memoryStack,
          chart: chart(
            OverviewChart.memory,
            controller.memory,
            colors.memory,
            history: window?.memory ?? (stored ? StoredSeries.empty : null),
            stack: memoryStack,
            stackTotal: window?.memory.average ?? controller.memory,
            tooltipValue: (p) => formatBytes(
              (p.value / 100 * latest.memoryTotalBytes).round(),
              locale,
            ),
          ),
        ),
      ),
      if (drives?.isNotEmpty ?? true)
        (
          OverviewChart.diskActive,
          chartCard(
            OverviewChart.diskActive,
            value: reading(controller.driveChart, window?.diskActive, percent),
            title: perDrive
                ? l10n.diskActivePerDriveTitle
                : l10n.diskActiveTitle,
            tooltip: l10n.diskActiveHint,
            color: colors.disk,
            devices: driveEntries,
            chart: chart(
              OverviewChart.diskActive,
              controller.driveChart,
              colors.disk,
              lines: driveLines,
              rows: driveTooltip,
              history:
                  window?.diskActive ?? (stored ? StoredSeries.empty : null),
              tooltipValue: (p) => l10n.diskActiveTooltip(
                formatPercent(p.value, locale),
                switch (controller.driveAt(p.timestampMs)?.busiest) {
                  final d? => driveLabel(l10n, d),
                  null => l10n.drivesIdle,
                },
              ),
            ),
          ),
        ),
      (
        OverviewChart.disk,
        chartCard(
          OverviewChart.disk,
          value: reading(controller.disk, window?.disk, rate),
          title: l10n.diskActivityTitle,
          color: colors.disk,
          byApp: true,
          apps: diskStack,
          chart: chart(
            OverviewChart.disk,
            controller.disk,
            colors.disk,
            history: window?.disk ?? (stored ? StoredSeries.empty : null),
            stack: diskStack,
            stackTotal: window?.disk.average ?? controller.disk,
            autoScale: true,
            ceiling: niceBytesCeiling,
            valueLabel: rate,
            axisLabel: (v) =>
                l10n.perSecond(formatBytes(v.round(), locale, decimals: 0)),
          ),
        ),
      ),
      if (controller.latestNetworks?.isNotEmpty ?? true)
        (
          OverviewChart.network,
          () {
            // The apps' areas in the chart with all adapters; there the
            // adapters are lines over them, without their faint sum.
            final byApp = mirrored && !split && netKnown;
            final appsShown = byApp && netReceivedStack != null;
            Widget networkChart(
              List<ChartLine> lines,
              List<ChartTooltipRow> Function(int)? rows, {
              bool apps = false,
            }) => chart(
              OverviewChart.network,
              controller.networkChart,
              colors.network,
              lines: apps && appsShown
                  ? [
                      for (final l in lines)
                        if (!l.background)
                          ChartLine(l.points, l.color, dash: l.dash),
                    ]
                  : lines,
              rows: rows,
              stack: apps ? netReceivedStack : null,
              mirrorStack: apps ? netSentStack : null,
              detail: !apps
                  ? null
                  : (ms, pinned, hint) {
                      final at = trafficAt(
                        netReceivedApps,
                        netSentApps,
                        ms,
                        tolerance: stackTolerance,
                      );
                      if (at == null) return null;
                      return NetworkAppsDetail(
                        apps: at,
                        rate: rate,
                        highlighted: highlightedApp,
                        pinned: pinned == null
                            ? null
                            : (name, build) =>
                                  pinned.row(name, const [], build),
                        hint: !hint
                            ? null
                            : _hintLine(
                                pinned?.hint ?? l10n.chartTooltipClickHint,
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: AppTokens.of(context).muted,
                                ),
                                pinned,
                              ),
                      );
                    },
              history: window?.network ?? (stored ? StoredSeries.empty : null),
              autoScale: true,
              mirrored: mirrored,
              ceiling: niceBytesCeiling,
              valueLabel: rate,
              axisLabel: (v) {
                final r = l10n.perSecond(
                  formatBytes(v.abs().round(), locale, decimals: 0),
                );
                if (!mirrored || v == 0) return r;
                return (v > 0) != uploadAbove ? '↓ $r' : '↑ $r';
              },
              tooltipValue: (p) {
                final n = controller.networkAt(p.timestampMs);
                return n == null
                    ? rate(p.value)
                    : '${l10n.networkDown(rate(n.receivedBytesPerSec.toDouble()))}'
                          ' · ${l10n.networkUp(rate(n.sentBytesPerSec.toDouble()))}';
              },
            );
            return chartCard(
              OverviewChart.network,
              // As in the chart with all adapters, each adapter's legend
              // has the values; the switches don't move between the two.
              value: split
                  ? null
                  : reading(controller.networkChart, window?.network, rate),
              title: perAdapter
                  ? l10n.networkPerAdapterTitle
                  : l10n.networkTitle,
              color: colors.network,
              // Split, each chart names its adapter itself.
              devices: split ? const [] : networkEntries,
              fit: split,
              action: mirrored
                  ? _NetworkViewSwitch(
                      uploadAbove: uploadAbove,
                      split: split,
                      canSplit: canSplit,
                      onFlip: () => setState(
                        () => _settings.networkUploadAbove = !uploadAbove,
                      ),
                      onSplit: (v) =>
                          setState(() => _settings.networkSplit = v),
                    )
                  : null,
              byApp: byApp,
              apps: netReceivedStack ?? netSentStack,
              footer: !mirrored || split
                  ? null
                  : NetworkTotals(
                      apps: netKnown
                          ? trafficOf(
                              netReceivedApps,
                              netSentApps,
                              fromMs: endMs - rangeMs,
                              toMs: endMs,
                              forward: stored,
                            )
                          : const [],
                      adapters: directions.received.isEmpty
                          ? null
                          : AppTraffic(
                              null,
                              bytesOf(
                                directions.totalReceived,
                                fromMs: endMs - rangeMs,
                                toMs: endMs,
                                forward: stored,
                              ),
                              bytesOf(
                                directions.totalSent,
                                fromMs: endMs - rangeMs,
                                toMs: endMs,
                                forward: stored,
                              ),
                            ),
                      withoutVirtual: directions.hasVirtual,
                      highlighted: highlightedApp,
                      onHover: hoverApp,
                      unavailable: netKnown
                          ? null
                          : l10n.networkAppsUnavailable(platformOs),
                    ),
              // One chart per adapter in the room of the one with all, as
              // the CPU's charts per core: a grid that keeps the card's
              // height, so nothing below moves when switching.
              chart: split
                  ? LayoutBuilder(
                      key: const Key('network-split'),
                      builder: (context, box) {
                        final n = directions.received.length;
                        const gap = Space.md;
                        const runGap = Space.sm;
                        final columns = networkColumnsFor(n, box.maxWidth);
                        final rows = (n / columns).ceil();
                        final width =
                            (box.maxWidth - gap * (columns - 1)) / columns;
                        final chartHeight =
                            ((ChartHeight.of(context) -
                                        rows * (_DeviceLegend.height + 2) -
                                        (rows - 1) * runGap) /
                                    rows)
                                .clamp(56.0, 560.0);
                        return Wrap(
                          spacing: gap,
                          runSpacing: runGap,
                          children: [
                            for (var i = 0; i < n; i++)
                              if (mirroredAdapters(only: i) case (
                                final lines,
                                final entries,
                                final rows,
                              ))
                                SizedBox(
                                  key: Key('network-adapter-$i'),
                                  width: width,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _DeviceLegend(entries: entries),
                                      const SizedBox(height: 2),
                                      SizedBox(
                                        height: chartHeight,
                                        child: networkChart(lines, rows),
                                      ),
                                    ],
                                  ),
                                ),
                          ],
                        );
                      },
                    )
                  : networkChart(networkLines, networkTooltip, apps: byApp),
            );
          }(),
        ),
      if ((gpus?.isNotEmpty ?? true) &&
          (gpus?.any((g) => g.engines.isNotEmpty) ?? true))
        (
          OverviewChart.gpu,
          chartCard(
            OverviewChart.gpu,
            value: reading(controller.gpuChart, window?.gpu, percent),
            title: perEngine ? l10n.gpuPerEngineTitle : l10n.gpuUsageTitle,
            tooltip: l10n.gpuUsageHint,
            color: colors.gpu,
            devices: gpuEntries,
            byApp: gpuByApp,
            apps: gpuStack,
            chart: chart(
              OverviewChart.gpu,
              controller.gpuChart,
              colors.gpu,
              stack: gpuStack,
              lines: gpuLines,
              rows: gpuTooltip,
              history: window?.gpu ?? (stored ? StoredSeries.empty : null),
              tooltipValue: (p) {
                final percent = formatPercent(p.value, locale);
                final gpu = controller.gpuAt(p.timestampMs)?.busiest;
                final engine = gpu == null ? null : busiestEngine(gpu);
                return gpu == null || engine == null
                    ? '$percent · ${l10n.gpusIdle}'
                    : l10n.gpuTooltip(
                        percent,
                        gpu.name,
                        gpuEngineLabel(l10n, engine.engine),
                      );
              },
            ),
          ),
        ),
      if (controller.latestPaging == null ||
          controller.latestPaging!.pageOutBytesPerSec != null)
        (
          OverviewChart.paging,
          chartCard(
            OverviewChart.paging,
            value: reading(pagingLive, window?.paging, rate),
            title: l10n.pagingTitle,
            color: colors.memory,
            chart: chart(
              OverviewChart.paging,
              pagingLive,
              colors.memory,
              history: window?.paging ?? (stored ? StoredSeries.empty : null),
              autoScale: true,
              ceiling: niceBytesCeiling,
              valueLabel: rate,
              axisLabel: (v) =>
                  l10n.perSecond(formatBytes(v.round(), locale, decimals: 0)),
              tooltipValue: (p) {
                final paging = controller.pagingAt(p.timestampMs);
                return paging == null
                    ? rate(p.value)
                    : l10n.pagingTooltip(
                        rate(paging.outBytesPerSec.toDouble()),
                        rate(paging.inBytesPerSec.toDouble()),
                      );
              },
            ),
          ),
        ),
      if (hasSwap)
        (
          OverviewChart.swap,
          chartCard(
            OverviewChart.swap,
            value: reading(controller.swap, window?.swap, bytes),
            title: windows ? l10n.pageFileChartTitle : l10n.swapChartTitle,
            tooltip: windows ? l10n.pageFileChartHint : l10n.swapChartHint,
            color: colors.memory,
            chart: chart(
              OverviewChart.swap,
              controller.swap,
              colors.memory,
              history: window?.swap ?? (stored ? StoredSeries.empty : null),
              autoScale: true,
              ceiling: niceBytesCeiling,
              valueLabel: (v) => formatBytes(v.round(), locale),
              tooltipValue: (p) => l10n.swapTooltip(
                formatBytes(p.value.round(), locale),
                formatBytes(latest.swapTotalBytes, locale),
              ),
            ),
          ),
        ),
      if (hasTemperatures)
        (
          OverviewChart.temperature,
          chartCard(
            OverviewChart.temperature,
            value: reading(
              controller.temperatureChart,
              stored ? storedMaxOf(window?.temperatures ?? const []) : null,
              celsius,
            ),
            title: l10n.temperatureTitle,
            tooltip: l10n.temperatureHint,
            color: colors.sensors,
            devices: tempEntries,
            chart: chart(
              OverviewChart.temperature,
              controller.temperatureChart,
              colors.sensors,
              lines: tempLines,
              rows: tempTooltip,
              history: stored
                  ? storedMaxOf(window?.temperatures ?? const [])
                  : null,
              autoScale: true,
              valueLabel: celsius,
            ),
          ),
        ),
      if (hasClock && _clockShown)
        (
          OverviewChart.clock,
          chartCard(
            OverviewChart.clock,
            value: reading(controller.clockChart, storedClock, mhz),
            title: l10n.clockTitle,
            tooltip: l10n.clockHint,
            color: colors.sensors,
            devices: clockEntries,
            chart: chart(
              OverviewChart.clock,
              controller.clockChart,
              colors.sensors,
              lines: clockLines,
              rows: clockTooltip,
              history: storedClock,
              autoScale: true,
              valueLabel: mhz,
            ),
          ),
        ),
      if (hasFans)
        (
          OverviewChart.fans,
          chartCard(
            OverviewChart.fans,
            value: reading(
              controller.fanChart,
              stored ? storedMaxOf(window?.fans ?? const []) : null,
              rpm,
            ),
            title: l10n.fansTitle,
            tooltip: l10n.fansHint,
            color: colors.sensors,
            devices: fanEntries,
            chart: chart(
              OverviewChart.fans,
              controller.fanChart,
              colors.sensors,
              lines: fanLines,
              rows: fanTooltip,
              history: stored ? storedMaxOf(window?.fans ?? const []) : null,
              autoScale: true,
              // At least 1,000 RPM: a fan that stands still (most graphics
              // cards stop theirs at idle) would otherwise get an axis of
              // 0–1 RPM with "1 RPM" twice.
              ceiling: fanCeiling,
              valueLabel: rpm,
            ),
          ),
        ),
      if (hasBattery)
        (
          OverviewChart.battery,
          chartCard(
            OverviewChart.battery,
            value: reading(controller.batteryChart, storedBattery, percent),
            title: l10n.batteryTitle,
            tooltip: l10n.batteryHint,
            color: colors.sensors,
            devices: batteryEntries,
            chart: chart(
              OverviewChart.battery,
              controller.batteryChart,
              colors.sensors,
              lines: batteryLines,
              rows: batteryTooltip,
              history: storedBattery,
              tooltipValue: (p) {
                final b = controller
                    .sensorsAt(p.timestampMs)
                    ?.sensors
                    .batteries
                    .firstOrNull;
                return [
                  percent(p.value),
                  if (b != null) batteryStateLabel(l10n, b.state),
                  if (b != null) ?batteryPowerLabel(l10n, b, locale),
                ].join(' · ');
              },
            ),
          ),
        ),
    ];

    // The moment looked at while paused (as long as it is in memory), else
    // now.
    final shownSensors = paused
        ? controller.sensorsAt(endMs)?.sensors ?? sensors
        : sensors;
    // The devices with their resource.
    final devices = <Widget>[
      if (_section == OverviewSection.cpu &&
          CpuSensorsCard.hasAny(shownSensors))
        CpuSensorsCard(
          sensors: shownSensors,
          onOpenCapabilities: widget.onOpenCapabilities,
        ),
      if (drives case final drives?
          when drives.isNotEmpty && _section == OverviewSection.disk)
        _DrivesCard(drives: drives, color: colors.disk),
      if (gpus case final gpus?
          when gpus.isNotEmpty && _section == OverviewSection.gpu)
        // With the sensors of the same moment as its usage: now.
        _GpusCard(gpus: gpus, color: colors.gpu, sensors: sensors),
      if (_section == OverviewSection.sensors)
        SensorsCard(
          sensors: shownSensors,
          color: colors.sensors,
          onOpenCapabilities: widget.onOpenCapabilities,
          hasBattery: widget.hasBattery,
        ),
    ];

    // The system log of the span shown: beside the charts where the window
    // is wide enough, so both are in view at once; below them otherwise.
    final logFeed = _logFeed;
    Widget? logPanel({required bool fill}) => logFeed == null
        ? null
        : SystemLogPanel(
            feed: logFeed,
            fromMs: endMs - rangeMs,
            toMs: endMs,
            live: live,
            time: clock,
            pointedMs: _chartPointMs,
            // About a pixel column of the charts, at least a second.
            toleranceMs: math.max(1000, rangeMs ~/ 150),
            onPoint: (ms) => setState(() => _logPointMs = ms),
            onFilterChanged: (f) => setState(() {
              logFeed.filter = f;
              _settings.systemLogFilter = f;
            }),
            fill: fill,
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final logBeside =
            logFeed != null && constraints.maxWidth >= logBesideWidth;
        final width = logBeside
            ? constraints.maxWidth - logPanelWidth
            : constraints.maxWidth;
        // Wide windows show two charts side by side, so CPU, memory and
        // the drives fit on one screen.
        final columns = width >= twoColumnWidth ? 2 : 1;
        _popoverLayout = columns > 1;
        final rows = <Widget>[];
        // The summary shows CPU and memory; a resource all its charts.
        final charts = [
          for (final c in allCharts)
            if (_shows(_section, c.$1)) c,
        ];
        final summary = _section == OverviewSection.summary;
        // A resource whose charts are all there is to see (CPU, memory,
        // network): they share the window's height instead of staying
        // small. Disk and GPU keep room for their cards below.
        final chartRows = (charts.length / columns).ceil();
        final grow = switch (_section) {
          OverviewSection.cpu ||
          OverviewSection.memory ||
          OverviewSection.pressure ||
          OverviewSection.network => constraints.maxHeight.isFinite,
          _ => false,
        };
        final chartHeight = grow
            ? ((constraints.maxHeight - _aboveCharts) / math.max(1, chartRows) -
                      _cardChrome)
                  .clamp(ChartHeight.normal, 560.0)
            : ChartHeight.normal;
        for (var i = 0; i < charts.length;) {
          // The charts per core keep the width of the total, so the switch
          // between them stays under the pointer.
          final n = columns == 1 ? 1 : 2;
          final row = charts.sublist(i, math.min(i + n, charts.length));
          i += row.length;
          rows.add(const SizedBox(height: Space.lg));
          rows.add(
            ChartHeight(
              height: chartHeight,
              // A chart alone in its row takes the whole width.
              child: row.length == 1
                  ? row.single.$2
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: row[0].$2),
                        const SizedBox(width: Space.lg),
                        Expanded(
                          child: row.length > 1 ? row[1].$2 : const SizedBox(),
                        ),
                      ],
                    ),
            ),
          );
          // Narrow windows: details open below the row of the clicked
          // chart, so it stays put, and scroll into view. Wide windows
          // show them in a popover where the click was.
          for (final (which, _) in row) {
            if (columns > 1) break;
            if (details(which) case final card?) {
              rows
                ..add(const SizedBox(height: Space.sm))
                ..add(AppearIn(key: ValueKey(_selectedMs), child: card));
            }
          }
        }
        final page = ListView(
          padding: const EdgeInsets.all(Space.lg),
          // Builds every chart, so a tile can scroll to any of them.
          scrollCacheExtent: const ScrollCacheExtent.pixels(10000),
          children: [
            _statusHeadline(
              context,
              span: _selectedMs != null
                  ? MomentSpan(_selectedMs!)
                  : paused
                  ? RangeSpan(endMs - rangeMs, endMs)
                  : const LiveSpan(),
              stored: stored,
              window: window,
              clock: clock,
            ),
            const SizedBox(height: Space.md),
            // The tiles follow the moment pointed at in any chart, without
            // rebuilding the page.
            ValueListenableBuilder<int?>(
              valueListenable: _chartPointMs,
              builder: (context, pointed, _) {
                final atMs = pointed ?? _selectedMs ?? (paused ? endMs : null);
                final data =
                    (atMs == null
                        ? null
                        : _TileData.at(
                            controller,
                            atMs,
                            byMouse: pointed != null,
                          )) ??
                    _TileData.live(controller);
                final at = _tileAt(context, data);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _TileGrid(tiles: tilesFor(data)),
                    // Not live: one label on the grid's edge says when the
                    // values are from (over the edge, so nothing moves).
                    if (at != null)
                      Positioned(
                        top: -10,
                        right: Space.md,
                        child: _TilesAt(at: at),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: Space.lg),
            _TimelineBar(
              ranges: _ranges,
              range: _range,
              onRange: (r) => setState(() {
                _range = r;
                _zoom = null;
                _settings.chartRange = r;
                // A moment picked in another span may not be in this one.
                _clearMoment();
                if (!storedChartRanges.contains(r)) _window = null;
              }),
              live: !paused,
              pausedAt: paused ? clock(endMs) : null,
              held: held,
              heldAt: held ? clock(_heldMs!) : null,
              heldByFlow: _heldByFlow,
              zoomedTo: _zoom == null
                  ? null
                  : l10n.zoomedTo(clock(endMs - rangeMs), clock(endMs)),
              onResetZoom: _resetZoom,
              onTogglePause: togglePause,
              pauseReminder: _pauseReminder,
              focusedApp: controller.focusedApp.value,
              focusInCharts: !stored,
              onClearFocus: () => controller.toggleFocus(null),
              hintHidden: _settings.momentHintHidden,
              onHideHint: () =>
                  setState(() => _settings.momentHintHidden = true),
              // Always shown, so pausing doesn't shift the layout; dragging
              // it pauses and scrolls back through the stored history.
              slider: _TimelineSlider(
                label: l10n.timelineSliderLabel,
                start: clock(oldestMs),
                end: l10n.now,
                slider: Slider(
                  key: const Key('timeline-slider'),
                  min: (oldestMs + rangeMs).toDouble(),
                  max: math.max(oldestMs + rangeMs, newestMs).toDouble(),
                  value: endMs
                      .clamp(
                        oldestMs + rangeMs,
                        math.max(oldestMs + rangeMs, newestMs),
                      )
                      .toDouble(),
                  label: clock(endMs),
                  semanticFormatterCallback: (v) => clock(v.round()),
                  onChanged: newestMs - oldestMs <= rangeMs
                      ? null
                      : (v) => setState(() {
                          // Dragged to the right end: back to live, as "now"
                          // is what that end means.
                          final live =
                              v >=
                              newestMs - (newestMs - oldestMs - rangeMs) / 100;
                          _endMs = live ? null : v.round();
                          _pausedByMoment = false;
                          if (live) _zoom = null;
                        }),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            _SectionHeader(
              title: switch (_section) {
                OverviewSection.summary => l10n.overviewSummary,
                OverviewSection.cpu => l10n.cpu,
                OverviewSection.memory => l10n.memory,
                OverviewSection.pressure => l10n.memoryPressure,
                OverviewSection.disk => l10n.disk,
                OverviewSection.network => l10n.network,
                OverviewSection.gpu => l10n.gpu,
                OverviewSection.sensors => l10n.sensors,
              },
              hint: summary
                  ? l10n.overviewSummaryHint
                  : l10n.overviewSectionHint,
              onBack: summary
                  ? null
                  : () => _setSection(OverviewSection.summary),
              // The CPU's clock, small beside the section's title; its
              // chart only on demand, so CPU usage keeps the height.
              action: _section == OverviewSection.cpu && clockNow != null
                  ? _ClockButton(
                      value: clockNow,
                      shown: _clockShown,
                      onPressed: _toggleClock,
                    )
                  : null,
            ),
            ...rows,
            // What happened: in the summary, where the question starts.
            if (summary) ...[
              const SizedBox(height: Space.lg),
              EventTrack(
                events: events,
                fromMs: endMs - rangeMs,
                toMs: endMs,
                shown: shown,
                onShownChanged: (v) => setState(() {
                  _trackRow = null;
                  _settings.eventsShown = v;
                }),
                icon: eventIcon,
                onHover: (row) => setState(() => _trackRow = row),
                canOpen: (row) => openable(row) != null,
                onOpen: (row) {
                  if (openable(row) case final p?) {
                    widget.onOpenProcess?.call(p);
                  } else {
                    showEvent(row.latest);
                  }
                },
                onShow: showEvent,
              ),
              const SizedBox(height: Space.lg),
              _EventsCard(
                events: shown == EventsShown.important
                    ? [
                        for (final e in events)
                          if (isImportantEvent(e.kind)) e,
                      ]
                    : events,
                time: clock,
                onShow: showEvent,
                onPoint: (ms) => setState(() => _eventPointMs = ms),
              ),
            ],
            if ((drives, controller.processes.value)
                case (final drives?, final processes?)
                when drives.isNotEmpty && _section == OverviewSection.disk) ...[
              const SizedBox(height: Space.lg),
              MouseRegion(
                // Holds still while the mouse is on it, at the moment it
                // showed then.
                onEnter: (_) => _holdFlow(
                  _flowHoverMs ??
                      (_selectedChart == OverviewChart.disk ||
                              _selectedChart == OverviewChart.diskActive
                          ? _selectedMs
                          : null) ??
                      (paused ? endMs : newestMs),
                ),
                onExit: (_) => _releaseFlow(),
                child: _diskFlowCard(
                  drives: drives,
                  processes: processes,
                  // Held under the mouse, else pointed at in a disk chart,
                  // else picked there, else where the view is paused; now
                  // while live.
                  atMs:
                      _flowHeldMs ??
                      _flowHoverMs ??
                      (_selectedChart == OverviewChart.disk ||
                              _selectedChart == OverviewChart.diskActive
                          ? _selectedMs
                          : null) ??
                      (paused ? endMs : null),
                  time: clock,
                  onOpenProcess: (pid) {
                    final p = processes.where((p) => p.pid == pid).firstOrNull;
                    if (p != null) widget.onOpenProcess?.call(p);
                  },
                ),
              ),
            ],
            // One resource's devices at a time: the whole width.
            for (final d in devices) ...[const SizedBox(height: Space.lg), d],
            if (!logBeside)
              if (logPanel(fill: false) case final panel?) ...[
                const SizedBox(height: Space.lg),
                panel,
              ],
          ],
        );
        final selected = _selectedChart;
        final withPopover = columns == 1
            ? page
            : MomentPopover(
                width: momentPopoverWidth,
                anchor: _selectedMs == null ? null : _anchor,
                popover: selected == null
                    ? null
                    : details(selected, floating: true),
                onDismiss: closeMoment,
                child: page,
              );
        if (!logBeside) return withPopover;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: withPopover),
            SizedBox(
              width: logPanelWidth,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  0,
                  Space.lg,
                  Space.lg,
                  Space.lg,
                ),
                child: logPanel(fill: true),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// How wide the details of a clicked moment float in wide windows.
const momentPopoverWidth = 600.0;

/// Width of the page from which the system log sits beside the charts, and
/// how wide it is there.
const logBesideWidth = 1400.0;
const logPanelWidth = 400.0;

/// The charts of the overview, e.g. for [DashboardPageState.showChart].
enum OverviewChart {
  cpu,
  memory,
  paging,
  swap,
  diskActive,
  disk,
  network,
  gpu,
  temperature,
  clock,
  fans,
  battery,
}

/// [chart]'s name in an export: `cpu`, `disk_active`, …
String chartExportName(OverviewChart chart) => chart.name.replaceAllMapped(
  RegExp('[A-Z]'),
  (m) => '_${m[0]!.toLowerCase()}',
);

/// Columns for [adapters] network charts side by side in [width]: one
/// for two, then about as many as rows, each at least 260 wide.
int networkColumnsFor(int adapters, double width, {double gap = Space.md}) {
  if (adapters <= 2) return 1;
  final fit = math.max(1, ((width + gap) / (260 + gap)).floor());
  return math.max(1, math.min(fit, math.sqrt(adapters).ceil()));
}

/// The resource [chart] belongs to.
OverviewSection sectionOf(OverviewChart chart) => switch (chart) {
  // The clock is the CPU's: its chart shows under the CPU's.
  OverviewChart.cpu || OverviewChart.clock => OverviewSection.cpu,
  OverviewChart.memory => OverviewSection.memory,
  OverviewChart.paging || OverviewChart.swap => OverviewSection.pressure,
  OverviewChart.diskActive || OverviewChart.disk => OverviewSection.disk,
  OverviewChart.network => OverviewSection.network,
  OverviewChart.gpu => OverviewSection.gpu,
  OverviewChart.temperature ||
  OverviewChart.fans ||
  OverviewChart.battery => OverviewSection.sensors,
};

/// Whether [section] shows [chart]: the summary CPU and memory, a
/// resource all of its charts.
bool _shows(OverviewSection section, OverviewChart chart) =>
    section == OverviewSection.summary
    ? chart == OverviewChart.cpu || chart == OverviewChart.memory
    : sectionOf(chart) == section;

/// Roughly the height above the first chart of a resource (status line,
/// tiles, timeline, hint, section header), and what a chart's card adds
/// to its chart (title, padding, gap): what is left of the window is the
/// charts' share.
const _aboveCharts = 380.0;
const _cardChrome = 76.0;

/// Content width from which the overview shows two charts side by side.
const twoColumnWidth = 1000.0;

/// The key figures as one panel: as many equal columns as fit (at least
/// two), divided by thin lines.
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.tiles});

  final List<Widget> tiles;

  static const _minWidth = 160.0;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final line = BorderSide(color: tokens.border);
    return Material(
      key: const Key('kpi-strip'),
      color: tokens.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(side: line, borderRadius: Radii.medium),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fit = (constraints.maxWidth / _minWidth).floor().clamp(
            2,
            tiles.length,
          );
          // As few rows as fit, filled evenly (7 tiles: 4 + 3, not 5 + 2).
          final rows = (tiles.length / fit).ceil();
          final columns = (tiles.length / rows).ceil();
          // Row by row, so the cells of a row share one height: a cell with
          // a longer text doesn't stick out below its neighbours. The last
          // row shares the whole width too, so the grid has no hole.
          return Column(
            children: [
              for (var i = 0; i < tiles.length; i += columns)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (j, t) in tiles.skip(i).take(columns).indexed)
                        Container(
                          width:
                              constraints.maxWidth /
                              math.min(columns, tiles.length - i),
                          constraints: const BoxConstraints(minHeight: 96),
                          // In front, so the lines don't narrow the cells.
                          foregroundDecoration: BoxDecoration(
                            border: Border(
                              left: j == 0 ? BorderSide.none : line,
                              top: i == 0 ? BorderSide.none : line,
                            ),
                          ),
                          child: t,
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The value of the point at [timestampMs] in [points] (sorted by time).
double? _valueAt(List<ChartPoint> points, int timestampMs) {
  var lo = 0;
  var hi = points.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (points[mid].timestampMs < timestampMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo < points.length && points[lo].timestampMs == timestampMs
      ? points[lo].value
      : null;
}

/// The busiest of the stored [processes] by [metric].
List<ProcessContribution> _topOf(
  List<HistoryProcess> processes,
  ProcessMetric metric, {
  int count = 5,
}) {
  double value(HistoryProcess p) => switch (metric) {
    ProcessMetric.cpu => p.cpu,
    ProcessMetric.memory => p.memory.toDouble(),
    ProcessMetric.disk => p.disk.toDouble(),
    ProcessMetric.swap => (p.swap ?? 0).toDouble(),
    ProcessMetric.gpu => p.gpu ?? 0,
    ProcessMetric.netReceived => (p.netReceived ?? 0).toDouble(),
    ProcessMetric.netSent => (p.netSent ?? 0).toDouble(),
    // The stored lists keep read and write only added up.
    ProcessMetric.diskRead || ProcessMetric.diskWrite => 0,
  };
  final busy = [
    for (final p in processes)
      if (value(p) > 0) p,
  ]..sort((a, b) => value(b).compareTo(value(a)));
  return [
    for (final p in busy.take(count))
      ProcessContribution(p.pid, p.name, value(p)),
  ];
}

/// The timeline slider with what it is (design review O3): a label for
/// screen readers and as a tooltip, the oldest time at its left end and
/// "now" at its right, and a smaller thumb than Material's.
class _TimelineSlider extends StatelessWidget {
  const _TimelineSlider({
    required this.slider,
    required this.label,
    required this.start,
    required this.end,
  });

  final Widget slider;
  final String label;
  final String start;
  final String end;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final caption = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: tokens.muted);
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 800),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                inactiveTrackColor: tokens.subtle,
              ),
              child: SizedBox(height: 28, child: slider),
            ),
            // The ends' times, in a line of fixed height.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              child: SizedBox(
                height: 14,
                child: Row(
                  children: [
                    Text(start, style: numberStyle(caption)),
                    const Spacer(),
                    Text(end, style: caption),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Time span selector, pause/live toggle and (while paused) a slider to
/// scroll back through the history.
class _TimelineBar extends StatelessWidget {
  const _TimelineBar({
    required this.ranges,
    required this.range,
    required this.onRange,
    required this.live,
    required this.pausedAt,
    this.held = false,
    this.heldByFlow = false,
    this.heldAt,
    required this.onTogglePause,
    this.pauseReminder = 0,
    required this.slider,
    this.zoomedTo,
    this.onResetZoom,
    this.focusedApp,
    this.focusInCharts = true,
    this.onClearFocus,
    this.hintHidden = false,
    this.onHideHint,
  });

  /// The app highlighted in the charts, shown as a chip that ends it.
  final String? focusedApp;

  /// Whether the charts can show the highlighted app's line (live spans);
  /// stored spans only highlight it in the lists.
  final bool focusInCharts;
  final VoidCallback? onClearFocus;

  /// Whether the hint on how to use the charts was put away: the status
  /// line then just says the charts are live.
  final bool hintHidden;
  final VoidCallback? onHideHint;

  final List<Duration> ranges;
  final Duration range;
  final ValueChanged<Duration> onRange;
  final bool live;

  /// Wall-clock time of the right chart edge while paused.
  final String? pausedAt;

  /// The charts stand still while the mouse is over one.
  final bool held;

  /// They stand still because the mouse is on the disk flow.
  final bool heldByFlow;

  /// Since when the view holds still under the mouse.
  final String? heldAt;
  final VoidCallback onTogglePause;

  /// Changes when the live button should draw attention to itself again
  /// while paused (see [PauseReminder]).
  final int pauseReminder;
  final Widget slider;

  /// The zoomed-into span, e.g. "14:03:10 – 14:03:40"; `null` when not
  /// zoomed.
  final String? zoomedTo;
  final VoidCallback? onResetZoom;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    Widget rangePicker(bool compact) => compact
        // Six segments don't fit a phone: a menu with the same choices.
        ? DropdownButton<Duration>(
            key: const Key('chart-range-menu'),
            value: range,
            underline: const SizedBox.shrink(),
            icon: const Icon(Icons.expand_more),
            items: [
              for (final r in ranges)
                DropdownMenuItem(
                  value: r,
                  child: Text(chartRangeLabel(l10n, r)),
                ),
            ],
            onChanged: (r) {
              if (r != null) onRange(r);
            },
          )
        : SegmentedToggle<Duration>(
            key: const Key('chart-range'),
            options: [
              for (final r in ranges) ToggleOption(r, chartRangeLabel(l10n, r)),
            ],
            selected: range,
            onChanged: onRange,
          );
    List<Widget> controls(bool compact) => [
      Tooltip(message: l10n.chartRangeTooltip, child: rangePicker(compact)),
      const SizedBox(width: 12, height: 8),
      Tooltip(
        message: live
            ? l10n.pauseShortcutHint
            : '${l10n.pausedReminder}\n${l10n.pauseShortcutHint}',
        // While paused, the button to go back to live pulses for a few
        // seconds and stays in the accent colour, so standing charts never
        // look like a broken app (usability principle 2).
        child: PauseReminder(
          active: !live,
          restart: pauseReminder,
          child: (live ? FilledButton.tonalIcon : FilledButton.icon)(
            key: const Key('pause-toggle'),
            style: FilledButton.styleFrom(
              minimumSize: Size(0, ControlSize.of(context)),
              maximumSize: Size.fromHeight(ControlSize.of(context)),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            ),
            onPressed: onTogglePause,
            icon: Icon(live ? Icons.pause : Icons.play_arrow),
            // Sized for the longer label, so the slider beside it doesn't
            // move when the label changes.
            label: IndexedStack(
              index: live ? 0 : 1,
              alignment: AlignmentDirectional.centerStart,
              children: [Text(l10n.pause), Text(l10n.backToLive)],
            ),
          ),
        ),
      ),
    ];
    // One status line whose text changes, so pausing doesn't move the
    // charts below.
    // A fixed height for up to two lines (a phone wraps the hint), so
    // the zoom button appearing doesn't move anything.
    Widget status(bool narrow) => SizedBox(
      height: 36,
      child: Row(
        children: [
          Icon(
            zoomedTo != null
                ? Icons.zoom_in
                : held
                ? Icons.mouse_outlined
                : live
                ? (hintHidden ? Icons.sensors : Icons.touch_app_outlined)
                : Icons.pause_circle_outline,
            size: 18,
          ),
          const SizedBox(width: Space.iconGap),
          Expanded(
            child: Text(
              zoomedTo != null
                  ? l10n.zoomedStatus(zoomedTo!)
                  : pausedAt != null
                  ? l10n.pausedAt(pausedAt!)
                  : held
                  ? (heldByFlow
                        ? l10n.heldByFlowStatus(heldAt ?? '')
                        : l10n.heldStatus(heldAt ?? ''))
                  : hintHidden
                  ? l10n.liveStatus
                  // Touch screens have no mouse wheel (design review O10).
                  : switch (Theme.of(context).platform) {
                      TargetPlatform.android ||
                      TargetPlatform.iOS => l10n.selectMomentHintTouch,
                      _ => l10n.selectMomentHint,
                    },
              key: zoomedTo != null
                  ? const Key('zoom-banner')
                  : pausedAt != null
                  ? const Key('paused-banner')
                  : held
                  ? const Key('held-banner')
                  : null,
              // Same size in both states, so the charts below stay put.
              style: pausedAt == null
                  ? text.bodySmall
                  : text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (live && !held && zoomedTo == null && !hintHidden)
            IconButton(
              key: const Key('hide-moment-hint'),
              tooltip: l10n.momentHintHide,
              onPressed: onHideHint,
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              icon: const Icon(Icons.close),
            ),
          if (zoomedTo != null)
            TextButton.icon(
              key: const Key('zoom-reset'),
              onPressed: onResetZoom,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.zoom_out, size: 18),
              label: Text(l10n.zoomReset),
            ),
          if (focusedApp case final app?) ...[
            const SizedBox(width: Space.sm),
            Tooltip(
              message:
                  '${l10n.focusChipLabel(app)}\n\n'
                  '${focusInCharts ? l10n.focusChipHint : l10n.focusChipStoredHint}',
              constraints: const BoxConstraints(maxWidth: 320),
              child: InputChip(
                key: const Key('focus-chip'),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                // Narrow windows keep room for the status text: the icon
                // in the app's colour says "highlighted", the name which.
                avatar: narrow
                    ? Icon(
                        Icons.filter_center_focus,
                        size: 16,
                        color: ProcessColors.of(context, app),
                      )
                    : ProcessSwatch(name: app, size: 10),
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: narrow ? 110 : 220),
                  child: Text(
                    narrow ? app : l10n.focusChipLabel(app),
                    semanticsLabel: l10n.focusChipLabel(app),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                deleteButtonTooltipMessage: l10n.focusClear,
                onDeleted: onClearFocus,
                onPressed: onClearFocus,
              ),
            ),
          ],
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // The slider sits beside the controls only where it stays long
        // (and the German labels of six spans still fit).
        final wide = constraints.maxWidth >= (ranges.length > 3 ? 1120 : 720);
        final compact = constraints.maxWidth < 84.0 * ranges.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                children: [
                  ...controls(compact),
                  const SizedBox(width: Space.md),
                  Expanded(child: slider),
                ],
              )
            else ...[
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: controls(compact),
              ),
              slider,
            ],
            const SizedBox(height: Space.xs),
            status(constraints.maxWidth < 600),
          ],
        );
      },
    );
  }
}

/// The busiest processes at a selected moment, per resource.
/// The busiest processes at a moment, in a chart's tooltip: name and value,
/// highest first. [top] is `null` while they are read from the history.
class _HoverProcesses extends StatelessWidget {
  const _HoverProcesses({
    this.title,
    required this.top,
    required this.format,
    this.unattributed,
    this.unattributedLabel,
    this.unattributedHint,
    this.focused,
    this.pinned,
    this.hint = true,
    this.dot,
  });

  /// The dot before an app's name, in its colour in the chart; `null`
  /// (for an app, or for all) for none.
  final Widget? Function(String name)? dot;

  /// The highlighted app, emphasised in the list.
  final String? focused;

  /// Set once the tooltip is pinned: its rows open and highlight.
  final _PinnedRows? pinned;

  /// Ends with what a click does.
  final bool hint;

  /// Explains the [unattributed] load in the pinned details.
  final String? unattributedHint;

  /// The list's heading, by what it ranks; "busiest processes" by default.
  final String? title;

  final List<ProcessContribution>? top;

  /// How to show the values listed, in one unit for all of them.
  final String Function(double) Function(List<double> values) format;

  /// The load no process accounts for: the last row, set apart, as it is
  /// no process and would otherwise push the processes aside.
  final double? unattributed;

  /// What to call it (disk traffic by default).
  final String? unattributedLabel;

  /// As many rows as the click details list, so the tooltip keeps its size
  /// while loading.
  static const rows = 5;

  /// How many processes to ask for: all, so that processes of the same
  /// name (a build's compilers, a browser's tabs) add up.
  static const all = 1 << 20;

  /// [top] summed by name, busiest first, with how many processes each is.
  static List<(String, double, int)> byName(List<ProcessContribution> top) {
    final sums = <String, (double, int)>{};
    for (final c in top) {
      final (sum, n) = sums[c.name] ?? (0.0, 0);
      sums[c.name] = (sum + c.value, n + 1);
    }
    return [for (final e in sums.entries) (e.key, e.value.$1, e.value.$2)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colors.textPrimary);
    final muted = small?.copyWith(color: AppTokens.of(context).muted);
    final top = this.top;
    final lineHeight = (small?.fontSize ?? 12) * (small?.height ?? 1.4);
    final shown = top == null ? null : byName(top).take(rows).toList();
    final unattributed = this.unattributed;
    final format = this.format([
      for (final (_, value, _) in shown ?? const <(String, double, int)>[])
        value,
      ?unattributed,
    ]);
    final number = small?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // An app's dot, or its place where it has none, so the names line up.
    Widget dotOf(String name) =>
        SizedBox.square(dimension: 8, child: dot?.call(name));
    // A process's row; [ended] (in the pinned details) when it no longer
    // runs.
    Widget processRow(
      String name,
      double value,
      int count,
      Widget swatch,
      bool ended,
    ) => Row(
      children: [
        Expanded(
          child: Row(
            children: [
              swatch,
              const SizedBox(width: Space.iconGap),
              Flexible(
                child: Text(
                  isOwnProcess(name) ? l10n.ownProcessName(name) : name,
                  style:
                      (focused != null && sameApp(name, focused!)
                              ? small?.copyWith(fontWeight: FontWeight.w700)
                              : small)
                          ?.copyWith(color: ended ? muted?.color : null),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (count > 1)
                Text(' ${l10n.chartTooltipCount(count)}', style: muted),
              if (ended) ...[
                const SizedBox(width: Space.iconGap),
                const _EndedBadge(),
              ],
            ],
          ),
        ),
        const SizedBox(width: Space.sm),
        Text(format(value), style: number),
      ],
    );
    return Column(
      key: const Key('chart-tooltip-processes'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title ?? l10n.chartTooltipProcesses, style: muted),
        const SizedBox(height: Space.xxs),
        if (top == null)
          SizedBox(
            height: rows * lineHeight,
            child: Text(l10n.historyLoading, style: muted),
          )
        else if (top.isEmpty && unattributed == null)
          Text(l10n.noBusyProcesses, style: small)
        else ...[
          for (final (name, value, count) in shown!)
            if (pinned case final pinned?)
              pinned.row(
                name,
                [
                  for (final c in [
                    ...top,
                  ]..sort((a, b) => b.value.compareTo(a.value)))
                    if (c.name == name) c.pid,
                ],
                (swatch, ended) =>
                    processRow(name, value, count, swatch, ended),
                // No dot where the list has none (the row's own default
                // is the app's colour).
                dot: switch (dot) {
                  final dot? => dot(name) ?? const SizedBox.shrink(),
                  null => null,
                },
              )
            else
              processRow(name, value, count, dotOf(name), false),
          if (unattributed != null)
            _unattributedRow(
              Padding(
                key: const Key('chart-tooltip-unattributed'),
                padding: EdgeInsets.only(top: shown.isEmpty ? 0 : Space.xxs),
                child: Row(
                  children: [
                    // In the dots' column: no process of its own.
                    const SizedBox(width: 8 + Space.iconGap),
                    Expanded(
                      child: Text(
                        unattributedLabel ?? l10n.unattributedDisk,
                        style: muted?.copyWith(fontStyle: FontStyle.italic),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Text(
                      format(unattributed),
                      style: number?.copyWith(color: muted?.color),
                    ),
                  ],
                ),
              ),
              pinned == null ? null : unattributedHint,
            ),
        ],
        if (hint) ...[
          const SizedBox(height: Space.xs),
          _hintLine(pinned?.hint ?? l10n.chartTooltipClickHint, muted, pinned),
        ],
      ],
    );
  }
}

/// A tooltip's last line, saying what a click does; once [pinned], on one
/// line, so the pinned tooltip keeps the hovered one's size.
Widget _hintLine(String text, TextStyle? style, _PinnedRows? pinned) =>
    pinned == null
    ? Text(text, style: style)
    : Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);

/// The load no process accounts for, as a row of a tooltip; with [hint]
/// explaining it on hover (in the pinned details).
Widget _unattributedRow(Widget row, String? hint) => hint == null
    ? row
    : Tooltip(
        message: hint,
        waitDuration: const Duration(milliseconds: 400),
        child: MouseRegion(cursor: SystemMouseCursors.help, child: row),
      );

/// Marks a process that no longer runs: its details can't open.
class _EndedBadge extends StatelessWidget {
  const _EndedBadge();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      decoration: BoxDecoration(
        color: tokens.subtle,
        borderRadius: Radii.small,
      ),
      child: Text(
        AppLocalizations.of(context).processEnded,
        maxLines: 1,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: tokens.muted, height: 1.2),
      ),
    );
  }
}

/// The apps of a stacked chart in one line, each with its colour, then
/// "Other": names stand next to every swatch, so colour is never the only
/// signal. Pointing at an app highlights it in all charts.
class _AppLegend extends StatelessWidget {
  const _AppLegend({
    required this.stack,
    required this.highlighted,
    required this.stored,
    required this.onHover,
    this.marked = const [],
    this.onMark,
    this.shown = true,
    this.onShown,
  });

  /// Whether the chart stacks the apps; with [onShown], a switch at the
  /// row's start puts them away (the total line alone) or back.
  final bool shown;
  final ValueChanged<bool>? onShown;

  /// `null` while no app used the resource in view.
  final ChartStack? stack;
  final String? highlighted;

  /// The apps marked by a click (lower case; "Other" as [otherAppsKey]).
  final List<String> marked;

  /// Marks an app (or "Other") in all charts, or unmarks it.
  final ValueChanged<String>? onMark;

  /// The chart shows the history: "Other" explains what it holds there.
  final bool stored;
  final ValueChanged<String?> onHover;

  /// One line, always there, so the chart doesn't move when apps come and
  /// go; more apps than fit scroll sideways.
  static const height = 20.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final muted = AppTokens.of(context).muted;
    final colors = ChartColors.of(context);
    final stack = this.stack;
    final style = text.bodySmall?.copyWith(color: muted);
    final strong = style?.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w700,
    );
    // An entry: pointing at it highlights its area, a click marks it in
    // every chart until clicked again; marked entries sit on a light
    // chip, so the mark is seen without pointing.
    Widget entry({
      required String key,
      required String hover,
      required Widget child,
    }) {
      final isMarked = marked.contains(key);
      return MouseRegion(
        cursor: onMark == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) => onHover(hover),
        onExit: (_) => onHover(null),
        child: GestureDetector(
          key: Key('legend-entry-$key'),
          behavior: HitTestBehavior.opaque,
          onTap: onMark == null ? null : () => onMark!(key),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: isMarked ? colors.grid.withValues(alpha: 0.6) : null,
              borderRadius: BorderRadius.circular(4),
            ),
            child: child,
          ),
        ),
      );
    }

    Widget swatch(Color color) => ExcludeSemantics(
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.7),
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    final onShown = this.onShown;
    final Widget entries = !shown
        ? const SizedBox.shrink()
        : stack == null
        ? Align(
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.stackNoApps,
              key: const Key('app-legend-empty'),
              style: style,
            ),
          )
        // The trailing edge fades out, so a legend wider than the chart
        // reads as "more to the side" instead of a word cut in half
        // (design review O13).
        : ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: AlignmentDirectional.centerStart.resolve(
                Directionality.of(context),
              ),
              end: AlignmentDirectional.centerEnd.resolve(
                Directionality.of(context),
              ),
              colors: const [Colors.white, Colors.white, Colors.transparent],
              stops: [0, 1 - 24 / bounds.width.clamp(48, double.infinity), 1],
            ).createShader(bounds),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                key: const Key('app-legend'),
                spacing: Space.md,
                children: [
                  // Bottom of the stack first, as the busiest started out.
                  for (final (i, name) in stack.source.names.indexed)
                    entry(
                      key: name.toLowerCase(),
                      hover: name,
                      child: Tooltip(
                        message: l10n.stackLegendHint,
                        waitDuration: const Duration(milliseconds: 800),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            swatch(stack.colors[i]),
                            const SizedBox(width: Space.xs),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 160),
                              child: Text(
                                isOwnProcess(name)
                                    ? l10n.ownProcessName(name)
                                    : name,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    (highlighted != null &&
                                            sameApp(name, highlighted!)) ||
                                        marked.contains(name.toLowerCase())
                                    ? strong
                                    : style,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  entry(
                    key: otherAppsKey,
                    hover: otherAppsKey,
                    child: Tooltip(
                      message: stored
                          ? '${l10n.stackOtherHint}\n\n${l10n.stackStoredHint}'
                          : l10n.stackOtherHint,
                      constraints: const BoxConstraints(maxWidth: 320),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          swatch(colors.textSecondary),
                          const SizedBox(width: Space.xs),
                          Text(
                            l10n.stackOther,
                            style:
                                highlighted == otherAppsKey ||
                                    marked.contains(otherAppsKey)
                                ? strong
                                : style,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Room for the fade, so the last entry stays readable
                  // when everything fits.
                  const SizedBox(width: Space.lg),
                ],
              ),
            ),
          );
    return SizedBox(
      height: height,
      child: onShown == null
          ? entries
          : Row(
              children: [
                // Puts the apps away (the total line alone) or back; in the
                // legend's row, so the chart keeps its size.
                Tooltip(
                  message: l10n.cpuByAppHint,
                  waitDuration: const Duration(milliseconds: 800),
                  child: InkWell(
                    key: const Key('apps-shown'),
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => onShown(!shown),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            shown
                                ? Icons.check_box_outlined
                                : Icons.check_box_outline_blank,
                            size: 16,
                            color: shown ? colors.textPrimary : muted,
                          ),
                          const SizedBox(width: Space.xs),
                          Text(l10n.cpuByApp, style: shown ? strong : style),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(child: entries),
              ],
            ),
    );
  }
}

/// The stack at the pointed-at moment for a chart's tooltip: the apps
/// busiest first, "Other", and what no listed process explains.
class _StackDetail extends StatelessWidget {
  const _StackDetail({
    required this.layers,
    required this.format,
    this.highlighted,
    this.unattributed,
    required this.unattributedLabel,
    this.pinned,
    this.formatFor,
    this.hint = true,
  });

  /// Set once the tooltip is pinned: its apps open and highlight.
  final _PinnedRows? pinned;

  /// Ends with what a click does.
  final bool hint;

  /// How to show the values listed, in one unit for all of them; [format]
  /// by default.
  final String Function(double) Function(List<double> values)? formatFor;

  /// The stack's layers at the moment; `null` names "Other". Listed with
  /// the largest first and "Other" last, without those that show as zero,
  /// so the biggest users stay in view where the tooltip runs out of room.
  final List<(String?, double)> layers;
  final String Function(double) format;
  final String? highlighted;
  final double? unattributed;
  final String unattributedLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colors.textPrimary);
    final muted = small?.copyWith(color: AppTokens.of(context).muted);
    final number = small?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // Busiest first; those that show as zero are left out, so the rows
    // that matter stay in view where the tooltip runs out of room. What no
    // listed process explains comes last, set apart (see below).
    final zero = this.format(0);
    final shown = [
      for (final r in _byValue(layers))
        if (this.format(r.$2) != zero) r,
    ];
    final format =
        formatFor?.call([for (final (_, v) in shown) v, ?unattributed]) ??
        this.format;
    Widget row(
      Widget swatch,
      String label,
      TextStyle? style,
      double value, {
      TextStyle? valueStyle,
    }) => Row(
      children: [
        swatch,
        const SizedBox(width: Space.iconGap),
        Expanded(
          child: Text(
            label,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: Space.sm),
        Text(format(value), style: valueStyle ?? number),
      ],
    );
    return Column(
      key: const Key('chart-tooltip-stack'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.stackTooltipTitle, style: muted),
        const SizedBox(height: Space.xxs),
        for (final (name, value) in shown)
          if (name == null)
            _OtherRow(
              key: const Key('chart-tooltip-other'),
              onHover: pinned?.hover == null
                  ? null
                  : (inside) => pinned!.hover!(otherAppsKey, inside),
              child: row(
                ExcludeSemantics(
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors.textSecondary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                l10n.stackOther,
                muted,
                value,
              ),
            )
          else if (pinned case final pinned?)
            pinned.row(
              name,
              const [],
              (swatch, ended) => row(
                swatch,
                isOwnProcess(name) ? l10n.ownProcessName(name) : name,
                (highlighted != null && sameApp(name, highlighted!)
                        ? small?.copyWith(fontWeight: FontWeight.w700)
                        : small)
                    ?.copyWith(color: ended ? muted?.color : null),
                value,
              ),
            )
          else
            row(
              ProcessSwatch(name: name),
              isOwnProcess(name) ? l10n.ownProcessName(name) : name,
              highlighted != null && sameApp(name, highlighted!)
                  ? small?.copyWith(fontWeight: FontWeight.w700)
                  : small,
              value,
            ),
        // What no listed process explains (the gap between the areas and
        // the total line): last and set apart, as it is no app.
        if (unattributed case final rest?)
          Padding(
            key: const Key('chart-tooltip-unattributed'),
            padding: const EdgeInsets.only(top: Space.xxs),
            child: row(
              const SizedBox(width: 8),
              unattributedLabel,
              muted?.copyWith(fontStyle: FontStyle.italic),
              rest,
              valueStyle: number?.copyWith(color: muted?.color),
            ),
          ),
        if (hint) ...[
          const SizedBox(height: Space.xs),
          _hintLine(pinned?.hint ?? l10n.chartTooltipClickHint, muted, pinned),
        ],
      ],
    );
  }

  /// The apps busiest first at this moment, with equal values in the
  /// stack's order; "Other" always last. The tooltip is read for what used
  /// the most; the swatches tie each row to its area.
  static List<(String?, double)> _byValue(List<(String?, double)> layers) {
    final ranked = [
      for (final layer in layers)
        if (layer.$1 != null) layer,
    ];
    final order = {for (final (i, r) in ranked.indexed) r: i};
    ranked.sort((a, b) {
      final byValue = b.$2.compareTo(a.$2);
      return byValue != 0 ? byValue : order[a]!.compareTo(order[b]!);
    });
    return [
      ...ranked,
      for (final layer in layers)
        if (layer.$1 == null) layer,
    ];
  }
}

/// How the rows of a pinned tooltip become interactive: [row] gets a
/// process's name, its pids (busiest first; none in a stacked chart) and
/// the row to build around the swatch it is given.
class _PinnedRows {
  const _PinnedRows(this.row, {required this.hint, this.hover});

  /// The pointer came onto (`true`) or left a row that isn't a process's,
  /// such as "Other" ([otherAppsKey]): its area is highlighted meanwhile.
  final void Function(String key, bool inside)? hover;

  final Widget Function(
    String name,
    List<int> pids,
    Widget Function(Widget swatch, bool ended) build, {
    Widget? dot,
  })
  row;

  /// Takes the place of the tooltip's "click for details".
  final String hint;
}

/// "Other" in a pinned tooltip: pointed at, it is marked as the processes'
/// rows are (a light background, the arrow rather than the card's move
/// cursor) and its area is highlighted in the charts; it opens nothing.
class _OtherRow extends StatefulWidget {
  const _OtherRow({super.key, required this.onHover, required this.child});

  /// `null` in a tooltip that is not pinned: nothing to point at.
  final ValueChanged<bool>? onHover;
  final Widget child;

  @override
  State<_OtherRow> createState() => _OtherRowState();
}

class _OtherRowState extends State<_OtherRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final onHover = widget.onHover;
    if (onHover == null) return widget.child;
    return MouseRegion(
      cursor: SystemMouseCursors.basic,
      onEnter: (_) {
        setState(() => _hovered = true);
        onHover(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        onHover(false);
      },
      child: DecoratedBox(
        key: const Key('chart-tooltip-other-hovered'),
        decoration: BoxDecoration(
          color: _hovered ? Theme.of(context).hoverColor : null,
          borderRadius: Radii.small,
        ),
        child: widget.child,
      ),
    );
  }
}

/// A process's row in the pinned details, laid out as in the tooltip: a
/// click opens its details while it runs; pointing at it shows, in place of
/// its colour, a button that highlights it in all charts.
class _PinnedRow extends StatefulWidget {
  const _PinnedRow({
    super.key,
    required this.name,
    required this.pid,
    required this.focused,
    required this.onFocus,
    required this.onOpen,
    required this.build,
    this.onHover,
    this.dot,
  });

  final String name;

  /// The pointer came onto the row (`true`) or left it.
  final ValueChanged<bool>? onHover;

  /// The dot before the name; the app's colour by default.
  final Widget? dot;

  /// The running process the row opens; `null` once it ended.
  final int? pid;
  final bool focused;
  final VoidCallback onFocus;
  final VoidCallback? onOpen;
  final Widget Function(Widget swatch, bool ended) build;

  @override
  State<_PinnedRow> createState() => _PinnedRowState();
}

class _PinnedRowState extends State<_PinnedRow> {
  bool _hovered = false;

  @override
  void dispose() {
    // Closed under the pointer: no exit comes, so let go of the highlight,
    // after this frame (it changes what the charts draw).
    if (_hovered) {
      final onHover = widget.onHover;
      WidgetsBinding.instance.addPostFrameCallback((_) => onHover?.call(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final showFocus = _hovered || widget.focused;
    final ended = widget.pid == null;
    // The swatch's place, kept while the button shows over it.
    final swatch = SizedBox.square(
      dimension: 8,
      child: showFocus ? null : widget.dot ?? ProcessSwatch(name: widget.name),
    );
    final open = widget.onOpen;
    final row = widget.build(swatch, ended);
    return MouseRegion(
      onEnter: (_) {
        setState(() => _hovered = true);
        widget.onHover?.call(true);
      },
      onExit: (_) {
        setState(() => _hovered = false);
        widget.onHover?.call(false);
      },
      child: Stack(
        children: [
          if (open == null)
            row
          else
            // No tooltip: the pinned tooltip's last line says what a click
            // does.
            InkWell(
              key: Key('top-process-${widget.pid}'),
              borderRadius: Radii.small,
              onTap: open,
              child: row,
            ),
          if (showFocus)
            Positioned(
              left: -5,
              top: 0,
              bottom: 0,
              width: 18,
              child: Tooltip(
                message: widget.focused ? l10n.focusClear : l10n.focusInCharts,
                child: InkResponse(
                  key: Key('pinned-focus-${widget.name}'),
                  radius: 10,
                  onTap: widget.onFocus,
                  child: Icon(
                    Icons.filter_center_focus,
                    size: 13,
                    color: widget.focused
                        ? ProcessColors.of(context, widget.name)
                        : AppTokens.of(context).muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One resource's busiest processes beside a pinned tooltip.
typedef _PinnedSection = ({
  ProcessMetric metric,
  String title,
  Color color,

  /// The resource's total at the moment, large as in the tooltip.
  String? value,
  String? info,
  Widget body,
});

/// The details of a clicked moment in a chart's tooltip's place: the
/// tooltip stays exactly as it was, now clickable, and the other resources
/// unfold beside and beneath it in the same style, away from the corner it
/// is anchored at ([left], [up]), so nothing the eye was on moves.
class _PinnedMoment extends StatelessWidget {
  const _PinnedMoment({
    required this.pin,
    required this.left,
    required this.up,
    required this.detail,
    required this.sections,
    required this.onClose,
    this.clicked,
  });

  final ChartTooltipPin pin;
  final bool left;
  final bool up;

  /// What the tooltip listed under its text, now clickable, at the same
  /// place: a click doesn't move what the eye is on.
  final Widget? detail;

  /// The clicked chart's resource: its cell is the tooltip's.
  final ProcessMetric? clicked;

  /// CPU, memory, disk and what is not in the RAM: a grid of two columns,
  /// in this order where the tooltip leaves them their place.
  final List<_PinnedSection> sections;
  final VoidCallback onClose;

  /// The least width of a column.
  static const columnWidth = 240.0;

  /// About how wide it is for [pin]: two columns.
  static double widthFor(ChartTooltipPin pin) =>
      2 * math.max(pin.rect.width, columnWidth);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final muted = AppTokens.of(context).muted;
    final width = math.max(pin.rect.width, columnWidth);

    final close = SizedBox.square(
      dimension: 20,
      child: IconButton(
        key: const Key('close-top-processes'),
        tooltip: l10n.close,
        onPressed: onClose,
        padding: EdgeInsets.zero,
        iconSize: 14,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 20, height: 20),
        icon: Icon(Icons.close, color: muted),
      ),
    );

    Widget sectionCell(_PinnedSection s, {bool withClose = false}) => SizedBox(
      key: Key('pinned-section-${s.metric.name}'),
      width: width,
      child: Padding(
        padding: chartTooltipPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Headed as the tooltip is: name small, the total large.
            ChartHeadline(
              title: s.title,
              color: s.color,
              value: s.value ?? '–',
              leading: withClose && left
                  ? Padding(
                      padding: const EdgeInsets.only(right: Space.xs),
                      child: close,
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.info case final info?)
                    Tooltip(
                      message: info,
                      child: Icon(Icons.info_outline, size: 12, color: muted),
                    ),
                  if (withClose && !left) ...[
                    const SizedBox(width: Space.xs),
                    close,
                  ],
                ],
              ),
            ),
            const SizedBox(height: Space.xs),
            s.body,
          ],
        ),
      ),
    );

    // The tooltip as it was, at the corner it stays at.
    final tooltip = SizedBox(
      key: const Key('pinned-tooltip'),
      width: pin.rect.width,
      child: Padding(
        padding: chartTooltipPadding,
        child: ChartTooltipContent(
          title: pin.title,
          text: pin.text,
          rows: pin.rows,
          detail: detail,
        ),
      ),
    );
    // One grid of two columns, the tooltip one of its cells, at the corner
    // it is anchored at, so no corner stays empty beside it. The resources
    // keep their fixed places (CPU | memory over disk | not in RAM); the
    // clicked chart's resource is listed in the tooltip, and the one whose
    // place the tooltip takes moves into the place that frees. A chart
    // without a place of its own (network, GPU) adds a row for the
    // tooltip, the resources filled in around it in their order.
    final inGrid = sections.any((s) => s.metric == clicked);
    final count = inGrid ? sections.length : sections.length + 1;
    final rows = (count + 1) ~/ 2;
    final corner = (up ? rows - 1 : 0) * 2 + (left ? 1 : 0);
    final slots = List<_PinnedSection?>.filled(rows * 2, null);
    if (inGrid) {
      for (final (i, section) in sections.indexed) {
        if (section.metric != clicked) slots[i] = section;
      }
      final displaced = slots[corner];
      slots[corner] = null;
      if (displaced != null) {
        // The clicked resource's place, which is free.
        slots[sections.indexWhere((s) => s.metric == clicked)] = displaced;
      }
    } else {
      var next = 0;
      for (var i = 0; i < slots.length && next < sections.length; i++) {
        if (i != corner) slots[i] = sections[next++];
      }
    }
    // The close button: in the top row, on the side away from the tooltip
    // where that cell is a resource, else on the other side.
    final farColumn = left ? 0 : 1;
    final closeAt = slots[farColumn] != null ? farColumn : 1 - farColumn;

    final line = BorderSide(color: colors.grid);
    return KeyedSubtree(
      key: const Key('top-processes'),
      child: Table(
        key: const Key('pinned-grid'),
        columnWidths: {0: FixedColumnWidth(width), 1: FixedColumnWidth(width)},
        border: TableBorder(verticalInside: line, horizontalInside: line),
        children: [
          for (var r = 0; r < rows; r++)
            TableRow(
              children: [
                for (var c = 0; c < 2; c++)
                  if (r * 2 + c == corner)
                    TableCell(
                      verticalAlignment: up
                          ? TableCellVerticalAlignment.bottom
                          : TableCellVerticalAlignment.top,
                      child: Align(
                        alignment: left
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: tooltip,
                      ),
                    )
                  else if (slots[r * 2 + c] case final section?)
                    sectionCell(section, withClose: r == 0 && c == closeAt)
                  else
                    const SizedBox.shrink(),
              ],
            ),
        ],
      ),
    );
  }
}

class _TopProcessesCard extends StatelessWidget {
  const _TopProcessesCard({
    required this.time,
    required this.top,
    required this.onClose,
    this.loading = false,
    this.showSwap = false,
    this.unattributedDisk,
    this.unattributedCpu,
    this.running = const {},
    this.onOpen,
    this.focused,
    this.onFocus,
    this.floating = false,
  });

  /// Shown in a popover, which draws the surface: no card of its own.
  final bool floating;

  /// The highlighted app, emphasised in the lists.
  final String? focused;

  /// Highlights an app in all charts, or ends its highlight.
  final ValueChanged<String>? onFocus;

  /// The processes running now, by pid.
  final Map<int, ProcessSample> running;

  /// Opens a running process's details; ended ones are marked instead.
  final ValueChanged<ProcessSample>? onOpen;

  /// The selected moment, formatted.
  final String time;

  /// The busiest processes by a metric.
  final List<ProcessContribution> Function(ProcessMetric metric) top;

  /// The processes are still being read from the history.
  final bool loading;

  /// Disk traffic at that moment that no process accounts for.
  final double? unattributedDisk;

  /// CPU load at that moment that the visible processes don't explain.
  final double? unattributedCpu;

  /// Also list the processes with the most memory swapped out.
  final bool showSwap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;
    final windows = Theme.of(context).platform == TargetPlatform.windows;

    final muted = AppTokens.of(context).muted;

    // One process: opens its details while it runs, says when it ended.
    Widget row(ProcessContribution c, String Function(double) format) {
      // The busiest of the app's processes that still runs opens.
      final pids = c is AppContribution ? c.pids : [c.pid];
      final processes = c is AppContribution ? c.count : 1;
      final process = [
        for (final pid in pids)
          if (running[pid] case final p? when sameApp(p.name, c.name)) p,
      ].firstOrNull;
      final open = onOpen;
      final ended = process == null;
      final isFocused = focused != null && sameApp(c.name, focused!);
      final focus = onFocus;
      final content = Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.xs,
          vertical: Space.xs,
        ),
        child: Row(
          children: [
            ProcessSwatch(name: c.name),
            const SizedBox(width: Space.iconGap),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      isOwnProcess(c.name, processId: c.pid)
                          ? l10n.ownProcessName(c.name)
                          : c.name,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: ended ? muted : null,
                        fontWeight: isFocused ? FontWeight.w700 : null,
                      ),
                    ),
                  ),
                  // The number of processes stays readable when the name
                  // has to give way.
                  if (processes > 1)
                    Text(
                      key: Key('top-count-${c.pid}'),
                      l10n.appGroupCount(processes),
                      style: text.bodyMedium?.copyWith(color: muted),
                    ),
                  // A quiet badge after the name, not a word in the value
                  // column (design review M1).
                  if (ended) ...[
                    const SizedBox(width: Space.iconGap),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.xs,
                        ),
                        decoration: BoxDecoration(
                          color: AppTokens.of(context).subtle,
                          borderRadius: Radii.small,
                        ),
                        child: Text(
                          l10n.processEnded,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelSmall?.copyWith(color: muted),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            Text(format(c.value), style: numberStyle(text.bodyMedium)),
            if (open != null)
              Opacity(
                opacity: ended ? 0 : 1,
                child: Icon(Icons.chevron_right, size: 16, color: muted),
              ),
          ],
        ),
      );
      final row = open == null || ended
          ? content
          : Tooltip(
              message: l10n.showProcessDetails,
              waitDuration: const Duration(milliseconds: 600),
              child: InkWell(
                key: Key('top-process-${c.pid}'),
                borderRadius: Radii.small,
                onTap: () => open(process),
                child: content,
              ),
            );
      if (focus == null) return row;
      // Highlighting sits beside the row, so a click on the row still
      // opens the details.
      return Row(
        children: [
          Expanded(child: row),
          IconButton(
            key: Key('focus-${c.pid}'),
            iconSize: 16,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            tooltip: isFocused ? l10n.focusClear : l10n.focusInCharts,
            isSelected: isFocused,
            icon: Icon(Icons.filter_center_focus, color: muted),
            selectedIcon: Icon(
              Icons.filter_center_focus,
              color: ProcessColors.of(context, c.name),
            ),
            onPressed: () => focus(c.name),
          ),
        ],
      );
    }

    Widget column(
      String title,
      Color color,
      ProcessMetric metric,
      String Function(double) format, {
      String? empty,
      String? tooltip,
      double? unattributed,
    }) {
      final top = loading ? const <ProcessContribution>[] : this.top(metric);
      return SizedBox(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: Space.iconGap),
                Text(title, style: text.labelLarge),
                if (tooltip != null) ...[
                  const SizedBox(width: Space.xs),
                  Tooltip(
                    message: tooltip,
                    child: Icon(
                      Icons.info_outline,
                      size: 14,
                      color: text.bodySmall?.color,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: Space.xs),
            if (top.isEmpty)
              Text(
                loading ? l10n.historyLoading : empty ?? l10n.noBusyProcesses,
                style: text.bodySmall,
              ),
            for (final c in top) row(c, format),
            if (unattributed != null && !loading)
              Tooltip(
                message: switch (metric) {
                  ProcessMetric.cpu => l10n.unattributedCpuHint(platformOs),
                  ProcessMetric.memory => l10n.unattributedMemoryHint(
                    platformOs,
                  ),
                  _ => l10n.unattributedDiskHint,
                },
                child: Padding(
                  key: Key('top-unattributed-${metric.name}'),
                  padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          metric == ProcessMetric.cpu
                              ? l10n.unattributedCpu
                              : l10n.unattributedDisk,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: muted,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                      Icon(Icons.info_outline, size: 14, color: muted),
                      const SizedBox(width: Space.xs),
                      Text(
                        format(unattributed),
                        style: numberStyle(text.bodyMedium),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Card(
      key: const Key('top-processes'),
      margin: floating ? EdgeInsets.zero : null,
      elevation: floating ? 0 : null,
      color: floating ? Colors.transparent : null,
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.topProcessesAt(time),
                    style: text.titleMedium,
                  ),
                ),
                IconButton(
                  key: const Key('close-top-processes'),
                  tooltip: l10n.close,
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Wrap(
              spacing: Space.xl,
              runSpacing: Space.md,
              children: [
                column(
                  l10n.cpu,
                  colors.cpu,
                  ProcessMetric.cpu,
                  (v) => formatPercentPrecise(v, locale),
                  unattributed: unattributedCpu,
                ),
                column(
                  l10n.memory,
                  colors.memory,
                  ProcessMetric.memory,
                  (v) => formatBytes(v.round(), locale),
                ),
                column(
                  l10n.columnDisk,
                  colors.disk,
                  ProcessMetric.disk,
                  (v) => l10n.perSecond(formatBytes(v.round(), locale)),
                  unattributed: unattributedDisk,
                ),
                if (showSwap)
                  column(
                    windows ? l10n.columnNotInRam : l10n.columnSwap,
                    colors.memory,
                    ProcessMetric.swap,
                    (v) => formatBytes(v.round(), locale),
                    empty: l10n.noSwappedProcesses,
                    tooltip: windows ? l10n.notInRamHint : l10n.swapColumnHint,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// App-bar menu to pick the sampling interval.
class SampleIntervalMenu extends StatelessWidget {
  const SampleIntervalMenu({
    super.key,
    required this.current,
    required this.onSelected,
  });

  final Duration current;
  final ValueChanged<Duration> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<Duration>(
      key: const Key('sample-interval-menu'),
      tooltip: l10n.sampleIntervalTooltip,
      initialValue: current,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final option in sampleIntervalOptions)
          PopupMenuItem(
            value: option,
            child: Text(
              option == recommendedSampleInterval
                  ? '${l10n.sampleIntervalOption(option.inMilliseconds)} '
                        '(${l10n.sampleIntervalRecommended})'
                  : l10n.sampleIntervalOption(option.inMilliseconds),
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: false,
          child: Text(
            l10n.sampleIntervalTaskManagerHint(platformOs),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.speed),
            const SizedBox(width: Space.xs),
            Text(l10n.sampleIntervalShort(current.inMilliseconds)),
          ],
        ),
      ),
    );
  }
}

/// What the tiles show: live, or the moment the charts show (the mouse on
/// a chart, a clicked moment, a paused view).
class _TileData {
  const _TileData({
    required this.sample,
    required this.drives,
    required this.networks,
    required this.gpus,
    required this.sensors,
    required this.paging,
    required this.pressure,
    this.atMs,
    this.byMouse = false,
  });

  final SystemSample sample;
  final List<DriveSample>? drives;
  final List<NetworkSample>? networks;
  final List<GpuSample>? gpus;
  final SensorsSample? sensors;
  final PagingSample? paging;
  final MemoryPressure pressure;

  /// The moment shown; `null` while live.
  final int? atMs;

  /// The moment is where the mouse points (else a clicked or paused one).
  final bool byMouse;

  /// The newest values.
  factory _TileData.live(MonitorController c) => _TileData(
    sample: c.latest!,
    drives: c.latestDrives,
    networks: c.latestNetworks,
    gpus: c.latestGpus,
    sensors: c.latestSensors,
    paging: c.latestPaging,
    pressure: c.memoryPressure,
  );

  /// The values at [ms] from the samples kept in memory, each device kind
  /// from the last sample up to then that had it; `null` where none lies
  /// within a few seconds of [ms] (older than kept).
  static _TileData? at(MonitorController c, int ms, {bool byMouse = false}) {
    final samples = c.samples;
    if (samples.isEmpty) return null;
    // The last sample at or before ms.
    var lo = 0, hi = samples.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (samples[mid].timestampMs <= ms) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (found < 0) found = 0;
    final sample = samples[found];
    if ((sample.timestampMs - ms).abs() > 5000) return null;
    T? last<T>(T? Function(SystemSample s) of) {
      for (var i = found; i >= 0; i--) {
        final s = samples[i];
        if (sample.timestampMs - s.timestampMs > 10000) break;
        if (of(s) case final v?) return v;
      }
      return null;
    }

    final paging = last((s) => s.paging);
    return _TileData(
      sample: sample,
      drives: last((s) => s.drives),
      networks: last((s) => s.networks),
      gpus: last((s) => s.gpus),
      sensors: last((s) => s.sensors),
      paging: paging,
      pressure: classifyMemoryPressure(
        usedBytes: sample.memoryUsedBytes,
        totalBytes: sample.memoryTotalBytes,
        commitUsedBytes: paging?.commitUsedBytes,
        commitLimitBytes: paging?.commitLimitBytes,
        recentPageOutBytesPerSec: (paging?.pageOutBytesPerSec ?? 0).toDouble(),
      ),
      atMs: sample.timestampMs,
      byMouse: byMouse,
    );
  }
}

/// The moment the tiles show instead of now, as a small label.
class _TilesAt extends StatelessWidget {
  const _TilesAt({required this.at});

  final ({int ms, String time, bool byMouse}) at;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return Container(
      key: const Key('tile-at'),
      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.panel,
        border: Border.all(color: tokens.accent),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            at.byMouse ? Icons.mouse_outlined : Icons.pause,
            size: 12,
            color: tokens.accent,
          ),
          const SizedBox(width: Space.xxs),
          Text(
            l10n.tilesAt(at.time),
            style: AppText.caption(context)?.copyWith(color: tokens.accent),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    super.key,
    required this.label,
    required this.value,
    this.detail,
    this.color,
    this.valueIcon,
    this.compact = false,
    this.tooltip,
    this.onTap,
    this.spark,
    this.sparkMax,
    this.selected,
    this.at,
  });

  /// The moment shown instead of now, with how it was chosen.
  final ({int ms, String time, bool byMouse})? at;

  final String label;
  final String value;
  final String? detail;

  /// Whether the tile's resource is shown below; `null` for a tile that
  /// leads elsewhere.
  final bool? selected;

  /// Identity marker linking the tile to its chart.
  final Color? color;

  /// Shown before the value, e.g. a status icon.
  final Widget? valueIcon;

  /// A smaller value style, for words instead of numbers.
  final bool compact;

  /// Plain-language explanation, shown on hover or long press.
  final String? tooltip;

  /// Leads to the details, e.g. the tile's chart.
  final VoidCallback? onTap;

  /// The last moments of the value, drawn under it in [color].
  final List<ChartPoint>? spark;

  /// Top of the sparkline's scale; `null` scales to its highest value.
  final double? sparkMax;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = AppTokens.of(context);
    // Words (with their icon) in the text font; figures in the number font,
    // all tiles alike, with the unit in the text font (V3, V4).
    final valueWidget = compact
        ? Text(
            value,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          )
        : ValueText(value, style: AppText.tileValue(context));
    final spark = this.spark;
    final selected = this.selected ?? false;
    final tile = InkWell(
      onTap: onTap,
      child: Container(
        // The chosen resource is marked by a bar on top and a fill, not
        // the colour alone.
        decoration: BoxDecoration(
          color: selected ? tokens.subtle : null,
          border: Border(
            top: BorderSide(
              color: selected ? tokens.accent : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Padding(
          // The top bar's 2 px come off the top padding.
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md - 2,
            Space.lg,
            Space.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (color != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(Space.xxs),
                      ),
                    ),
                    const SizedBox(width: Space.xs + Space.xxs),
                  ],
                  Flexible(
                    child: Text(
                      label.toUpperCase(),
                      style: AppText.tileHeading(context),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              // One height for the value line, words or figures, so the
              // details below start at the same place in every tile.
              SizedBox(
                height: 28,
                child: Row(
                  children: [
                    if (valueIcon != null) ...[
                      valueIcon!,
                      const SizedBox(width: Space.xs + Space.xxs),
                    ],
                    Flexible(child: valueWidget),
                  ],
                ),
              ),
              if (detail != null)
                Text(detail!, style: AppText.caption(context)),
              const Spacer(),
              if (spark != null && color != null) ...[
                const SizedBox(height: Space.sm),
                Sparkline(
                  points: spark,
                  color: color!,
                  max: sparkMax,
                  markMs: at?.ms,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final hint = this.selected == null
        ? null
        : AppLocalizations.of(context).overviewShowDetails;
    final message = [?tooltip, ?hint].join('\n\n');
    final semantic = this.selected == null
        ? tile
        : Semantics(
            container: true,
            selected: selected,
            button: true,
            child: tile,
          );
    return message.isEmpty
        ? semantic
        : Tooltip(
            message: message,
            constraints: const BoxConstraints(maxWidth: 320),
            child: semantic,
          );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    super.key,
    required this.title,
    required this.child,
    this.value,
    this.liveValue,
    this.valueTick,
    this.devices = const [],
    this.tooltip,
    this.legend,
    this.color,
    this.action,
    this.fit = false,
    this.appLegend,
    this.footer,
    this.onExport,
  });

  final String title;
  final Widget child;

  /// Exports the chart's data of the span in view; a button at the right
  /// of the title row, after [action].
  final VoidCallback? onExport;

  /// Under the chart, e.g. the network chart's totals per app.
  final Widget? footer;

  /// The apps of a stacked chart, under the title (and the devices).
  final Widget? appLegend;

  /// The child takes the height it needs instead of the charts' height.
  final bool fit;

  /// A small control at the right of the title row (e.g. a view switch).
  final Widget? action;

  /// The value at the right edge of the chart, beside the title.
  final String? value;

  /// The value now, asked for again on every [valueTick] (each sample)
  /// without rebuilding the card; [value] where `null`.
  final String? Function()? liveValue;
  final Listenable? valueTick;

  /// The devices the chart shows, as a legend under the title.
  final List<_DeviceEntry> devices;

  /// When set, a legend for average (area) and peak (line) in [color], with
  /// this explanation as its tooltip.
  final String? legend;
  final Color? color;

  /// Explanation behind an info icon next to the title.
  final String? tooltip;

  /// The height of the average/peak legend's row.
  static const _legendHeight = 20.0;

  @override
  Widget build(BuildContext context) {
    // Title on the left; value and switch on the right, in a row of fixed
    // height whose right part never moves (L2). Legends go below, on rows
    // of their own, so a legend that comes with a longer span can't push
    // anything aside or overflow in German (T2).
    // The value follows every sample through [liveValue], without
    // rebuilding the card.
    final liveValue = this.liveValue;
    final tick = valueTick;
    Widget valueText(String v) => ValueText(
      v,
      key: const Key('chart-value'),
      style: AppText.value(context),
    );
    final header = PanelHeader(
      title: title,
      info: tooltip,
      trailing: [
        if (liveValue != null && tick != null)
          ListenableBuilder(
            listenable: tick,
            builder: (context, _) => switch (liveValue()) {
              final v? => valueText(v),
              null => const SizedBox.shrink(),
            },
          )
        else if (value != null)
          valueText(value!),
        ?action,
        if (onExport != null)
          IconButton(
            key: const Key('chart-export'),
            // As high as the title row and the switches in it (V2).
            constraints: const BoxConstraints.tightFor(
              width: ControlSize.dense,
              height: ControlSize.dense,
            ),
            padding: EdgeInsets.zero,
            iconSize: 18,
            tooltip: AppLocalizations.of(context).chartExportButton,
            icon: const Icon(Icons.file_download_outlined),
            onPressed: onExport,
          ),
      ],
    );
    final legend = this.legend == null
        ? null
        : SizedBox(
            height: _legendHeight,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Tooltip(
                message: this.legend,
                constraints: const BoxConstraints(maxWidth: 320),
                child: _AveragePeakLegend(color: color!),
              ),
            ),
          );
    return Panel(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.sm,
        Space.lg,
        Space.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          ?legend,
          if (devices.isNotEmpty) ...[
            const SizedBox(height: Space.xxs),
            _DeviceLegend(entries: devices),
          ],
          if (appLegend != null) ...[
            const SizedBox(height: Space.xxs),
            appLegend!,
          ],
          const SizedBox(height: Space.sm),
          // The legends' lines come off the chart, so charts side by side
          // end at the same height.
          if (fit)
            child
          else
            SizedBox(
              height:
                  ChartHeight.of(context) -
                  (legend == null ? 0 : _legendHeight) -
                  (devices.isEmpty ? 0 : _DeviceLegend.height + 2) -
                  (appLegend == null ? 0 : _AppLegend.height + 2),
              child: child,
            ),
          if (footer != null) ...[const SizedBox(height: Space.sm), footer!],
        ],
      ),
    );
  }
}

/// One device in a chart's legend: its line and its value at the right
/// edge.
class _DeviceEntry {
  const _DeviceEntry(
    this.label,
    this.line,
    this.value, {
    this.tooltip,
    this.removed = false,
  });

  /// The device was unplugged: [value] says so in words.
  final bool removed;

  final String label;
  final ChartLine line;
  final String? value;
  final String? tooltip;
}

/// The devices of a chart, each with a sample of its line, so they are
/// told apart by colour and dash, and its current value.
class _DeviceLegend extends StatelessWidget {
  const _DeviceLegend({required this.entries});

  final List<_DeviceEntry> entries;

  /// One line; more devices than fit scroll sideways.
  static const height = 20.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = AppTokens.of(context).muted;
    return SizedBox(
      height: height,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          key: const Key('device-legend'),
          spacing: Space.lg,
          children: [
            for (final e in entries)
              Tooltip(
                message: e.tooltip ?? '',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size(16, 10),
                      painter: ChartLineSample(e.line),
                    ),
                    const SizedBox(width: Space.xs),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        e.label,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                    if (e.value != null) ...[
                      const SizedBox(width: Space.sm),
                      Text(
                        e.value!,
                        style: e.removed
                            ? text.bodySmall?.copyWith(color: muted)
                            : numberStyle(text.bodySmall),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The lines, legend and tooltip of a mirrored network chart: each
/// adapter's download above zero and its upload below (or, with
/// [uploadAbove], the other way round), both in the adapter's colour and
/// dash, lightly filled. With several adapters, their sum lies behind as a
/// faint area of the same hue, so each adapter's share of the whole shows.
/// With [only], just that adapter (by index, keeping its look) and the sum.
typedef _MirroredAdapters = (
  List<ChartLine>,
  List<_DeviceEntry>,
  List<ChartTooltipRow> Function(int),
);

_MirroredAdapters _mirroredAdapters(
  AdapterDirections directions, {
  required ChartColors colors,
  required bool dark,
  required String Function(String key) label,
  required String Function(double) rate,
  required int endMs,
  required int goneAfter,
  required String removed,
  required String allAdapters,
  required String virtualHint,
  required String Function(String value, String peak) withPeak,
  bool uploadAbove = false,
  int? only,
}) {
  final down = uploadAbove ? -1.0 : 1.0;
  List<ChartPoint> signed(List<ChartPoint> points, double sign) => sign > 0
      ? points
      : [for (final p in points) ChartPoint(p.timestampMs, -p.value)];
  ChartPoint? last(List<ChartPoint> points) {
    for (final p in points.reversed) {
      if (p.timestampMs <= endMs) return p;
    }
    return null;
  }

  String both(ChartPoint? d, ChartPoint? u) =>
      '↓ ${rate(d?.value ?? 0)}  ↑ ${rate(u?.value ?? 0)}';

  final lines = <ChartLine>[];
  final entries = <_DeviceEntry>[];
  final rows = <(String, ChartLine, DeviceSeries, DeviceSeries)>[];
  // The sum first, so it lies behind the adapters.
  ChartLine? totalLine;
  if (directions.hasTotal) {
    final color = colors.network;
    totalLine = ChartLine(
      signed(directions.totalReceived, down),
      color,
      background: true,
    );
    lines
      ..add(totalLine)
      ..add(
        ChartLine(signed(directions.totalSent, -down), color, background: true),
      );
  }
  for (final (i, received) in directions.received.indexed) {
    if (only != null && only != i) continue;
    final sent = directions.sent[i];
    final other = received.key == otherDevicesKey;
    final style = deviceLine(
      const [],
      colors.network,
      i,
      other: colors.textSecondary,
      isOther: other,
      dark: dark,
    );
    final downLine = ChartLine(
      signed(received.points, down),
      style.color,
      dash: style.dash,
      fill: true,
    );
    final upLine = ChartLine(
      signed(sent.points, -down),
      style.color,
      dash: style.dash,
      fill: true,
    );
    lines
      ..add(downLine)
      ..add(upLine);
    final d = last(received.points), u = last(sent.points);
    final gone = d == null || d.timestampMs < endMs - goneAfter;
    final name = label(received.key);
    entries.add(
      _DeviceEntry(
        name,
        downLine,
        gone && !other ? removed : both(d, u),
        tooltip: received.label == virtualAdapterLabel ? virtualHint : null,
        removed: gone && !other,
      ),
    );
    rows.add((name, downLine, received, sent));
  }
  if (totalLine != null) {
    entries.add(
      _DeviceEntry(
        allAdapters,
        totalLine,
        both(last(directions.totalReceived), last(directions.totalSent)),
        tooltip: directions.hasVirtual ? virtualHint : null,
      ),
    );
  }

  // The busiest first; adapters idle at that moment left out, so the
  // values that matter stand out. The sum of all comes last.
  List<ChartTooltipRow> at(int ms) {
    (double, double?) valueAt(DeviceSeries s) {
      final p = nearest(s.points, ms, (p) => p.timestampMs);
      if (p == null || (p.timestampMs - ms).abs() > goneAfter) return (0, null);
      final peak = s.peaks == null
          ? null
          : nearest(s.peaks!, ms, (p) => p.timestampMs)?.value;
      return (p.value, peak);
    }

    String format((double, double?) v) =>
        v.$2 == null ? rate(v.$1) : withPeak(rate(v.$1), rate(v.$2!));
    double load((double, double?) v) => math.max(v.$1, v.$2 ?? 0);
    final values = [
      for (final (name, line, down, up) in rows)
        (name, line, valueAt(down), valueAt(up)),
    ];
    final zero = rate(0);
    bool busy((double, double?) v) => rate(load(v)) != zero;
    final shown = values.where((v) => busy(v.$3) || busy(v.$4)).toList()
      ..sort(
        (a, b) => (load(b.$3) + load(b.$4)).compareTo(load(a.$3) + load(a.$4)),
      );
    final total = totalLine;
    return [
      for (final (name, line, down, up) in shown)
        ChartTooltipRow(
          name,
          '↓ ${format(down)}',
          second: '↑ ${format(up)}',
          line: line,
        ),
      if (total != null)
        ChartTooltipRow(
          allAdapters,
          '↓ ${format(valueAt(DeviceSeries('', directions.totalReceived)))}',
          second:
              '↑ ${format(valueAt(DeviceSeries('', directions.totalSent)))}',
          line: total,
        ),
    ];
  }

  return (lines, entries, at);
}

/// The look of the [index]th device line in a chart of [base] colour: a
/// lighter or darker step of the resource's hue, and a dash pattern, so
/// devices stay apart without colour alone.

ChartLine deviceLine(
  List<ChartPoint> points,
  Color base,
  int index, {
  required Color other,
  bool isOther = false,
  bool dark = false,
}) {
  if (isOther) return ChartLine(points, other, dash: const [2, 3]);
  // Steps that keep their contrast to the surface: darker ones on light,
  // lighter ones on dark.
  final steps = dark
      ? const [0.0, 0.16, -0.1, 0.28]
      : const [0.0, -0.14, 0.08, -0.24];
  const dashes = <List<double>?>[
    null,
    [6, 4],
    [2, 3],
    [9, 3, 2, 3],
  ];
  final hsl = HSLColor.fromColor(base);
  final step = steps[index % steps.length];
  return ChartLine(
    points,
    hsl.withLightness((hsl.lightness + step).clamp(0.2, 0.85)).toColor(),
    dash: dashes[index % dashes.length],
  );
}

/// Names the two lines of a stored chart: the area is the average, the thin
/// line the peak.
class _AveragePeakLegend extends StatelessWidget {
  const _AveragePeakLegend({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: ChartColors.of(context).textSecondary);
    return Row(
      key: const Key('average-peak-legend'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 10,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.35),
            border: Border(top: BorderSide(color: color, width: 2)),
          ),
        ),
        const SizedBox(width: Space.xs),
        Text(l10n.chartAverage, style: style),
        const SizedBox(width: Space.md),
        Container(width: 14, height: 1.5, color: color.withValues(alpha: 0.75)),
        const SizedBox(width: Space.xs),
        Text(l10n.chartPeak, style: style),
      ],
    );
  }
}

/// The CPU clock right now, small in the CPU chart's header; a click
/// shows or hides the clock's chart under the CPU's.
class _ClockButton extends StatelessWidget {
  const _ClockButton({
    required this.value,
    required this.shown,
    required this.onPressed,
  });

  final String value;
  final bool shown;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = shown ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Tooltip(
      message: '${l10n.clockTitle}: ${shown ? l10n.clockHide : l10n.clockShow}',
      waitDuration: const Duration(milliseconds: 800),
      child: Material(
        color: shown ? scheme.secondaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: InkWell(
          key: const Key('cpu-clock'),
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.speed, size: 16, color: color),
                ...[
                  const SizedBox(width: 4),
                  Text(
                    value,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Per-core usage as small meters, all in the CPU hue.
/// Switches the CPU chart between the total and one chart per core.
class _PerCoreSwitch extends StatelessWidget {
  const _PerCoreSwitch({
    required this.perCore,
    required this.enabled,
    required this.onChanged,
  });

  final bool perCore;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 640;
    // Both choices side by side: the chosen one is marked, and nothing
    // moves under the pointer when switching back and forth (L1). A phone
    // has room for the icons only; their names are in the tooltips.
    return Tooltip(
      message: enabled ? l10n.perCoreSwitchHint : l10n.perCoreLiveOnly,
      waitDuration: const Duration(milliseconds: 800),
      child: SegmentedToggle<bool>(
        key: const Key('cpu-per-core'),
        dense: true,
        compact: narrow,
        options: [
          ToggleOption(
            false,
            l10n.perCoreTotal,
            icon: Icons.show_chart,
            enabled: enabled,
          ),
          ToggleOption(
            true,
            l10n.perCoreShow,
            icon: Icons.grid_view,
            enabled: enabled,
          ),
        ],
        selected: perCore && enabled,
        onChanged: onChanged,
      ),
    );
  }
}

/// The network chart's view: which direction lies above the zero line,
/// and all adapters in one chart or one chart each.
class _NetworkViewSwitch extends StatelessWidget {
  const _NetworkViewSwitch({
    required this.uploadAbove,
    required this.split,
    required this.canSplit,
    required this.onFlip,
    required this.onSplit,
  });

  final bool uploadAbove;
  final bool split;
  final bool canSplit;
  final VoidCallback onFlip;
  final ValueChanged<bool> onSplit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 640;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Space.xs,
      children: [
        // The arrows on the axis show which side is which; the tooltip
        // says it in words and what a click does.
        IconButton(
          key: const Key('network-flip'),
          tooltip: l10n.networkFlipHint(uploadAbove ? 'upload' : 'download'),
          visualDensity: VisualDensity.compact,
          iconSize: 18,
          onPressed: onFlip,
          icon: const Icon(Icons.swap_vert),
        ),
        // Both choices side by side, as for the processor (L1).
        Tooltip(
          message: canSplit ? l10n.networkSplitHint : l10n.networkSplitOne,
          waitDuration: const Duration(milliseconds: 800),
          child: SegmentedToggle<bool>(
            key: const Key('network-split-toggle'),
            dense: true,
            compact: narrow,
            options: [
              ToggleOption(
                false,
                l10n.networkCombined,
                icon: Icons.show_chart,
                enabled: canSplit,
              ),
              ToggleOption(
                true,
                l10n.networkSplit,
                icon: Icons.view_agenda_outlined,
                enabled: canSplit,
              ),
            ],
            selected: split,
            onChanged: onSplit,
          ),
        ),
      ],
    );
  }
}

/// Full-page message shown when system data can't be read.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: Space.md),
            Text(AppLocalizations.of(context).errorReadingSystemData),
            const SizedBox(height: Space.xs),
            Text('$error', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Display name of a drive: "Disk 0 (C:)" on Windows, the model (or device
/// name) on Linux.
String driveLabel(AppLocalizations l10n, DriveSample d) {
  if (windowsDriveName(d.name) case (final number, final letters)) {
    return letters.isEmpty
        ? l10n.driveNumber(number)
        : l10n.driveNumberLetters(number, letters);
  }
  return d.model ?? d.name;
}

/// Current activity of every physical drive.
class _DrivesCard extends StatelessWidget {
  const _DrivesCard({required this.drives, required this.color});

  final List<DriveSample> drives;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme;
    String rate(int v) => l10n.perSecond(formatBytes(v, locale));
    return Card(
      key: const Key('drives'),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.drivesTitle, style: text.titleSmall),
            for (final d in drives) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      driveLabel(l10n, d),
                      style: text.bodyMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (d.model != null && windowsDriveName(d.name) == null)
                    Text(d.name, style: text.bodySmall),
                ],
              ),
              const SizedBox(height: Space.xs),
              ClipRRect(
                borderRadius: Radii.small,
                child: LinearProgressIndicator(
                  value: d.activePercent / 100,
                  minHeight: 6,
                  color: color,
                ),
              ),
              const SizedBox(height: Space.xxs),
              Text(
                l10n.driveActivity(
                  formatPercent(d.activePercent, locale),
                  rate(d.readBytesPerSec),
                  rate(d.writeBytesPerSec),
                ),
                style: text.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String gpuEngineLabel(AppLocalizations l10n, GpuEngineType type) =>
    switch (type) {
      GpuEngineType.graphics => l10n.gpuEngineGraphics,
      GpuEngineType.compute => l10n.gpuEngineCompute,
      GpuEngineType.copy => l10n.gpuEngineCopy,
      GpuEngineType.video => l10n.gpuEngineVideo,
      GpuEngineType.videoDecode => l10n.gpuEngineVideoDecode,
      GpuEngineType.videoEncode => l10n.gpuEngineVideoEncode,
      GpuEngineType.videoProcessing => l10n.gpuEngineVideoProcessing,
      GpuEngineType.other => l10n.gpuEngineOther,
    };

/// Every graphics card: usage per kind of engine and memory.
class _GpusCard extends StatelessWidget {
  const _GpusCard({required this.gpus, required this.color, this.sensors});

  final List<GpuSample> gpus;
  final Color color;

  /// Each card's temperature and fan come from here, where reported.
  final SensorsSample? sensors;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = text.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String bytes(int v) => formatBytes(v, locale);
    String? memory(int? used, int? total, bool dedicated) {
      if (used == null) return null;
      if (total == null) {
        return dedicated
            ? l10n.gpuDedicatedUsed(bytes(used))
            : l10n.gpuSharedUsed(bytes(used));
      }
      return dedicated
          ? l10n.gpuDedicatedOfTotal(bytes(used), bytes(total))
          : l10n.gpuSharedOfTotal(bytes(used), bytes(total));
    }

    final cardSensors = gpuSensorsByCard(gpus, sensors);
    return Card(
      key: const Key('gpus'),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.gpusTitle, style: text.titleSmall),
            for (final g in gpus) ...[
              const SizedBox(height: Space.sm),
              Text(
                g.name,
                style: text.bodyMedium,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: Space.xs),
              if (g.engines.isEmpty)
                Text(l10n.gpuNoEngineData, style: muted)
              else
                Wrap(
                  spacing: Space.lg,
                  runSpacing: Space.sm,
                  children: [
                    for (final e in g.engines)
                      SizedBox(
                        width: 150,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    gpuEngineLabel(l10n, e.engine),
                                    style: text.bodySmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  formatPercent(e.percent, locale),
                                  style: text.bodySmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: Space.xxs),
                            ClipRRect(
                              borderRadius: Radii.small,
                              child: LinearProgressIndicator(
                                value: e.percent / 100,
                                minHeight: 6,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              for (final line in [
                memory(g.dedicatedUsedBytes, g.dedicatedTotalBytes, true),
                memory(g.sharedUsedBytes, g.sharedTotalBytes, false),
              ].nonNulls) ...[
                const SizedBox(height: Space.xs),
                Tooltip(
                  message: l10n.gpuMemoryHint,
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: Text(line, style: text.bodySmall),
                ),
              ],
              if (cardSensors.temperatures[g.id] != null ||
                  cardSensors.fans[g.id] != null) ...[
                const SizedBox(height: Space.xs),
                // About as wide as the engines above, so label and value
                // stay in one glance on wide windows.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 482),
                  child: GpuSensorRows(
                    key: Key('gpu-sensors-${g.id}'),
                    temperatures: cardSensors.temperatures[g.id] ?? const [],
                    fans: cardSensors.fans[g.id] ?? const [],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

IconData eventIcon(EventKind kind) => switch (kind) {
  EventKind.cpuSpike => Icons.speed,
  EventKind.diskBusy => Icons.storage,
  EventKind.swapping => Icons.swap_vert,
  EventKind.swapGrew => Icons.move_down,
  EventKind.processStarted => Icons.play_circle_outline,
  EventKind.processEnded => Icons.stop_circle_outlined,
  EventKind.antivirusScan => Icons.shield_outlined,
  EventKind.systemUpdate => Icons.system_update_alt,
  EventKind.searchIndexing => Icons.manage_search,
  EventKind.maintenance => Icons.build_outlined,
  EventKind.crashReport => Icons.report_outlined,
  EventKind.bigFile => Icons.file_download_outlined,
  EventKind.cacheGrew => Icons.cached,
};

String eventText(AppLocalizations l10n, String locale, MonitorEvent e) {
  final process = e.process ?? '?';
  return switch (e.kind) {
    EventKind.cpuSpike =>
      e.process == null
          ? l10n.eventCpuSpikeSpread(
              formatPercent(e.percent ?? 0, locale),
              platformOs,
            )
          : l10n.eventCpuSpike(formatPercent(e.percent ?? 0, locale), process),
    EventKind.diskBusy => l10n.eventDiskBusy(
      e.drive == null ? '?' : driveLabel(l10n, e.drive!),
    ),
    EventKind.swapping => l10n.eventSwapping,
    EventKind.swapGrew => switch ((e.process, e.processBytes)) {
      (final p?, final b?) when b > 0 => l10n.eventSwapGrewBy(
        formatBytes(e.bytes ?? 0, locale),
        p,
        formatBytes(b, locale),
      ),
      _ => l10n.eventSwapGrew(formatBytes(e.bytes ?? 0, locale)),
    },
    EventKind.processStarted => l10n.eventProcessStarted(process),
    EventKind.processEnded => l10n.eventProcessEnded(process),
    EventKind.antivirusScan => l10n.eventAntivirusScan(process),
    EventKind.systemUpdate => l10n.eventSystemUpdate(process),
    EventKind.searchIndexing => l10n.eventSearchIndexing(process),
    EventKind.maintenance => l10n.eventMaintenance(process),
    EventKind.crashReport => l10n.eventCrashReport(process),
    EventKind.bigFile => l10n.eventBigFile(
      _fileName(e.path ?? '?'),
      formatBytes(e.bytes ?? 0, locale),
    ),
    EventKind.cacheGrew => l10n.eventCacheGrew(
      formatBytes(e.bytes ?? 0, locale),
      e.path ?? '?',
    ),
  };
}

String _fileName(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? path : path.substring(i + 1);
}

/// Notable moments in the time span shown, newest first. Always the same
/// height, so the charts below don't move when events come and go.
class _EventsCard extends StatefulWidget {
  const _EventsCard({
    required this.events,
    required this.onShow,
    required this.time,
    this.onPoint,
  });

  /// Called with the time of the entry under the mouse, and with `null`
  /// when it leaves, so the charts can point out its marker.
  final ValueChanged<int?>? onPoint;

  /// Formats the time of an event.
  final String Function(int timestampMs) time;

  final List<MonitorEvent> events;
  final ValueChanged<MonitorEvent> onShow;

  @override
  State<_EventsCard> createState() => _EventsCardState();
}

class _EventsCardState extends State<_EventsCard> {
  static const _rowHeight = 36.0;
  static const _rows = 4;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.events;
    final onShow = widget.onShow;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurfaceVariant;
    final newestFirst = events.reversed.toList();
    return Card(
      key: const Key('events'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.md,
          Space.md,
          Space.md,
          Space.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // The title gives way first on narrow screens; the count
                // stays at the right edge.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          l10n.eventsTitle,
                          style: text.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: Space.iconGap),
                      Tooltip(
                        message: l10n.eventsHint,
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: const Icon(Icons.info_outline, size: 18),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                Text(
                  l10n.eventsCount(events.length),
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            SizedBox(
              height: _rowHeight * _rows,
              child: newestFirst.isEmpty
                  ? Center(
                      child: Text(
                        l10n.eventsNone,
                        style: text.bodyMedium?.copyWith(color: muted),
                      ),
                    )
                  : Scrollbar(
                      controller: _scroll,
                      // Visible when there are more events than rows.
                      thumbVisibility: newestFirst.length > _rows,
                      child: ListView.builder(
                        controller: _scroll,
                        key: const Key('event-list'),
                        itemCount: newestFirst.length,
                        itemExtent: _rowHeight,
                        itemBuilder: (context, i) {
                          final e = newestFirst[i];
                          final crash = e.kind == EventKind.crashReport;
                          return Tooltip(
                            // The full text (rows can be cut off on narrow
                            // screens) and what a click does.
                            message:
                                '${eventText(l10n, locale, e)}\n'
                                '${l10n.eventShowHint}',
                            waitDuration: const Duration(milliseconds: 600),
                            child: InkWell(
                              key: Key('event-$i'),
                              borderRadius: Radii.medium,
                              onTap: () => onShow(e),
                              onHover: (inside) => widget.onPoint?.call(
                                inside ? e.timestampMs : null,
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(width: Space.xs),
                                  Icon(
                                    eventIcon(e.kind),
                                    size: 18,
                                    color: crash
                                        ? ToneColors.of(context, Tone.critical)
                                        : muted,
                                  ),
                                  const SizedBox(width: Space.md),
                                  SizedBox(
                                    width: 72,
                                    child: Text(
                                      widget.time(e.timestampMs),
                                      style: text.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      eventText(l10n, locale, e),
                                      style: text.bodyMedium,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  // Room for the scrollbar.
                                  const SizedBox(width: Space.md),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Names what is shown below the key figures, with a way back to the
/// summary.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.hint,
    this.onBack,
    this.action,
  });

  final String title;
  final String hint;
  final VoidCallback? onBack;

  /// Beside the back button, such as the CPU clock's.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tokens = AppTokens.of(context);
    // The same height with and without the button.
    return SizedBox(
      key: const Key('overview-section'),
      height: 40,
      child: Row(
        children: [
          Text(
            title,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: tokens.muted),
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(width: Space.sm),
            action,
            const SizedBox(width: Space.sm),
          ],
          if (onBack != null)
            // Narrow windows keep the room for the hint: just the arrow.
            MediaQuery.sizeOf(context).width < 640
                ? IconButton(
                    key: const Key('overview-back'),
                    tooltip: AppLocalizations.of(context).overviewBack,
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back),
                  )
                : TextButton.icon(
                    key: const Key('overview-back'),
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: Text(AppLocalizations.of(context).overviewBack),
                  ),
        ],
      ),
    );
  }
}
