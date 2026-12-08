import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';

/// Throughput of all physical network adapters at one point in time.
@immutable
class NetworkPoint {
  const NetworkPoint(
    this.timestampMs,
    this.receivedBytesPerSec,
    this.sentBytesPerSec,
  );

  final int timestampMs;
  final int receivedBytesPerSec;
  final int sentBytesPerSec;

  int get totalBytesPerSec => receivedBytesPerSec + sentBytesPerSec;

  static NetworkPoint of(int timestampMs, List<NetworkSample> adapters) =>
      NetworkPoint(
        timestampMs,
        adapters.fold(0, (sum, n) => sum + n.receivedBytesPerSec),
        adapters.fold(0, (sum, n) => sum + n.sentBytesPerSec),
      );
}

/// Active time of the busiest drive at one point in time – the drive that
/// limits how responsive the system feels.
@immutable
class DrivePoint {
  const DrivePoint(this.timestampMs, this.activePercent, this.busiest);

  final int timestampMs;
  final double activePercent;

  /// The busiest drive, or `null` if no drive was active.
  final DriveSample? busiest;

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
  const GpuPoint(this.timestampMs, this.percent, this.busiest);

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
    return GpuPoint(timestampMs, max, max <= 0 ? null : busiest);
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
