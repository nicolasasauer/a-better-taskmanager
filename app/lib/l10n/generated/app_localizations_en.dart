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
}
