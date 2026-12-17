import '../rust/api/export.dart' as rust;
import '../rust/api/history.dart' as stored;
import '../rust/api/monitor.dart';

/// What an export contains.
enum ExportContent {
  /// The process list as it is now.
  processes,

  /// System totals over a time range: CPU, memory, swap, paging, disk,
  /// network, GPU.
  systemHistory,

  /// The stored processes of each moment of a time range.
  processHistory;

  bool get isHistory => this != processes;

  /// The part of the file name that says what is inside.
  String get fileStem => switch (this) {
    processes => 'processes',
    systemHistory => 'system-history',
    processHistory => 'process-history',
  };
}

/// The file format of an export.
enum ExportFormat {
  csv,
  json;

  String get extension => name;
}

/// How far back a history export reaches.
enum ExportRange {
  minutes15(Duration(minutes: 15)),
  hour1(Duration(hours: 1)),
  hours6(Duration(hours: 6)),
  hours24(Duration(hours: 24)),
  days7(Duration(days: 7)),

  /// Everything still stored.
  all(null);

  const ExportRange(this.duration);

  /// `null`: since the oldest stored data.
  final Duration? duration;
}

String _two(int v) => v.toString().padLeft(2, '0');
String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';
String _time(DateTime t) => '${_two(t.hour)}${_two(t.minute)}';

/// A file name that says what is inside and when it is from, in local time
/// and without characters any file system rejects:
/// `glasstask-processes-2026-12-10_1432.csv`,
/// `glasstask-system-history-2026-12-10_1332-1432.json`, or across days
/// `glasstask-process-history-2026-12-03_1432-2026-12-10_1432.csv`.
String exportFileName(
  ExportContent content,
  ExportFormat format, {
  required DateTime now,
  DateTime? from,
}) {
  final stem = 'glasstask-${content.fileStem}';
  final end = '${_date(now)}_${_time(now)}';
  if (!content.isHistory || from == null) {
    return '$stem-$end.${format.extension}';
  }
  final sameDay = _date(from) == _date(now);
  final range = sameDay
      ? '${_date(from)}_${_time(from)}-${_time(now)}'
      : '${_date(from)}_${_time(from)}-$end';
  return '$stem-$range.${format.extension}';
}

/// Writes exports; the app's goes through the Rust core, tests use a fake.
abstract interface class Exporter {
  /// Writes [processes] in their order to [path]; the number of rows.
  Future<int> processes(
    String path,
    ExportFormat format,
    List<ProcessSample> processes,
  );

  /// Writes the history between [from] and [to] to [path]; the number of
  /// rows.
  Future<int> history(
    String path,
    ExportFormat format,
    ExportContent content, {
    required DateTime from,
    required DateTime to,
  });

  /// When the oldest stored history is from, if any.
  Future<DateTime?> oldest();
}

class RustExporter implements Exporter {
  const RustExporter();

  static rust.ExportFileFormat _format(ExportFormat f) => switch (f) {
    ExportFormat.csv => rust.ExportFileFormat.csv,
    ExportFormat.json => rust.ExportFileFormat.json,
  };

  @override
  Future<int> processes(
    String path,
    ExportFormat format,
    List<ProcessSample> processes,
  ) => rust.exportProcesses(
    path: path,
    format: _format(format),
    processes: processes,
  );

  @override
  Future<int> history(
    String path,
    ExportFormat format,
    ExportContent content, {
    required DateTime from,
    required DateTime to,
  }) => rust.exportHistory(
    path: path,
    format: _format(format),
    what: content == ExportContent.systemHistory
        ? rust.HistoryExport.system
        : rust.HistoryExport.processes,
    fromMs: from.millisecondsSinceEpoch,
    toMs: to.millisecondsSinceEpoch,
  );

  @override
  Future<DateTime?> oldest() async {
    final ms = await stored.historyOldestMs();
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }
}
