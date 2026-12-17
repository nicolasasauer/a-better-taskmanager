import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'process_search.dart';

/// Columns the process list can be sorted by.
enum ProcessSortKey {
  name,
  pid,
  cpu,
  memory,
  disk,
  gpu,
  swap,
  diskRead,
  diskWrite,
  network,
  netReceived,
  netSent,
  started,
}

/// How the process list is laid out.
enum ProcessView {
  /// One row per process.
  list,

  /// Processes nested under their parent process.
  tree,

  /// Processes of the same executable combined into one expandable row.
  apps,
}

/// One visible row of the process list: a single process, or (in the apps
/// view) a group of processes of the same application.
@immutable
class ProcessRow {
  const ProcessRow({
    required this.key,
    required this.label,
    required this.cpuPercent,
    required this.memoryBytes,
    required this.diskBytesPerSec,
    this.diskReadBytesPerSec = 0,
    this.diskWriteBytesPerSec = 0,
    this.startTimeS,
    this.process,
    this.appExePath,
    this.gpuPercent,
    this.swapBytes,
    this.netReceivedBytesPerSec,
    this.netSentBytesPerSec,
    this.depth = 0,
    this.childCount = 0,
    this.expanded = false,
  });

  /// Stable identity across updates: `p:<pid>` for processes, `a:<app>` for
  /// application groups.
  final String key;
  final String label;

  /// The process this row shows, or `null` for an application group.
  final ProcessSample? process;

  /// The program of an application group, for its icon.
  final String? appExePath;
  final double cpuPercent;
  final int memoryBytes;
  final int diskBytesPerSec;
  final int diskReadBytesPerSec;
  final int diskWriteBytesPerSec;

  /// Start time in seconds since the Unix epoch; for a group, of the
  /// member that started first.
  final int? startTimeS;
  final double? gpuPercent;

  /// Memory not in RAM (see [ProcessSample.swapBytes]).
  final int? swapBytes;

  /// Network traffic per second; `null` where unknown (see
  /// [ProcessSample.netReceivedBytesPerSec]).
  final int? netReceivedBytesPerSec;
  final int? netSentBytesPerSec;

  /// Received and sent per second; `null` where unknown.
  int? get networkBytesPerSec =>
      netReceivedBytesPerSec == null && netSentBytesPerSec == null
      ? null
      : (netReceivedBytesPerSec ?? 0) + (netSentBytesPerSec ?? 0);

  /// Indentation level (tree view, group members).
  final int depth;

  /// Number of direct children (tree view) or members (application group).
  final int childCount;
  final bool expanded;

  bool get isGroup => process == null;
  bool get expandable => childCount > 0;
  int? get pid => process?.pid;
  String? get exePath => process?.exePath;

  /// Program and name to look the row's icon up by.
  String get iconName => process?.name ?? label;
  String? get iconExePath => process?.exePath ?? appExePath;
}

/// Row key of a single process.
String processKey(int pid) => 'p:$pid';

/// Combined disk read and write rate of a process.
int diskBytesPerSec(ProcessSample p) =>
    p.diskReadBytesPerSec + p.diskWriteBytesPerSec;

/// Whether [p] matches a search [query] (see [ProcessSearch]: name, path
/// and PID; tolerant of typos in the name). An empty query matches
/// everything.
bool matchesQuery(ProcessSample p, String query) =>
    ProcessSearch(query).matches(p);

/// Turns a process list into the rows to display.
///
/// - [search] (or else [query]) filters the processes, see [ProcessSearch].
///   In the tree view, ancestors of matches stay visible to keep the
///   context; in the apps view, a group shows its matching members.
///   Matching never changes the order.
/// - Rows are sorted by [sortKey]; in the tree view, siblings are sorted
///   among themselves.
/// - [frozenOrder] (row keys in their previous display order) takes
///   precedence over sorting: known rows keep their relative position, new
///   ones are appended after them (within their parent in the tree), and
///   rows that disappeared are dropped. This stops rows from jumping while
///   the user is pointing at the list.
/// - [collapsed]: tree nodes the user collapsed (all expanded by default).
/// - [expandedGroups]: app groups the user expanded (collapsed by default).
List<ProcessRow> buildProcessRows(
  List<ProcessSample> processes, {
  ProcessView view = ProcessView.list,
  String query = '',
  ProcessSearch? search,
  ProcessSortKey sortKey = ProcessSortKey.cpu,
  bool descending = true,
  List<String>? frozenOrder,
  Set<String> collapsed = const {},
  Set<String> expandedGroups = const {},
}) {
  final filter = search ?? ProcessSearch(query);
  bool matches(ProcessSample p) => filter.matches(p);

  final position = frozenOrder == null
      ? null
      : {for (var i = 0; i < frozenOrder.length; i++) frozenOrder[i]: i};
  void sortRows(List<ProcessRow> rows) =>
      rows.sort(_comparator(sortKey, descending, position));

  switch (view) {
    case ProcessView.list:
      final rows = [
        for (final p in processes)
          if (matches(p)) _processRow(p),
      ];
      sortRows(rows);
      return rows;
    case ProcessView.tree:
      return _treeRows(processes, matches, sortRows, collapsed);
    case ProcessView.apps:
      // An app's row is keyed by its process while it has one and by the
      // app once it has more: a frozen row keeps its place across that
      // change instead of jumping to the end under the pointer.
      if (position != null) {
        for (final p in processes) {
          final asProcess = position[processKey(p.pid)];
          final asApp = position[appKeyOf(p)];
          if (asProcess != null) {
            position.putIfAbsent(appKeyOf(p), () => asProcess);
          }
          if (asApp != null) {
            position.putIfAbsent(processKey(p.pid), () => asApp);
          }
        }
      }
      return _appRows(processes, matches, sortRows, expandedGroups);
  }
}

ProcessRow _processRow(
  ProcessSample p, {
  int depth = 0,
  int childCount = 0,
  bool expanded = false,
}) => ProcessRow(
  key: processKey(p.pid),
  label: p.name,
  process: p,
  cpuPercent: p.cpuPercent,
  memoryBytes: p.memoryBytes,
  diskBytesPerSec: diskBytesPerSec(p),
  diskReadBytesPerSec: p.diskReadBytesPerSec,
  diskWriteBytesPerSec: p.diskWriteBytesPerSec,
  startTimeS: p.startTimeS,
  gpuPercent: p.gpuPercent,
  swapBytes: p.swapBytes,
  netReceivedBytesPerSec: p.netReceivedBytesPerSec,
  netSentBytesPerSec: p.netSentBytesPerSec,
  depth: depth,
  childCount: childCount,
  expanded: expanded,
);

Comparator<ProcessRow> _comparator(
  ProcessSortKey sortKey,
  bool descending,
  Map<String, int>? frozen,
) {
  int byValue(ProcessRow a, ProcessRow b) {
    final c = switch (sortKey) {
      ProcessSortKey.name => a.label.toLowerCase().compareTo(
        b.label.toLowerCase(),
      ),
      ProcessSortKey.pid => (a.pid ?? -1).compareTo(b.pid ?? -1),
      ProcessSortKey.cpu => a.cpuPercent.compareTo(b.cpuPercent),
      ProcessSortKey.memory => a.memoryBytes.compareTo(b.memoryBytes),
      ProcessSortKey.disk => a.diskBytesPerSec.compareTo(b.diskBytesPerSec),
      ProcessSortKey.gpu => (a.gpuPercent ?? -1).compareTo(b.gpuPercent ?? -1),
      ProcessSortKey.swap => (a.swapBytes ?? -1).compareTo(b.swapBytes ?? -1),
      ProcessSortKey.diskRead => a.diskReadBytesPerSec.compareTo(
        b.diskReadBytesPerSec,
      ),
      ProcessSortKey.diskWrite => a.diskWriteBytesPerSec.compareTo(
        b.diskWriteBytesPerSec,
      ),
      ProcessSortKey.started => (a.startTimeS ?? -1).compareTo(
        b.startTimeS ?? -1,
      ),
      ProcessSortKey.network => (a.networkBytesPerSec ?? -1).compareTo(
        b.networkBytesPerSec ?? -1,
      ),
      ProcessSortKey.netReceived => (a.netReceivedBytesPerSec ?? -1).compareTo(
        b.netReceivedBytesPerSec ?? -1,
      ),
      ProcessSortKey.netSent => (a.netSentBytesPerSec ?? -1).compareTo(
        b.netSentBytesPerSec ?? -1,
      ),
    };
    // Stable tie-breaker so equal values don't shuffle between updates.
    final result = c != 0 ? c : _tieBreak(a, b);
    return descending ? -result : result;
  }

  if (frozen == null) return byValue;
  return (a, b) {
    final pa = frozen[a.key];
    final pb = frozen[b.key];
    if (pa != null && pb != null) return pa.compareTo(pb);
    if (pa != null) return -1;
    if (pb != null) return 1;
    return byValue(a, b);
  };
}

int _tieBreak(ProcessRow a, ProcessRow b) {
  final pa = a.pid;
  final pb = b.pid;
  if (pa != null && pb != null) return pa.compareTo(pb);
  return a.key.compareTo(b.key);
}

/// Parent of [p] in [byPid], or `null` if it is a root. A parent that started
/// after its child is a different process that reused the PID.
int? _parentOf(ProcessSample p, Map<int, ProcessSample> byPid) {
  final parentPid = p.parentPid;
  if (parentPid == null || parentPid == p.pid) return null;
  final parent = byPid[parentPid];
  if (parent == null || parent.startTimeS > p.startTimeS) return null;
  return parentPid;
}

List<ProcessRow> _treeRows(
  List<ProcessSample> processes,
  bool Function(ProcessSample) matches,
  void Function(List<ProcessRow>) sortRows,
  Set<String> collapsed,
) {
  final byPid = {for (final p in processes) p.pid: p};
  final children = <int, List<ProcessSample>>{};
  final roots = <ProcessSample>[];
  for (final p in processes) {
    final parent = _parentOf(p, byPid);
    if (parent == null) {
      roots.add(p);
    } else {
      (children[parent] ??= []).add(p);
    }
  }

  // With a query, keep matches and their ancestors.
  Set<int>? visible;
  if (processes.any((p) => !matches(p))) {
    visible = {};
    for (final p in processes) {
      if (!matches(p)) continue;
      int? pid = p.pid;
      while (pid != null && visible.add(pid)) {
        pid = _parentOf(byPid[pid]!, byPid);
      }
    }
  }

  final rows = <ProcessRow>[];
  final visited = <int>{};
  void walk(List<ProcessSample> level, int depth) {
    final levelRows =
        [
          for (final p in level)
            if ((visible == null || visible.contains(p.pid)) &&
                visited.add(p.pid))
              p,
        ].map((p) {
          final kids = [
            for (final c in children[p.pid] ?? const <ProcessSample>[])
              if (visible == null || visible.contains(c.pid)) c,
          ];
          final key = processKey(p.pid);
          return _processRow(
            p,
            depth: depth,
            childCount: kids.length,
            expanded: kids.isNotEmpty && !collapsed.contains(key),
          );
        }).toList();
    sortRows(levelRows);
    for (final row in levelRows) {
      rows.add(row);
      if (row.expanded) walk(children[row.pid!]!, depth + 1);
    }
  }

  walk(roots, 0);
  // Processes in a parent cycle have no root; show them at the top level.
  final orphans = [
    for (final p in processes)
      if (!visited.contains(p.pid) &&
          (visible == null || visible.contains(p.pid)) &&
          !_hasVisitedAncestor(p, byPid, visited))
        p,
  ];
  if (orphans.isNotEmpty) walk(orphans, 0);
  return rows;
}

/// Whether a collapsed ancestor already accounts for [p].
bool _hasVisitedAncestor(
  ProcessSample p,
  Map<int, ProcessSample> byPid,
  Set<int> visited,
) {
  final seen = <int>{p.pid};
  int? pid = _parentOf(p, byPid);
  while (pid != null && seen.add(pid)) {
    if (visited.contains(pid)) return true;
    pid = _parentOf(byPid[pid]!, byPid);
  }
  return false;
}

/// Key that identifies the application a process belongs to.
String appKeyOf(ProcessSample p) => 'a:${(p.exePath ?? p.name).toLowerCase()}';

List<ProcessRow> _appRows(
  List<ProcessSample> processes,
  bool Function(ProcessSample) matches,
  void Function(List<ProcessRow>) sortRows,
  Set<String> expandedGroups,
) {
  final groups = <String, List<ProcessSample>>{};
  for (final p in processes) {
    if (matches(p)) (groups[appKeyOf(p)] ??= []).add(p);
  }

  final top = <ProcessRow>[];
  for (final MapEntry(key: key, value: members) in groups.entries) {
    if (members.length == 1) {
      top.add(_processRow(members.single));
      continue;
    }
    final gpus = members.map((p) => p.gpuPercent).whereType<double>();
    final swaps = members.map((p) => p.swapBytes).whereType<int>();
    final received = members
        .map((p) => p.netReceivedBytesPerSec)
        .whereType<int>();
    final sent = members.map((p) => p.netSentBytesPerSec).whereType<int>();
    top.add(
      ProcessRow(
        key: key,
        label: members.first.name,
        appExePath: members.first.exePath,
        cpuPercent: members.fold(0, (sum, p) => sum + p.cpuPercent),
        memoryBytes: members.fold(0, (sum, p) => sum + p.memoryBytes),
        diskBytesPerSec: members.fold(0, (sum, p) => sum + diskBytesPerSec(p)),
        diskReadBytesPerSec: members.fold(
          0,
          (sum, p) => sum + p.diskReadBytesPerSec,
        ),
        diskWriteBytesPerSec: members.fold(
          0,
          (sum, p) => sum + p.diskWriteBytesPerSec,
        ),
        startTimeS: members.map((p) => p.startTimeS).reduce(math.min),
        gpuPercent: gpus.isEmpty ? null : gpus.fold<double>(0, (s, g) => s + g),
        swapBytes: swaps.isEmpty ? null : swaps.fold<int>(0, (s, b) => s + b),
        netReceivedBytesPerSec: received.isEmpty
            ? null
            : received.fold<int>(0, (s, b) => s + b),
        netSentBytesPerSec: sent.isEmpty
            ? null
            : sent.fold<int>(0, (s, b) => s + b),
        childCount: members.length,
        expanded: expandedGroups.contains(key),
      ),
    );
  }
  sortRows(top);

  final rows = <ProcessRow>[];
  for (final row in top) {
    rows.add(row);
    if (row.isGroup && row.expanded) {
      final members = [
        for (final p in groups[row.key]!) _processRow(p, depth: 1),
      ];
      sortRows(members);
      rows.addAll(members);
    }
  }
  return rows;
}

/// Number of processes started by [pid], directly or indirectly.
int countDescendants(List<ProcessSample> processes, int pid) {
  final byPid = {for (final p in processes) p.pid: p};
  final children = <int, List<int>>{};
  for (final p in processes) {
    final parent = _parentOf(p, byPid);
    if (parent != null) (children[parent] ??= []).add(p.pid);
  }
  final seen = <int>{pid};
  final stack = [pid];
  while (stack.isNotEmpty) {
    for (final child in children[stack.removeLast()] ?? const <int>[]) {
      if (seen.add(child)) stack.add(child);
    }
  }
  return seen.length - 1;
}

/// The processes behind [row]: the process itself, or a group's members.
List<ProcessSample> processesOf(ProcessRow row, List<ProcessSample> all) {
  final p = row.process;
  if (p != null) return [p];
  return [
    for (final q in all)
      if (appKeyOf(q) == row.key) q,
  ];
}
