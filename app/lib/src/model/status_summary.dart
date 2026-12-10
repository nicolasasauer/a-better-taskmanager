import '../rust/api/history.dart';
import '../rust/api/status.dart';
import 'devices.dart';
import 'events.dart';
import 'memory_pressure.dart';
import 'monitor_controller.dart';
import 'process_history.dart';
import 'stored_history.dart';

/// Decides the traffic light and its causes from readings; the previous
/// live summary is passed back for hysteresis. The Rust core by default.
typedef StatusSummarizer = StatusSummary Function(
  StatusReadings readings,
  StatusSummary? previous,
);

StatusSummary rustStatusSummarizer(
  StatusReadings readings,
  StatusSummary? previous,
) => summarizeStatus(readings: readings, previous: previous);

/// What the status line describes: the last moments, a moment picked in a
/// chart, or the span shown while paused.
sealed class StatusSpan {
  const StatusSpan();
}

class LiveSpan extends StatusSpan {
  const LiveSpan();
}

class MomentSpan extends StatusSpan {
  const MomentSpan(this.ms);
  final int ms;

  @override
  bool operator ==(Object other) => other is MomentSpan && other.ms == ms;

  @override
  int get hashCode => ms.hashCode;
}

class RangeSpan extends StatusSpan {
  const RangeSpan(this.fromMs, this.toMs);
  final int fromMs;
  final int toMs;

  @override
  bool operator ==(Object other) =>
      other is RangeSpan && other.fromMs == fromMs && other.toMs == toMs;

  @override
  int get hashCode => Object.hash(fromMs, toMs);
}

/// Keeps the status line calm: live, it is decided again at most once per
/// [minInterval] of sample time (and passed the previous answer for its
/// hysteresis); a moment or span in the past is decided once per input.
class StatusTracker {
  StatusTracker({
    StatusSummarizer? summarize,
    this.minInterval = const Duration(seconds: 1),
  }) : _summarize = summarize ?? rustStatusSummarizer;

  final StatusSummarizer _summarize;
  final Duration minInterval;

  StatusSummary? _live;
  int? _liveAtMs;
  Object? _pastKey;
  StatusSummary? _past;

  /// The live summary at sample time [nowMs]; [readings] is only asked for
  /// when it is decided again.
  StatusSummary live(int nowMs, StatusReadings Function() readings) {
    final at = _liveAtMs;
    final live = _live;
    if (live != null &&
        at != null &&
        nowMs >= at &&
        nowMs - at < minInterval.inMilliseconds) {
      return live;
    }
    _liveAtMs = nowMs;
    return _live = _summarize(readings(), live);
  }

  /// The summary of a past moment or span; decided again only when [key]
  /// (everything the readings depend on) changes.
  StatusSummary past(Object key, StatusReadings Function() readings) {
    final known = _past;
    if (known != null && _pastKey == key) return known;
    _pastKey = key;
    return _past = _summarize(readings(), null);
  }
}

/// How far around a picked moment the readings are averaged, as live.
const statusMomentSpan = Duration(seconds: 2);

/// Live, the readings are averaged over this span: a single spike doesn't
/// count, a load that stays shows at once.
const statusLiveSpan = Duration(seconds: 2);

/// Events this close to a picked moment belong to it.
const statusMomentEvents = Duration(seconds: 5);

/// The readings for the status line from what [controller] keeps in
/// memory: the last moments ([LiveSpan]), or a moment or span of the last
/// minutes.
StatusReadings memoryReadings(MonitorController controller, StatusSpan span) {
  final latest = controller.latest;
  final nowMs = latest?.timestampMs ?? 0;
  final half = statusMomentSpan.inMilliseconds ~/ 2;
  final (fromMs, toMs) = switch (span) {
    LiveSpan() => (nowMs - statusLiveSpan.inMilliseconds, nowMs),
    MomentSpan(:final ms) => (ms - half, ms + half),
    RangeSpan(:final fromMs, :final toMs) => (fromMs, toMs),
  };
  final live = span is LiveSpan;
  final processes = switch (span) {
    LiveSpan() => [
      for (final p in controller.processes.value ?? const [])
        StatusProcess(
          pid: p.pid,
          name: p.name,
          cpuPercent: p.cpuPercent,
          memoryBytes: p.memoryBytes,
          diskBytesPerSec: p.diskReadBytesPerSec + p.diskWriteBytesPerSec,
          gpuPercent: p.gpuPercent ?? 0,
        ),
    ],
    MomentSpan(:final ms) => _processes(
      controller.processHistory.processesAt(ms),
    ),
    RangeSpan(:final fromMs, :final toMs) => _processes(
      controller.processHistory.averageIn(fromMs, toMs),
    ),
  };

  // Each drive's active time, averaged over the span.
  final drives = <String, (double, int)>{};
  for (final p in _within(
    controller.drive,
    (p) => p.timestampMs,
    fromMs,
    toMs,
  )) {
    for (final d in p.drives) {
      final (sum, n) = drives[d.name] ?? (0.0, 0);
      drives[d.name] = (sum + d.activePercent, n + 1);
    }
  }
  if (drives.isEmpty && !live) {
    // A moment between two readings: the one covering it.
    final near = controller.driveAt(toMs);
    if (near != null && (near.timestampMs - toMs).abs() <= 2000) {
      for (final d in near.drives) {
        drives[d.name] = (d.activePercent, 1);
      }
    }
  }

  // Memory pressure as the memory tile classifies it, from the span's
  // averages (live: as the tile shows it now).
  final MemoryPressure pressure;
  if (live) {
    pressure = controller.memoryPressure;
  } else {
    final memory = averageIn(controller.memory, fromMs, toMs);
    final total = latest?.memoryTotalBytes ?? 0;
    final pageOut = _within(
      controller.paging,
      (p) => p.timestampMs,
      // A moment: the few seconds before it, as live.
      span is MomentSpan
          ? toMs - MonitorController.pressureSpan.inMilliseconds
          : fromMs,
      toMs,
    ).map((p) => p.outBytesPerSec).toList();
    pressure = memory == null
        ? MemoryPressure.relaxed
        : classifyMemoryPressure(
            usedBytes: (memory / 100 * total).round(),
            totalBytes: total,
            recentPageOutBytesPerSec: pageOut.isEmpty
                ? 0
                : pageOut.reduce((a, b) => a + b) / pageOut.length,
          );
  }

  final eventsFrom = span is MomentSpan
      ? span.ms - statusMomentEvents.inMilliseconds
      : fromMs;
  final eventsTo = span is MomentSpan
      ? span.ms + statusMomentEvents.inMilliseconds
      : toMs;
  return StatusReadings(
    live: live,
    fromMs: live ? fromMs : eventsFrom,
    toMs: live ? toMs : eventsTo,
    cpuPercent: averageIn(controller.cpu, fromMs, toMs),
    memory: _pressure(pressure),
    drives: [
      for (final MapEntry(key: name, value: (sum, n)) in drives.entries)
        StatusDrive(name: name, activePercent: sum / n),
    ],
    gpuPercent: averageIn(controller.gpuChart, fromMs, toMs),
    networkBytesPerSec: averageIn(
      controller.networkChart,
      fromMs,
      toMs,
    )?.round(),
    processes: processes,
    events: [for (final e in controller.events) statusEvent(e)],
  );
}

/// The readings for a moment or span of the history on disk, from the
/// [window] read for the charts and, for a moment, its stored [processes]
/// (`null` while they are read).
StatusReadings storedReadings(
  StoredWindow window,
  StatusSpan span, {
  List<HistoryProcess>? processes,
}) {
  final (fromMs, toMs) = switch (span) {
    // A stored moment is a span starting there, as wide as a chart point.
    MomentSpan(:final ms) => (ms, ms + _pointWidth(window)),
    RangeSpan(:final fromMs, :final toMs) => (fromMs, toMs),
    LiveSpan() => (window.fromMs, window.toMs),
  };
  final half = _pointWidth(window) ~/ 2;
  double? avg(StoredSeries s) =>
      averageIn(s.average, fromMs - half, toMs - half);

  // The busiest drive with its active time (the history keeps each drive
  // where it was recorded with devices; otherwise all drives as one).
  final drives = <StatusDrive>[];
  for (final d in window.drives) {
    final v = averageIn(d.points, fromMs - half, toMs - half);
    if (v != null) {
      drives.add(
        StatusDrive(
          name: d.key == otherDevicesKey ? '' : d.key,
          activePercent: v,
        ),
      );
    }
  }
  if (drives.isEmpty) {
    final v = avg(window.diskActive);
    if (v != null) drives.add(StatusDrive(name: '', activePercent: v));
  }
  final memory = avg(window.memory);
  final pageOut = avg(window.paging);
  final pressure = memory == null
      ? MemoryPressure.relaxed
      : classifyMemoryPressure(
          usedBytes: (memory * 1000).round(),
          totalBytes: 100 * 1000,
          recentPageOutBytesPerSec: pageOut ?? 0,
        );
  final eventsFrom = span is MomentSpan
      ? fromMs - statusMomentEvents.inMilliseconds
      : fromMs;
  return StatusReadings(
    live: false,
    fromMs: eventsFrom,
    toMs: toMs,
    cpuPercent: avg(window.cpu),
    memory: _pressure(pressure),
    drives: drives,
    gpuPercent: avg(window.gpu),
    networkBytesPerSec: avg(window.network)?.round(),
    processes: [
      for (final p in processes ?? const <HistoryProcess>[])
        StatusProcess(
          pid: p.pid,
          name: p.name,
          cpuPercent: p.cpu,
          memoryBytes: p.memory,
          diskBytesPerSec: p.disk,
          gpuPercent: p.gpu ?? 0,
        ),
    ],
    events: [for (final e in window.events) statusEvent(e)],
  );
}

/// The span one chart point of [window] stands for.
int _pointWidth(StoredWindow window) {
  final points = window.cpu.average;
  if (points.length < 2) return 60000;
  return points[1].timestampMs - points[0].timestampMs;
}

/// The average of the [points] from [fromMs] to [toMs], or `null` if there
/// are none.
double? averageIn(List<ChartPoint> points, int fromMs, int toMs) {
  var sum = 0.0;
  var n = 0;
  for (final p in _within(points, (p) => p.timestampMs, fromMs, toMs)) {
    sum += p.value;
    n++;
  }
  return n == 0 ? null : sum / n;
}

/// The [points] (sorted by time) from [fromMs] to [toMs].
Iterable<T> _within<T>(
  List<T> points,
  int Function(T) timestampOf,
  int fromMs,
  int toMs,
) sync* {
  // Binary search for the first one, as the lists are long.
  var lo = 0;
  var hi = points.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (timestampOf(points[mid]) < fromMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  for (var i = lo; i < points.length; i++) {
    if (timestampOf(points[i]) > toMs) break;
    yield points[i];
  }
}

List<StatusProcess> _processes(List<ProcessLoad>? list) => [
  for (final p in list ?? const <ProcessLoad>[])
    StatusProcess(
      pid: p.pid,
      name: p.name,
      cpuPercent: p.cpu,
      memoryBytes: p.memory,
      diskBytesPerSec: p.disk,
      gpuPercent: p.gpu,
    ),
];

StatusMemoryPressure _pressure(MemoryPressure p) => switch (p) {
  MemoryPressure.relaxed => StatusMemoryPressure.relaxed,
  MemoryPressure.tight => StatusMemoryPressure.tight,
  MemoryPressure.swapping => StatusMemoryPressure.swapping,
};

/// An event marker as the status line's rules know it.
StatusEvent statusEvent(MonitorEvent e) => StatusEvent(
  timestampMs: e.timestampMs,
  kind: StatusEventKind.values.byName(e.kind.name),
  process: e.process,
  pid: e.pid,
  percent: e.percent,
  drive: e.drive?.name,
);

/// Readings with nothing measured (e.g. while the history is read).
StatusReadings emptyStatusReadings(StatusSpan span) => const StatusReadings(
  live: false,
  fromMs: 0,
  toMs: 0,
  memory: StatusMemoryPressure.relaxed,
  drives: [],
  processes: [],
  events: [],
);
