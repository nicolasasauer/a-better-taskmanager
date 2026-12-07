// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'a better taskmanager';

  @override
  String get cpu => 'CPU';

  @override
  String get memory => 'Memory';

  @override
  String get processes => 'Processes';

  @override
  String get logicalCores => 'Logical cores';

  @override
  String get cpuUsageTitle => 'CPU usage';

  @override
  String get memoryUsageTitle => 'Memory';

  @override
  String get perCoreTitle => 'Usage per core';

  @override
  String coreLabel(int index) {
    return '#$index';
  }

  @override
  String memoryUsedOfTotal(String used, String total) {
    return '$used of $total';
  }

  @override
  String get now => 'now';

  @override
  String secondsAgo(int seconds) {
    return '$seconds s ago';
  }

  @override
  String chartSemanticsLabel(int seconds) {
    return 'History of the last $seconds seconds';
  }

  @override
  String tooltipValue(String time, String value) {
    return '$time · $value';
  }

  @override
  String get errorReadingSystemData => 'Could not read system data.';

  @override
  String get sampleIntervalTooltip => 'Update interval';

  @override
  String sampleIntervalOption(int milliseconds) {
    return 'Every $milliseconds ms';
  }

  @override
  String get sampleIntervalRecommended => 'recommended';

  @override
  String get sampleIntervalTaskManagerHint =>
      'Windows Task Manager: 1000 ms by default, 500 ms at most';

  @override
  String get navOverview => 'Overview';

  @override
  String get navProcesses => 'Processes';

  @override
  String get searchProcessesHint => 'Search by name, path or PID';

  @override
  String processesShown(int shown, int total) {
    return '$shown of $total processes';
  }

  @override
  String noProcessesMatch(String query) {
    return 'No process matches “$query”.';
  }

  @override
  String get columnName => 'Name';

  @override
  String get columnPid => 'PID';

  @override
  String get columnCpu => 'CPU';

  @override
  String get columnMemory => 'Memory';

  @override
  String get columnDisk => 'Disk';

  @override
  String get columnGpu => 'GPU';

  @override
  String perSecond(String value) {
    return '$value/s';
  }

  @override
  String get sortingPaused => 'Order paused';

  @override
  String get sortingPausedTooltip =>
      'The order is kept while the pointer is over the list, so rows don\'t jump. Values keep updating.';

  @override
  String get viewList => 'List';

  @override
  String get viewTree => 'Tree';

  @override
  String get viewApps => 'Apps';

  @override
  String get expand => 'Expand';

  @override
  String get collapse => 'Collapse';

  @override
  String appGroupLabel(String name, int count) {
    return '$name ($count)';
  }

  @override
  String minutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String timeRangeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get pause => 'Pause';

  @override
  String get backToLive => 'Back to live';

  @override
  String get selectMomentHint =>
      'Click a chart to see which processes were busy at that moment.';

  @override
  String get diskActivityTitle => 'Disk activity (all processes)';

  @override
  String topProcessesAt(String time) {
    return 'Busiest processes at $time';
  }

  @override
  String get noBusyProcesses => 'None';

  @override
  String get close => 'Close';

  @override
  String pausedAt(String time) {
    return 'Paused at $time – still recording';
  }
}
