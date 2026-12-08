import 'dart:math' as math;

import '../rust/api/process_details.dart';

/// Linux counts CPU time in clock ticks of 1/100 s (`USER_HZ`).
const _ticksPerSecond = 100;

/// Turns successive readings of a process's threads into how much of each
/// logical CPU the process used in between (0–1 per CPU).
class CoreActivity {
  Map<int, int>? _ticks;

  /// Takes a reading made [intervalMs] after the previous one and returns
  /// the use per CPU in between, or `null` for the first reading.
  List<double>? update(
    List<ThreadCpuSample> threads,
    int cores, {
    required int intervalMs,
  }) {
    final previous = _ticks;
    _ticks = {for (final t in threads) t.threadId: t.cpuTicks};
    if (previous == null || intervalMs <= 0) return null;
    final available = intervalMs / 1000 * _ticksPerSecond;
    final used = List<double>.filled(math.max(cores, 1), 0);
    for (final t in threads) {
      // New threads count from zero; their time fell into this interval
      // only if they started in it, which is close enough.
      final delta = t.cpuTicks - (previous[t.threadId] ?? t.cpuTicks);
      if (delta <= 0 || t.cpu >= used.length) continue;
      used[t.cpu] += delta / available;
    }
    return [for (final u in used) u.clamp(0.0, 1.0)];
  }
}

/// How many cores [cpuPercent] of the whole machine (0–100) amounts to.
double busyCores(double cpuPercent, int cores) => cpuPercent / 100 * cores;
