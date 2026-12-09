import 'dart:io';

import 'package:flutter/foundation.dart';

import 'process_history.dart';

/// This app's own program file name, as process lists show it.
final String ownProgramName = Platform.resolvedExecutable
    .split(RegExp(r'[/\\]'))
    .last;

/// Whether the process [name] (and, if known, [processId]) is this app
/// itself, so lists can say so: it reads and writes its own history, which
/// can put it among the busy processes.
bool isOwnProcess(String name, {int? processId}) {
  if (processId != null && processId == pid) return true;
  if (name == ownProgramName) return true;
  // Linux reports at most 15 characters of a program's name.
  return name.length == 15 && ownProgramName.startsWith(name);
}

/// What a process cost on average over the process history.
@immutable
class Footprint {
  const Footprint({
    required this.cpuPercent,
    required this.memoryBytes,
    required this.diskBytesPerSec,
    required this.span,
  });

  /// Share of the whole machine's CPU, 0–100.
  final double cpuPercent;

  /// Memory now.
  final int memoryBytes;

  /// Disk reads and writes.
  final double diskBytesPerSec;

  /// What the averages cover.
  final Duration span;
}

/// Averages of process [pid] over [history]; `null` if it isn't in it.
Footprint? footprintOf(ProcessHistory history, int pid) {
  final cpu = history.seriesOf(pid, ProcessMetric.cpu);
  if (cpu.isEmpty) return null;
  final memory = history.seriesOf(pid, ProcessMetric.memory);
  final disk = history.seriesOf(pid, ProcessMetric.disk);
  double mean(List<(int, double)> s) =>
      s.fold(0.0, (sum, p) => sum + p.$2) / s.length;
  return Footprint(
    cpuPercent: mean(cpu),
    memoryBytes: memory.last.$2.toInt(),
    diskBytesPerSec: mean(disk),
    span: Duration(milliseconds: cpu.last.$1 - cpu.first.$1),
  );
}

/// Names of the background service's program.
const agentProgramNames = {'tm-agent', 'tm-agent.exe'};
