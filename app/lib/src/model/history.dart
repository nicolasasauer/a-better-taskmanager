import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../rust/api/history.dart' as rust;
import '../rust/api/mcp.dart' as mcp;
import '../rust/api/monitor.dart';
import 'events.dart';

/// How long the history on disk is kept: every sample for [full], one-minute
/// summaries (average and peak) for [downsampled].
class HistoryRetention {
  const HistoryRetention(this.full, this.downsampled);

  final Duration full;
  final Duration downsampled;

  static const recommended = HistoryRetention(
    Duration(hours: 1),
    Duration(days: 7),
  );

  /// Choices offered for each part.
  static const fullOptions = [
    Duration(minutes: 15),
    Duration(hours: 1),
    Duration(hours: 6),
    Duration(hours: 24),
  ];
  static const downsampledOptions = [
    Duration(days: 1),
    Duration(days: 7),
    Duration(days: 30),
    Duration(days: 90),
  ];

  @override
  bool operator ==(Object other) =>
      other is HistoryRetention &&
      other.full == full &&
      other.downsampled == downsampled;

  @override
  int get hashCode => Object.hash(full, downsampled);
}

/// The history database on this computer.
abstract interface class HistoryService {
  /// Expected space for [retention] at the current sampling interval.
  int estimateBytes(HistoryRetention retention);

  /// Space taken now, or `null` if there is no history (e.g. it could not
  /// be opened).
  Future<int?> sizeBytes();

  void setRetention(HistoryRetention retention);
  Future<void> clear();
  void recordEvents(List<MonitorEvent> events);

  /// Why the history is unavailable, if it is.
  String? get error;

  /// The folder GlassTask keeps its data in (the history among it), if
  /// known.
  String? get directory;

  /// System totals between [fromMs] and [toMs] in at most [maxPoints] spans.
  Future<List<rust.HistoryPointSample>> points(
    int fromMs,
    int toMs,
    int maxPoints,
  );

  /// Each drive, adapter and GPU engine type between [fromMs] and [toMs],
  /// in the spans of [points].
  Future<List<rust.HistoryDeviceSeries>> devices(
    int fromMs,
    int toMs,
    int maxPoints,
  );

  /// What the [limit] busiest apps used between [fromMs] and [toMs], in
  /// the spans of [points]: CPU, memory, disk and GPU, in this order.
  Future<List<rust.HistoryAppPoints>> appPoints(
    int fromMs,
    int toMs,
    int maxPoints, {
    int limit,
  });

  /// The stored processes closest to [timestampMs], busiest by CPU first.
  Future<List<rust.HistoryProcess>> processesAt(
    int timestampMs,
    Duration tolerance,
  );

  /// Stored events between [fromMs] and [toMs], oldest first.
  Future<List<MonitorEvent>> events(int fromMs, int toMs);

  /// When the oldest stored data was recorded.
  Future<int?> oldestMs();
}

/// A stored event as a [MonitorEvent]; `null` for a kind this version
/// doesn't know (e.g. written by a newer one).
MonitorEvent? eventFromStored(rust.HistoryEvent e) {
  final kind = EventKind.values.where((k) => k.name == e.kind).firstOrNull;
  if (kind == null) return null;
  final detail = e.detail;
  if (kind == EventKind.bigFile || kind == EventKind.cacheGrew) {
    // Stored as "<bytes> <path>".
    final d = detail ?? '';
    final space = d.indexOf(' ');
    return MonitorEvent(
      e.timestampMs,
      kind,
      bytes: int.tryParse(space < 0 ? d : d.substring(0, space)),
      path: space < 0 ? null : d.substring(space + 1),
    );
  }
  if (kind == EventKind.swapGrew) {
    // Stored as "<bytes> <process bytes>".
    final parts = (detail ?? '').split(' ');
    return MonitorEvent(
      e.timestampMs,
      kind,
      process: e.process,
      pid: e.pid,
      bytes: int.tryParse(parts.first),
      processBytes: parts.length > 1 ? int.tryParse(parts[1]) : null,
    );
  }
  return MonitorEvent(
    e.timestampMs,
    kind,
    process: e.process,
    pid: e.pid,
    percent: e.percent,
    drive: detail == null
        ? null
        : DriveSample(
            name: detail,
            activePercent: e.percent ?? 0,
            readBytesPerSec: 0,
            writeBytesPerSec: 0,
          ),
  );
}

/// The detail column of a stored event: the drive of a busy drive, the
/// amounts of a swap growth, the size and path of a file event.
String? storedDetail(MonitorEvent e) => switch (e.kind) {
  EventKind.swapGrew => '${e.bytes ?? 0} ${e.processBytes ?? 0}',
  EventKind.bigFile || EventKind.cacheGrew => '${e.bytes ?? 0} ${e.path ?? ''}',
  _ => e.drive?.name,
};

/// The history kept by the Rust core, in the app's support directory.
class RustHistoryService implements HistoryService {
  RustHistoryService._();

  @override
  String? error;

  @override
  String? directory;

  /// Opens the history; on failure the app runs without it.
  static Future<RustHistoryService> open(HistoryRetention retention) async {
    final service = RustHistoryService._();
    try {
      final dir = await getApplicationSupportDirectory();
      service.directory = dir.path;
      await rust.openHistory(
        directory: dir.path,
        fullSeconds: retention.full.inSeconds,
        downsampledSeconds: retention.downsampled.inSeconds,
      );
      // So the MCP server finds the history; it works without, too.
      if (!Platform.isAndroid) {
        unawaited(
          mcp.rememberMcpHistoryDir(directory: dir.path).catchError((_) {}),
        );
      }
    } catch (e) {
      service.error = '$e';
    }
    return service;
  }

  @override
  int estimateBytes(HistoryRetention retention) => rust
      .estimateHistoryBytes(
        fullSeconds: retention.full.inSeconds,
        downsampledSeconds: retention.downsampled.inSeconds,
      )
      .toInt();

  @override
  Future<int?> sizeBytes() async =>
      error == null ? (await rust.historySizeBytes()).toInt() : null;

  @override
  void setRetention(HistoryRetention retention) => unawaited(
    rust.setHistoryRetention(
      fullSeconds: retention.full.inSeconds,
      downsampledSeconds: retention.downsampled.inSeconds,
    ),
  );

  @override
  Future<void> clear() => rust.clearHistory();

  @override
  Future<List<rust.HistoryPointSample>> points(
    int fromMs,
    int toMs,
    int maxPoints,
  ) => rust.historyPoints(fromMs: fromMs, toMs: toMs, maxPoints: maxPoints);

  @override
  Future<List<rust.HistoryDeviceSeries>> devices(
    int fromMs,
    int toMs,
    int maxPoints,
  ) => rust.historyDevicePoints(
    fromMs: fromMs,
    toMs: toMs,
    maxPoints: maxPoints,
  );

  @override
  Future<List<rust.HistoryAppPoints>> appPoints(
    int fromMs,
    int toMs,
    int maxPoints, {
    int limit = 12,
  }) => rust.historyAppPoints(
    fromMs: fromMs,
    toMs: toMs,
    maxPoints: maxPoints,
    limit: limit,
  );

  @override
  Future<List<rust.HistoryProcess>> processesAt(
    int timestampMs,
    Duration tolerance,
  ) => rust.historyProcessesAt(
    timestampMs: timestampMs,
    toleranceMs: tolerance.inMilliseconds,
  );

  @override
  Future<List<MonitorEvent>> events(int fromMs, int toMs) async => [
    for (final e in await rust.historyEvents(fromMs: fromMs, toMs: toMs))
      ?eventFromStored(e),
  ];

  @override
  Future<int?> oldestMs() => rust.historyOldestMs();

  @override
  void recordEvents(List<MonitorEvent> events) => unawaited(
    rust.recordHistoryEvents(
      events: [
        for (final e in events)
          rust.HistoryEvent(
            timestampMs: e.timestampMs,
            kind: e.kind.name,
            process: e.process,
            pid: e.pid,
            percent: e.percent,
            detail: storedDetail(e),
          ),
      ],
    ),
  );
}
