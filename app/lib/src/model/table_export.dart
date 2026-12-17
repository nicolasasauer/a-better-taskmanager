import 'dart:io';

import '../rust/api/history.dart' show HistoryDeviceSeries;
import 'events.dart';
import 'export.dart';
import 'monitor_controller.dart' show ChartPoint;

/// Exports written by the app itself rather than the Rust core: a chart's
/// series, the stored devices and the stored events. The files follow the
/// core's layout (`tm_core::export`, `docs/EXPORT.md`) to the byte, so every
/// export reads the same way:
///
/// - **CSV** (RFC 4180): UTF-8, comma-separated, a header row, CRLF line
///   ends, `.` as the decimal separator, empty cells for unknown values.
/// - **JSON**: one object with `format`, `version`, `kind`, the export time,
///   the time range, `columns` (name and description) and `rows`.

/// The first part of every export's file name and of the JSON `format`.
const exportPrefix = 'glasstask';

/// Decimals kept for fractional values (percentages), as in the core.
const exportDecimals = 2;

/// A column: its name (with the unit) and what it means.
class ExportColumn {
  const ExportColumn(this.name, this.description);
  final String name;
  final String description;
}

/// One line of a chart: a column (or, with [peaks], an average and a peak
/// column) and its values.
class ExportSeries {
  const ExportSeries(
    this.name,
    this.unit,
    this.description,
    this.points, {
    this.peaks,
    this.scale = 1,
  });

  /// What is measured, e.g. `cpu`, `disk_active`; the columns are
  /// `<name>_<unit>`, or `<name>_avg_<unit>` and `<name>_max_<unit>`.
  final String name;

  /// The unit as it ends a column name, e.g. `percent`, `bytes_per_sec`.
  final String unit;
  final String description;
  final List<ChartPoint> points;

  /// The highest value of each span (stored history), at the same moments.
  final List<ChartPoint>? peaks;

  /// Multiplies each value, e.g. from percent of the RAM to bytes.
  final double scale;

  /// The device or app a line is about; it ends the column name in
  /// brackets: `disk_active_percent [C:]`.
  ExportSeries about(String? label) => label == null
      ? this
      : ExportSeries(
          '$name\u0000$label',
          unit,
          description,
          points,
          peaks: peaks,
          scale: scale,
        );

  List<ExportColumn> get columns {
    final parts = name.split('\u0000');
    final suffix = parts.length > 1 ? ' [${parts[1]}]' : '';
    final base = parts.first;
    if (peaks == null) {
      return [ExportColumn('${base}_$unit$suffix', description)];
    }
    return [
      ExportColumn('${base}_avg_$unit$suffix', '$description (average)'),
      ExportColumn('${base}_max_$unit$suffix', '$description (peak)'),
    ];
  }
}

/// A whole export: what it is, when it was made, the range it covers and
/// its rows (one value per column, in order; `null` for unknown values).
class ExportTable {
  const ExportTable({
    required this.kind,
    required this.exportedAtMs,
    required this.columns,
    required this.rows,
    this.fromMs,
    this.toMs,
    this.chart,
  });

  /// Stable name, written as the JSON `kind`.
  final String kind;

  /// The chart a `chart` export is of, e.g. `cpu`.
  final String? chart;
  final int exportedAtMs;
  final int? fromMs;
  final int? toMs;
  final List<ExportColumn> columns;

  /// Values: `int`, `double`, `String`, `bool` or `null`.
  final List<List<Object?>> rows;

  /// The lines of a chart between [fromMs] and [toMs] as one table: a row
  /// per moment any line has a value at, oldest first, and empty cells
  /// where a line has none then (lines are sampled at different moments,
  /// e.g. process lists once a second).
  factory ExportTable.ofChart(
    String chart,
    List<ExportSeries> series, {
    required int fromMs,
    required int toMs,
    required int exportedAtMs,
  }) {
    final columns = <ExportColumn>[
      const ExportColumn(
        'time_utc',
        'The moment, ISO 8601 in UTC (with milliseconds where needed)',
      ),
      const ExportColumn(
        'timestamp_ms',
        'The moment, milliseconds since 1970-01-01 UTC',
      ),
    ];
    final byTime = <int, List<Object?>>{};
    final width = series.fold(0, (n, s) => n + s.columns.length);
    var at = 0;
    for (final s in series) {
      columns.addAll(s.columns);
      void put(List<ChartPoint> points, int column) {
        for (final p in points) {
          if (p.timestampMs < fromMs || p.timestampMs > toMs) continue;
          final row = byTime.putIfAbsent(
            p.timestampMs,
            () => List<Object?>.filled(width, null),
          );
          row[column] = p.value.isFinite ? p.value * s.scale : null;
        }
      }

      put(s.points, at);
      if (s.peaks case final peaks?) put(peaks, at + 1);
      at += s.columns.length;
    }
    final times = byTime.keys.toList()..sort();
    return ExportTable(
      kind: 'chart',
      chart: chart,
      exportedAtMs: exportedAtMs,
      fromMs: fromMs,
      toMs: toMs,
      columns: columns,
      rows: [
        for (final t in times) [isoUtc(t, millis: true), t, ...byTime[t]!],
      ],
    );
  }

  /// Every stored device value, one row per device and span: drives,
  /// network adapters, GPU engines and sensors.
  factory ExportTable.ofDevices(
    List<HistoryDeviceSeries> devices, {
    required int fromMs,
    required int toMs,
    required int exportedAtMs,
  }) {
    final rows = <(int, List<Object?>)>[];
    for (final d in devices) {
      final (kind, unit) = deviceKindOf(d.kind);
      // A GPU engine is stored as its GPU's id, a NUL and the engine.
      final device = d.device.replaceAll('\u0000', ' ');
      for (final (i, t) in d.timestampsMs.indexed) {
        final ms = t.toInt();
        rows.add((
          ms,
          [
            isoUtc(ms),
            ms,
            kind,
            device,
            d.label,
            d.avg[i].toDouble(),
            d.max[i].toDouble(),
            unit,
          ],
        ));
      }
    }
    // Oldest first; a stable sort keeps the devices' order within a span.
    final order = List.generate(rows.length, (i) => i)
      ..sort((a, b) {
        final c = rows[a].$1.compareTo(rows[b].$1);
        return c != 0 ? c : a.compareTo(b);
      });
    return ExportTable(
      kind: 'device_history',
      exportedAtMs: exportedAtMs,
      fromMs: fromMs,
      toMs: toMs,
      columns: deviceHistoryColumns,
      rows: [for (final i in order) rows[i].$2],
    );
  }

  /// The stored events: spikes, busy drives, swapping, big files.
  factory ExportTable.ofEvents(
    List<MonitorEvent> events, {
    required int fromMs,
    required int toMs,
    required int exportedAtMs,
  }) => ExportTable(
    kind: 'events',
    exportedAtMs: exportedAtMs,
    fromMs: fromMs,
    toMs: toMs,
    columns: eventColumns,
    rows: [
      for (final e in events)
        [
          isoUtc(e.timestampMs),
          e.timestampMs,
          e.kind.name,
          e.process,
          e.pid,
          e.percent,
          e.drive?.name,
          e.bytes,
          e.processBytes,
          e.path,
        ],
    ],
  );

  /// The table in [format].
  String encode(ExportFormat format) => switch (format) {
    ExportFormat.csv => _csv(),
    ExportFormat.json => _json(),
  };

  /// Writes the table to [path]; the number of rows.
  Future<int> write(String path, ExportFormat format) async {
    await File(path).writeAsString(encode(format), flush: true);
    return rows.length;
  }

  String _csv() {
    final out = StringBuffer()
      ..write(columns.map((c) => _csvField(c.name)).join(','))
      ..write('\r\n');
    for (final row in rows) {
      out
        ..write(
          row.map((v) => v is String ? _csvField(v) : _plain(v)).join(','),
        )
        ..write('\r\n');
    }
    return out.toString();
  }

  String _json() {
    final out = StringBuffer()
      ..writeln('{')
      ..writeln('  "format": ${_jsonString('$exportPrefix-export')},')
      ..writeln('  "version": 1,')
      ..writeln('  "kind": ${_jsonString(kind)},');
    if (chart != null) out.writeln('  "chart": ${_jsonString(chart!)},');
    out.writeln('  "exported_at_utc": ${_jsonString(isoUtc(exportedAtMs))},');
    if ((fromMs, toMs) case (final from?, final to?)) {
      out
        ..writeln(
          '  "from_utc": ${_jsonString(isoUtc(from))}, '
          '"to_utc": ${_jsonString(isoUtc(to))},',
        )
        ..writeln('  "from_ms": $from, "to_ms": $to,');
    }
    out.writeln('  "columns": [');
    for (final (i, c) in columns.indexed) {
      final comma = i + 1 < columns.length ? ',' : '';
      out.writeln(
        '    {"name": ${_jsonString(c.name)}, '
        '"description": ${_jsonString(c.description)}}$comma',
      );
    }
    out
      ..writeln('  ],')
      ..write('  "rows": [');
    for (final (i, row) in rows.indexed) {
      final fields = [
        for (final (j, c) in columns.indexed)
          '${_jsonString(c.name)}: ${_jsonValue(j < row.length ? row[j] : null)}',
      ];
      final comma = i + 1 < rows.length ? ',' : '';
      out.write('\n    {${fields.join(', ')}}$comma');
    }
    if (rows.isNotEmpty) out.write('\n  ');
    out
      ..writeln(']')
      ..writeln('}');
    return out.toString();
  }
}

/// Columns of the device history (see `docs/EXPORT.md`).
const deviceHistoryColumns = [
  ExportColumn('time_utc', 'Start of the span, ISO 8601 in UTC'),
  ExportColumn(
    'timestamp_ms',
    'Start of the span, milliseconds since 1970-01-01 UTC',
  ),
  ExportColumn(
    'kind',
    'What is measured: drive_active, network, network_received, network_sent, gpu_engine, temperature, fan, cpu_clock, battery_charge or battery_power',
  ),
  ExportColumn(
    'device',
    'The drive, network adapter, GPU and engine, sensor chip, fan or battery',
  ),
  ExportColumn(
    'label',
    "What the device is called (a drive's model, a GPU's name); empty if unknown",
  ),
  ExportColumn('avg', 'Average in the span, in the row\'s unit'),
  ExportColumn('max', 'Highest value in the span, in the row\'s unit'),
  ExportColumn(
    'unit',
    'Unit of avg and max: percent, bytes_per_sec, celsius, rpm, mhz or watts',
  ),
];

/// Columns of the events (see `docs/EXPORT.md`).
const eventColumns = [
  ExportColumn('time_utc', 'When it happened, ISO 8601 in UTC'),
  ExportColumn(
    'timestamp_ms',
    'When it happened, milliseconds since 1970-01-01 UTC',
  ),
  ExportColumn(
    'kind',
    'What happened, e.g. cpuSpike, diskBusy, swapping, swapGrew, bigFile, cacheGrew',
  ),
  ExportColumn('process', 'The process it is about; empty if none'),
  ExportColumn('pid', 'Its process ID; empty if none'),
  ExportColumn(
    'percent',
    'CPU usage of a spike or active time of a busy drive, 0-100',
  ),
  ExportColumn('drive', 'The busy drive; empty for other events'),
  ExportColumn(
    'bytes',
    'How much swap grew, or the size of a big file or a grown folder',
  ),
  ExportColumn('process_bytes', "The process's share of a swap growth"),
  ExportColumn('path', 'The big file or the grown folder'),
];

/// A stored device kind (`DeviceKind` in the core) as its name in an
/// export and its unit.
(String, String) deviceKindOf(int kind) => switch (kind) {
  0 => ('drive_active', 'percent'),
  1 => ('network', 'bytes_per_sec'),
  2 => ('gpu_engine', 'percent'),
  3 => ('temperature', 'celsius'),
  4 => ('fan', 'rpm'),
  5 => ('cpu_clock', 'mhz'),
  6 => ('battery_charge', 'percent'),
  7 => ('battery_power', 'watts'),
  8 => ('network_received', 'bytes_per_sec'),
  9 => ('network_sent', 'bytes_per_sec'),
  _ => ('kind_$kind', ''),
};

/// A file name for an export of [stem] from [from] to [to], in local time,
/// as [exportFileName] makes them: `glasstask-chart-cpu-2026-12-10_1427-1432.csv`.
String exportRangeFileName(
  String stem,
  ExportFormat format, {
  required DateTime from,
  required DateTime to,
}) {
  String two(int v) => v.toString().padLeft(2, '0');
  String date(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';
  String time(DateTime t) => '${two(t.hour)}${two(t.minute)}';
  final range = date(from) == date(to)
      ? '${date(from)}_${time(from)}-${time(to)}'
      : '${date(from)}_${time(from)}-${date(to)}_${time(to)}';
  return '$exportPrefix-$stem-$range.${format.extension}';
}

/// Milliseconds since 1970 as ISO 8601 in UTC, to the second:
/// `2026-12-10T14:32:05Z` (as `iso_utc` in the core). With [millis], a
/// moment between whole seconds keeps them (`2026-12-10T14:32:05.250Z`):
/// live charts take several samples a second.
String isoUtc(int ms, {bool millis = false}) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  String two(int v) => v.toString().padLeft(2, '0');
  final fraction = millis && t.millisecond != 0
      ? '.${t.millisecond.toString().padLeft(3, '0')}'
      : '';
  return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)}'
      'T${two(t.hour)}:${two(t.minute)}:${two(t.second)}${fraction}Z';
}

/// A number, boolean or nothing as text (CSV and JSON alike).
String _plain(Object? v) => switch (v) {
  null => '',
  int i => '$i',
  double d when !d.isFinite => '',
  double d => () {
    var s = d.toStringAsFixed(exportDecimals);
    if (s.contains('.')) {
      s = s.replaceFirst(RegExp(r'0+$'), '');
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    }
    return s == '-0' ? '0' : s;
  }(),
  bool b => '$b',
  _ => '$v',
};

String _jsonValue(Object? v) => switch (v) {
  null => 'null',
  String s => _jsonString(s),
  double d when !d.isFinite => 'null',
  _ => _plain(v),
};

/// A CSV field, quoted where needed (RFC 4180). Text starting with `=`,
/// `+`, `-`, `@`, a tab or a carriage return gets a leading `'`, so a
/// spreadsheet shows it as text instead of evaluating it.
String _csvField(String s) {
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
  final quote =
      s.contains(RegExp('[,"\r\n]')) || s.startsWith(' ') || s.endsWith(' ');
  return quote ? '"${s.replaceAll('"', '""')}"' : s;
}

String _jsonString(String s) {
  final out = StringBuffer('"');
  for (final c in s.runes) {
    switch (c) {
      case 0x22:
        out.write(r'\"');
      case 0x5c:
        out.write(r'\\');
      case 0x0a:
        out.write(r'\n');
      case 0x0d:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      case < 0x20:
        out.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
      default:
        out.writeCharCode(c);
    }
  }
  out.write('"');
  return out.toString();
}
