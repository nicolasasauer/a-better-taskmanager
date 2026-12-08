import 'package:flutter/foundation.dart';

import 'events.dart';

/// Whether an event usually explains load by itself. Programs starting and
/// ending are frequent (a build starts a compiler again and again), so they
/// are not.
bool isImportantEvent(EventKind kind) =>
    kind != EventKind.processStarted && kind != EventKind.processEnded;

/// The order of the rows of important kinds: what most likely needs
/// attention first.
const _kindOrder = [
  EventKind.crashReport,
  EventKind.antivirusScan,
  EventKind.systemUpdate,
  EventKind.cpuSpike,
  EventKind.diskBusy,
  EventKind.bigFile,
  EventKind.cacheGrew,
  EventKind.swapping,
  EventKind.swapGrew,
  EventKind.searchIndexing,
  EventKind.maintenance,
];

/// One row of the event track: every event of one program, or of one kind
/// (scans, spikes, crashes…), in the time span shown.
@immutable
class EventRow {
  const EventRow({
    required this.key,
    required this.kind,
    required this.events,
    this.process,
    this.runs = const [],
  });

  /// Stable while the row exists: `p:<program>` or `k:<kind>`.
  final String key;

  /// For a program's row [EventKind.processStarted]; else the kind.
  final EventKind kind;

  /// The program of a program's row.
  final String? process;

  /// Oldest first.
  final List<MonitorEvent> events;

  /// When the program ran, from start to end, within the time span: a run
  /// that began earlier starts at its left edge, one still going ends at
  /// its right edge.
  final List<(int, int)> runs;

  bool get isProcess => process != null;
  bool get important => isImportantEvent(kind);

  /// How often: runs for a program, events for a kind.
  int get count => isProcess ? runs.length : events.length;

  /// The newest event.
  MonitorEvent get latest => events.last;
}

/// The rows of the event track for [events] between [fromMs] and [toMs]:
/// important kinds first (crashes, scans, updates, spikes…), then programs,
/// most often first. With [importantOnly], programs starting and ending are
/// left out.
List<EventRow> eventRows(
  List<MonitorEvent> events, {
  required int fromMs,
  required int toMs,
  bool importantOnly = false,
}) {
  final sorted = [
    for (final e in events)
      if (e.timestampMs >= fromMs &&
          e.timestampMs <= toMs &&
          (!importantOnly || isImportantEvent(e.kind)))
        e,
  ]..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));

  final byKind = <EventKind, List<MonitorEvent>>{};
  final byProcess = <String, List<MonitorEvent>>{};
  for (final e in sorted) {
    if (isImportantEvent(e.kind)) {
      byKind.putIfAbsent(e.kind, () => []).add(e);
    } else {
      byProcess.putIfAbsent(e.process ?? '?', () => []).add(e);
    }
  }

  final programs =
      [
        for (final MapEntry(key: name, value: list) in byProcess.entries)
          EventRow(
            key: 'p:$name',
            kind: EventKind.processStarted,
            process: name,
            events: list,
            runs: _runs(list, fromMs, toMs),
          ),
      ]..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        return byCount != 0 ? byCount : a.process!.compareTo(b.process!);
      });

  return [
    for (final kind in _kindOrder)
      if (byKind[kind] case final list?)
        EventRow(key: 'k:${kind.name}', kind: kind, events: list),
    ...programs,
  ];
}

/// Pairs starts and ends of the same process (by pid).
List<(int, int)> _runs(List<MonitorEvent> events, int fromMs, int toMs) {
  final open = <int?, int>{};
  final runs = <(int, int)>[];
  for (final e in events) {
    if (e.kind == EventKind.processStarted) {
      // A second start of the same pid without an end (pids are reused):
      // the earlier run ended unseen, so it is closed here.
      if (open[e.pid] case final start?) runs.add((start, e.timestampMs));
      open[e.pid] = e.timestampMs;
    } else {
      runs.add((open.remove(e.pid) ?? fromMs, e.timestampMs));
    }
  }
  for (final start in open.values) {
    runs.add((start, toMs));
  }
  return runs..sort((a, b) => a.$1.compareTo(b.$1));
}
