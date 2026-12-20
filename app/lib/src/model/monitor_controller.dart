import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../rust/api/monitor.dart';
import 'devices.dart';
import 'events.dart';
import 'memory_pressure.dart';
import 'process_history.dart';
import 'sensors.dart';
import 'time_window.dart';

/// One point of a time series: a timestamp and a value.
@immutable
class ChartPoint {
  const ChartPoint(this.timestampMs, this.value);

  final int timestampMs;
  final double value;
}

/// Subscribes to the sample stream once and keeps the derived state that
/// all pages share: the history for the charts (system totals and process
/// lists, see [retention]) and the latest process list.
///
/// Listeners of the controller itself are notified on every sample (up to
/// 10× per second); [processes] only changes when a new process list arrives
/// (about once per second), so the process page doesn't rebuild needlessly.
class MonitorController extends ChangeNotifier {
  MonitorController(
    Stream<SystemSample> samples, {
    this.retention = const Duration(minutes: 15),
    this.onEvents,
  }) : _history = TimeWindow(
         window: retention,
         timestampMsOf: (s) => s.timestampMs,
       ),
       _cpuPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _memoryPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _pagingPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _networkPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _drivePoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _gpuPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _swapPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       _sensorPoints = TimeWindow(
         window: retention,
         timestampMsOf: (p) => p.timestampMs,
       ),
       processHistory = ProcessHistory(retention: retention) {
    _subscription = samples.listen(_onSample, onError: _onError);
  }

  /// How far back the history goes.
  final Duration retention;

  /// Called with newly detected events (e.g. to store them).
  final void Function(List<MonitorEvent> events)? onEvents;

  final TimeWindow<SystemSample> _history;
  final TimeWindow<ChartPoint> _cpuPoints;
  final TimeWindow<ChartPoint> _memoryPoints;
  final TimeWindow<PagingPoint> _pagingPoints;
  final TimeWindow<NetworkPoint> _networkPoints;
  final TimeWindow<DrivePoint> _drivePoints;
  final TimeWindow<GpuPoint> _gpuPoints;
  final TimeWindow<ChartPoint> _swapPoints;
  final TimeWindow<SensorPoint> _sensorPoints;

  /// Paging-out rate is averaged over this span to classify the pressure,
  /// so a single burst doesn't flip the state.
  static const pressureSpan = Duration(seconds: 5);

  /// Past process lists, for "which process was busy then?".
  final ProcessHistory processHistory;
  late final StreamSubscription<SystemSample> _subscription;

  /// Latest process list, or `null` until the first one arrives.
  final ValueNotifier<List<ProcessSample>?> processes = ValueNotifier(null);

  /// Whether the disk reads and writes in [processes] count all I/O –
  /// network, pipes and devices too – not only the drives (Windows without
  /// administrator rights or the background service).
  final ValueNotifier<bool> processDiskAllIo = ValueNotifier(false);

  /// The app highlighted in all charts and lists (its program name), or
  /// `null`. Chosen from a process's menu or details; not remembered
  /// across restarts.
  final ValueNotifier<String?> focusedApp = ValueNotifier(null);

  /// The apps marked in the stacked charts by a click on their legend
  /// entry (lower case; "Other" as its key): their areas stay highlighted
  /// in every chart that stacks them until clicked again.
  final ValueNotifier<List<String>> markedApps = ValueNotifier(const []);

  /// Marks the app [key] in the stacked charts, or unmarks it.
  void toggleMarked(String key) {
    final k = key.toLowerCase();
    final current = markedApps.value;
    markedApps.value = List.unmodifiable(
      current.contains(k)
          ? [
              for (final m in current)
                if (m != k) m,
            ]
          : [...current, k],
    );
  }

  /// The app whose area in a stacked chart is under the pointer, or `null`:
  /// highlighted in all charts while pointed at, ahead of [focusedApp].
  final ValueNotifier<String?> hoveredApp = ValueNotifier(null);

  /// The apps followed side by side in the comparison charts (live panel),
  /// in the order they were added; names as the process list shows them.
  final ValueNotifier<List<String>> comparedApps = ValueNotifier(const []);

  /// How many apps the comparison holds; more lines can't be told apart.
  static const maxComparedApps = 6;

  /// Whether the app [name] is in the comparison (case-insensitive).
  bool isCompared(String name) =>
      comparedApps.value.any((a) => a.toLowerCase() == name.toLowerCase());

  /// Adds the app [name] to the comparison (nothing if it is in already).
  /// Returns `false` when the comparison is full.
  bool addToCompare(String name) {
    if (isCompared(name)) return true;
    if (comparedApps.value.length >= maxComparedApps) return false;
    comparedApps.value = List.unmodifiable([...comparedApps.value, name]);
    return true;
  }

  /// Takes the app [name] out of the comparison.
  void removeFromCompare(String name) {
    if (!isCompared(name)) return;
    comparedApps.value = List.unmodifiable([
      for (final a in comparedApps.value)
        if (a.toLowerCase() != name.toLowerCase()) a,
    ]);
  }

  /// The app the charts highlight now: the one pointed at, else the chosen
  /// one.
  String? get highlightedApp => hoveredApp.value ?? focusedApp.value;

  /// Highlights the app [name] everywhere, or ends the highlight when it is
  /// already the highlighted one (or [name] is `null`).
  void toggleFocus(String? name) {
    final current = focusedApp.value;
    focusedApp.value =
        name == null ||
            (current != null && current.toLowerCase() == name.toLowerCase())
        ? null
        : name;
  }

  List<SystemSample> _samples = const [];
  List<ChartPoint> _cpu = const [];
  List<ChartPoint> _memory = const [];
  List<ChartPoint> _disk = const [];
  List<ChartPoint> _processDisk = const [];
  List<ChartPoint> _driveDisk = const [];
  List<ChartPoint> _swap = const [];
  List<PagingPoint> _paging = const [];
  List<ChartPoint> _pagingChart = const [];
  PagingSample? _latestPaging;
  MemoryPressure _pressure = MemoryPressure.relaxed;
  List<NetworkPoint> _network = const [];
  List<ChartPoint> _networkChart = const [];
  List<NetworkSample>? _latestNetworks;
  List<DrivePoint> _drive = const [];
  List<ChartPoint> _driveChart = const [];
  List<DriveSample>? _latestDrives;
  List<GpuPoint> _gpu = const [];
  List<ChartPoint> _gpuChart = const [];
  List<GpuSample>? _latestGpus;
  List<SensorPoint> _sensors = const [];
  SensorsSample? _latestSensors;
  List<ChartPoint> _temperatureChart = const [];
  List<ChartPoint> _fanChart = const [];
  List<ChartPoint> _clockChart = const [];
  List<ChartPoint> _batteryChart = const [];
  final _detector = EventDetector();
  List<MonitorEvent> _events = const [];
  int? _lastProcessListMs;
  List<double> _smoothedCores = const [];
  Object? _error;

  /// Samples in the current window, oldest first.
  List<SystemSample> get samples => _samples;
  SystemSample? get latest => _history.latest;
  List<ChartPoint> get cpu => _cpu;
  List<ChartPoint> get memory => _memory;

  /// Combined disk read + write rate in bytes per second: of all drives
  /// where the platform reports drives, otherwise of all processes (one
  /// point per process list). The drives also count what no process is
  /// charged for, such as files read through memory mapping (an AI model
  /// being loaded) or the system's own writes.
  List<ChartPoint> get disk => _disk;

  /// Disk traffic around [timestampMs] that no process accounts for: the
  /// drives' total minus the sum over all processes, averaged over the
  /// interval of the process list that covers the moment. `null` without
  /// drive readings or process lists for that moment.
  int? unattributedDiskAt(int timestampMs) {
    final procs = processHistory.diskTotalAt(timestampMs);
    if (procs == null || _latestDrives?.isNotEmpty != true) return null;
    var sum = 0;
    var n = 0;
    for (final p in _drive) {
      if (p.timestampMs > procs.fromMs && p.timestampMs <= procs.toMs) {
        sum += p.bytesPerSec;
        n++;
      }
    }
    if (n == 0) {
      final near = driveAt(procs.toMs);
      if (near == null || (near.timestampMs - procs.toMs).abs() > 2000) {
        return null;
      }
      sum = near.bytesPerSec;
      n = 1;
    }
    return math.max(0, sum ~/ n - procs.bytesPerSec);
  }

  /// Memory moved between RAM and the disk, one point per process list.
  /// Empty where the platform doesn't report it.
  List<PagingPoint> get paging => _paging;

  /// [paging] as a chart series: in + out, in bytes per second.
  List<ChartPoint> get pagingChart => _pagingChart;

  /// Swap / page file in use in bytes, one point per process list. Empty
  /// where there is none.
  List<ChartPoint> get swap => _swap;

  /// Latest paging reading, including the commit charge.
  PagingSample? get latestPaging => _latestPaging;

  MemoryPressure get memoryPressure => _pressure;

  /// The paging point closest to [timestampMs], for tooltips.
  PagingPoint? pagingAt(int timestampMs) =>
      nearest(_paging, timestampMs, (p) => p.timestampMs);

  /// Throughput of all physical network adapters, one point per process
  /// list.
  List<NetworkPoint> get network => _network;

  /// [network] as a chart series: received + sent, in bytes per second.
  List<ChartPoint> get networkChart => _networkChart;

  /// Latest per-adapter readings, or `null` before the first one.
  List<NetworkSample>? get latestNetworks => _latestNetworks;
  NetworkPoint? networkAt(int timestampMs) =>
      nearest(_network, timestampMs, (p) => p.timestampMs);

  /// Active time of the busiest drive, one point per process list.
  List<DrivePoint> get drive => _drive;

  /// [drive] as a chart series, in percent.
  List<ChartPoint> get driveChart => _driveChart;

  /// Latest per-drive readings, or `null` before the first one.
  List<DriveSample>? get latestDrives => _latestDrives;
  DrivePoint? driveAt(int timestampMs) =>
      nearest(_drive, timestampMs, (p) => p.timestampMs);

  /// Usage of the busiest GPU, one point per process list. Empty when no
  /// GPU reports its usage.
  List<GpuPoint> get gpu => _gpu;

  /// [gpu] as a chart series, in percent.
  List<ChartPoint> get gpuChart => _gpuChart;

  /// Latest per-adapter readings, or `null` before the first one.
  List<GpuSample>? get latestGpus => _latestGpus;
  GpuPoint? gpuAt(int timestampMs) =>
      nearest(_gpu, timestampMs, (p) => p.timestampMs);

  /// Temperatures, fans, CPU clock and battery, one point per process
  /// list. Empty where the computer reports none of them.
  List<SensorPoint> get sensors => _sensors;

  /// Latest sensor reading, or `null` before the first one.
  SensorsSample? get latestSensors => _latestSensors;
  SensorPoint? sensorsAt(int timestampMs) =>
      nearest(_sensors, timestampMs, (p) => p.timestampMs);

  /// The hottest sensor in °C, one point per reading that has one.
  List<ChartPoint> get temperatureChart => _temperatureChart;

  /// The fastest fan in RPM.
  List<ChartPoint> get fanChart => _fanChart;

  /// The CPU clock averaged over all cores, in MHz.
  List<ChartPoint> get clockChart => _clockChart;

  /// The first battery's charge, in percent.
  List<ChartPoint> get batteryChart => _batteryChart;

  /// The hottest sensor of each chip, keyed by [temperatureKey].
  List<DeviceSeries> get temperatureSeries => _cached(
    3,
    _sensors,
    () => splitByDevice(_sensors, (p) => p.timestampMs, (p) {
      return [for (final c in hottestPerChip(p.sensors)) (c.key, c.celsius)];
    }),
  );

  /// Each fan's speed in RPM, keyed by its id.
  List<DeviceSeries> get fanSeries => _cached(
    4,
    _sensors,
    () => splitByDevice(
      _sensors,
      (p) => p.timestampMs,
      (p) => [for (final f in p.sensors.fans) (f.id, f.rpm.toDouble())],
    ),
  );

  /// The CPU's clock in MHz: average over all cores and the fastest core
  /// ([clockAverageKey], [clockFastestKey]).
  List<DeviceSeries> get clockSeries => _cached(
    5,
    _sensors,
    () => splitByDevice(_sensors, (p) => p.timestampMs, (p) {
      final clock = p.sensors.cpuClock;
      if (clock == null) return const <(String, double)>[];
      return [
        if (averageMhz(clock) case final v?) (clockAverageKey, v),
        if (fastestMhz(clock) case final v?) (clockFastestKey, v),
      ];
    }),
  );

  /// Each battery's charge in percent, keyed by its id.
  List<DeviceSeries> get batterySeries => _cached(
    6,
    _sensors,
    () => splitByDevice(
      _sensors,
      (p) => p.timestampMs,
      (p) => [
        for (final b in p.sensors.batteries) (b.id, b.chargePercent.toDouble()),
      ],
    ),
  );

  /// Active time of each drive (see [splitByDevice]), keyed by drive name.
  List<DeviceSeries> get driveSeries => _cached(
    0,
    _drive,
    () => splitByDevice(
      _drive,
      (p) => p.timestampMs,
      (p) => [for (final d in p.drives) (d.name, d.activePercent)],
    ),
  );

  /// Download and upload of each adapter (see [AdapterDirections]).
  AdapterDirections get networkDirections {
    final hit = _directionsCache;
    if (hit != null && identical(hit.$1, _network)) return hit.$2;
    final directions = AdapterDirections.ofPoints(_network);
    _directionsCache = (_network, directions);
    return directions;
  }

  (Object, AdapterDirections)? _directionsCache;

  /// Throughput (received + sent) of each adapter, keyed by its name.
  List<DeviceSeries> get networkSeries => _cached(
    1,
    _network,
    () => splitByDevice(
      _network,
      (p) => p.timestampMs,
      (p) => [
        for (final a in p.adapters)
          (a.name, (a.receivedBytesPerSec + a.sentBytesPerSec).toDouble()),
      ],
    ),
  );

  /// Usage of each engine type of each GPU (the busiest engine of a type,
  /// as there can be several), keyed by [gpuEngineKey].
  List<DeviceSeries> get gpuEngineSeries => _cached(
    2,
    _gpu,
    () => splitByDevice(_gpu, (p) => p.timestampMs, (p) {
      final usage = <String, double>{};
      for (final g in p.gpus) {
        for (final e in g.engines) {
          final key = gpuEngineKey(g, e.engine);
          usage[key] = math.max(usage[key] ?? 0, e.percent);
        }
      }
      return [for (final e in usage.entries) (e.key, e.value)];
    }),
  );

  /// The newest reading of the drive called [name], also after it was
  /// unplugged (while it is in the window).
  DriveSample? lastDrive(String name) {
    for (final p in _drive.reversed) {
      for (final d in p.drives) {
        if (d.name == name) return d;
      }
    }
    return null;
  }

  /// The GPU with [id], from the newest reading that has it.
  GpuSample? lastGpu(String id) {
    for (final p in _gpu.reversed) {
      for (final g in p.gpus) {
        if (g.id == id) return g;
      }
    }
    return null;
  }

  // Split series, rebuilt only when their source list changes.
  final _seriesCache = <int, (Object, List<DeviceSeries>)>{};
  List<DeviceSeries> _cached(
    int slot,
    Object source,
    List<DeviceSeries> Function() build,
  ) {
    final hit = _seriesCache[slot];
    if (hit != null && identical(hit.$1, source)) return hit.$2;
    final series = build();
    _seriesCache[slot] = (source, series);
    return series;
  }

  /// Notable moments (spikes, programs started and ended, background
  /// work), oldest first, within [retention].
  List<MonitorEvent> get events => _events;

  /// Adds events found outside the samples (the live file watch): shown
  /// like the others and handed to [onEvents] to be kept.
  void addEvents(List<MonitorEvent> found) {
    if (found.isEmpty) return;
    onEvents?.call(found);
    final oldest =
        DateTime.now().millisecondsSinceEpoch - retention.inMilliseconds;
    _events = [
      for (final e in [..._events, ...found])
        if (e.timestampMs >= oldest) e,
    ]..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    notifyListeners();
  }

  /// Per-core usage, smoothed over roughly 300 ms (see [_smooth]).
  List<double> get smoothedCores => _smoothedCores;
  Object? get error => _error;

  static double memoryPercent(SystemSample s) => s.memoryTotalBytes == 0
      ? 0
      : s.memoryUsedBytes / s.memoryTotalBytes * 100;

  /// How far a sample may be older than the one before before the clock
  /// counts as set back; smaller steps are jitter and are ignored.
  static const clockStepBackMs = 1000;

  void _onSample(SystemSample sample) {
    var previous = _history.latest;
    if (previous != null &&
        sample.timestampMs < previous.timestampMs - clockStepBackMs) {
      // The clock was set back: start the windows afresh, or every new
      // sample would count as old and the charts would freeze until the
      // clock caught up.
      _clearWindows();
      previous = null;
    }
    // Process lists are kept in compact form in [processHistory]; the
    // system history doesn't hold on to them.
    _history.add(sample.processes == null ? sample : _withoutProcesses(sample));
    _samples = _history.toList();
    _cpuPoints.add(ChartPoint(sample.timestampMs, sample.cpuTotal));
    _memoryPoints.add(ChartPoint(sample.timestampMs, memoryPercent(sample)));
    _cpu = _cpuPoints.toList();
    _memory = _memoryPoints.toList();
    final intervalMs = previous == null
        ? 0
        : sample.timestampMs - previous.timestampMs;
    _smoothedCores = _smooth(_smoothedCores, sample.cpuPerCore, intervalMs);
    final list = sample.processes;
    if (list != null) {
      processHistory.add(sample.timestampMs, list);
      _processDisk = [
        for (final (t, bytes) in processHistory.diskTotals())
          ChartPoint(t, bytes.toDouble()),
      ];
      if (_latestDrives?.isNotEmpty != true) _disk = _processDisk;
      processDiskAllIo.value = sample.processDiskAllIo;
      processes.value = list;
      if (sample.swapTotalBytes > 0) {
        _swapPoints.add(
          ChartPoint(sample.timestampMs, sample.swapUsedBytes.toDouble()),
        );
        _swap = _swapPoints.toList();
      }
    }
    final paging = sample.paging;
    if (paging != null) {
      _latestPaging = paging;
      final pageIn = paging.pageInBytesPerSec;
      final pageOut = paging.pageOutBytesPerSec;
      if (pageIn != null || pageOut != null) {
        _pagingPoints.add(
          PagingPoint(sample.timestampMs, pageIn ?? 0, pageOut ?? 0),
        );
        _paging = _pagingPoints.toList();
        _pagingChart = [
          for (final p in _paging)
            ChartPoint(p.timestampMs, p.totalBytesPerSec.toDouble()),
        ];
      }
    }
    final networks = sample.networks;
    if (networks != null) {
      _latestNetworks = networks;
      _networkPoints.add(NetworkPoint.of(sample.timestampMs, networks));
      _network = _networkPoints.toList();
      _networkChart = [
        for (final p in _network)
          ChartPoint(p.timestampMs, p.totalBytesPerSec.toDouble()),
      ];
    }
    final drives = sample.drives;
    if (drives != null) {
      _latestDrives = drives;
      _drivePoints.add(DrivePoint.of(sample.timestampMs, drives));
      _drive = _drivePoints.toList();
      _driveChart = [
        for (final p in _drive) ChartPoint(p.timestampMs, p.activePercent),
      ];
      _driveDisk = [
        for (final p in _drive)
          ChartPoint(p.timestampMs, p.bytesPerSec.toDouble()),
      ];
      _disk = drives.isEmpty ? _processDisk : _driveDisk;
    }
    final gpus = sample.gpus;
    if (gpus != null) {
      _latestGpus = gpus;
      final point = GpuPoint.of(sample.timestampMs, gpus);
      if (point != null) {
        _gpuPoints.add(point);
        _gpu = _gpuPoints.toList();
        _gpuChart = [
          for (final p in _gpu) ChartPoint(p.timestampMs, p.percent),
        ];
      }
    }
    final sensors = sample.sensors;
    if (sensors != null) {
      _latestSensors = sensors;
      if (hasAnySensor(sensors)) {
        _sensorPoints.add(SensorPoint(sample.timestampMs, sensors));
        _sensors = _sensorPoints.toList();
        List<ChartPoint> series(double? Function(SensorsSample) value) => [
          for (final p in _sensors)
            if (value(p.sensors) case final v?) ChartPoint(p.timestampMs, v),
        ];
        _temperatureChart = series(
          (s) => s.temperatures.isEmpty
              ? null
              : s.temperatures
                    .map((t) => t.celsius.toDouble())
                    .reduce(math.max),
        );
        _fanChart = series(
          (s) => s.fans.isEmpty
              ? null
              : s.fans.map((f) => f.rpm.toDouble()).reduce(math.max),
        );
        _clockChart = series(
          (s) => s.cpuClock == null ? null : averageMhz(s.cpuClock!),
        );
        _batteryChart = series(
          (s) => s.batteries.firstOrNull?.chargePercent.toDouble(),
        );
      }
    }
    _pressure = classifyMemoryPressure(
      usedBytes: sample.memoryUsedBytes,
      totalBytes: sample.memoryTotalBytes,
      commitUsedBytes: _latestPaging?.commitUsedBytes,
      commitLimitBytes: _latestPaging?.commitLimitBytes,
      recentPageOutBytesPerSec: _recentPageOut(sample.timestampMs),
    );
    if (list != null) _detectEvents(sample, list);
    notifyListeners();
  }

  void _clearWindows() {
    for (final w in <TimeWindow<Object?>>[
      _history,
      _cpuPoints,
      _memoryPoints,
      _pagingPoints,
      _networkPoints,
      _drivePoints,
      _gpuPoints,
      _swapPoints,
    ]) {
      w.clear();
    }
    processHistory.clear();
    _lastProcessListMs = null;
    _swap = const [];
    _paging = const [];
    _pagingChart = const [];
    _network = const [];
    _networkChart = const [];
    _drive = const [];
    _driveChart = const [];
    _driveDisk = const [];
    _gpu = const [];
    _gpuChart = const [];
    _processDisk = const [];
    _disk = const [];
  }

  void _detectEvents(SystemSample sample, List<ProcessSample> list) {
    final since = _lastProcessListMs ?? sample.timestampMs;
    _lastProcessListMs = sample.timestampMs;
    // Average CPU since the previous list, so a single 100 ms reading
    // neither makes nor hides a spike.
    final recent = _cpu.reversed
        .takeWhile((p) => p.timestampMs > since)
        .map((p) => p.value)
        .toList();
    final cpu = recent.isEmpty
        ? sample.cpuTotal
        : recent.reduce((a, b) => a + b) / recent.length;
    final found = _detector.add(
      sample.timestampMs,
      list,
      cpuPercent: cpu,
      drive: sample.drives == null || _drive.isEmpty ? null : _drive.last,
      pressure: _pressure,
      swapUsedBytes: sample.swapTotalBytes > 0 ? sample.swapUsedBytes : null,
    );
    if (found.isNotEmpty) onEvents?.call(found);
    final oldest = sample.timestampMs - retention.inMilliseconds;
    if (found.isEmpty &&
        (_events.isEmpty || _events.first.timestampMs >= oldest)) {
      return;
    }
    _events = [
      for (final e in [..._events, ...found])
        if (e.timestampMs >= oldest) e,
    ]..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
  }

  double _recentPageOut(int nowMs) {
    final from = nowMs - pressureSpan.inMilliseconds;
    final recent = _paging.reversed.takeWhile((p) => p.timestampMs >= from);
    if (recent.isEmpty) return 0;
    return recent.fold(0, (sum, p) => sum + p.outBytesPerSec) / recent.length;
  }

  static SystemSample _withoutProcesses(SystemSample s) => SystemSample(
    timestampMs: s.timestampMs,
    cpuTotal: s.cpuTotal,
    cpuPerCore: s.cpuPerCore,
    memoryUsedBytes: s.memoryUsedBytes,
    memoryTotalBytes: s.memoryTotalBytes,
    swapUsedBytes: s.swapUsedBytes,
    swapTotalBytes: s.swapTotalBytes,
    processCount: s.processCount,
    paging: s.paging,
    drives: s.drives,
    networks: s.networks,
    gpus: s.gpus,
    sensors: s.sensors,
    processDiskAllIo: s.processDiskAllIo,
  );

  void _onError(Object error) {
    _error = error;
    notifyListeners();
  }

  /// Exponential smoothing of per-core values. Per-core readings at short
  /// intervals are coarse (few OS clock ticks per sample), so they are
  /// smoothed over roughly 300 ms regardless of the sampling interval.
  static List<double> _smooth(
    List<double> previous,
    List<double> current,
    int intervalMs,
  ) {
    if (previous.length != current.length || intervalMs <= 0) {
      return List.of(current);
    }
    final alpha = intervalMs / (intervalMs + 300);
    return [
      for (var i = 0; i < current.length; i++)
        previous[i] + alpha * (current[i] - previous[i]),
    ];
  }

  @override
  void dispose() {
    _subscription.cancel();
    processes.dispose();
    focusedApp.dispose();
    markedApps.dispose();
    hoveredApp.dispose();
    comparedApps.dispose();
    super.dispose();
  }
}
