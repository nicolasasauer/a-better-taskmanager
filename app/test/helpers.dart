import 'dart:typed_data';

import 'package:a_better_taskmanager/l10n/generated/app_localizations.dart';
import 'package:a_better_taskmanager/src/rust/api/monitor.dart';
import 'package:a_better_taskmanager/src/ui/chart_colors.dart';
import 'package:material_ui/material_ui.dart';

ProcessSample process(
  int pid,
  String name, {
  double cpu = 0,
  int memory = 0,
  int read = 0,
  int write = 0,
  double? gpu,
  String? exe,
  int? parent,
  int start = 0,
  int? swap,
}) => ProcessSample(
  pid: pid,
  parentPid: parent,
  name: name,
  exePath: exe,
  cpuPercent: cpu,
  memoryBytes: memory,
  diskReadBytesPerSec: read,
  diskWriteBytesPerSec: write,
  gpuPercent: gpu,
  startTimeS: start,
  swapBytes: swap,
);

SystemSample sample({
  required int t,
  double cpu = 42,
  int used = 4 << 30,
  List<ProcessSample>? processes,
  PagingSample? paging,
  List<DriveSample>? drives,
  List<NetworkSample>? networks,
  List<GpuSample>? gpus,
  int swapUsed = 0,
  int swapTotal = 0,
  List<double> cores = const [10, 90],
}) => SystemSample(
  timestampMs: t,
  cpuTotal: cpu,
  cpuPerCore: Float32List.fromList(cores),
  memoryUsedBytes: used,
  memoryTotalBytes: 16 << 30,
  swapUsedBytes: swapUsed,
  swapTotalBytes: swapTotal,
  processCount: processes?.length ?? 123,
  processes: processes,
  paging: paging,
  drives: drives,
  networks: networks,
  gpus: gpus,
);

GpuSample gpu(
  String name, {
  Map<GpuEngineType, double> engines = const {},
  int? vramUsed,
  int? vramTotal,
  int? sharedUsed,
  int? sharedTotal,
}) => GpuSample(
  id: name,
  name: name,
  engines: [
    for (final MapEntry(:key, :value) in engines.entries)
      GpuEngineSample(engine: key, percent: value),
  ],
  dedicatedUsedBytes: vramUsed,
  dedicatedTotalBytes: vramTotal,
  sharedUsedBytes: sharedUsed,
  sharedTotalBytes: sharedTotal,
);

DriveSample drive(
  String name, {
  double active = 0,
  int read = 0,
  int write = 0,
  String? model,
}) => DriveSample(
  name: name,
  model: model,
  activePercent: active,
  readBytesPerSec: read,
  writeBytesPerSec: write,
);

NetworkSample adapter(String name, {int down = 0, int up = 0}) =>
    NetworkSample(name: name, receivedBytesPerSec: down, sentBytesPerSec: up);

PagingSample paging({
  int? pageIn = 0,
  int? pageOut = 0,
  int? commitUsed,
  int? commitLimit,
}) => PagingSample(
  pageInBytesPerSec: pageIn,
  pageOutBytesPerSec: pageOut,
  commitUsedBytes: commitUsed,
  commitLimitBytes: commitLimit,
);

Widget localizedApp(Widget home, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(extensions: const [ChartColors.light]),
      home: home,
    );
