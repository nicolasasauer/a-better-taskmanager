// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'a better taskmanager';

  @override
  String get cpu => 'CPU';

  @override
  String get memory => 'Arbeitsspeicher';

  @override
  String get processes => 'Prozesse';

  @override
  String get logicalCores => 'Logische Kerne';

  @override
  String get cpuUsageTitle => 'CPU-Auslastung';

  @override
  String get memoryUsageTitle => 'Arbeitsspeicher';

  @override
  String get perCoreTitle => 'Auslastung pro Kern';

  @override
  String coreLabel(int index) {
    return '#$index';
  }

  @override
  String memoryUsedOfTotal(String used, String total) {
    return '$used von $total';
  }

  @override
  String get now => 'jetzt';

  @override
  String secondsAgo(int seconds) {
    return 'vor $seconds s';
  }

  @override
  String chartSemanticsLabel(int seconds) {
    return 'Verlauf der letzten $seconds Sekunden';
  }

  @override
  String tooltipValue(String time, String value) {
    return '$time · $value';
  }

  @override
  String get errorReadingSystemData =>
      'Systemdaten konnten nicht gelesen werden.';

  @override
  String get sampleIntervalTooltip => 'Aktualisierungsintervall';

  @override
  String sampleIntervalOption(int milliseconds) {
    return 'Alle $milliseconds ms';
  }

  @override
  String get sampleIntervalRecommended => 'empfohlen';

  @override
  String get sampleIntervalTaskManagerHint =>
      'Windows-Taskmanager: standardmäßig 1000 ms, höchstens 500 ms';
}
