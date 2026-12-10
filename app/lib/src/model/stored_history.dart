import 'package:flutter/foundation.dart';

import '../rust/api/history.dart';
import 'app_stacks.dart';
import 'events.dart';
import 'devices.dart';
import 'monitor_controller.dart';
import 'process_history.dart' show ProcessMetric;

/// Averages and peaks of one metric over a time window.
class StoredSeries {
  const StoredSeries(this.average, this.peak);

  static const empty = StoredSeries([], []);

  final List<ChartPoint> average;
  final List<ChartPoint> peak;

  bool get isEmpty => average.isEmpty;
}

/// A time window read from the history on disk, prepared for the charts.
class StoredWindow {
  StoredWindow({
    required this.fromMs,
    required this.toMs,
    required List<HistoryPointSample> points,
    this.events = const [],
    this.oldestMs,
    List<HistoryDeviceSeries> devices = const [],
    this._apps = const [],
  }) : _points = points,
       drives = _devices(devices, 0),
       adapters = _devices(devices, 1),
       gpuEngines = _devices(devices, 2),
       temperatures = _devices(devices, 3),
       fans = _devices(devices, 4),
       clock = _devices(devices, 5),
       batteryCharge = _devices(devices, 6),
       batteryPower = _devices(devices, 7),
       cpu = _series(points, (p) => (p.cpuAvg, p.cpuMax)),
       memory = _series(points, (p) {
         if (p.memoryTotal <= 0) return (null, null);
         return (
           p.memoryUsedAvg / p.memoryTotal * 100,
           p.memoryUsedMax / p.memoryTotal * 100,
         );
       }),
       paging = _series(points, (p) => (p.pageOutAvg, p.pageOutMax)),
       // Only the peak is stored: swap use changes slowly.
       swap = _series(points, (p) => (p.swapUsedMax, p.swapUsedMax)),
       diskActive = _series(points, (p) => (p.diskActiveAvg, p.diskActiveMax)),
       disk = _series(points, (p) => (p.diskAvg, p.diskMax)),
       network = _series(points, (p) => (p.netAvg, p.netMax)),
       gpu = _series(points, (p) => (p.gpuAvg, p.gpuMax));

  final int fromMs;
  final int toMs;
  final List<HistoryPointSample> _points;
  final List<HistoryAppPoints> _apps;

  /// Which entry of the stored app points holds a metric.
  static const _appMetrics = [
    ProcessMetric.cpu,
    ProcessMetric.memory,
    ProcessMetric.disk,
    ProcessMetric.gpu,
  ];

  final _stacks = <ProcessMetric, (int, AppStack)>{};

  /// [metric] per app over the window (CPU, memory, disk or GPU), the
  /// busiest apps on their own and the rest as "Other"; empty for another
  /// metric or history without processes. The same object is returned
  /// while [previous] stays the same.
  AppStack appStack(ProcessMetric metric, {List<String> previous = const []}) {
    final index = _appMetrics.indexOf(metric);
    if (index < 0 || index >= _apps.length) return AppStack.empty;
    final key = Object.hashAll(previous);
    final hit = _stacks[metric];
    if (hit != null && hit.$1 == key) return hit.$2;
    final points = _apps[index];
    final stack = points.timestampsMs.isEmpty
        ? AppStack.empty
        : AppStack.of(
            timestampsMs: Int64List.fromList([
              for (final t in points.timestampsMs) t.toInt(),
            ]),
            apps: {
              for (final a in points.apps)
                a.name.toLowerCase(): (a.name, a.values),
            },
            rest: points.rest,
            previous: previous,
          );
    _stacks[metric] = (key, stack);
    return stack;
  }

  final List<MonitorEvent> events;

  /// When the oldest stored data was recorded, if any.
  final int? oldestMs;

  final StoredSeries cpu;
  final StoredSeries memory;
  final StoredSeries paging;
  final StoredSeries swap;
  final StoredSeries diskActive;
  final StoredSeries disk;
  final StoredSeries network;
  final StoredSeries gpu;

  /// Each drive's active time, adapter's throughput and GPU engine type's
  /// usage (averages, with their peaks), sorted by key; empty in history
  /// written before devices were stored.
  final List<DeviceSeries> drives;
  final List<DeviceSeries> adapters;
  final List<DeviceSeries> gpuEngines;

  /// The sensors (see `DeviceKind` in Rust): each chip's hottest sensor in
  /// °C, each fan in RPM, the CPU clock in MHz (average and fastest core),
  /// each battery's charge in percent and its power in watts. Empty in
  /// history written before sensors were stored.
  final List<DeviceSeries> temperatures;
  final List<DeviceSeries> fans;
  final List<DeviceSeries> clock;
  final List<DeviceSeries> batteryCharge;
  final List<DeviceSeries> batteryPower;

  static List<DeviceSeries> _devices(List<HistoryDeviceSeries> all, int kind) {
    final series = [
      for (final s in all)
        if (s.kind == kind)
          DeviceSeries(
            s.device,
            [
              for (final (i, t) in s.timestampsMs.indexed)
                ChartPoint(t.toInt(), s.avg[i].toDouble()),
            ],
            peaks: [
              for (final (i, t) in s.timestampsMs.indexed)
                ChartPoint(t.toInt(), s.max[i].toDouble()),
            ],
            label: s.label,
          ),
    ]..sort((a, b) => a.key.compareTo(b.key));
    return foldDevices(series);
  }

  /// The span starting at [timestampMs] (as given by a chart point).
  HistoryPointSample? at(int timestampMs) {
    var lo = 0;
    var hi = _points.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_points[mid].timestampMs < timestampMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < _points.length && _points[lo].timestampMs == timestampMs
        ? _points[lo]
        : null;
  }

  static StoredSeries _series(
    List<HistoryPointSample> points,
    (num?, num?) Function(HistoryPointSample) values,
  ) {
    final average = <ChartPoint>[];
    final peak = <ChartPoint>[];
    for (final p in points) {
      final (avg, max) = values(p);
      if (avg == null) continue;
      average.add(ChartPoint(p.timestampMs, avg.toDouble()));
      peak.add(ChartPoint(p.timestampMs, (max ?? avg).toDouble()));
    }
    return average.isEmpty ? StoredSeries.empty : StoredSeries(average, peak);
  }
}

/// The highest of [series] at each moment, as one [StoredSeries] (the
/// averages' highest and the peaks' highest): e.g. the hottest chip.
StoredSeries storedMaxOf(List<DeviceSeries> series) {
  final average = <int, double>{};
  final peak = <int, double>{};
  for (final s in series) {
    for (final p in s.points) {
      final a = average[p.timestampMs];
      if (a == null || p.value > a) average[p.timestampMs] = p.value;
    }
    for (final p in s.peaks ?? s.points) {
      final m = peak[p.timestampMs];
      if (m == null || p.value > m) peak[p.timestampMs] = p.value;
    }
  }
  if (average.isEmpty) return StoredSeries.empty;
  final times = average.keys.toList()..sort();
  return StoredSeries(
    [for (final t in times) ChartPoint(t, average[t]!)],
    [for (final t in times) ChartPoint(t, peak[t] ?? average[t]!)],
  );
}
