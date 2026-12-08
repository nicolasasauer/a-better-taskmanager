import 'dart:io';
import 'dart:typed_data';

import '../rust/api/actions.dart' as rust;
import '../rust/api/actions.dart' show ActionOutcome, ProcessPriority;
import '../rust/api/monitor.dart';
import '../rust/api/process_details.dart' as info_api;
import '../rust/api/process_details.dart'
    show ProcessInfoResult, ThreadCpuSample;

export '../rust/api/actions.dart'
    show ActionOutcome, ActionStatus, ProcessPriority;
export '../rust/api/process_details.dart'
    show
        FileSignature,
        ProcessInfo,
        ProcessInfoResult,
        ProcessRunState,
        ThreadCpuSample;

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

  /// Command line, owner, threads, signature and more; can take a moment.
  Future<ProcessInfoResult> details(ProcessSample process);

  /// Suspends ([suspend] true) or resumes the process.
  Future<ActionOutcome> suspend(ProcessSample process, {required bool suspend});

  /// The logical CPUs the process may run on, or `null` if unreadable.
  Future<List<int>?> affinity(ProcessSample process);
  Future<ActionOutcome> setAffinity(ProcessSample process, List<int> cpus);

  /// Opens an https address in the browser.
  Future<ActionOutcome> openUrl(String url);

  /// The threads with the CPU each ran on last, or `null` where the system
  /// doesn't tell (Windows without the elevated service).
  Future<List<ThreadCpuSample>?> threadCpus(ProcessSample process);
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

  @override
  Future<ProcessInfoResult> details(ProcessSample p) =>
      info_api.processInfo(pid: p.pid, startTimeS: p.startTimeS);

  @override
  Future<ActionOutcome> suspend(ProcessSample p, {required bool suspend}) =>
      rust.suspendProcess(
        pid: p.pid,
        startTimeS: p.startTimeS,
        suspend: suspend,
      );

  @override
  Future<List<int>?> affinity(ProcessSample p) async =>
      (await rust.processAffinity(
        pid: p.pid,
        startTimeS: p.startTimeS,
      ))?.toList();

  @override
  Future<ActionOutcome> setAffinity(ProcessSample p, List<int> cpus) =>
      rust.setProcessAffinity(
        pid: p.pid,
        startTimeS: p.startTimeS,
        cpus: Uint32List.fromList(cpus),
      );

  @override
  Future<ActionOutcome> openUrl(String url) => rust.openInBrowser(url: url);

  @override
  Future<List<ThreadCpuSample>?> threadCpus(ProcessSample p) =>
      info_api.processThreadCpus(pid: p.pid, startTimeS: p.startTimeS);
}

/// The address that searches the web for what [name] is.
String lookUpUrl(String name) =>
    'https://duckduckgo.com/?q=${Uri.encodeQueryComponent('"$name" process')}';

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
