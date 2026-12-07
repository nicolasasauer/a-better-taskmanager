import 'dart:async';

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'time_window.dart';

/// One point of a time series: a timestamp and a value.
@immutable
class ChartPoint {
  const ChartPoint(this.timestampMs, this.value);

  final int timestampMs;
  final double value;
}

/// Subscribes to the sample stream once and keeps the derived state that
/// all pages share: the history for the charts and the latest process list.
///
/// Listeners of the controller itself are notified on every sample (up to
/// 10× per second); [processes] only changes when a new process list arrives
/// (about once per second), so the process page doesn't rebuild needlessly.
class MonitorController extends ChangeNotifier {
  MonitorController(
    Stream<SystemSample> samples, {
    this.window = const Duration(seconds: 60),
  }) : _history = TimeWindow(
         window: window,
         timestampMsOf: (s) => s.timestampMs,
       ) {
    _subscription = samples.listen(_onSample, onError: _onError);
  }

  /// Time span of the history.
  final Duration window;

  final TimeWindow<SystemSample> _history;
  late final StreamSubscription<SystemSample> _subscription;

  /// Latest process list, or `null` until the first one arrives.
  final ValueNotifier<List<ProcessSample>?> processes = ValueNotifier(null);

  List<SystemSample> _samples = const [];
  List<ChartPoint> _cpu = const [];
  List<ChartPoint> _memory = const [];
  List<double> _smoothedCores = const [];
  Object? _error;

  /// Samples in the current window, oldest first.
  List<SystemSample> get samples => _samples;
  SystemSample? get latest => _history.latest;
  List<ChartPoint> get cpu => _cpu;
  List<ChartPoint> get memory => _memory;

  /// Per-core usage, smoothed over roughly 300 ms (see [_smooth]).
  List<double> get smoothedCores => _smoothedCores;
  Object? get error => _error;

  static double memoryPercent(SystemSample s) => s.memoryTotalBytes == 0
      ? 0
      : s.memoryUsedBytes / s.memoryTotalBytes * 100;

  void _onSample(SystemSample sample) {
    final previous = _history.latest;
    _history.add(sample);
    _samples = _history.toList();
    _cpu = [for (final s in _samples) ChartPoint(s.timestampMs, s.cpuTotal)];
    _memory = [
      for (final s in _samples) ChartPoint(s.timestampMs, memoryPercent(s)),
    ];
    final intervalMs = previous == null
        ? 0
        : sample.timestampMs - previous.timestampMs;
    _smoothedCores = _smooth(_smoothedCores, sample.cpuPerCore, intervalMs);
    final list = sample.processes;
    if (list != null) processes.value = list;
    notifyListeners();
  }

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
