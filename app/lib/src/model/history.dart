import 'dart:async';

import 'package:path_provider/path_provider.dart';

import '../rust/api/history.dart' as rust;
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
}

/// The history kept by the Rust core, in the app's support directory.
class RustHistoryService implements HistoryService {
  RustHistoryService._();

  @override
  String? error;

  /// Opens the history; on failure the app runs without it.
  static Future<RustHistoryService> open(HistoryRetention retention) async {
    final service = RustHistoryService._();
    try {
      final dir = await getApplicationSupportDirectory();
      await rust.openHistory(
        directory: dir.path,
        fullSeconds: retention.full.inSeconds,
        downsampledSeconds: retention.downsampled.inSeconds,
      );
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
            detail: e.drive?.name,
          ),
      ],
    ),
  );
}
