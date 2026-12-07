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
  String get searchProcessesHint => 'Search by name, path or PID (Ctrl+F)';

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

  @override
  String get actionEndProcess => 'End process';

  @override
  String get actionEndTree => 'End process tree';

  @override
  String actionEndGroup(int count) {
    return 'End all $count processes';
  }

  @override
  String get actionPriority => 'Priority';

  @override
  String get priorityLow => 'Low';

  @override
  String get priorityBelowNormal => 'Below normal';

  @override
  String get priorityNormal => 'Normal';

  @override
  String get priorityAboveNormal => 'Above normal';

  @override
  String get priorityHigh => 'High';

  @override
  String get actionReveal => 'Open file location';

  @override
  String get actionCopyPath => 'Copy path';

  @override
  String get moreActions => 'More actions';

  @override
  String confirmEndTitle(String name, int pid) {
    return 'End “$name” (PID $pid)?';
  }

  @override
  String confirmEndGroupTitle(int count, String name) {
    return 'End all $count “$name” processes?';
  }

  @override
  String get confirmEndBody => 'Unsaved data in this program will be lost.';

  @override
  String confirmEndTreeBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count processes',
      one: '1 process',
    );
    return 'This also ends $_temp0 it started.';
  }

  @override
  String get criticalProcessWarning =>
      'This is an essential system process. Ending it can crash or restart the computer.';

  @override
  String get ownProcessWarning =>
      'This is a better taskmanager itself – the app will close.';

  @override
  String get cancel => 'Cancel';

  @override
  String resultEnded(String name) {
    return 'Ended $name.';
  }

  @override
  String resultEndedTree(String name) {
    return 'Ended $name and the processes it started.';
  }

  @override
  String resultEndedCount(int count) {
    return 'Ended $count processes.';
  }

  @override
  String resultGone(String name) {
    return '$name had already exited.';
  }

  @override
  String resultChanged(String name) {
    return '$name has exited and its process ID was reused by another process. Nothing was changed.';
  }

  @override
  String resultAccessDenied(String name) {
    return 'Access to $name was denied: it belongs to another user or is protected. Administrator rights are needed.';
  }

  @override
  String get resultUnsupported => 'This isn\'t supported on this system.';

  @override
  String resultFailed(String name, String message) {
    return 'Couldn\'t complete the action for $name: $message';
  }

  @override
  String resultPrioritySet(String name, String priority) {
    return 'Priority of $name set to “$priority”.';
  }

  @override
  String get resultPathCopied => 'Path copied.';

  @override
  String get pauseShortcutHint => 'Pause or resume the charts (Space)';

  @override
  String get memoryPressure => 'Memory pressure';

  @override
  String get pressureRelaxed => 'Relaxed';

  @override
  String get pressureTight => 'Tight';

  @override
  String get pressureSwapping => 'Swapping';

  @override
  String get pressureRelaxedHint =>
      'Enough memory is available. A full cache is normal: the system hands cached memory to apps instantly when they need it.';

  @override
  String get pressureTightHint =>
      'Little memory is left. If it runs out, the system starts moving memory to the disk and gets slower. Closing apps you don\'t need helps.';

  @override
  String get pressureSwappingHint =>
      'Memory is full, so the system is moving data to the disk right now. This makes the PC noticeably slower. Closing apps you don\'t need helps.';

  @override
  String swapUsage(String used, String total) {
    return 'Swap: $used of $total';
  }

  @override
  String pageFileUsage(String used, String total) {
    return 'Page file: $used of $total';
  }

  @override
  String get noSwap => 'No swap configured';

  @override
  String get noPageFile => 'No page file';

  @override
  String commitUsage(String used, String limit) {
    return 'Committed: $used of $limit';
  }

  @override
  String get commitHint =>
      'Committed memory is what apps have reserved. When it reaches the limit (RAM + page file), apps can fail to start or crash.';

  @override
  String get pagingTitle => 'Paging between memory and disk';

  @override
  String pagingTooltip(String out, String inBytes) {
    return 'to disk $out · back to memory $inBytes';
  }
}
