import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'devices.dart';
import 'memory_pressure.dart';

/// What happened.
enum EventKind {
  /// The CPU was nearly fully used for a while.
  cpuSpike,

  /// A drive was busy all the time.
  diskBusy,

  /// Memory ran short and the system started swapping.
  swapping,

  /// The swap / page file in use grew notably (see [MonitorEvent.bytes]).
  swapGrew,

  /// A program that uses a notable amount of CPU or memory started or ended.
  processStarted,
  processEnded,

  /// The usual hidden causes of periodic load, recognised by process name.
  antivirusScan,
  systemUpdate,
  searchIndexing,
  maintenance,

  /// The system's crash reporter ran: a program crashed.
  crashReport,

  /// A big file appeared (a download, a copy…), seen by the live file
  /// watch: [MonitorEvent.path] and its size in [MonitorEvent.bytes].
  bigFile,

  /// A cache folder ([MonitorEvent.path]) grew fast, by
  /// [MonitorEvent.bytes].
  cacheGrew,
}

/// Something notable at one moment, shown as a marker on the charts and in
/// the event list.
@immutable
class MonitorEvent {
  const MonitorEvent(
    this.timestampMs,
    this.kind, {
    this.process,
    this.pid,
    this.percent,
    this.drive,
    this.bytes,
    this.processBytes,
    this.path,
  });

  final int timestampMs;
  final EventKind kind;

  /// The process the event is about (for spikes: the busiest one).
  final String? process;
  final int? pid;

  /// CPU usage for spikes, active time for busy drives.
  final double? percent;
  final DriveSample? drive;

  /// For [EventKind.swapGrew]: how much the swap in use grew, and how much
  /// of that was [process]'s.
  final int? bytes;
  final int? processBytes;

  /// For [EventKind.bigFile] the file, for [EventKind.cacheGrew] the folder.
  final String? path;

  @override
  String toString() => 'MonitorEvent($timestampMs, $kind, $process)';
}

/// Background work that commonly causes load without the user starting
/// anything, by process name (lower case, without `.exe`).
const _knownBackground = {
  // Windows Defender.
  'msmpeng': EventKind.antivirusScan,
  'mpcmdrun': EventKind.antivirusScan,
  'nissrv': EventKind.antivirusScan,
  // Windows Update and installers.
  'tiworker': EventKind.systemUpdate,
  'trustedinstaller': EventKind.systemUpdate,
  'wuauclt': EventKind.systemUpdate,
  'mousocoreworker': EventKind.systemUpdate,
  'usoclient': EventKind.systemUpdate,
  // Linux package managers and firmware updates.
  'unattended-upgr': EventKind.systemUpdate,
  'unattended-upgrade': EventKind.systemUpdate,
  'packagekitd': EventKind.systemUpdate,
  'apt': EventKind.systemUpdate,
  'apt-get': EventKind.systemUpdate,
  'dnf': EventKind.systemUpdate,
  'zypper': EventKind.systemUpdate,
  'pacman': EventKind.systemUpdate,
  'fwupd': EventKind.systemUpdate,
  // Search indexing.
  'searchindexer': EventKind.searchIndexing,
  'searchprotocolhost': EventKind.searchIndexing,
  'searchfilterhost': EventKind.searchIndexing,
  'tracker-miner-fs': EventKind.searchIndexing,
  'tracker-miner-f': EventKind.searchIndexing,
  'baloo_file': EventKind.searchIndexing,
  'baloo_file_extr': EventKind.searchIndexing,
  'updatedb': EventKind.searchIndexing,
  'updatedb.plocat': EventKind.searchIndexing,
  'updatedb.mlocat': EventKind.searchIndexing,
  // Maintenance and telemetry.
  'compattelrunner': EventKind.maintenance,
  'defrag': EventKind.maintenance,
  'cleanmgr': EventKind.maintenance,
  'fstrim': EventKind.maintenance,
  'mandb': EventKind.maintenance,
  'logrotate': EventKind.maintenance,
  // Crash reporters.
  'werfault': EventKind.crashReport,
  'werfaultsecure': EventKind.crashReport,
  'systemd-coredump': EventKind.crashReport,
  'systemd-coredum': EventKind.crashReport,
  'apport': EventKind.crashReport,
  'drkonqi': EventKind.crashReport,
};

/// The background category of a process name, if it is a known one.
EventKind? backgroundKind(String processName) {
  var name = processName.toLowerCase();
  if (name.endsWith('.exe')) name = name.substring(0, name.length - 4);
  return _knownBackground[name];
}

class _Tracked {
  _Tracked(this.name, this.firstSeenMs, {required this.preexisting});

  final String name;
  final int firstSeenMs;

  /// Already running when monitoring began: no "started" event.
  final bool preexisting;
  bool notable = false;
}

/// Finds [MonitorEvent]s in the stream of process lists.
///
/// Thresholds have hysteresis, so a value hovering around a limit gives one
/// event, not one per sample.
class EventDetector {
  /// CPU usage (whole machine) that counts as a spike, and below which the
  /// next spike can be reported.
  static const cpuSpikePercent = 90.0;
  static const cpuRearmPercent = 70.0;

  /// Active time of a drive that counts as fully busy, and the re-arm level.
  static const diskBusyPercent = 95.0;
  static const diskRearmPercent = 60.0;

  /// How long a level must hold before it is an event.
  static const sustain = Duration(seconds: 2);

  /// A process is notable from this CPU share or memory on.
  static const notableCpuPercent = 10.0;
  static const notableMemoryBytes = 500 << 20;

  /// Growth of the swap in use that is an event, and how long it must have
  /// stopped growing before the event is reported with its full amount.
  static const swapGrowthBytes = 256 << 20;
  static const swapSettle = Duration(seconds: 10);

  /// A started process is reported if it becomes notable this soon.
  static const startWindow = Duration(seconds: 60);

  /// Background work counts as active from this CPU share or disk rate on,
  /// and as a new occurrence after being idle this long.
  static const backgroundCpuPercent = 5.0;
  static const backgroundDiskBytesPerSec = 1 << 20;
  static const backgroundQuiet = Duration(seconds: 60);

  final _tracked = <(int, int), _Tracked>{};
  bool _warm = false;

  int? _cpuHighSinceMs;
  ProcessSample? _cpuTop;
  double _cpuPeak = 0;
  bool _cpuArmed = true;

  int? _diskHighSinceMs;
  DriveSample? _diskTop;
  bool _diskArmed = true;

  MemoryPressure _pressure = MemoryPressure.relaxed;
  _SwapState? _swapStart;
  _SwapState? _swapPeak;
  final _backgroundLastBusyMs = <EventKind, int>{};
  final _crashPids = <int>{};

  /// Events for the process list at [timestampMs]. [cpuPercent] is the
  /// average CPU usage since the previous list.
  List<MonitorEvent> add(
    int timestampMs,
    List<ProcessSample> processes, {
    required double cpuPercent,
    DrivePoint? drive,
    MemoryPressure pressure = MemoryPressure.relaxed,
    int? swapUsedBytes,
  }) {
    final events = <MonitorEvent>[];
    if (swapUsedBytes != null) {
      _swap(events, timestampMs, swapUsedBytes, processes);
    }
    _cpu(events, timestampMs, processes, cpuPercent);
    if (drive != null) _disk(events, timestampMs, drive);
    if (pressure == MemoryPressure.swapping &&
        _pressure != MemoryPressure.swapping) {
      events.add(MonitorEvent(timestampMs, EventKind.swapping));
    }
    _pressure = pressure;
    _processes(events, timestampMs, processes);
    _warm = true;
    return events;
  }

  void _cpu(
    List<MonitorEvent> events,
    int ts,
    List<ProcessSample> processes,
    double cpu,
  ) {
    if (cpu >= cpuSpikePercent) {
      final top = _busiest(processes, cpu);
      if (_cpuHighSinceMs == null) {
        _cpuHighSinceMs = ts;
        _cpuTop = top;
        _cpuPeak = cpu;
      } else if (cpu > _cpuPeak) {
        // The cause at the peak – none, if nothing visible explains it.
        _cpuPeak = cpu;
        _cpuTop = top;
      }
      if (_cpuArmed && ts - _cpuHighSinceMs! >= sustain.inMilliseconds) {
        _cpuArmed = false;
        events.add(
          MonitorEvent(
            _cpuHighSinceMs!,
            EventKind.cpuSpike,
            process: _cpuTop?.name,
            pid: _cpuTop?.pid,
            percent: _cpuPeak,
          ),
        );
      }
    } else {
      _cpuHighSinceMs = null;
      if (cpu < cpuRearmPercent) _cpuArmed = true;
    }
  }

  /// A growth episode runs from the lowest swap use to its peak, and ends
  /// once the swap hasn't grown for [swapSettle].
  void _swap(
    List<MonitorEvent> events,
    int ts,
    int used,
    List<ProcessSample> processes,
  ) {
    _SwapState now() => _SwapState(ts, used, {
      for (final p in processes)
        if ((p.swapBytes ?? 0) > 0) p.pid: (p.name, p.swapBytes!),
    });
    final start = _swapStart;
    final peak = _swapPeak;
    if (start == null || peak == null || used < start.bytes) {
      _swapStart = _swapPeak = now();
      return;
    }
    if (used > peak.bytes) {
      _swapPeak = now();
      return;
    }
    if (ts - peak.timestampMs < swapSettle.inMilliseconds) return;
    final grown = peak.bytes - start.bytes;
    if (grown >= swapGrowthBytes) {
      // The process whose swap grew the most over the episode.
      (int, String, int)? top;
      for (final MapEntry(key: pid, value: (name, bytes))
          in peak.byPid.entries) {
        final delta = bytes - (start.byPid[pid]?.$2 ?? 0);
        if (delta > 0 && (top == null || delta > top.$3)) {
          top = (pid, name, delta);
        }
      }
      // Dated at the peak, so the processes of that moment show whose
      // memory went out.
      events.add(
        MonitorEvent(
          peak.timestampMs,
          EventKind.swapGrew,
          process: top?.$2,
          pid: top?.$1,
          bytes: grown,
          processBytes: top?.$3,
        ),
      );
    }
    _swapStart = _swapPeak = now();
  }

  void _disk(List<MonitorEvent> events, int ts, DrivePoint drive) {
    if (drive.activePercent >= diskBusyPercent) {
      _diskHighSinceMs ??= ts;
      _diskTop = drive.busiest ?? _diskTop;
      if (_diskArmed && ts - _diskHighSinceMs! >= sustain.inMilliseconds) {
        _diskArmed = false;
        events.add(
          MonitorEvent(
            _diskHighSinceMs!,
            EventKind.diskBusy,
            drive: _diskTop,
            percent: drive.activePercent,
          ),
        );
      }
    } else {
      _diskHighSinceMs = null;
      if (drive.activePercent < diskRearmPercent) _diskArmed = true;
    }
  }

  void _processes(
    List<MonitorEvent> events,
    int ts,
    List<ProcessSample> processes,
  ) {
    final seen = <(int, int)>{};
    final busyKinds = <EventKind, ProcessSample>{};
    for (final p in processes) {
      final key = (p.pid, p.startTimeS.toInt());
      seen.add(key);
      final tracked = _tracked.putIfAbsent(
        key,
        () => _Tracked(p.name, ts, preexisting: !_warm),
      );
      final kind = backgroundKind(p.name);
      if (kind == EventKind.crashReport) {
        if (!tracked.preexisting && _crashPids.add(p.pid)) {
          events.add(
            MonitorEvent(
              ts,
              EventKind.crashReport,
              process: p.name,
              pid: p.pid,
            ),
          );
        }
        continue;
      }
      if (kind != null) {
        final busy =
            p.cpuPercent >= backgroundCpuPercent ||
            p.diskReadBytesPerSec + p.diskWriteBytesPerSec >=
                backgroundDiskBytesPerSec;
        if (busy) busyKinds.putIfAbsent(kind, () => p);
        continue;
      }
      if (!tracked.notable &&
          (p.cpuPercent >= notableCpuPercent ||
              p.memoryBytes >= notableMemoryBytes)) {
        tracked.notable = true;
        if (!tracked.preexisting &&
            ts - tracked.firstSeenMs <= startWindow.inMilliseconds) {
          events.add(
            MonitorEvent(
              tracked.firstSeenMs,
              EventKind.processStarted,
              process: p.name,
              pid: p.pid,
            ),
          );
        }
      }
    }

    for (final MapEntry(:key, :value) in busyKinds.entries) {
      final last = _backgroundLastBusyMs[key];
      if (last == null || ts - last > backgroundQuiet.inMilliseconds) {
        events.add(MonitorEvent(ts, key, process: value.name, pid: value.pid));
      }
      _backgroundLastBusyMs[key] = ts;
    }

    final ended = _tracked.keys.where((k) => !seen.contains(k)).toList();
    for (final key in ended) {
      final t = _tracked.remove(key)!;
      _crashPids.remove(key.$1);
      if (t.notable) {
        events.add(
          MonitorEvent(
            ts,
            EventKind.processEnded,
            process: t.name,
            pid: key.$1,
          ),
        );
      }
    }
  }

  /// The share of a spike a program must explain to be named as its
  /// cause; below it, the spike comes from processes this app can't see
  /// into (protected system processes) or from many small ones.
  static const culpritShare = 0.3;

  /// The program (all its processes together) behind a CPU load of [cpu]
  /// percent – its busiest process stands for it – or `null` when no
  /// program explains at least [culpritShare] of it.
  static ProcessSample? _busiest(List<ProcessSample> processes, double cpu) {
    final byName = <String, (double, ProcessSample)>{};
    for (final p in processes) {
      final (sum, top) = byName[p.name] ?? (0.0, p);
      byName[p.name] = (
        sum + p.cpuPercent,
        p.cpuPercent > top.cpuPercent ? p : top,
      );
    }
    (double, ProcessSample)? best;
    for (final entry in byName.values) {
      if (best == null || entry.$1 > best.$1) best = entry;
    }
    if (best == null || best.$1 < cpu * culpritShare) return null;
    return best.$2;
  }
}

/// Swap use at a moment, and each process's share of it.
class _SwapState {
  _SwapState(this.timestampMs, this.bytes, this.byPid);

  final int timestampMs;
  final int bytes;
  final Map<int, (String, int)> byPid;
}
