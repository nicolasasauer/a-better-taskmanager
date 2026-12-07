import 'dart:io';

import '../rust/api/actions.dart' as rust;
import '../rust/api/actions.dart' show ActionOutcome, ProcessPriority;
import '../rust/api/monitor.dart';

export '../rust/api/actions.dart'
    show ActionOutcome, ActionStatus, ProcessPriority;

/// Actions on processes. An interface so the UI can be tested without
/// touching real processes.
abstract interface class ProcessActions {
  Future<ActionOutcome> end(ProcessSample process, {bool tree = false});
  Future<ProcessPriority?> priority(ProcessSample process);
  Future<ActionOutcome> setPriority(
    ProcessSample process,
    ProcessPriority priority,
  );
  Future<ActionOutcome> reveal(String path);
}

/// The real implementation, backed by the Rust core.
class RustProcessActions implements ProcessActions {
  const RustProcessActions();

  @override
  Future<ActionOutcome> end(ProcessSample p, {bool tree = false}) =>
      rust.endProcess(pid: p.pid, startTimeS: p.startTimeS, tree: tree);

  @override
  Future<ProcessPriority?> priority(ProcessSample p) =>
      rust.processPriority(pid: p.pid, startTimeS: p.startTimeS);

  @override
  Future<ActionOutcome> setPriority(
    ProcessSample p,
    ProcessPriority priority,
  ) => rust.setProcessPriority(
    pid: p.pid,
    startTimeS: p.startTimeS,
    priority: priority,
  );

  @override
  Future<ActionOutcome> reveal(String path) =>
      rust.revealInFileManager(path: path);
}

/// Processes whose termination can crash or restart the system.
const _criticalNames = {
  'system',
  'smss.exe',
  'csrss.exe',
  'wininit.exe',
  'winlogon.exe',
  'services.exe',
  'lsass.exe',
  'systemd',
  'init',
};

/// Whether ending [p] is likely to crash or restart the computer.
bool isCriticalProcess(ProcessSample p) =>
    p.pid <= 4 || _criticalNames.contains(p.name.toLowerCase());

/// Whether [p] is this app.
bool isOwnProcess(ProcessSample p) => p.pid == pid;
