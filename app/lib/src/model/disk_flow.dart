import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'devices.dart';
import 'process_history.dart' show ProcessDisk;

/// What a node in the disk flow stands for.
enum FlowNodeKind { drive, process, others, unattributed }

/// A drive, a program, or a group of them, with the traffic through it.
@immutable
class FlowNode {
  const FlowNode({
    required this.kind,
    required this.label,
    this.readBytesPerSec = 0,
    this.writeBytesPerSec = 0,
    this.pid,
    this.activePercent,
    this.model,
    this.count = 1,
  });

  final FlowNodeKind kind;

  /// For a program: how many of its processes it stands for.
  final int count;

  /// Drive or program name; empty for the groups (the UI names them).
  final String label;

  /// Read from the drives: by this program, or this drive delivered.
  final double readBytesPerSec;

  /// Written to the drives: by this program, or this drive took.
  final double writeBytesPerSec;

  double get bytesPerSec => readBytesPerSec + writeBytesPerSec;

  /// The program's process ID.
  final int? pid;

  /// For a drive: how busy it was, 0–100.
  final double? activePercent;

  /// For a drive: its model, where known.
  final String? model;
}

/// Bytes per second from node [from] to node [to] (indices into the lists of
/// the [DiskFlow]).
@immutable
class FlowLink {
  const FlowLink(this.from, this.to, this.bytesPerSec);

  final int from;
  final int to;
  final double bytesPerSec;
}

/// Disk traffic at one moment as flows: drives → programs (reads) and
/// programs → drives (writes).
///
/// The drives' totals are measured. What each program read or wrote is
/// measured too, but not on which drive; with more than one drive busy, the
/// split between drives is [estimated] in proportion to each drive's
/// traffic. Programs also read and write through the file cache in memory,
/// so their sum can exceed what the drives moved: then their bands are
/// scaled down to the drives' total, each keeping its share. Traffic no
/// program accounts for (files read through memory mapping, the cache
/// writing back, the system) is its own node.
@immutable
class DiskFlow {
  const DiskFlow({
    required this.readDrives,
    required this.writeDrives,
    required this.processes,
    required this.reads,
    required this.writes,
    required this.estimated,
  });

  /// Drives that delivered data (left), busiest first.
  final List<FlowNode> readDrives;

  /// Drives that took data (right), busiest first.
  final List<FlowNode> writeDrives;

  /// Programs and groups (middle), with their reads and writes as drawn.
  final List<FlowNode> processes;

  /// From an index in [readDrives] to one in [processes].
  final List<FlowLink> reads;

  /// From an index in [processes] to one in [writeDrives].
  final List<FlowLink> writes;

  /// Whether the split between drives is estimated (more than one busy).
  final bool estimated;

  double get readBytesPerSec =>
      readDrives.fold(0.0, (sum, d) => sum + d.readBytesPerSec);
  double get writeBytesPerSec =>
      writeDrives.fold(0.0, (sum, d) => sum + d.writeBytesPerSec);
  bool get isEmpty => reads.isEmpty && writes.isEmpty;
}

/// The flow for [drives] and [processes] at the same moment: the [top]
/// programs with the most disk traffic each get a node, the rest share one.
/// Traffic below [minBytesPerSec] is left out, so idle drives and programs
/// don't clutter it.
DiskFlow diskFlow({
  required List<DriveSample> drives,
  required List<ProcessSample> processes,
  int top = 6,
  double minBytesPerSec = 1024,
}) => diskFlowOf(
  drives: drives,
  processes: [
    for (final p in processes)
      (
        pid: p.pid,
        name: p.name,
        read: p.diskReadBytesPerSec,
        write: p.diskWriteBytesPerSec,
      ),
  ],
  top: top,
  minBytesPerSec: minBytesPerSec,
);

/// [diskFlow] from what each process read and wrote, e.g. a past moment
/// from [ProcessHistory.diskAt].
DiskFlow diskFlowOf({
  required List<DriveSample> drives,
  required Iterable<ProcessDisk> processes,
  int top = 6,
  double minBytesPerSec = 1024,
}) {
  final readDrives = [
    for (final d in drives)
      if (d.readBytesPerSec >= minBytesPerSec) d,
  ]..sort((a, b) => b.readBytesPerSec.compareTo(a.readBytesPerSec));
  final writeDrives = [
    for (final d in drives)
      if (d.writeBytesPerSec >= minBytesPerSec) d,
  ]..sort((a, b) => b.writeBytesPerSec.compareTo(a.writeBytesPerSec));
  final driveRead = readDrives.fold(0.0, (s, d) => s + d.readBytesPerSec);
  final driveWrite = writeDrives.fold(0.0, (s, d) => s + d.writeBytesPerSec);

  // A program's processes as one (a browser or an editor runs many), with
  // the busiest one's ID, for its details.
  final programs = <String, _Program>{};
  for (final p in processes) {
    final read = p.read.toDouble();
    final write = p.write.toDouble();
    if (read + write <= 0) continue;
    final g = programs.putIfAbsent(p.name, () => _Program(p.name, p.pid));
    if (read + write > g.busiest) {
      g.busiest = read + write;
      g.pid = p.pid;
    }
    g.read += read;
    g.write += write;
    g.count++;
  }
  final busy = [
    for (final g in programs.values)
      if (g.read + g.write >= minBytesPerSec) g,
  ]..sort((a, b) => (b.read + b.write).compareTo(a.read + a.write));
  final procRead = busy.fold(0.0, (s, p) => s + p.read);
  final procWrite = busy.fold(0.0, (s, p) => s + p.write);
  // Programs' traffic shown, at most what the drives moved.
  final readScale = procRead > driveRead && procRead > 0
      ? driveRead / procRead
      : 1.0;
  final writeScale = procWrite > driveWrite && procWrite > 0
      ? driveWrite / procWrite
      : 1.0;

  // (node, read, write) in the middle column.
  final middle = <(FlowNode, double, double)>[];
  for (final p in busy.take(top)) {
    middle.add((
      FlowNode(
        kind: FlowNodeKind.process,
        label: p.name,
        pid: p.pid,
        count: p.count,
      ),
      p.read * readScale,
      p.write * writeScale,
    ));
  }
  final rest = busy.skip(top);
  if (rest.isNotEmpty) {
    middle.add((
      const FlowNode(kind: FlowNodeKind.others, label: ''),
      rest.fold(0.0, (s, p) => s + p.read) * readScale,
      rest.fold(0.0, (s, p) => s + p.write) * writeScale,
    ));
  }
  final unRead = driveRead - procRead * readScale;
  final unWrite = driveWrite - procWrite * writeScale;
  if (unRead >= minBytesPerSec || unWrite >= minBytesPerSec) {
    middle.add((
      const FlowNode(kind: FlowNodeKind.unattributed, label: ''),
      unRead < minBytesPerSec ? 0.0 : unRead,
      unWrite < minBytesPerSec ? 0.0 : unWrite,
    ));
  }
  middle.removeWhere((m) => m.$2 + m.$3 < minBytesPerSec);
  // The busiest first, the groups last.
  middle.sort((a, b) {
    final ga = a.$1.kind == FlowNodeKind.process ? 0 : 1;
    final gb = b.$1.kind == FlowNodeKind.process ? 0 : 1;
    if (ga != gb) return ga.compareTo(gb);
    return (b.$2 + b.$3).compareTo(a.$2 + a.$3);
  });

  final reads = <FlowLink>[];
  final writes = <FlowLink>[];
  for (final (i, (_, read, write)) in middle.indexed) {
    for (final (j, d) in readDrives.indexed) {
      final v = read * d.readBytesPerSec / driveRead;
      if (v > 0) reads.add(FlowLink(j, i, v));
    }
    for (final (j, d) in writeDrives.indexed) {
      final v = write * d.writeBytesPerSec / driveWrite;
      if (v > 0) writes.add(FlowLink(i, j, v));
    }
  }
  FlowNode drive(DriveSample d, {double read = 0, double write = 0}) =>
      FlowNode(
        kind: FlowNodeKind.drive,
        label: d.name,
        readBytesPerSec: read,
        writeBytesPerSec: write,
        activePercent: d.activePercent,
        model: d.model,
      );
  return DiskFlow(
    readDrives: [
      for (final d in readDrives) drive(d, read: d.readBytesPerSec.toDouble()),
    ],
    writeDrives: [
      for (final d in writeDrives)
        drive(d, write: d.writeBytesPerSec.toDouble()),
    ],
    processes: [
      for (final (n, read, write) in middle)
        FlowNode(
          kind: n.kind,
          label: n.label,
          readBytesPerSec: read,
          writeBytesPerSec: write,
          pid: n.pid,
          count: n.count,
        ),
    ],
    reads: reads,
    writes: writes,
    estimated: readDrives.length > 1 || writeDrives.length > 1,
  );
}

/// A program's processes added up, while building the flow.
class _Program {
  _Program(this.name, this.pid);

  final String name;
  int pid;
  int count = 0;
  double read = 0;
  double write = 0;

  /// The traffic of the busiest process, whose [pid] is kept.
  double busiest = 0;
}

/// Each drive's reading averaged over the samples in [points] taken after
/// [fromMs] up to [toMs], the interval a process list covers, so drives and
/// programs describe the same span. With no sample in it, the one nearest
/// to [toMs]; `null` without any.
List<DriveSample>? drivesOver(List<DrivePoint> points, int fromMs, int toMs) {
  if (points.isEmpty) return null;
  final inside = [
    for (final p in points)
      if (p.timestampMs > fromMs && p.timestampMs <= toMs) p,
  ];
  if (inside.isEmpty) {
    var best = points.first;
    for (final p in points) {
      if ((p.timestampMs - toMs).abs() < (best.timestampMs - toMs).abs()) {
        best = p;
      }
    }
    return best.drives;
  }
  if (inside.length == 1) return inside.single.drives;
  final sums = <String, (DriveSample, double, double, double)>{};
  for (final p in inside) {
    for (final d in p.drives) {
      final (_, active, read, write) = sums[d.name] ?? (d, 0.0, 0.0, 0.0);
      sums[d.name] = (
        d,
        active + d.activePercent,
        read + d.readBytesPerSec.toDouble(),
        write + d.writeBytesPerSec.toDouble(),
      );
    }
  }
  final n = inside.length;
  return [
    for (final (d, active, read, write) in sums.values)
      DriveSample(
        name: d.name,
        model: d.model,
        activePercent: active / n,
        readBytesPerSec: (read / n).round(),
        writeBytesPerSec: (write / n).round(),
      ),
  ];
}
