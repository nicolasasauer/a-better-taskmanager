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
       adapterDirections = AdapterDirections.fold(
         _devices(devices, 8, fold: false),
         _devices(devices, 9, fold: false),
       ),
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
    ProcessMetric.netReceived,
    ProcessMetric.netSent,
  ];

  final _stacks = <ProcessMetric, (int, AppStack)>{};

  /// [metric] per app over the window (CPU, memory, disk, GPU or network
  /// traffic), the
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

  (int, (AppStack, AppStack))? _network;

  /// Download and upload per app over the window, both stacked with the
  /// same apps: those with the most traffic both ways together. Empty in
  /// history without the traffic per process.
  (AppStack, AppStack) networkStacks({List<String> previous = const []}) {
    final rxIndex = _appMetrics.indexOf(ProcessMetric.netReceived);
    final txIndex = _appMetrics.indexOf(ProcessMetric.netSent);
    if (txIndex >= _apps.length) return (AppStack.empty, AppStack.empty);
    final key = Object.hashAll(previous);
    final hit = _network;
    if (hit != null && hit.$1 == key) return hit.$2;
    final rx = _apps[rxIndex], tx = _apps[txIndex];
    final totals = <String, double>{};
    for (final points in [rx, tx]) {
      for (final a in points.apps) {
        final k = a.name.toLowerCase();
        totals[k] = (totals[k] ?? 0) + a.values.fold(0.0, (s, v) => s + v);
      }
    }
    final keys = pickTopApps(totals, previous: previous);
    AppStack of(HistoryAppPoints points) => points.timestampsMs.isEmpty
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
            keys: keys,
          );
    final stacks = (of(rx), of(tx));
    _network = (key, stacks);
    return stacks;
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

  /// Each adapter's download and upload apart (see `DeviceKind` in Rust);
  /// empty in history written before they were stored apart, which has
  /// only their sum in [adapters].
  final AdapterDirections adapterDirections;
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

  static List<DeviceSeries> _devices(
    List<HistoryDeviceSeries> all,
    int kind, {
    bool fold = true,
  }) {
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
    return fold ? foldDevices(series) : series;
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

/// [stored] continued up to now with the samples kept in memory, so a
/// stored span scrolls live: the history is read again only every few
/// seconds (and its newest span may still be filling), while samples
/// arrive several times a second.
///
/// [live] are the samples in memory, oldest first, in the same unit as
/// [stored]. Stored spans from [cutMs] on are replaced: the samples after
/// it are summed up in spans of [spanMs] counted from [cutMs] (average and
/// peak, like the history), the newest of them still filling. The newest
/// sample itself ends both lines, so the chart reaches the right edge and
/// its marker shows the current reading at the sampling rate.
StoredSeries withLiveTail(
  StoredSeries stored,
  List<ChartPoint> live, {
  required int cutMs,
  required int spanMs,
}) {
  if (live.isEmpty || spanMs <= 0 || live.last.timestampMs < cutMs) {
    return stored;
  }
  // The first sample at or after the cut.
  var lo = 0;
  var hi = live.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (live[mid].timestampMs < cutMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  final average = [
    for (final p in stored.average)
      if (p.timestampMs < cutMs) p,
  ];
  final peak = [
    for (final p in stored.peak)
      if (p.timestampMs < cutMs) p,
  ];
  int? bucket;
  var sum = 0.0;
  var n = 0;
  var max = 0.0;
  void flush() {
    if (bucket == null) return;
    average.add(ChartPoint(bucket, sum / n));
    peak.add(ChartPoint(bucket, max));
  }

  for (var i = lo; i < live.length; i++) {
    final p = live[i];
    final b = cutMs + (p.timestampMs - cutMs) ~/ spanMs * spanMs;
    if (b != bucket) {
      flush();
      bucket = b;
      sum = 0;
      n = 0;
      max = p.value;
    }
    sum += p.value;
    n++;
    if (p.value > max) max = p.value;
  }
  flush();
  final newest = live.last;
  if (newest.timestampMs > bucket!) {
    average.add(newest);
    peak.add(newest);
  }
  return StoredSeries(average, peak);
}
