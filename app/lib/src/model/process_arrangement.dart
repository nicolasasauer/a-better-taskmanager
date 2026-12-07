import '../rust/api/monitor.dart';

/// Columns the process list can be sorted by.
enum ProcessSortKey { name, pid, cpu, memory, disk, gpu }

/// Filters and sorts a process list.
///
/// [query] matches name, executable path or PID (case-insensitive).
/// If [frozenOrder] is given (PIDs in display order), it takes precedence
/// over sorting: known processes keep their position, new ones are appended
/// in sorted order, and exited ones disappear. This stops rows from jumping
/// while the user is pointing at the list.
List<ProcessSample> arrangeProcesses(
  List<ProcessSample> processes, {
  String query = '',
  ProcessSortKey sortKey = ProcessSortKey.cpu,
  bool descending = true,
  List<int>? frozenOrder,
}) {
  final q = query.trim().toLowerCase();
  final filtered = q.isEmpty
      ? List.of(processes)
      : [
          for (final p in processes)
            if (p.name.toLowerCase().contains(q) ||
                (p.exePath?.toLowerCase().contains(q) ?? false) ||
                p.pid.toString() == q)
              p,
        ];

  int compare(ProcessSample a, ProcessSample b) {
    final c = switch (sortKey) {
      ProcessSortKey.name => a.name.toLowerCase().compareTo(
        b.name.toLowerCase(),
      ),
      ProcessSortKey.pid => a.pid.compareTo(b.pid),
      ProcessSortKey.cpu => a.cpuPercent.compareTo(b.cpuPercent),
      ProcessSortKey.memory => a.memoryBytes.compareTo(b.memoryBytes),
      ProcessSortKey.disk => diskBytesPerSec(a).compareTo(diskBytesPerSec(b)),
      ProcessSortKey.gpu => (a.gpuPercent ?? -1).compareTo(b.gpuPercent ?? -1),
    };
    // Stable tie-breaker so equal values don't shuffle between updates.
    final result = c != 0 ? c : a.pid.compareTo(b.pid);
    return descending ? -result : result;
  }

  filtered.sort(compare);
  if (frozenOrder == null) return filtered;

  final position = {
    for (var i = 0; i < frozenOrder.length; i++) frozenOrder[i]: i,
  };
  final known = [
    for (final p in filtered)
      if (position.containsKey(p.pid)) p,
  ]..sort((a, b) => position[a.pid]!.compareTo(position[b.pid]!));
  final added = [
    for (final p in filtered)
      if (!position.containsKey(p.pid)) p,
  ];
  return [...known, ...added];
}

/// Combined disk read and write rate of a process.
int diskBytesPerSec(ProcessSample p) =>
    p.diskReadBytesPerSec + p.diskWriteBytesPerSec;
