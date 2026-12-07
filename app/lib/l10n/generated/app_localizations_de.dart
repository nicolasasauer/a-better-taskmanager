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

  @override
  String get navOverview => 'Übersicht';

  @override
  String get navProcesses => 'Prozesse';

  @override
  String get searchProcessesHint => 'Nach Name, Pfad oder PID suchen';

  @override
  String processesShown(int shown, int total) {
    return '$shown von $total Prozessen';
  }

  @override
  String noProcessesMatch(String query) {
    return 'Kein Prozess passt zu „$query“.';
  }

  @override
  String get columnName => 'Name';

  @override
  String get columnPid => 'PID';

  @override
  String get columnCpu => 'CPU';

  @override
  String get columnMemory => 'Arbeitsspeicher';

  @override
  String get columnDisk => 'Datenträger';

  @override
  String get columnGpu => 'GPU';

  @override
  String perSecond(String value) {
    return '$value/s';
  }

  @override
  String get sortingPaused => 'Reihenfolge pausiert';

  @override
  String get sortingPausedTooltip =>
      'Solange der Mauszeiger über der Liste ist, bleibt die Reihenfolge stehen, damit Zeilen nicht springen. Die Werte aktualisieren sich weiter.';

  @override
  String get viewList => 'Liste';

  @override
  String get viewTree => 'Baum';

  @override
  String get viewApps => 'Apps';

  @override
  String get expand => 'Aufklappen';

  @override
  String get collapse => 'Zuklappen';

  @override
  String appGroupLabel(String name, int count) {
    return '$name ($count)';
  }

  @override
  String minutesAgo(int minutes) {
    return 'vor $minutes min';
  }

  @override
  String timeRangeMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get pause => 'Pausieren';

  @override
  String get backToLive => 'Zurück zu live';

  @override
  String get selectMomentHint =>
      'Klicke in ein Diagramm, um zu sehen, welche Prozesse in diesem Moment aktiv waren.';

  @override
  String get diskActivityTitle => 'Datenträgeraktivität (alle Prozesse)';

  @override
  String topProcessesAt(String time) {
    return 'Aktivste Prozesse um $time';
  }

  @override
  String get noBusyProcesses => 'Keine';

  @override
  String get close => 'Schließen';

  @override
  String pausedAt(String time) {
    return 'Pausiert um $time – Aufzeichnung läuft weiter';
  }
}
