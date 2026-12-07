import 'dart:async';

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'process_history.dart';
import 'time_window.dart';

/// One point of a time series: a timestamp and a value.
@immutable
class ChartPoint {
  const ChartPoint(this.timestampMs, this.value);

  final int timestampMs;
  final double value;
}

/// Subscribes to the sample stream once and keeps the derived state that
/// all pages share: the history for the charts (system totals and process
/// lists, see [retention]) and the latest process list.
///
/// Listeners of the controller itself are notified on every sample (up to
/// 10× per second); [processes] only changes when a new process list arrives
/// (about once per second), so the process page doesn't rebuild needlessly.
class MonitorController extends ChangeNotifier {
  MonitorController(
    Stream<SystemSample> samples, {
    this.retention = const Duration(minutes: 15),
  }) : _history = TimeWindow(
         window: retention,
         timestampMsOf: (s) => s.timestampMs,
       ),
       _cpuPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _memoryPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       processHistory = ProcessHistory(retention: retention) {
    _subscription = samples.listen(_onSample, onError: _onError);
  }

  /// How far back the history goes.
  final Duration retention;

  final TimeWindow<SystemSample> _history;
  final TimeWindow<ChartPoint> _cpuPoints;
  final TimeWindow<ChartPoint> _memoryPoints;

  /// Past process lists, for "which process was busy then?".
  final ProcessHistory processHistory;
  late final StreamSubscription<SystemSample> _subscription;

  /// Latest process list, or `null` until the first one arrives.
  final ValueNotifier<List<ProcessSample>?> processes = ValueNotifier(null);

  List<SystemSample> _samples = const [];
  List<ChartPoint> _cpu = const [];
  List<ChartPoint> _memory = const [];
  List<ChartPoint> _disk = const [];
  List<double> _smoothedCores = const [];
  Object? _error;

  /// Samples in the current window, oldest first.
  List<SystemSample> get samples => _samples;
  SystemSample? get latest => _history.latest;
  List<ChartPoint> get cpu => _cpu;
  List<ChartPoint> get memory => _memory;

  /// Combined disk read + write rate of all processes in bytes per second,
  /// one point per process list.
  List<ChartPoint> get disk => _disk;

  /// Per-core usage, smoothed over roughly 300 ms (see [_smooth]).
  List<double> get smoothedCores => _smoothedCores;
  Object? get error => _error;

  static double memoryPercent(SystemSample s) => s.memoryTotalBytes == 0
      ? 0
      : s.memoryUsedBytes / s.memoryTotalBytes * 100;

  void _onSample(SystemSample sample) {
    final previous = _history.latest;
    // Process lists are kept in compact form in [processHistory]; the
    // system history doesn't hold on to them.
    _history.add(sample.processes == null ? sample : _withoutProcesses(sample));
    _samples = _history.toList();
    _cpuPoints.add(ChartPoint(sample.timestampMs, sample.cpuTotal));
    _memoryPoints.add(ChartPoint(sample.timestampMs, memoryPercent(sample)));
    _cpu = _cpuPoints.toList();
    _memory = _memoryPoints.toList();
    final intervalMs = previous == null
        ? 0
        : sample.timestampMs - previous.timestampMs;
    _smoothedCores = _smooth(_smoothedCores, sample.cpuPerCore, intervalMs);
    final list = sample.processes;
    if (list != null) {
      processHistory.add(sample.timestampMs, list);
      _disk = [
        for (final (t, bytes) in processHistory.diskTotals())
          ChartPoint(t, bytes.toDouble()),
      ];
      processes.value = list;
    }
    notifyListeners();
  }

  static SystemSample _withoutProcesses(SystemSample s) => SystemSample(
    timestampMs: s.timestampMs,
    cpuTotal: s.cpuTotal,
    cpuPerCore: s.cpuPerCore,
    memoryUsedBytes: s.memoryUsedBytes,
    memoryTotalBytes: s.memoryTotalBytes,
    swapUsedBytes: s.swapUsedBytes,
    swapTotalBytes: s.swapTotalBytes,
    processCount: s.processCount,
  );

  void _onError(Object error) {
    _error = error;
    notifyListeners();
  }

  /// Exponential smoothing of per-core values. Per-core readings at short
  /// intervals are coarse (few OS clock ticks per sample), so they are
  /// smoothed over roughly 300 ms regardless of the sampling interval.
  static List<double> _smooth(
    List<double> previous,
    List<double> current,
    int intervalMs,
  ) {
    if (previous.length != current.length || intervalMs <= 0) {
      return List.of(current);
    }
    final alpha = intervalMs / (intervalMs + 300);
    return [
      for (var i = 0; i < current.length; i++)
        previous[i] + alpha * (current[i] - previous[i]),
    ];
  }

  @override
  void dispose() {
    _subscription.cancel();
    processes.dispose();
    super.dispose();
  }
}
