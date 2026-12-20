import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'app_stacks.dart';
import 'monitor_controller.dart' show ChartPoint;

/// What a process contributed to, for "who caused this?" lookups.
enum ProcessMetric {
  cpu,
  memory,
  disk,
  swap,
  gpu,

  /// Network bytes received per second.
  netReceived,

  /// Network bytes sent per second.
  netSent,

  /// Bytes read from the drives per second: the reading part of [disk].
  /// Kept last, with [diskWrite], as neither is stacked per app.
  diskRead,

  /// Bytes written to the drives per second: the writing part of [disk].
  diskWrite,
}

/// The metrics stacked per app ([ProcessHistory.appStack]): every one
/// before [ProcessMetric.diskRead]. Disk read and write are only drawn as
/// lines (the comparison), so they cost the stacks no memory.
const stackedProcessMetrics = ProcessMetric.diskRead;

/// A process and its value of one [ProcessMetric] at a point in time.
@immutable
class ProcessContribution {
  const ProcessContribution(this.pid, this.name, this.value);

  final int pid;
  final String name;

  /// CPU and GPU in percent, memory and swap in bytes, disk and network in
  /// bytes per second.
  final double value;
}

/// An app's share at a moment: the [ProcessContribution]s of all its
/// processes added up. [pid] and [name] are those of its busiest process;
/// [pids] lists all of them, busiest first.
class AppContribution extends ProcessContribution {
  const AppContribution(super.pid, super.name, super.value, this.pids);

  final List<int> pids;

  /// How many processes the app had.
  int get count => pids.length;
}

/// [processes] added up per app (programs with the same name, compared
/// without case), busiest app first, at most [count] of them: "rustc.exe
/// (6) 59 %" instead of six rows of 9.9 %.
List<AppContribution> groupByApp(
  Iterable<ProcessContribution> processes, {
  int count = 5,
}) {
  final byApp = <String, List<ProcessContribution>>{};
  for (final p in processes) {
    if (p.value <= 0) continue;
    byApp.putIfAbsent(p.name.toLowerCase(), () => []).add(p);
  }
  final apps = [
    for (final list in byApp.values)
      () {
        list.sort((a, b) => b.value.compareTo(a.value));
        return AppContribution(
          list.first.pid,
          list.first.name,
          list.fold(0.0, (sum, p) => sum + p.value),
          [for (final p in list) p.pid],
        );
      }(),
  ]..sort((a, b) => b.value.compareTo(a.value));
  return apps.take(count).toList();
}

/// A process's load: CPU and GPU in percent, memory in bytes, disk (read +
/// write) in bytes per second.
typedef ProcessLoad = ({
  int pid,
  String name,
  double cpu,
  int memory,
  int disk,
  double gpu,
});

/// What a process read from and wrote to the drives, in bytes per second.
typedef ProcessDisk = ({int pid, String name, int read, int write});

/// One stored process list, packed into typed arrays to keep a long history
/// small (roughly 45 bytes per process instead of a full object).
class _Frame {
  _Frame(this.timestampMs, List<ProcessSample> list)
    : pids = Int32List.fromList([for (final p in list) p.pid]),
      cpu = Float32List.fromList([for (final p in list) p.cpuPercent]),
      memory = Int64List.fromList([for (final p in list) p.memoryBytes]),
      diskRead = Int64List.fromList([
        for (final p in list) p.diskReadBytesPerSec,
      ]),
      diskWrite = Int64List.fromList([
        for (final p in list) p.diskWriteBytesPerSec,
      ]),
      swap = Int64List.fromList([for (final p in list) p.swapBytes ?? 0]),
      gpu = Float32List.fromList([for (final p in list) p.gpuPercent ?? 0]),
      netReceived = Int64List.fromList([
        for (final p in list) p.netReceivedBytesPerSec ?? 0,
      ]),
      netSent = Int64List.fromList([
        for (final p in list) p.netSentBytesPerSec ?? 0,
      ]),
      netKnown = list.any((p) => p.netReceivedBytesPerSec != null);

  final int timestampMs;
  final Int32List pids;
  final Float32List cpu;
  final Int64List memory;
  final Int64List diskRead;
  final Int64List diskWrite;
  final Int64List swap;
  final Float32List gpu;
  final Int64List netReceived;
  final Int64List netSent;

  /// Whether the list has the traffic of (some of) its processes.
  final bool netKnown;

  double valueAt(ProcessMetric metric, int i) => switch (metric) {
    ProcessMetric.cpu => cpu[i],
    ProcessMetric.memory => memory[i].toDouble(),
    ProcessMetric.disk => (diskRead[i] + diskWrite[i]).toDouble(),
    ProcessMetric.swap => swap[i].toDouble(),
    ProcessMetric.gpu => gpu[i],
    ProcessMetric.netReceived => netReceived[i].toDouble(),
    ProcessMetric.netSent => netSent[i].toDouble(),
    ProcessMetric.diskRead => diskRead[i].toDouble(),
    ProcessMetric.diskWrite => diskWrite[i].toDouble(),
  };

  int get totalDisk =>
      diskRead.fold(0, (sum, d) => sum + d) +
      diskWrite.fold(0, (sum, d) => sum + d);
}

/// History of process lists over [retention], to answer "which processes
/// were busy at that moment?" for any time in the past few minutes.
class ProcessHistory {
  ProcessHistory({required this.retention});

  final Duration retention;
  final ListQueue<_Frame> _frames = ListQueue();
  final Map<int, String> _names = {};
  final Map<int, int> _lastSeenMs = {};
  final Map<(String, ProcessMetric, bool), _AppSeries> _apps = {};
  final _stacks = LiveAppStacks(metrics: stackedProcessMetrics.index);

  int get length => _frames.length;
  bool get isEmpty => _frames.isEmpty;

  /// Forgets every stored list (e.g. after the clock was set back).
  void clear() {
    _frames.clear();
    _names.clear();
    _lastSeenMs.clear();
    _apps.clear();
    _stacks.clear();
  }

  /// Stores the process list taken at [timestampMs]. Older lists than the
  /// newest one are ignored.
  void add(int timestampMs, List<ProcessSample> processes) {
    if (_frames.isNotEmpty && timestampMs < _frames.last.timestampMs) return;
    final frame = _Frame(timestampMs, processes);
    _frames.addLast(frame);
    for (final p in processes) {
      _names[p.pid] = p.name;
      _lastSeenMs[p.pid] = timestampMs;
    }
    _stacks.add(
      timestampMs,
      [for (final p in processes) p.name],
      [
        for (final m in ProcessMetric.values.take(stackedProcessMetrics.index))
          [for (var i = 0; i < processes.length; i++) frame.valueAt(m, i)],
      ],
    );
    final oldest = timestampMs - retention.inMilliseconds;
    _stacks.dropBefore(oldest);
    var dropped = false;
    while (_frames.first.timestampMs < oldest) {
      _frames.removeFirst();
      dropped = true;
    }
    if (dropped) {
      // Forget names of processes that appear in no stored list any more.
      final firstMs = _frames.first.timestampMs;
      _lastSeenMs.removeWhere((pid, seen) {
        final gone = seen < firstMs;
        if (gone) _names.remove(pid);
        return gone;
      });
    }
  }

  /// Total disk rate of all processes per stored list, oldest first.
  List<(int timestampMs, int bytesPerSec)> diskTotals() => [
    for (final f in _frames) (f.timestampMs, f.totalDisk),
  ];

  /// The [count] processes with the highest [metric] at [timestampMs],
  /// highest first. Processes with a value of 0 are left out.
  /// Returns the list's timestamp along with the result, or `null` if there
  /// is no history.
  (int timestampMs, List<ProcessContribution>)? topAt(
    int timestampMs,
    ProcessMetric metric, {
    int count = 5,
  }) {
    final frame = _covering(timestampMs);
    if (frame == null) return null;
    final indices =
        [
          for (var i = 0; i < frame.pids.length; i++)
            if (frame.valueAt(metric, i) > 0) i,
        ]..sort(
          (a, b) =>
              frame.valueAt(metric, b).compareTo(frame.valueAt(metric, a)),
        );
    return (
      frame.timestampMs,
      [
        for (final i in indices.take(count))
          ProcessContribution(
            frame.pids[i],
            _names[frame.pids[i]] ?? '${frame.pids[i]}',
            frame.valueAt(metric, i),
          ),
      ],
    );
  }

  /// [metric] of process [pid] in every stored list, oldest first; lists
  /// without the process are left out.
  List<(int timestampMs, double value)> seriesOf(
    int pid,
    ProcessMetric metric,
  ) {
    final series = <(int, double)>[];
    for (final f in _frames) {
      final i = f.pids.indexOf(pid);
      if (i >= 0) series.add((f.timestampMs, f.valueAt(metric, i)));
    }
    return series;
  }

  /// [metric] summed over all processes of the app [name] (its program
  /// name, case-insensitive) in every stored list, oldest first; 0 where
  /// none of them ran – or, with [gaps], NaN there, so a chart can leave
  /// the moments out instead of showing a process that wasn't running as
  /// idle.
  ///
  /// Kept up to date incrementally, so asking again on every redraw only
  /// looks at lists that arrived since; the same list object is returned
  /// while nothing changed.
  List<ChartPoint> seriesOfApp(
    String name,
    ProcessMetric metric, {
    bool gaps = false,
  }) {
    final key = (name.toLowerCase(), metric, gaps);
    // Only the few apps asked for lately are kept: the highlighted one and
    // those compared, a series per metric each.
    if (!_apps.containsKey(key) && _apps.length >= 48) _apps.clear();
    final series = _apps[key] ??= _AppSeries();
    if (_frames.isEmpty) {
      series.lastMs = -1;
      return series.points = const [];
    }
    final oldest = _frames.first.timestampMs;
    var points = series.points;
    var changed = false;
    if (points.isNotEmpty && points.first.timestampMs < oldest) {
      points = [
        for (final p in points)
          if (p.timestampMs >= oldest) p,
      ];
      changed = true;
    }
    final added = <ChartPoint>[];
    for (final f in _frames) {
      if (f.timestampMs <= series.lastMs) continue;
      var sum = 0.0;
      var running = false;
      for (var i = 0; i < f.pids.length; i++) {
        final n = _names[f.pids[i]];
        if (n != null && n.toLowerCase() == key.$1) {
          sum += f.valueAt(metric, i);
          running = true;
        }
      }
      added.add(ChartPoint(f.timestampMs, running || !gaps ? sum : double.nan));
    }
    if (added.isNotEmpty) {
      series.lastMs = added.last.timestampMs;
      points = [...points, ...added];
      changed = true;
    }
    if (changed) series.points = List.unmodifiable(points);
    return series.points;
  }

  /// [metric] per app (processes added up by program name) in the lists
  /// from [fromMs] to [toMs], the busiest apps on their own and the rest as
  /// "Other"; see [LiveAppStacks.stack] for [previous] and the caching.
  /// Not for [ProcessMetric.diskRead] and [ProcessMetric.diskWrite], which
  /// aren't stacked ([stackedProcessMetrics]).
  AppStack appStack(
    ProcessMetric metric,
    int fromMs,
    int toMs, {
    List<String> previous = const [],
  }) => _stacks.stack(metric.index, fromMs, toMs, previous: previous);

  /// Download and upload per app in the lists from [fromMs] to [toMs],
  /// both stacked with the same apps: those with the most traffic both
  /// ways together (see [appStack] for [previous]).
  (AppStack, AppStack) networkStacks(
    int fromMs,
    int toMs, {
    List<String> previous = const [],
  }) {
    final rx = ProcessMetric.netReceived.index;
    final tx = ProcessMetric.netSent.index;
    final keys = _stacks.topApps([rx, tx], fromMs, toMs, previous: previous);
    return (
      _stacks.stack(rx, fromMs, toMs, keys: keys),
      _stacks.stack(tx, fromMs, toMs, keys: keys),
    );
  }

  /// Whether the newest list knows the network traffic of its processes
  /// (Windows: only with administrator rights or the background service).
  bool get knowsNetwork => _frames.isNotEmpty && _frames.last.netKnown;

  /// The disk rate of all processes in the list that covers [timestampMs],
  /// with the interval it is an average over: from the list before it (or
  /// one second earlier for the first) to its own time. `null` if there is
  /// no history.
  ({int fromMs, int toMs, int bytesPerSec})? diskTotalAt(int timestampMs) {
    final i = _coveringIndex(timestampMs);
    if (i == null) return null;
    final frame = _frames.elementAt(i);
    final fromMs = i > 0
        ? _frames.elementAt(i - 1).timestampMs
        : frame.timestampMs - 1000;
    return (
      fromMs: fromMs,
      toMs: frame.timestampMs,
      bytesPerSec: frame.totalDisk,
    );
  }

  /// What each process read and wrote in the list that covers
  /// [timestampMs] (processes without disk traffic left out), with the
  /// interval it is an average over, as for [diskTotalAt]. `null` if there
  /// is no history.
  ({int fromMs, int toMs, List<ProcessDisk> processes})? diskAt(
    int timestampMs,
  ) {
    final i = _coveringIndex(timestampMs);
    if (i == null) return null;
    final frame = _frames.elementAt(i);
    final fromMs = i > 0
        ? _frames.elementAt(i - 1).timestampMs
        : frame.timestampMs - 1000;
    return (
      fromMs: fromMs,
      toMs: frame.timestampMs,
      processes: [
        for (var j = 0; j < frame.pids.length; j++)
          if (frame.diskRead[j] + frame.diskWrite[j] > 0)
            (
              pid: frame.pids[j],
              name: _names[frame.pids[j]] ?? '${frame.pids[j]}',
              read: frame.diskRead[j],
              write: frame.diskWrite[j],
            ),
      ],
    );
  }

  /// Every process in the list that covers [timestampMs], or `null` if no
  /// list was taken within [tolerance] of it (older than kept).
  List<ProcessLoad>? processesAt(
    int timestampMs, {
    Duration tolerance = const Duration(seconds: 5),
  }) {
    final frame = _covering(timestampMs);
    if (frame == null ||
        (frame.timestampMs - timestampMs).abs() > tolerance.inMilliseconds) {
      return null;
    }
    return [for (var i = 0; i < frame.pids.length; i++) _load(frame, i)];
  }

  /// Each process's average over the lists taken from [fromMs] to [toMs]
  /// (counting 0 for lists it is missing from), or `null` if there are
  /// none in that span.
  List<ProcessLoad>? averageIn(int fromMs, int toMs) {
    final sums = <int, ProcessLoad>{};
    var n = 0;
    for (final f in _frames) {
      if (f.timestampMs < fromMs) continue;
      if (f.timestampMs > toMs) break;
      n++;
      for (var i = 0; i < f.pids.length; i++) {
        final p = _load(f, i);
        final sum = sums[p.pid];
        sums[p.pid] = sum == null
            ? p
            : (
                pid: p.pid,
                name: p.name,
                cpu: sum.cpu + p.cpu,
                memory: sum.memory + p.memory,
                disk: sum.disk + p.disk,
                gpu: sum.gpu + p.gpu,
              );
      }
    }
    if (n == 0) return null;
    return [
      for (final p in sums.values)
        (
          pid: p.pid,
          name: p.name,
          cpu: p.cpu / n,
          memory: p.memory ~/ n,
          disk: p.disk ~/ n,
          gpu: p.gpu / n,
        ),
    ];
  }

  ProcessLoad _load(_Frame f, int i) => (
    pid: f.pids[i],
    name: _names[f.pids[i]] ?? '${f.pids[i]}',
    cpu: f.cpu[i],
    memory: f.memory[i],
    disk: f.diskRead[i] + f.diskWrite[i],
    gpu: f.gpu[i],
  );

  /// The list that covers [timestampMs]: per-process values are averages
  /// over the interval before each list, so that is the first list taken at
  /// or after the timestamp (or the newest one).
  _Frame? _covering(int timestampMs) {
    final i = _coveringIndex(timestampMs);
    return i == null ? null : _frames.elementAt(i);
  }

  int? _coveringIndex(int timestampMs) {
    if (_frames.isEmpty) return null;
    var lo = 0;
    var hi = _frames.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_frames.elementAt(mid).timestampMs < timestampMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == _frames.length ? lo - 1 : lo;
  }
}

/// The running sum of one app's metric, see [ProcessHistory.seriesOfApp].
class _AppSeries {
  List<ChartPoint> points = const [];
  int lastMs = -1;
}
