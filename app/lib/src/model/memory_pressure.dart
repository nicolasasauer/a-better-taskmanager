import 'package:flutter/foundation.dart';

/// How hard the system is pressed for memory.
enum MemoryPressure {
  /// Enough memory is available (a full cache is normal and healthy).
  relaxed,

  /// Little memory is left; the system may start paging soon.
  tight,

  /// Memory is being moved to the disk right now, which slows the PC down.
  swapping,
}

/// Memory moved between RAM and the disk at one point in time.
@immutable
class PagingPoint {
  const PagingPoint(this.timestampMs, this.inBytesPerSec, this.outBytesPerSec);

  final int timestampMs;

  /// Read back from the disk into memory.
  final int inBytesPerSec;

  /// Written from memory to the disk – the actual "swapping" signal.
  final int outBytesPerSec;

  int get totalBytesPerSec => inBytesPerSec + outBytesPerSec;
}

/// Below this share of available memory, memory is tight.
const tightAvailableShare = 0.10;

/// Above this share of the commit limit (Windows), memory is tight.
const tightCommitShare = 0.90;

/// Paging out at least this fast, averaged over a few seconds, counts as
/// swapping – if memory is also running low (see [classifyMemoryPressure]).
const swappingBytesPerSec = 1 << 20;

/// Classifies memory pressure.
///
/// Based on available memory, the commit charge and the paging-out rate,
/// not on "memory in use", because a full cache is normal. Paging out alone
/// is not enough: Windows also writes memory-mapped files and Linux may swap
/// idle pages early, both harmless while plenty of memory is free.
MemoryPressure classifyMemoryPressure({
  required int usedBytes,
  required int totalBytes,
  int? commitUsedBytes,
  int? commitLimitBytes,
  double recentPageOutBytesPerSec = 0,
}) {
  if (totalBytes <= 0) return MemoryPressure.relaxed;
  final available = (totalBytes - usedBytes) / totalBytes;
  final commit =
      commitUsedBytes != null &&
          commitLimitBytes != null &&
          commitLimitBytes > 0
      ? commitUsedBytes / commitLimitBytes
      : 0.0;
  final low = available < 0.25 || commit > 0.80;
  if (low && recentPageOutBytesPerSec >= swappingBytesPerSec) {
    return MemoryPressure.swapping;
  }
  if (available < tightAvailableShare || commit > tightCommitShare) {
    return MemoryPressure.tight;
  }
  return MemoryPressure.relaxed;
}
