import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'monitor_controller.dart';

/// Throughput of the network adapters at one point in time. The totals count
/// the physical ones only: what a virtual one (WSL, a VPN) carries also passes
/// a physical one, or never leaves the computer.
@immutable
class NetworkPoint {
  const NetworkPoint(
    this.timestampMs,
    this.receivedBytesPerSec,
    this.sentBytesPerSec, {
    this.adapters = const [],
  });

  /// Each adapter's own reading.
  final List<NetworkSample> adapters;

  final int timestampMs;
  final int receivedBytesPerSec;
  final int sentBytesPerSec;

  int get totalBytesPerSec => receivedBytesPerSec + sentBytesPerSec;

  static NetworkPoint of(int timestampMs, List<NetworkSample> adapters) {
    final physical = adapters.where((n) => !n.isVirtual);
    return NetworkPoint(
      timestampMs,
      physical.fold(0, (sum, n) => sum + n.receivedBytesPerSec),
      physical.fold(0, (sum, n) => sum + n.sentBytesPerSec),
      adapters: adapters,
    );
  }
}

/// Active time of the busiest drive at one point in time – the drive that
/// limits how responsive the system feels.
@immutable
class DrivePoint {
  const DrivePoint(
    this.timestampMs,
    this.activePercent,
    this.busiest, {
    this.drives = const [],
  });

  /// Each drive's own reading.
  final List<DriveSample> drives;

  final int timestampMs;
  final double activePercent;

  /// The busiest drive, or `null` if no drive was active.
  final DriveSample? busiest;

  /// Read + write of all drives, in bytes per second.
  int get bytesPerSec => drives.fold(
    0,
    (sum, d) => sum + d.readBytesPerSec.toInt() + d.writeBytesPerSec.toInt(),
  );

  static DrivePoint of(int timestampMs, List<DriveSample> drives) {
    DriveSample? busiest;
    for (final d in drives) {
      if (busiest == null || d.activePercent > busiest.activePercent) {
        busiest = d;
      }
    }
    return DrivePoint(
      timestampMs,
      busiest?.activePercent ?? 0,
      busiest == null || busiest.activePercent <= 0 ? null : busiest,
      drives: drives,
    );
  }
}

/// Overall usage of [gpu] as the Windows Task Manager shows it: its
/// busiest engine. `null` when the driver doesn't report engine usage.
double? gpuUsage(GpuSample gpu) => gpu.engines.isEmpty
    ? null
    : gpu.engines.map((e) => e.percent).reduce(math.max);

/// The busiest engine of [gpu], or `null` if none was active.
GpuEngineSample? busiestEngine(GpuSample gpu) {
  GpuEngineSample? busiest;
  for (final e in gpu.engines) {
    if (e.percent > (busiest?.percent ?? 0)) busiest = e;
  }
  return busiest;
}

/// Usage of the busiest GPU at one point in time.
@immutable
class GpuPoint {
  const GpuPoint(
    this.timestampMs,
    this.percent,
    this.busiest, {
    this.gpus = const [],
  });

  /// Each GPU's own reading.
  final List<GpuSample> gpus;

  final int timestampMs;
  final double percent;

  /// The busiest GPU, or `null` if no GPU was active.
  final GpuSample? busiest;

  /// `null` when no GPU reports its usage.
  static GpuPoint? of(int timestampMs, List<GpuSample> gpus) {
    GpuSample? busiest;
    double? max;
    for (final g in gpus) {
      final usage = gpuUsage(g);
      if (usage != null && (max == null || usage > max)) {
        max = usage;
        busiest = g;
      }
    }
    if (max == null) return null;
    return GpuPoint(timestampMs, max, max <= 0 ? null : busiest, gpus: gpus);
  }
}

/// The element of [points] (sorted by time) closest to [timestampMs].
T? nearest<T>(List<T> points, int timestampMs, int Function(T) timestampOf) {
  if (points.isEmpty) return null;
  var lo = 0;
  var hi = points.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (timestampOf(points[mid]) < timestampMs) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  if (lo > 0 &&
      (timestampOf(points[lo - 1]) - timestampMs).abs() <
          (timestampOf(points[lo]) - timestampMs).abs()) {
    return points[lo - 1];
  }
  return points[lo];
}

/// Windows drive instances look like `0 C: D:` (disk number, then the drive
/// letters on it). Returns the number and the letters, or `null` for other
/// names (Linux device names such as `nvme0n1`).
(int, String)? windowsDriveName(String name) {
  final m = RegExp(r'^(\d+)\s*(.*)$').firstMatch(name);
  if (m == null) return null;
  return (int.parse(m.group(1)!), m.group(2)!.trim());
}

/// One device's line in a chart: a drive, an adapter, a GPU engine.
@immutable
class DeviceSeries {
  const DeviceSeries(this.key, this.points, {this.peaks, this.label});

  /// The highest value in each span, for stored history (whose [points]
  /// are averages).
  final List<ChartPoint>? peaks;

  /// How the device is shown, where the series says (stored history): a
  /// drive's model, a GPU's name. For a network adapter,
  /// [virtualAdapterLabel] or `null`.
  final String? label;

  /// Identifies the device (its name, or GPU and engine), for its label and
  /// colour.
  final String key;

  /// Sorted by time; a device that was unplugged simply has no points then.
  final List<ChartPoint> points;
}

/// Most devices a chart shows as lines of their own; the rest are folded
/// into one line (their highest value), so a chart stays readable.
const maxDeviceLines = 4;

/// Key of the line that folds the devices beyond [maxDeviceLines].
const otherDevicesKey = '';

/// Splits [points] into one series per device. [values] gives each
/// device's value at a point. With more than [maxDeviceLines] devices, the
/// busiest ones (by their peak) keep their own line and the others become
/// one [otherDevicesKey] line of their highest value. Lines are ordered by
/// key, so a device keeps its place (and colour) while others come and go.
List<DeviceSeries> splitByDevice<T>(
  List<T> points,
  int Function(T) timestampOf,
  Iterable<(String, double)> Function(T) values,
) {
  final byKey = <String, List<ChartPoint>>{};
  final peak = <String, double>{};
  for (final p in points) {
    final t = timestampOf(p);
    for (final (key, v) in values(p)) {
      (byKey[key] ??= []).add(ChartPoint(t, v));
      peak[key] = math.max(peak[key] ?? 0, v);
    }
  }
  final keys = byKey.keys.toList()..sort();
  if (keys.length <= maxDeviceLines) {
    return [for (final k in keys) DeviceSeries(k, byKey[k]!)];
  }
  final kept = (keys.toList()..sort((a, b) => peak[b]!.compareTo(peak[a]!)))
      .take(maxDeviceLines - 1)
      .toSet();
  final other = <ChartPoint>[];
  for (final p in points) {
    double? highest;
    for (final (key, v) in values(p)) {
      if (!kept.contains(key)) highest = math.max(highest ?? 0, v);
    }
    if (highest != null) other.add(ChartPoint(timestampOf(p), highest));
  }
  return [
    for (final k in keys)
      if (kept.contains(k)) DeviceSeries(k, byKey[k]!),
    DeviceSeries(otherDevicesKey, other),
  ];
}

/// [series] with at most [maxDeviceLines] lines, as [splitByDevice] folds
/// them: the busiest keep their own, the rest share one line of their
/// highest value per moment.
List<DeviceSeries> foldDevices(List<DeviceSeries> series) {
  if (series.length <= maxDeviceLines) return series;
  double peakOf(DeviceSeries s) =>
      (s.peaks ?? s.points).fold(0.0, (m, p) => math.max(m, p.value));
  final kept = (series.toList()..sort((a, b) => peakOf(b).compareTo(peakOf(a))))
      .take(maxDeviceLines - 1)
      .map((s) => s.key)
      .toSet();
  final other = <int, double>{};
  for (final s in series) {
    if (kept.contains(s.key)) continue;
    for (final p in s.points) {
      other[p.timestampMs] = math.max(other[p.timestampMs] ?? 0, p.value);
    }
  }
  final times = other.keys.toList()..sort();
  return [
    for (final s in series)
      if (kept.contains(s.key)) s,
    DeviceSeries(otherDevicesKey, [
      for (final t in times) ChartPoint(t, other[t]!),
    ]),
  ];
}

/// [DeviceSeries.label] of a virtual network adapter (`VIRTUAL_ADAPTER` in
/// Rust), whose traffic is not part of the total.
const virtualAdapterLabel = 'virtual';

/// Download and upload of each adapter: [received] and [sent] hold the
/// same keys in the same order, so an adapter keeps one colour on both
/// sides of a mirrored chart.
@immutable
class AdapterDirections {
  const AdapterDirections(
    this.received,
    this.sent, {
    this.totalReceived = const [],
    this.totalSent = const [],
    this.hasVirtual = false,
  });

  static const empty = AdapterDirections([], []);

  final List<DeviceSeries> received;
  final List<DeviceSeries> sent;

  /// The sum of the physical adapters (folded or not) in each direction,
  /// sorted by time; see [NetworkPoint] for why virtual ones don't count.
  final List<ChartPoint> totalReceived;
  final List<ChartPoint> totalSent;

  /// Whether some adapters are virtual, so the sum leaves them out.
  final bool hasVirtual;

  /// Whether there are several adapters, so their sum says more than each.
  bool get hasTotal => received.length > 1;

  bool get isEmpty => received.isEmpty;

  /// Each adapter's download and upload in [points] (live readings).
  static AdapterDirections ofPoints(List<NetworkPoint> points) {
    final received = <String, List<ChartPoint>>{};
    final sent = <String, List<ChartPoint>>{};
    final virtual = <String>{};
    for (final p in points) {
      for (final a in p.adapters) {
        if (a.isVirtual) virtual.add(a.name);
        (received[a.name] ??= []).add(
          ChartPoint(p.timestampMs, a.receivedBytesPerSec.toDouble()),
        );
        (sent[a.name] ??= []).add(
          ChartPoint(p.timestampMs, a.sentBytesPerSec.toDouble()),
        );
      }
    }
    final keys = received.keys.toList()..sort();
    DeviceSeries series(String key, List<ChartPoint> points) => DeviceSeries(
      key,
      points,
      label: virtual.contains(key) ? virtualAdapterLabel : null,
    );
    return fold(
      [for (final k in keys) series(k, received[k]!)],
      [for (final k in keys) series(k, sent[k]!)],
    );
  }

  /// [received] and [sent] (each sorted by key) paired by adapter, with at
  /// most [maxDeviceLines] adapters: the busiest (by their peak in either
  /// direction) keep their own, the rest share one [otherDevicesKey] line
  /// per direction, as [foldDevices] does.
  static AdapterDirections fold(
    List<DeviceSeries> received,
    List<DeviceSeries> sent,
  ) {
    final down = {for (final s in received) s.key: s};
    final up = {for (final s in sent) s.key: s};
    final keys = {...down.keys, ...up.keys}.toList()..sort();
    if (keys.isEmpty) return empty;
    List<ChartPoint> sum(List<DeviceSeries> series) {
      final total = <int, double>{};
      for (final s in series) {
        if (s.label == virtualAdapterLabel) continue;
        for (final p in s.points) {
          total[p.timestampMs] = (total[p.timestampMs] ?? 0) + p.value;
        }
      }
      final times = total.keys.toList()..sort();
      return [for (final t in times) ChartPoint(t, total[t]!)];
    }

    final totalReceived = sum(received);
    final totalSent = sum(sent);
    final hasVirtual = [
      ...received,
      ...sent,
    ].any((s) => s.label == virtualAdapterLabel);
    DeviceSeries none(String key) => DeviceSeries(key, const []);
    if (keys.length <= maxDeviceLines) {
      return AdapterDirections(
        [for (final k in keys) down[k] ?? none(k)],
        [for (final k in keys) up[k] ?? none(k)],
        totalReceived: totalReceived,
        totalSent: totalSent,
        hasVirtual: hasVirtual,
      );
    }
    double peakOf(DeviceSeries? s) => s == null
        ? 0
        : (s.peaks ?? s.points).fold(0.0, (m, p) => math.max(m, p.value));
    double busiest(String k) => math.max(peakOf(down[k]), peakOf(up[k]));
    final kept =
        (keys.toList()..sort((a, b) => busiest(b).compareTo(busiest(a))))
            .take(maxDeviceLines - 1)
            .toSet();
    DeviceSeries rest(Map<String, DeviceSeries> byKey) {
      final highest = <int, double>{};
      for (final MapEntry(:key, :value) in byKey.entries) {
        if (kept.contains(key)) continue;
        for (final p in value.points) {
          highest[p.timestampMs] = math.max(
            highest[p.timestampMs] ?? 0,
            p.value,
          );
        }
      }
      final times = highest.keys.toList()..sort();
      return DeviceSeries(otherDevicesKey, [
        for (final t in times) ChartPoint(t, highest[t]!),
      ]);
    }

    return AdapterDirections(
      [
        for (final k in keys)
          if (kept.contains(k)) down[k] ?? none(k),
        rest(down),
      ],
      [
        for (final k in keys)
          if (kept.contains(k)) up[k] ?? none(k),
        rest(up),
      ],
      totalReceived: totalReceived,
      totalSent: totalSent,
      hasVirtual: hasVirtual,
    );
  }
}

/// Key of [engine]'s line on [gpu]: the GPU's id and the engine type.
String gpuEngineKey(GpuSample gpu, GpuEngineType engine) =>
    '${gpu.id}\u0000${engine.name}';
