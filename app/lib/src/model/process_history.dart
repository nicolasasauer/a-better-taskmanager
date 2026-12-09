import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';

/// What a process contributed to, for "who caused this?" lookups.
enum ProcessMetric { cpu, memory, disk, swap, gpu }

/// A process and its value of one [ProcessMetric] at a point in time.
@immutable
class ProcessContribution {
  const ProcessContribution(this.pid, this.name, this.value);

  final int pid;
  final String name;

  /// CPU and GPU in percent, memory and swap in bytes, disk in bytes per
  /// second.
  final double value;
}

/// One stored process list, packed into typed arrays to keep a long history
/// small (roughly 37 bytes per process instead of a full object).
class _Frame {
  _Frame(this.timestampMs, List<ProcessSample> list)
    : pids = Int32List.fromList([for (final p in list) p.pid]),
      cpu = Float32List.fromList([for (final p in list) p.cpuPercent]),
      memory = Int64List.fromList([for (final p in list) p.memoryBytes]),
      disk = Int64List.fromList([
        for (final p in list) p.diskReadBytesPerSec + p.diskWriteBytesPerSec,
      ]),
      swap = Int64List.fromList([for (final p in list) p.swapBytes ?? 0]),
      gpu = Float32List.fromList([for (final p in list) p.gpuPercent ?? 0]);

  final int timestampMs;
  final Int32List pids;
  final Float32List cpu;
  final Int64List memory;
  final Int64List disk;
  final Int64List swap;
  final Float32List gpu;

  double valueAt(ProcessMetric metric, int i) => switch (metric) {
    ProcessMetric.cpu => cpu[i],
    ProcessMetric.memory => memory[i].toDouble(),
    ProcessMetric.disk => disk[i].toDouble(),
    ProcessMetric.swap => swap[i].toDouble(),
    ProcessMetric.gpu => gpu[i],
  };

  int get totalDisk => disk.fold(0, (sum, d) => sum + d);
}

/// History of process lists over [retention], to answer "which processes
/// were busy at that moment?" for any time in the past few minutes.
class ProcessHistory {
  ProcessHistory({required this.retention});

  final Duration retention;
  final ListQueue<_Frame> _frames = ListQueue();
  final Map<int, String> _names = {};
  final Map<int, int> _lastSeenMs = {};

  int get length => _frames.length;
  bool get isEmpty => _frames.isEmpty;

  /// Stores the process list taken at [timestampMs]. Older lists than the
  /// newest one are ignored.
  void add(int timestampMs, List<ProcessSample> processes) {
    if (_frames.isNotEmpty && timestampMs < _frames.last.timestampMs) return;
    _frames.addLast(_Frame(timestampMs, processes));
    for (final p in processes) {
      _names[p.pid] = p.name;
      _lastSeenMs[p.pid] = timestampMs;
    }
    final oldest = timestampMs - retention.inMilliseconds;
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
