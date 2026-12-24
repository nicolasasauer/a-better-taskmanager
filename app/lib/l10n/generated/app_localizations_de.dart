// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get appTitle => 'GlassTask';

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
  String sampleIntervalShort(int milliseconds) {
    return '$milliseconds ms';
  }

  @override
  String get sampleIntervalRecommended => 'empfohlen';

  @override
  String sampleIntervalTaskManagerHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'macos':
          'Aktivitätsanzeige: standardmäßig alle 5 s, höchstens jede Sekunde',
      'other': 'Windows-Taskmanager: standardmäßig 1000 ms, höchstens 500 ms',
    });
    return '$_temp0';
  }

  @override
  String get navOverview => 'Übersicht';

  @override
  String get navProcesses => 'Prozesse';

  @override
  String get searchClear => 'Suche leeren (Esc)';

  @override
  String get searchMatchCommandLine => 'Befehlszeile';

  @override
  String get searchMatchPublisher => 'Herausgeber';

  @override
  String get searchMatchPath => 'Pfad';

  @override
  String get columnDiskRead => 'Lesen';

  @override
  String get columnDiskWrite => 'Schreiben';

  @override
  String get columnStarted => 'Gestartet';

  @override
  String get columnsButton => 'Spalten';

  @override
  String get columnsHint =>
      'Der Name steht immer vorn; von oben nach unten ist von links nach rechts.';

  @override
  String columnMoveLeft(String column) {
    return '$column nach links';
  }

  @override
  String columnMoveRight(String column) {
    return '$column nach rechts';
  }

  @override
  String get columnsReset => 'Standard wiederherstellen';

  @override
  String get columnNoData => 'Auf diesem Computer keine Daten';

  @override
  String get columnNoRoom => 'Braucht ein breiteres Fenster';

  @override
  String get exportButton => 'Exportieren…';

  @override
  String get exportTitle => 'Daten exportieren';

  @override
  String get exportIntro =>
      'Speichere deine Daten als Datei für eine Tabellenkalkulation oder eigene Werkzeuge. Exportieren ist immer kostenlos – die Daten gehören dir.';

  @override
  String get exportProcesses => 'Prozessliste (jetzt)';

  @override
  String exportProcessesHint(int count) {
    return '$count Prozesse: CPU, Arbeitsspeicher, Datenträger, GPU, Startzeit und Programm';
  }

  @override
  String get exportSystemHistory => 'Systemverlauf';

  @override
  String get exportSystemHistoryHint =>
      'CPU, Arbeitsspeicher, Swap, Auslagerung, Datenträger, Netzwerk und GPU über die Zeit, Mittel und Spitze';

  @override
  String get exportProcessHistory => 'Prozessverlauf';

  @override
  String get exportProcessHistoryHint =>
      'Die aktivsten Prozesse jedes aufgezeichneten Moments';

  @override
  String get exportRange => 'Zeitraum';

  @override
  String exportRangeMinutes(int count) {
    return 'Letzte $count Minuten';
  }

  @override
  String exportRangeHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Letzte $count Stunden',
      one: 'Letzte Stunde',
    );
    return '$_temp0';
  }

  @override
  String exportRangeDays(int count) {
    return 'Letzte $count Tage';
  }

  @override
  String get exportRangeAll => 'Alles Aufgezeichnete';

  @override
  String exportOnlyMatching(int count) {
    return 'Nur die $count Prozesse, die zur Suche passen';
  }

  @override
  String get exportFormat => 'Format';

  @override
  String get exportCsvHint =>
      'CSV: eine Zeile pro Eintrag, durch Kommas getrennt, die Einheit steht im Spaltennamen (z. B. memory_bytes). Öffnet sich in jeder Tabellenkalkulation.';

  @override
  String get exportJsonHint =>
      'JSON: dieselbe Tabelle, dazu was jede Spalte bedeutet und welcher Zeitraum enthalten ist.';

  @override
  String get exportSave => 'Speichern…';

  @override
  String exportDone(int rows, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      rows,
      locale: localeName,
      other: '$rows Zeilen nach $file exportiert.',
      one: '1 Zeile nach $file exportiert.',
    );
    return '$_temp0';
  }

  @override
  String exportFailed(String error) {
    return 'Export fehlgeschlagen: $error';
  }

  @override
  String get chartExportButton => 'Daten dieses Diagramms exportieren…';

  @override
  String chartExportTitle(String chart) {
    return 'Exportieren: $chart';
  }

  @override
  String chartExportIntro(String span) {
    return 'Speichert, was das Diagramm für $span zeigt: jede Linie und jede App, jeweils in ihrer eigenen Einheit. Die Zeiten in der Datei sind UTC.';
  }

  @override
  String get storedExportButton => 'Alle gespeicherten Daten exportieren…';

  @override
  String get storedExportTitle => 'Alle gespeicherten Daten exportieren';

  @override
  String get storedExportIntro =>
      'Speichert alles, was der Verlauf enthält – vom ältesten aufgezeichneten Moment bis jetzt –, als vier Dateien in einem Ordner deiner Wahl:';

  @override
  String get storedExportDevices => 'Geräteverlauf';

  @override
  String get storedExportDevicesHint =>
      'Jeder Datenträger, Netzwerkadapter, jede GPU-Engine und jeder Sensor über die Zeit, Mittel und Spitze';

  @override
  String get storedExportEvents => 'Ereignisse';

  @override
  String get storedExportEventsHint =>
      'CPU-Spitzen, ausgelastete Datenträger, Auslagern, große Dateien und die anderen Ereignisse der Zeitleiste';

  @override
  String storedExportDone(int files, int rows, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files Dateien',
      one: '1 Datei',
    );
    String _temp1 = intl.Intl.pluralLogic(
      rows,
      locale: localeName,
      other: '$rows Zeilen',
      one: '1 Zeile',
    );
    return '$_temp0 mit $_temp1 in $folder gespeichert.';
  }

  @override
  String get searchProcessesHint =>
      'Name, Pfad, Befehlszeile, Herausgeber oder PID suchen (Strg+F)';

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
  String get processesLiveStatus =>
      'Live – solange die Maus auf der Liste ist, bleibt die Reihenfolge stehen, damit Zeilen nicht springen';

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
      'Klicke in ein Diagramm, um zu sehen, welche Prozesse in diesem Moment aktiv waren; das Mausrad blättert in der Zeit zurück, Strg + Mausrad oder Aufziehen vergrößert.';

  @override
  String get selectMomentHintTouch =>
      'Tippe auf ein Diagramm, um zu sehen, welche Prozesse in diesem Moment aktiv waren; zum Vergrößern einen Bereich aufziehen.';

  @override
  String get timelineSliderLabel => 'Position im Verlauf';

  @override
  String appGroupCount(int count) {
    return ' ($count)';
  }

  @override
  String get diskActivityTitle => 'Datenträgeraktivität (alle Laufwerke)';

  @override
  String topProcessesAt(String time) {
    return 'Aktivste Prozesse um $time';
  }

  @override
  String get noBusyProcesses => 'Keine';

  @override
  String get chartTooltipProcesses => 'Aktivste Prozesse';

  @override
  String get chartTooltipProcessesMemory => 'Größter Speicherbedarf';

  @override
  String get chartTooltipProcessesSwap => 'Am meisten ausgelagert';

  @override
  String get chartTooltipClickHint => 'Klicken für Details';

  @override
  String chartTooltipCount(int count) {
    return '×$count';
  }

  @override
  String get unattributedDisk => 'Keinem Prozess zuzuordnen';

  @override
  String get unattributedDiskHint =>
      'Auf den Laufwerken gelesen oder geschrieben, aber keinem Prozess angerechnet: meist Dateien, die als Speicherabbild geöffnet werden (ein KI-Modell oder ein Spiel wird geladen), der Dateicache beim Zurückschreiben oder das System selbst. Windows und Linux sagen nicht, welches Programm es war.';

  @override
  String ownProcessName(String name) {
    return '$name (diese App)';
  }

  @override
  String get close => 'Schließen';

  @override
  String heldStatus(String time) {
    return 'Angehalten bei $time, solange die Maus auf dem Diagramm ist – Aufzeichnung läuft weiter; Klick hält es fest';
  }

  @override
  String pausedAt(String time) {
    return 'Pausiert um $time – Aufzeichnung läuft weiter';
  }

  @override
  String get actionEndProcess => 'Prozess beenden';

  @override
  String get actionEndTree => 'Prozessbaum beenden';

  @override
  String actionEndGroup(int count) {
    return 'Alle $count Prozesse beenden';
  }

  @override
  String get actionPriority => 'Priorität';

  @override
  String get priorityLow => 'Niedrig';

  @override
  String get priorityBelowNormal => 'Niedriger als normal';

  @override
  String get priorityNormal => 'Normal';

  @override
  String get priorityAboveNormal => 'Höher als normal';

  @override
  String get priorityHigh => 'Hoch';

  @override
  String get actionReveal => 'Dateispeicherort öffnen';

  @override
  String get actionCopyPath => 'Pfad kopieren';

  @override
  String get moreActions => 'Weitere Aktionen';

  @override
  String confirmEndTitle(String name, int pid) {
    return '„$name“ (PID $pid) beenden?';
  }

  @override
  String confirmEndGroupTitle(int count, String name) {
    return 'Alle $count „$name“-Prozesse beenden?';
  }

  @override
  String get confirmEndBody =>
      'Nicht gespeicherte Daten in diesem Programm gehen verloren.';

  @override
  String confirmEndTreeBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'werden auch $count Prozesse beendet, die es gestartet hat',
      one: 'wird auch 1 Prozess beendet, den es gestartet hat',
    );
    return 'Dabei $_temp0.';
  }

  @override
  String get criticalProcessWarning =>
      'Das ist ein wichtiger Systemprozess. Ihn zu beenden kann den Computer abstürzen lassen oder neu starten.';

  @override
  String get ownProcessWarning =>
      'Das ist GlassTask selbst – die App wird geschlossen.';

  @override
  String get cancel => 'Abbrechen';

  @override
  String resultEnded(String name) {
    return '$name wurde beendet.';
  }

  @override
  String resultEndedTree(String name) {
    return '$name und die davon gestarteten Prozesse wurden beendet.';
  }

  @override
  String resultEndedCount(int count) {
    return '$count Prozesse beendet.';
  }

  @override
  String resultGone(String name) {
    return '$name war bereits beendet.';
  }

  @override
  String resultChanged(String name) {
    return '$name wurde beendet und die Prozess-ID an einen anderen Prozess vergeben. Es wurde nichts geändert.';
  }

  @override
  String resultAccessDenied(String name) {
    return 'Zugriff auf $name verweigert: Der Prozess gehört einem anderen Benutzer oder ist geschützt. Dafür sind Administratorrechte nötig.';
  }

  @override
  String get resultUnsupported =>
      'Das wird auf diesem System nicht unterstützt.';

  @override
  String resultFailed(String name, String message) {
    return 'Aktion für $name fehlgeschlagen: $message';
  }

  @override
  String resultPrioritySet(String name, String priority) {
    return 'Priorität von $name auf „$priority“ gesetzt.';
  }

  @override
  String get resultPathCopied => 'Pfad kopiert.';

  @override
  String get pauseShortcutHint =>
      'Diagramme anhalten oder fortsetzen (Leertaste)';

  @override
  String get memoryPressure => 'Speicherdruck';

  @override
  String get pressureRelaxed => 'Entspannt';

  @override
  String get pressureTight => 'Knapp';

  @override
  String get pressureSwapping => 'Lagert aus';

  @override
  String get pressureRelaxedHint =>
      'Es ist genug Speicher frei. Ein voller Cache ist normal: Das System gibt zwischengespeicherten Speicher sofort an Apps ab, wenn sie ihn brauchen.';

  @override
  String get pressureTightHint =>
      'Es ist nur noch wenig Speicher frei. Geht er aus, lagert das System Speicher auf den Datenträger aus und wird langsamer. Nicht benötigte Apps zu schließen hilft.';

  @override
  String get pressureSwappingHint =>
      'Der Speicher ist voll, deshalb lagert das System gerade Daten auf den Datenträger aus. Das macht den PC spürbar langsamer. Nicht benötigte Apps zu schließen hilft.';

  @override
  String swapUsage(String used, String total) {
    return 'Swap: $used / $total';
  }

  @override
  String pageFileUsage(String used, String total) {
    return 'Auslagerung: $used / $total';
  }

  @override
  String get noSwap => 'Kein Swap eingerichtet';

  @override
  String get noPageFile => 'Keine Auslagerungsdatei';

  @override
  String commitUsage(String used, String limit) {
    return 'Zugesichert: $used / $limit';
  }

  @override
  String get commitHint =>
      'Zugesicherter Speicher ist das, was Apps reserviert haben. Erreicht er die Grenze (RAM + Auslagerungsdatei), können Apps nicht mehr starten oder abstürzen.';

  @override
  String get pagingTitle => 'Auslagerung zwischen Speicher und Datenträger';

  @override
  String pagingTooltip(String out, String inBytes) {
    return 'auf Datenträger $out · zurück in den Speicher $inBytes';
  }

  @override
  String get network => 'Netzwerk';

  @override
  String get networkTitle => 'Netzwerk (alle Adapter)';

  @override
  String get noNetworkAdapters => 'Kein Netzwerkadapter gefunden';

  @override
  String get diskActiveTitle =>
      'Aktive Zeit (am stärksten ausgelastetes Laufwerk)';

  @override
  String diskActiveTooltip(String percent, String drive) {
    return '$percent · $drive';
  }

  @override
  String get drivesIdle => 'alle Laufwerke im Leerlauf';

  @override
  String get drivesTitle => 'Laufwerke';

  @override
  String driveActivity(String active, String read, String write) {
    return 'Aktiv $active · Lesen $read · Schreiben $write';
  }

  @override
  String driveNumber(int number) {
    return 'Datenträger $number';
  }

  @override
  String driveNumberLetters(int number, String letters) {
    return 'Datenträger $number ($letters)';
  }

  @override
  String get diskActiveHint =>
      'Die aktive Zeit ist der Anteil der Zeit, in der ein Laufwerk beschäftigt war. Bei 100 % kommt es nicht mehr hinterher, und Apps, die darauf warten, wirken langsam – auch wenn es nur wenige Daten überträgt.';

  @override
  String logicalCoresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count logische Kerne',
      one: '1 logischer Kern',
    );
    return '$_temp0';
  }

  @override
  String networkDown(String rate) {
    return 'Empfangen $rate';
  }

  @override
  String networkUp(String rate) {
    return 'Gesendet $rate';
  }

  @override
  String get navConnections => 'Verbindungen';

  @override
  String get searchConnectionsHint =>
      'Nach Prozess, Adresse oder Port suchen (Strg+F)';

  @override
  String get connectionsActive => 'Aktiv';

  @override
  String get connectionsListening => 'Lauschend';

  @override
  String get connectionsAll => 'Alle';

  @override
  String tableSortBy(String column) {
    return 'Nach $column sortieren';
  }

  @override
  String tableSortedAscending(String column) {
    return '$column, aufsteigend sortiert';
  }

  @override
  String tableSortedDescending(String column) {
    return '$column, absteigend sortiert';
  }

  @override
  String get columnProtocol => 'Protokoll';

  @override
  String get columnLocal => 'Lokale Adresse';

  @override
  String get columnRemote => 'Gegenstelle';

  @override
  String get columnState => 'Status';

  @override
  String get stateListen => 'Lauschend';

  @override
  String get stateConnecting => 'Verbindet';

  @override
  String get stateEstablished => 'Verbunden';

  @override
  String get stateClosing => 'Wird geschlossen';

  @override
  String get stateTimeWait => 'Kürzlich geschlossen';

  @override
  String get stateClosed => 'Geschlossen';

  @override
  String get stateUnknown => 'Unbekannt';

  @override
  String get ownerUnknown => 'Unbekannter Prozess';

  @override
  String get ownerUnknownHint =>
      'Diese Verbindung gehört zu einem Prozess eines anderen Benutzers. Der Hintergrunddienst kann anzeigen, zu welchem.';

  @override
  String connectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Verbindungen',
      one: '1 Verbindung',
    );
    return '$_temp0';
  }

  @override
  String connectionsProcessFilter(String name, int pid) {
    return 'Prozess: $name ($pid)';
  }

  @override
  String get removeFilter => 'Filter entfernen';

  @override
  String get noConnectionsMatch => 'Keine passenden Verbindungen';

  @override
  String get actionShowConnections => 'Netzwerkverbindungen anzeigen';

  @override
  String get listeningHint =>
      'Lauschende Ports warten auf eingehende Verbindungen von anderen Programmen oder Computern.';

  @override
  String get reachLocal => 'Nur lokal';

  @override
  String get reachLocalHint =>
      'Nur Programme auf diesem Computer können sich verbinden (Loopback-Adresse).';

  @override
  String get reachNetwork => 'Netzwerk';

  @override
  String get reachNetworkHint =>
      'Auch andere Computer können sich verbinden, sofern keine Firewall sie blockiert.';

  @override
  String get gpu => 'GPU';

  @override
  String get gpuUsageTitle => 'GPU-Auslastung (stärkste Engine)';

  @override
  String get gpuUsageHint =>
      'Wie im Windows-Task-Manager zählt bei einer GPU die am stärksten ausgelastete Engine (3D, Kopieren, Video …). Bleibt 3D beim Spielen nahe 100 %, ist die Grafikkarte der Engpass.';

  @override
  String gpuTooltip(String percent, String gpu, String engine) {
    return '$percent · $gpu ($engine)';
  }

  @override
  String get gpusIdle => 'keine GPU aktiv';

  @override
  String get gpusTitle => 'Grafikkarten';

  @override
  String gpuDedicatedOfTotal(String used, String total) {
    return 'Eigener Grafikspeicher: $used von $total';
  }

  @override
  String gpuDedicatedUsed(String used) {
    return 'Eigener Grafikspeicher: $used';
  }

  @override
  String gpuSharedOfTotal(String used, String total) {
    return 'Gemeinsamer Speicher: $used von $total';
  }

  @override
  String gpuSharedUsed(String used) {
    return 'Gemeinsamer Speicher: $used';
  }

  @override
  String get gpuMemoryHint =>
      'Eigener Grafikspeicher (VRAM) sitzt auf der Grafikkarte. Gemeinsamer Speicher ist Arbeitsspeicher, den die GPU nutzt, wenn der VRAM nicht reicht oder bei integrierter Grafik – er ist deutlich langsamer.';

  @override
  String gpuVram(String used, String total) {
    return '$used von $total VRAM';
  }

  @override
  String get gpuNoEngineData => 'Dieser Treiber meldet keine GPU-Auslastung.';

  @override
  String get gpuEngineGraphics => '3D';

  @override
  String get gpuEngineCompute => 'Berechnung';

  @override
  String get gpuEngineCopy => 'Kopieren';

  @override
  String get gpuEngineVideo => 'Video';

  @override
  String get gpuEngineVideoDecode => 'Video-Dekodierung';

  @override
  String get gpuEngineVideoEncode => 'Video-Kodierung';

  @override
  String get gpuEngineVideoProcessing => 'Videoverarbeitung';

  @override
  String get gpuEngineOther => 'Sonstige';

  @override
  String get eventsTitle => 'Ereignisse';

  @override
  String get eventsHint =>
      'Auffällige Momente im angezeigten Zeitraum: Lastspitzen, gestartete oder beendete Programme und Hintergrundarbeit wie Virenscans oder Updates. Sie sind auch in den Diagrammen markiert. Klicke auf eines, um zu sehen, was damals beschäftigt war.';

  @override
  String get eventsNone => 'Nichts Auffälliges in diesem Zeitraum';

  @override
  String eventsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Ereignisse',
      one: '1 Ereignis',
    );
    return '$_temp0';
  }

  @override
  String eventCpuSpike(String percent, String process) {
    return 'CPU bei $percent – vor allem $process';
  }

  @override
  String eventDiskBusy(String drive) {
    return '$drive voll ausgelastet';
  }

  @override
  String get eventSwapping =>
      'Arbeitsspeicher knapp – Auslagern auf die Festplatte begann';

  @override
  String eventProcessStarted(String process) {
    return '$process gestartet';
  }

  @override
  String eventProcessEnded(String process) {
    return '$process beendet';
  }

  @override
  String eventAntivirusScan(String process) {
    return 'Virenscan ($process)';
  }

  @override
  String eventSystemUpdate(String process) {
    return 'Systemaktualisierung ($process)';
  }

  @override
  String eventSearchIndexing(String process) {
    return 'Suchindizierung ($process)';
  }

  @override
  String eventMaintenance(String process) {
    return 'Wartungsaufgabe ($process)';
  }

  @override
  String eventCrashReport(String process) {
    return 'Ein Programm ist abgestürzt – Fehlerbericht von $process';
  }

  @override
  String get eventShowHint => 'Diesen Moment anzeigen';

  @override
  String get settingsTooltip => 'Einstellungen';

  @override
  String get settingsTitle => 'Einstellungen';

  @override
  String get save => 'Speichern';

  @override
  String get historyTitle => 'Verlauf';

  @override
  String get historyLocalHint =>
      'Wird nur auf diesem Computer gespeichert und nirgendwohin gesendet.';

  @override
  String get historyFullLabel => 'Volle Auflösung für';

  @override
  String get historyFullHelp => 'Jeder Messwert, wie live angezeigt.';

  @override
  String get historyDownsampledLabel => 'Minutenübersicht für';

  @override
  String get historyDownsampledHelp =>
      'Durchschnitt und Spitze jeder Minute, damit kurze Spitzen sichtbar bleiben.';

  @override
  String durationMinutes(int count) {
    return '$count Min.';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stunden',
      one: '1 Stunde',
    );
    return '$_temp0';
  }

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tage',
      one: '1 Tag',
    );
    return '$_temp0';
  }

  @override
  String historyOptionRecommended(String option) {
    return '$option (empfohlen)';
  }

  @override
  String historyOptionSize(String size) {
    return 'etwa $size';
  }

  @override
  String historyEstimate(String size) {
    return 'Erwartete Größe: etwa $size';
  }

  @override
  String get historyEstimateSame => 'Aktuelle Einstellung';

  @override
  String historyEstimateMore(String size) {
    return '$size mehr als jetzt';
  }

  @override
  String historyEstimateLess(String size) {
    return '$size weniger als jetzt';
  }

  @override
  String get historyEstimateHint =>
      'Geschätzt für das aktuelle Aktualisierungsintervall; die tatsächliche Größe kann um etwa 20 % abweichen.';

  @override
  String historyCurrentSize(String size) {
    return 'Belegt jetzt $size auf dem Datenträger';
  }

  @override
  String get historyCurrentSizeLoading =>
      'Belegter Speicherplatz wird ermittelt …';

  @override
  String historyUnavailable(String error) {
    return 'Verlauf nicht verfügbar: $error';
  }

  @override
  String get historyDelete => 'Verlauf löschen';

  @override
  String get historyDeleteTitle => 'Gespeicherten Verlauf löschen?';

  @override
  String get historyDeleteBody =>
      'Alles bisher Aufgezeichnete wird entfernt. Die Aufzeichnung läuft weiter.';

  @override
  String timeRangeHours(int hours) {
    return '$hours Std.';
  }

  @override
  String timeRangeDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(int hours) {
    return 'vor $hours Std.';
  }

  @override
  String daysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'vor $days Tagen',
      one: 'vor 1 Tag',
    );
    return '$_temp0';
  }

  @override
  String get chartAverage => 'Durchschnitt';

  @override
  String get chartPeak => 'Spitze';

  @override
  String get chartLegendHint =>
      'Aus dem gespeicherten Verlauf: Die Fläche zeigt den Durchschnitt je Abschnitt, die Linie den Höchstwert.';

  @override
  String tooltipAveragePeak(String time, String average, String peak) {
    return '$time\nDurchschnitt $average\nSpitze $peak';
  }

  @override
  String get historyLoading => 'Wird geladen …';

  @override
  String get chartRangeTooltip => 'Zeitraum';

  @override
  String get navFileLocks => 'Gesperrte Dateien';

  @override
  String get fileLocksTitle => 'Wer verwendet diese Datei?';

  @override
  String get fileLocksIntro =>
      'Findet die Programme, die eine Datei oder einen Ordner geöffnet halten, sodass sie sich nicht löschen, verschieben oder umbenennen lässt.';

  @override
  String get fileLocksPathLabel => 'Datei oder Ordner';

  @override
  String get fileLocksPathHint =>
      'Pfad, oder eine Datei auf diese Seite ziehen';

  @override
  String get fileLocksChooseFile => 'Datei wählen …';

  @override
  String get fileLocksChooseFolder => 'Ordner wählen …';

  @override
  String get fileLocksCheck => 'Prüfen';

  @override
  String get fileLocksCheckAgain => 'Erneut prüfen';

  @override
  String get fileLocksDropHere => 'Loslassen, um zu prüfen, wer sie verwendet';

  @override
  String get fileLocksIdle =>
      'Ziehe eine Datei oder einen Ordner auf diese Seite, wähle sie aus oder gib den Pfad ein.';

  @override
  String get fileLocksChecking => 'Wird geprüft …';

  @override
  String get fileLocksNotFound =>
      'Diese Datei bzw. dieser Ordner existiert nicht.';

  @override
  String get fileLocksFree => 'Kein Programm verwendet sie.';

  @override
  String get fileLocksFreeHint =>
      'Lässt sie sich trotzdem nicht löschen, prüfe, ob sie schreibgeschützt ist und ob du sie ändern darfst.';

  @override
  String fileLocksUsers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Programme verwenden sie',
      one: '1 Programm verwendet sie',
    );
    return '$_temp0';
  }

  @override
  String get fileUseOpen => 'Geöffnet';

  @override
  String get fileUseWorkingDirectory => 'Arbeitsordner';

  @override
  String get fileUseExecutable => 'Laufendes Programm';

  @override
  String get fileUseMapped => 'In den Speicher geladen';

  @override
  String fileLocksPid(int pid) {
    return 'PID $pid';
  }

  @override
  String fileLocksService(String name) {
    return 'Dienst $name';
  }

  @override
  String get fileLocksCritical =>
      'Systemprozess – Beenden hält den Computer an';

  @override
  String fileLocksUnchecked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Prozesse anderer Benutzer konnten nicht geprüft werden; dafür sind Administratorrechte nötig.',
      one: '1 Prozess eines anderen Benutzers konnte nicht geprüft werden; dafür sind Administratorrechte nötig.',
    );
    return '$_temp0';
  }

  @override
  String get fileLocksUncheckedSome =>
      'Einige Prozesse anderer Benutzer konnten nicht geprüft werden; dafür sind Administratorrechte nötig.';

  @override
  String fileLocksTruncated(int count) {
    return 'Nur die ersten $count Dateien des Ordners wurden geprüft.';
  }

  @override
  String get fileLocksFolderNote =>
      'Windows meldet nur geöffnete Dateien: Ein Programm, dessen Arbeitsordner darin liegt, wird nicht gefunden.';

  @override
  String fileLocksError(String error) {
    return 'Die Prüfung ist fehlgeschlagen: $error';
  }

  @override
  String get navStartup => 'Autostart';

  @override
  String get startupTitle => 'Programme, die mit dem Computer starten';

  @override
  String get startupIntro =>
      'Sie starten bei der Anmeldung und können den Start verlangsamen. Ausschalten deinstalliert nichts – das Programm startet nur nicht mehr von selbst.';

  @override
  String startupSummary(int on, int total) {
    return '$on von $total starten automatisch';
  }

  @override
  String get startupEmpty => 'Keine Programme starten mit dem Computer.';

  @override
  String get startupLoading => 'Autostart-Programme werden gesucht …';

  @override
  String get startupScopeUser => 'Nur für dich';

  @override
  String get startupScopeAll => 'Alle Benutzer';

  @override
  String startupRunning(String memory) {
    return 'Läuft gerade · $memory';
  }

  @override
  String get startupNeedsAdmin => 'Ändern erfordert Administratorrechte';

  @override
  String startupSwitchLabel(String name) {
    return '$name automatisch starten';
  }

  @override
  String startupResultOn(String name) {
    return '$name startet jetzt mit dem Computer.';
  }

  @override
  String startupResultOff(String name) {
    return '$name startet nicht mehr von selbst.';
  }

  @override
  String startupResultGone(String name) {
    return '$name steht nicht mehr in der Autostart-Liste.';
  }

  @override
  String startupResultDenied(String name) {
    return '$name zu ändern erfordert Administratorrechte.';
  }

  @override
  String startupResultFailed(String name, String error) {
    return '$name konnte nicht geändert werden: $error';
  }

  @override
  String get startupCopyCommand => 'Befehl kopieren';

  @override
  String get startupCommandCopied => 'Befehl kopiert.';

  @override
  String get startupRefresh => 'Aktualisieren';

  @override
  String get navConnectionsShort => 'Netzwerk';

  @override
  String get navFileLocksShort => 'Gesperrt?';

  @override
  String get startupTabPrograms => 'Programme';

  @override
  String get startupTabServices => 'Dienste';

  @override
  String get servicesTitle => 'Hintergrunddienste';

  @override
  String get servicesIntro =>
      'Dienste laufen ohne Fenster im Hintergrund, viele davon für das System selbst. Wird einer gestoppt, funktioniert anderes womöglich nicht mehr.';

  @override
  String get servicesLoading => 'Dienste werden gelesen …';

  @override
  String servicesUnavailable(String reason) {
    return 'Dienste lassen sich hier nicht lesen: $reason';
  }

  @override
  String get servicesSearch => 'Dienste durchsuchen';

  @override
  String get servicesFilterRunning => 'Laufend';

  @override
  String get servicesFilterAll => 'Alle';

  @override
  String servicesCount(int shown, int total) {
    return '$shown von $total Diensten';
  }

  @override
  String get servicesNoMatch => 'Kein Dienst passt.';

  @override
  String get serviceRunning => 'Läuft';

  @override
  String get serviceStopped => 'Gestoppt';

  @override
  String get serviceStarting => 'Startet …';

  @override
  String get serviceStopping => 'Stoppt …';

  @override
  String get servicePaused => 'Angehalten';

  @override
  String get serviceFailed => 'Fehlgeschlagen';

  @override
  String get serviceOther => 'Unbekannt';

  @override
  String get serviceStartAutomatic => 'Startet automatisch';

  @override
  String get serviceStartDelayed => 'Startet automatisch, verzögert';

  @override
  String get serviceStartManual => 'Startet bei Bedarf';

  @override
  String get serviceStartDisabled => 'Deaktiviert';

  @override
  String get serviceUserService => 'Deine Sitzung';

  @override
  String get serviceStart => 'Starten';

  @override
  String get serviceStop => 'Stoppen';

  @override
  String get serviceRestart => 'Neu starten';

  @override
  String get serviceCopyName => 'Dienstnamen kopieren';

  @override
  String get serviceNameCopied => 'Dienstname kopiert.';

  @override
  String serviceConfirmStopTitle(String name) {
    return '$name stoppen?';
  }

  @override
  String serviceConfirmRestartTitle(String name) {
    return '$name neu starten?';
  }

  @override
  String get serviceConfirmBody =>
      'Programme und Teile des Systems, die diesen Dienst nutzen, funktionieren womöglich nicht, bis er wieder läuft.';

  @override
  String serviceResultStarted(String name) {
    return '$name wird gestartet.';
  }

  @override
  String serviceResultStopped(String name) {
    return '$name wird gestoppt.';
  }

  @override
  String serviceResultRestarted(String name) {
    return '$name wird neu gestartet.';
  }

  @override
  String serviceResultGone(String name) {
    return '$name existiert nicht mehr.';
  }

  @override
  String serviceResultDenied(String name) {
    return '$name zu starten oder zu stoppen erfordert Administratorrechte.';
  }

  @override
  String serviceResultFailed(String name, String error) {
    return '$name konnte nicht geändert werden: $error';
  }

  @override
  String get servicesNeedAdmin =>
      'Dienste zu starten und zu stoppen erfordert Administratorrechte.';

  @override
  String get navStorage => 'Speicher';

  @override
  String get navMore => 'Mehr';

  @override
  String get storageTitle => 'Was belegt den Speicherplatz?';

  @override
  String get storageIntro =>
      'Liest die Ordner einmal, wenn du es startest, mit niedriger Priorität – der Computer bleibt dabei bedienbar. Es wird nichts verändert oder gelöscht.';

  @override
  String storageVolumeFree(String free, String total) {
    return '$free frei von $total';
  }

  @override
  String get storageAnalyze => 'Analysieren';

  @override
  String get storageChooseFolder => 'Ordner analysieren …';

  @override
  String storageScanning(String files, String size) {
    return 'Ordner werden gelesen … $files Dateien, $size';
  }

  @override
  String get storageCancel => 'Stoppen';

  @override
  String get storageCancelled =>
      'Vorzeitig gestoppt – die Größen sind unvollständig.';

  @override
  String storageSummary(String size, String files, String duration) {
    return '$size in $files Dateien · gelesen in $duration';
  }

  @override
  String storageUnreadable(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString Ordner konnten nicht gelesen werden (keine Berechtigung).',
      one: '1 Ordner konnte nicht gelesen werden (keine Berechtigung).',
    );
    return '$_temp0';
  }

  @override
  String get storageFilesHere => 'Dateien in diesem Ordner';

  @override
  String storageFileCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Dateien',
      one: '1 Datei',
    );
    return '$_temp0';
  }

  @override
  String get storageEmptyFolder => 'Dieser Ordner ist leer.';

  @override
  String get storageTabFolders => 'Ordner';

  @override
  String get storageTabLargest => 'Größte Dateien';

  @override
  String get storageUp => 'Eine Ebene höher';

  @override
  String get storageOpenFolder => 'Im Dateimanager öffnen';

  @override
  String get storageNotFound => 'Dieser Ordner existiert nicht.';

  @override
  String get storageNotAFolder => 'Das ist eine Datei, kein Ordner.';

  @override
  String storageFailed(String error) {
    return 'Die Analyse ist fehlgeschlagen: $error';
  }

  @override
  String get storageStale =>
      'Das Ergebnis ist nicht mehr verfügbar. Bitte erneut analysieren.';

  @override
  String get storageNoVolumes =>
      'Keine Laufwerke gefunden. Analysiere stattdessen einen Ordner.';

  @override
  String get storageNewScan => 'Etwas anderes analysieren';

  @override
  String storageShare(String percent) {
    return '$percent dieses Ordners';
  }

  @override
  String durationSeconds(int count) {
    return '$count s';
  }

  @override
  String get capTitle => 'Was auf diesem Computer funktioniert';

  @override
  String get capIntro =>
      'Live auf diesem Computer geprüft. Manche Funktionen brauchen mehr Rechte, andere den optionalen Hintergrunddienst.';

  @override
  String capRunningElevated(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Läuft als Administrator',
      'other': 'Läuft als Root',
    });
    return '$_temp0';
  }

  @override
  String capRunningStandard(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Läuft ohne Administrator-Rechte',
      'other': 'Läuft ohne Root-Rechte',
    });
    return '$_temp0';
  }

  @override
  String capElevateHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Starte die App als Administrator (Rechtsklick, dann „Als Administrator ausführen“), um die Funktionen freizuschalten, die das brauchen.',
      'other': 'Root-Rechte schalten die Funktionen frei, die sie brauchen. Die ganze App als Root zu starten wird nicht empfohlen.',
    });
    return '$_temp0';
  }

  @override
  String capSummary(int available, int partial, int missing) {
    final intl.NumberFormat availableNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String availableString = availableNumberFormat.format(available);
    final intl.NumberFormat partialNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String partialString = partialNumberFormat.format(partial);
    final intl.NumberFormat missingNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String missingString = missingNumberFormat.format(missing);

    return '$availableString verfügbar · $partialString teilweise · $missingString nicht verfügbar';
  }

  @override
  String get capCheckAgain => 'Erneut prüfen';

  @override
  String get capAvailable => 'Verfügbar';

  @override
  String get capPartial => 'Teilweise';

  @override
  String get capMissing => 'Nicht verfügbar';

  @override
  String capReasonNeedsAdmin(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Administrator',
      'other': 'Root',
    });
    return 'Braucht $_temp0-Rechte.';
  }

  @override
  String capReasonSomeNeedAdmin(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Administrator',
      'other': 'Root',
    });
    return 'Einige Einträge brauchen $_temp0-Rechte.';
  }

  @override
  String get capReasonOwnProcessesOnly =>
      'Nur für deine eigenen Prozesse; die anderer Benutzer brauchen Root-Rechte.';

  @override
  String get capReasonUserServicesOnly =>
      'Nur deine eigenen Benutzerdienste; Systemdienste brauchen Root-Rechte.';

  @override
  String get capReasonDriverDependent =>
      'Hängt vom Grafiktreiber ab; nicht jeder Treiber meldet die Auslastung pro Prozess.';

  @override
  String get capReasonNoGpu => 'Keine unterstützte Grafikkarte gefunden.';

  @override
  String get capReasonNoServiceManager =>
      'Auf diesem System wurde keine Dienstverwaltung gefunden.';

  @override
  String get capReasonNeedsService =>
      'Braucht den optionalen Hintergrunddienst, der nicht installiert ist.';

  @override
  String get capSystemTotals => 'CPU, Arbeitsspeicher und Auslagerung (gesamt)';

  @override
  String get capProcessList => 'Prozessliste mit CPU und Speicher';

  @override
  String get capOtherProcessDetails =>
      'Pfad und Befehlszeile von Prozessen anderer Benutzer';

  @override
  String get capDiskIoPerProcess => 'Lesen und Schreiben pro Prozess';

  @override
  String get capConnectionsPerProcess => 'Netzwerkverbindungen pro Prozess';

  @override
  String get capFileLocks => 'Welches Programm eine Datei benutzt';

  @override
  String get capGpuPerProcess => 'GPU-Auslastung pro Prozess';

  @override
  String get capEndOtherProcesses => 'Prozesse anderer Benutzer beenden';

  @override
  String get capServicesView => 'Dienste anzeigen';

  @override
  String get capServicesControl => 'Dienste starten und stoppen';

  @override
  String get capStartupChange => 'Autostart-Programme ein- und ausschalten';

  @override
  String get capStorageScan => 'Speicheranalyse (liest die Ordner)';

  @override
  String get capStorageFast => 'Schnelle Speicheranalyse und Platzverlauf';

  @override
  String get capFileLevelIo =>
      'Welche Datei gerade gelesen oder geschrieben wird';

  @override
  String get capBandwidthPerProcess => 'Bandbreite pro Prozess';

  @override
  String get capBackgroundHistory =>
      'Verlauf aufzeichnen, während die App geschlossen ist';

  @override
  String get capFileChangesAnytime =>
      'Große neue Dateien auf ganzen Laufwerken bemerken, auch bei geschlossener App';

  @override
  String get capRemoteAccess => 'Fernzugriff vom Handy';

  @override
  String get capTitleShort => 'Dieser Computer';

  @override
  String get storageTabChanges => 'Verlauf';

  @override
  String storageChangesSince(String date, String delta) {
    return 'Seit $date: $delta';
  }

  @override
  String storageChangesTotals(String before, String after) {
    return 'Damals $before, jetzt $after';
  }

  @override
  String get storageChangesFirst =>
      'Diese erste Analyse des Ordners ist jetzt gespeichert. Analysiere ihn später noch einmal – zum Beispiel in ein paar Tagen –, um zu sehen, welche Ordner gewachsen sind und wo sich Caches gefüllt haben.';

  @override
  String storageChangesNone(String size) {
    return 'Seitdem hat sich kein Ordner um mehr als $size verändert.';
  }

  @override
  String get storageChangesUnavailable =>
      'Frühere Analysen werden mit dem Verlauf gespeichert, der nicht verfügbar ist.';

  @override
  String get storageChangesPrivacy =>
      'Gespeichert werden nur Ordnerpfade und Größen, auf diesem Computer; wer den Verlauf löscht, löscht sie mit.';

  @override
  String get storageChangeNew => 'neu';

  @override
  String get storageChangeGone => 'entfernt';

  @override
  String get storageChangeCache => 'Cache';

  @override
  String get storageChangeCacheHint =>
      'Ein Cache- oder Temp-Ordner: Programme füllen ihn von selbst, und er lässt sich meist aufräumen.';

  @override
  String get storageTabCleanup => 'Aufräumen';

  @override
  String get cleanupIntro =>
      'Nur Vorschläge – entfernt wird nur, was du auswählst, und alles landet zuerst im Papierkorb.';

  @override
  String cleanupTotal(String size) {
    return 'Bis zu $size lassen sich hier freigeben';
  }

  @override
  String get cleanupNothing => 'In diesem Ordner gibt es nichts aufzuräumen.';

  @override
  String cleanupBrowserCache(String name) {
    return '$name-Cache';
  }

  @override
  String get cleanupBrowserCacheWhat =>
      'Kopien von Webseiten und Bildern, mit denen der Browser Seiten schneller lädt.';

  @override
  String get cleanupBrowserCacheAfter =>
      'Der Browser lädt sie neu, die ersten Seitenaufrufe sind etwas langsamer. Schließe den Browser vorher, sonst bleiben benutzte Dateien liegen.';

  @override
  String get cleanupThumbnails => 'Vorschaubilder-Cache';

  @override
  String get cleanupThumbnailsWhat =>
      'Kleine Vorschaubilder deiner Bilder und Videos.';

  @override
  String get cleanupThumbnailsAfter =>
      'Sie werden neu erstellt, wenn du einen Ordner öffnest.';

  @override
  String cleanupPackageCache(String name) {
    return '$name-Download-Cache';
  }

  @override
  String get cleanupPackageCacheWhat =>
      'Pakete, die ein Entwicklerwerkzeug einmal heruntergeladen hat und für später aufhebt.';

  @override
  String get cleanupPackageCacheAfter =>
      'Sie werden neu heruntergeladen, wenn ein Projekt sie braucht.';

  @override
  String get cleanupTemp => 'Temporäre Dateien';

  @override
  String get cleanupTempWhat =>
      'Dateien, die Programme kurzzeitig angelegt und vor über einem Tag liegen gelassen haben.';

  @override
  String get cleanupTempAfter =>
      'Es geht nichts verloren. Neuere Dateien und solche, die gerade benutzt werden, bleiben.';

  @override
  String get cleanupCrashDumps => 'Absturzberichte';

  @override
  String get cleanupCrashDumpsWhat =>
      'Speicherabbilder und Berichte von abgestürzten Programmen.';

  @override
  String get cleanupCrashDumpsAfter =>
      'Sie werden nur gebraucht, um diese Abstürze zu untersuchen.';

  @override
  String get cleanupWindowsUpdate => 'Windows-Update-Downloads';

  @override
  String get cleanupWindowsUpdateWhat =>
      'Update-Dateien, die Windows schon installiert hat.';

  @override
  String get cleanupWindowsUpdateAfter =>
      'Windows lädt sie neu herunter, falls es sie braucht.';

  @override
  String get cleanupRecycleBin => 'Papierkorb';

  @override
  String get cleanupRecycleBinWhat => 'Dateien, die du früher gelöscht hast.';

  @override
  String get cleanupRecycleBinAfter =>
      'Leeren entfernt sie endgültig – das lässt sich nicht rückgängig machen.';

  @override
  String cleanupBuildFolder(String name) {
    return 'Build-Ausgabe von „$name“';
  }

  @override
  String cleanupBuildFolderWhat(String folder, int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    return 'Der Ordner $folder eines Projekts, das seit $daysString Tagen nicht geändert wurde.';
  }

  @override
  String get cleanupBuildFolderAfter =>
      'Der nächste Build des Projekts legt ihn neu an und dauert dann länger.';

  @override
  String get cleanupMove => 'In den Papierkorb';

  @override
  String get cleanupEmpty => 'Papierkorb leeren';

  @override
  String get cleanupNeedsAdmin => 'Braucht Administrator-Rechte.';

  @override
  String get cleanupConfirmMove => 'In den Papierkorb verschieben?';

  @override
  String cleanupConfirmMoveBody(String what, String size) {
    return '$what ($size). Du kannst es aus dem Papierkorb wiederherstellen.';
  }

  @override
  String get cleanupConfirmEmpty => 'Papierkorb leeren?';

  @override
  String cleanupConfirmEmptyBody(String size) {
    return '$size werden endgültig entfernt. Das lässt sich nicht rückgängig machen.';
  }

  @override
  String get cleanupDone =>
      'In den Papierkorb verschoben. Leere ihn, um den Platz freizugeben.';

  @override
  String get cleanupEmptied => 'Papierkorb geleert.';

  @override
  String cleanupPartly(int moved, int failed) {
    final intl.NumberFormat movedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String movedString = movedNumberFormat.format(moved);
    final intl.NumberFormat failedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String failedString = failedNumberFormat.format(failed);

    return '$movedString verschoben; $failedString werden benutzt und sind geblieben.';
  }

  @override
  String get cleanupGone => 'Schon weg.';

  @override
  String get cleanupDenied => 'Nicht erlaubt – dafür fehlen Rechte.';

  @override
  String get cleanupOutdated =>
      'Dieses Ergebnis ist nicht mehr aktuell – bitte neu analysieren.';

  @override
  String get cleanupFailed => 'Konnte nicht aufgeräumt werden.';

  @override
  String get capReasonServiceStopped =>
      'Der Hintergrunddienst ist installiert, läuft aber nicht.';

  @override
  String get capReasonPlanned =>
      'Geplant für eine spätere Version des Hintergrunddienstes.';

  @override
  String get agentTitle => 'Hintergrunddienst';

  @override
  String agentExplain(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Zeichnet den Systemverlauf auf, während die App geschlossen ist, und bemerkt große neue Dateien auf ganzen Laufwerken und zählt den Netzwerkverkehr jeder App – so kannst du später nachsehen, was passiert ist. Er läuft im Hintergrund mit Administrator-Rechten und niedriger Priorität; die Installation fragt einmal danach.',
      'other': 'Zeichnet den Systemverlauf auf, während die App geschlossen ist, und bemerkt große neue Dateien auf ganzen Laufwerken und zählt den Netzwerkverkehr jeder App – so kannst du später nachsehen, was passiert ist. Er läuft im Hintergrund mit Root-Rechten und niedriger Priorität; die Installation fragt einmal danach.',
    });
    return '$_temp0';
  }

  @override
  String get agentRunning => 'Läuft';

  @override
  String get agentStopped => 'Installiert, läuft aber nicht';

  @override
  String get agentNotInstalled => 'Nicht installiert';

  @override
  String get agentInstall => 'Installieren';

  @override
  String get agentReinstall => 'Neu starten';

  @override
  String get agentRemove => 'Entfernen';

  @override
  String get agentNotBundled =>
      'Dieser Build enthält den Hintergrunddienst nicht.';

  @override
  String get agentDeclined =>
      'Nichts geändert – die Anfrage nach mehr Rechten wurde abgelehnt.';

  @override
  String agentFailed(String message) {
    return 'Das hat nicht geklappt: $message';
  }

  @override
  String get agentRemoveTitle => 'Hintergrunddienst entfernen?';

  @override
  String get agentRemoveBody =>
      'Er wird beendet, und der Verlauf, den er aufgezeichnet hat, wird gelöscht. Der Verlauf, den die App aufzeichnet, während sie offen ist, bleibt.';

  @override
  String zoomedTo(String from, String to) {
    return '$from – $to';
  }

  @override
  String zoomedStatus(String span) {
    return 'Vergrößert: $span';
  }

  @override
  String get zoomReset => 'Ganzer Zeitraum';

  @override
  String get disk => 'Datenträger';

  @override
  String get livePanelTitle => 'Live';

  @override
  String get livePanelHide => 'Live-Leiste ausblenden';

  @override
  String get livePanelShow => 'Live-Leiste einblenden';

  @override
  String get appearanceTitle => 'Darstellung';

  @override
  String get appearanceHint =>
      'Wirkt sofort. „System“ folgt der hellen oder dunklen Einstellung deines Computers.';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Hell';

  @override
  String get themeDark => 'Dunkel';

  @override
  String get themeToDark => 'Zum dunklen Design wechseln';

  @override
  String get themeToLight => 'Zum hellen Design wechseln';

  @override
  String get swapChartTitle => 'Belegter Swap';

  @override
  String get pageFileChartTitle => 'Belegte Auslagerungsdatei';

  @override
  String get swapChartHint =>
      'Wie viel Speicher auf den Swap-Bereich der Festplatte ausgelagert ist, im Zeitverlauf. Klicke auf einen Zeitpunkt, um zu sehen, wessen Speicher es ist.';

  @override
  String get pageFileChartHint =>
      'Wie viel der Auslagerungsdatei belegt ist, im Zeitverlauf. Klicke auf einen Zeitpunkt, um zu sehen, welche Programme Speicher außerhalb des RAM haben.';

  @override
  String swapTooltip(String used, String total) {
    return '$used von $total';
  }

  @override
  String get columnSwap => 'Swap';

  @override
  String get columnNotInRam => 'Nicht im RAM';

  @override
  String get swapColumnHint =>
      'Speicher des Prozesses, der im Swap-Bereich auf der Festplatte liegt.';

  @override
  String get notInRamHint =>
      'Privater Speicher des Programms, der nicht im RAM liegt: ausgelagert, komprimiert oder reserviert, aber nie benutzt. Windows sagt nicht, wie viel davon in der Auslagerungsdatei liegt – das ist also der Höchstwert.';

  @override
  String get noSwappedProcesses => 'Nichts ausgelagert';

  @override
  String eventSwapGrew(String amount) {
    return 'Swap um $amount gewachsen';
  }

  @override
  String eventSwapGrewBy(String amount, String process, String processAmount) {
    return 'Swap um $amount gewachsen – am meisten von $process (+$processAmount)';
  }

  @override
  String get actionDetails => 'Details';

  @override
  String get actionLookUp => 'Im Web suchen';

  @override
  String detailsPid(String pid) {
    return 'PID $pid';
  }

  @override
  String get stateRunning => 'Läuft';

  @override
  String get stateSuspended => 'Angehalten';

  @override
  String get stateZombie => 'Beendet, noch nicht aufgeräumt';

  @override
  String get detailsEnded => 'Dieser Prozess wurde beendet.';

  @override
  String get detailsLoading => 'Wird gelesen …';

  @override
  String get detailsNotReadable => 'Nicht lesbar';

  @override
  String get detailsNotReadableHint =>
      'Das System zeigt das nur für eigene Prozesse oder mit Administrator-Rechten.';

  @override
  String get detailsPath => 'Programmdatei';

  @override
  String get detailsCommandLine => 'Befehlszeile';

  @override
  String get detailsWorkingDir => 'Arbeitsordner';

  @override
  String get detailsUser => 'Benutzer';

  @override
  String get detailsStarted => 'Gestartet';

  @override
  String get detailsParent => 'Gestartet von';

  @override
  String detailsParentValue(String name, String pid) {
    return '$name (PID $pid)';
  }

  @override
  String get detailsThreads => 'Threads';

  @override
  String get detailsHandles => 'Handles';

  @override
  String get detailsOpenFiles => 'Offene Dateien';

  @override
  String get detailsDescription => 'Beschreibung';

  @override
  String get detailsCompany => 'Firma';

  @override
  String get detailsVersion => 'Version';

  @override
  String get detailsSignature => 'Signatur';

  @override
  String signatureValid(String signer) {
    return 'Signiert von $signer';
  }

  @override
  String get signatureValidNoName => 'Signiert';

  @override
  String get signatureUnsigned => 'Nicht signiert';

  @override
  String get signatureInvalid => 'Signatur ungültig';

  @override
  String get signatureHint =>
      'Von Windows geprüft, ohne Internet. Eine gültige Signatur sagt, wer das Programm herausgibt und dass die Datei seitdem nicht verändert wurde. Viele harmlose Programme sind nicht signiert.';

  @override
  String detailsHistory(String minutes) {
    return 'Letzte $minutes min';
  }

  @override
  String detailsNow(String value) {
    return 'Jetzt: $value';
  }

  @override
  String get detailsCopied => 'Kopiert.';

  @override
  String get detailsOpenFolder => 'Ordner öffnen';

  @override
  String get copy => 'Kopieren';

  @override
  String get actionSuspend => 'Anhalten';

  @override
  String get actionResume => 'Fortsetzen';

  @override
  String get suspendHint =>
      'Pausiert das Programm: Es behält Speicher und offene Dateien und macht beim Fortsetzen dort weiter, wo es stand. Solange es angehalten ist, reagiert es nicht.';

  @override
  String resultSuspended(String name) {
    return '$name ist angehalten.';
  }

  @override
  String resultResumed(String name) {
    return '$name läuft wieder.';
  }

  @override
  String get actionAffinity => 'CPU-Kerne…';

  @override
  String affinityTitle(String name) {
    return 'Kerne, die $name nutzen darf';
  }

  @override
  String get affinityHint =>
      'Weniger Kerne für dieses Programm lassen mehr für andere übrig. Das System vergisst das, wenn das Programm neu startet.';

  @override
  String get affinityAll => 'Alle Kerne';

  @override
  String affinityCore(String n) {
    return 'Kern $n';
  }

  @override
  String get affinityNone => 'Wähle mindestens einen Kern.';

  @override
  String affinityUnreadable(String name) {
    return 'Die Kerne von $name sind nicht lesbar.';
  }

  @override
  String resultAffinitySet(String name, String count, String total) {
    return '$name nutzt jetzt $count von $total Kernen.';
  }

  @override
  String get apply => 'Übernehmen';

  @override
  String get detailsCores => 'CPU-Kerne';

  @override
  String coresBusy(String busy, String total) {
    return '≈ $busy von $total Kernen ausgelastet';
  }

  @override
  String get coresActivityHint =>
      'Jedes Kästchen ist ein logischer Kern: Je voller es ist, desto mehr hat dieser Prozess davon in der letzten Sekunde genutzt. Blasse Kerne sind für ihn nicht erlaubt (siehe CPU-Kerne…).';

  @override
  String coresUnknownHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Auf welchen Kernen ein Prozess läuft, verrät Windows nur mit Administrator-Rechten; gezeigt sind die Kerne, die er nutzen darf.',
      'macos': 'Auf welchen Kernen ein Prozess läuft, verrät macOS nicht; gezeigt sind die Kerne, die er nutzen darf.',
      'other': 'Bei Prozessen anderer Benutzer verrät Linux nur mit Root-Rechten, auf welchen Kernen sie laufen; gezeigt sind die Kerne, die sie nutzen dürfen.',
    });
    return '$_temp0';
  }

  @override
  String coreUse(String n, String percent) {
    return 'Kern $n: $percent';
  }

  @override
  String coreAllowed(String n) {
    return 'Kern $n: erlaubt';
  }

  @override
  String coreNotAllowed(String n) {
    return 'Kern $n: nicht erlaubt';
  }

  @override
  String get aboutTooltip => 'Über GlassTask';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String aboutVersionBuild(String version, String build) {
    return 'Version $version (Build $build)';
  }

  @override
  String get aboutLicense =>
      'Freie Software unter der MIT- oder Apache-2.0-Lizenz, nach deiner Wahl.';

  @override
  String get aboutDescription =>
      'Ein Taskmanager, der erklärt, was dein Computer gerade tut.';

  @override
  String get aboutSource => 'Quellcode auf GitHub';

  @override
  String get mcpTitle => 'KI-Assistenten (MCP)';

  @override
  String get mcpSettingsOff => 'Aus – Assistenten bekommen keine Antwort';

  @override
  String mcpSettingsOn(int count, int total) {
    return 'Lesen erlaubt · $count von $total Befehlen';
  }

  @override
  String get mcpIntro =>
      'Ein KI-Assistent auf diesem Computer (zum Beispiel Claude Desktop oder Claude Code) kann diesen Task-Manager fragen, was los ist – jetzt und vorhin. Das bleibt aus, bis du es erlaubst.';

  @override
  String get mcpReadHint =>
      'System, Prozesse und Verlauf – nichts wird beendet, geändert oder gelöscht.';

  @override
  String get mcpCommands => 'Befehle';

  @override
  String mcpCommandsCount(int count, int total) {
    return '$count von $total erlaubt';
  }

  @override
  String get mcpPrivacy =>
      'Was ein Befehl liest, geht an den KI-Dienst, den der Assistent nutzt – zum Beispiel Prozessnamen, Befehlszeilen und Dateipfade. Schalte ab, was er nicht sehen soll.';

  @override
  String get mcpConnect => 'Assistenten verbinden';

  @override
  String get mcpConnectDesktop =>
      'Claude Desktop und andere Apps – in deren MCP-Konfiguration eintragen (claude_desktop_config.json):';

  @override
  String get mcpConnectCode => 'Claude Code – im Terminal ausführen:';

  @override
  String get mcpCopy => 'Kopieren';

  @override
  String get mcpCopied => 'Kopiert';

  @override
  String get mcpNoServer =>
      'Diese Version enthält den MCP-Server (tm-mcp) nicht. Er gehört zu jedem Release: Windows-Zip und App-Paket, Linux-Archiv und macOS-App.';

  @override
  String mcpSaveFailed(String error) {
    return 'Speichern fehlgeschlagen: $error';
  }

  @override
  String get mcpToolSystemOverview => 'Systemüberblick';

  @override
  String get mcpToolSystemOverviewHint =>
      'CPU, Arbeitsspeicher, Laufwerke, Netzwerk und GPU jetzt, dazu die aktivsten Prozesse';

  @override
  String get mcpToolListProcesses => 'Prozesse';

  @override
  String get mcpToolListProcessesHint =>
      'Laufende Prozesse mit CPU, Arbeitsspeicher, Datenträger und GPU';

  @override
  String get mcpToolProcessDetails => 'Prozessdetails';

  @override
  String get mcpToolProcessDetailsHint =>
      'Befehlszeile, Benutzer, Arbeitsordner und Herausgeber eines Prozesses';

  @override
  String get mcpToolNetworkConnections => 'Netzwerkverbindungen';

  @override
  String get mcpToolNetworkConnectionsHint =>
      'Offene Verbindungen und Ports, mit Adressen und Prozess';

  @override
  String get mcpToolHistory => 'Verlauf';

  @override
  String get mcpToolHistoryHint =>
      'CPU, Arbeitsspeicher, Datenträger, Netzwerk und GPU über die gespeicherte Zeit';

  @override
  String get mcpToolProcessesAt => 'Prozesse zu einem Zeitpunkt';

  @override
  String get mcpToolProcessesAtHint =>
      'Welche Prozesse zu einem Zeitpunkt im Verlauf am aktivsten waren';

  @override
  String get mcpToolEvents => 'Ereignisse';

  @override
  String get mcpToolEventsHint =>
      'CPU-Spitzen, ausgelastete Laufwerke, Abstürze, Scans und Updates, die die App aufgezeichnet hat';

  @override
  String get mcpToolFileUsers => 'Wer eine Datei nutzt';

  @override
  String get mcpToolFileUsersHint =>
      'Welche Prozesse eine bestimmte Datei oder einen Ordner geöffnet haben';

  @override
  String get mcpToolStartupPrograms => 'Autostart';

  @override
  String get mcpToolStartupProgramsHint =>
      'Was mit dem Computer startet, mit Befehl';

  @override
  String get mcpToolServices => 'Dienste';

  @override
  String get mcpToolServicesHint => 'Systemdienste mit Status und Startart';

  @override
  String get mcpToolStorageOverview => 'Speicher-Übersicht';

  @override
  String get mcpToolStorageOverviewHint =>
      'Wie voll jedes Laufwerk ist, wie sich das verändert hat und wann jedes Laufwerk oder jeder Ordner zuletzt analysiert wurde';

  @override
  String get mcpToolStorageFolders => 'Speicher: Ordner nach Größe';

  @override
  String get mcpToolStorageFoldersHint =>
      'Der Ordnerbaum der letzten Analyse, Ebene für Ebene, mit den größten Dateien (Namen und Pfade deiner Ordner)';

  @override
  String get mcpToolStorageChanges => 'Speicher: Was gewachsen ist';

  @override
  String get mcpToolStorageChangesHint =>
      'Welche Ordner zwischen Analysen gewachsen oder geschrumpft sind, und neu hinzugekommene größere Dateien';

  @override
  String get searchShortcut => 'Prozesse suchen';

  @override
  String get searchShortcutKey => 'Strg+F';

  @override
  String get chartLinesTitle => 'Diagrammlinien';

  @override
  String get chartLineSmooth => 'Glatt';

  @override
  String get chartLineStraight => 'Gerade';

  @override
  String get chartLineStep => 'Stufen';

  @override
  String get chartLinesHint =>
      'Glatte Linien laufen durch jeden Messwert und nie darüber oder darunter. Stufen halten jeden Wert bis zum nächsten.';

  @override
  String updateAvailableChip(String version) {
    return 'Update $version';
  }

  @override
  String get updateAvailableTooltip => 'Eine neue Version ist verfügbar';

  @override
  String updateDialogTitle(String version) {
    return 'Version $version ist verfügbar';
  }

  @override
  String updateDialogCurrent(String current) {
    return 'Du hast Version $current. Nichts wird von selbst heruntergeladen: Der Button öffnet die Release-Seite auf GitHub.';
  }

  @override
  String get updateDialogNotes => 'Was ist neu';

  @override
  String get updateDialogNoNotes =>
      'Die Release-Seite listet, was sich geändert hat.';

  @override
  String get updateSkip => 'Diese Version überspringen';

  @override
  String get updateLater => 'Später';

  @override
  String get updateOpen => 'Download-Seite öffnen';

  @override
  String get updateCheckTitle => 'Updates';

  @override
  String get updateCheckLabel => 'Nach neuen Versionen suchen';

  @override
  String get updateCheckHint =>
      'Einmal am Tag fragt die App bei GitHub nach der neuesten Version und zeigt einen Hinweis, wenn es eine gibt. Heruntergeladen oder installiert wird nichts von selbst.';

  @override
  String get processEnded => 'beendet';

  @override
  String get showProcessDetails => 'Details anzeigen';

  @override
  String get diskActivePerDriveTitle => 'Aktive Zeit (pro Laufwerk)';

  @override
  String get networkAllAdapters => 'Alle Adapter';

  @override
  String networkFlipHint(String above) {
    String _temp0 = intl.Intl.selectLogic(above, {
      'upload':
          'Upload über der Nulllinie, Download darunter. Klicken zum Tauschen.',
      'other':
          'Download über der Nulllinie, Upload darunter. Klicken zum Tauschen.',
    });
    return '$_temp0';
  }

  @override
  String get networkCombined => 'Zusammen';

  @override
  String get networkPhysicalAdapters => 'Physische Adapter';

  @override
  String get networkVirtualHint =>
      'Virtuelle Adapter (etwa von WSL, einer virtuellen Maschine oder einem VPN) zählen nicht zur Summe: Ihr Verkehr läuft entweder auch über einen physischen Adapter und würde doppelt zählen, oder er bleibt auf diesem Computer.';

  @override
  String get networkSplit => 'Pro Adapter';

  @override
  String get networkSplitHint =>
      'Alle Adapter in einem Diagramm oder jeder in einem eigenen. Die blasse Fläche dahinter ist die Summe aller physischen Adapter.';

  @override
  String get networkSplitOne => 'Es gibt nur einen Adapter.';

  @override
  String get networkPerAdapterTitle => 'Netzwerk (pro Adapter)';

  @override
  String get gpuPerEngineTitle => 'GPU-Auslastung (pro Engine)';

  @override
  String get otherDrives => 'Weitere Laufwerke';

  @override
  String get otherAdapters => 'Weitere Adapter';

  @override
  String get otherEngines => 'Weitere Engines';

  @override
  String get deviceRemoved => 'entfernt';

  @override
  String deviceAveragePeak(String device, String average, String peak) {
    return '$device: $average (Spitze $peak)';
  }

  @override
  String mcpSettingsWrite(int count, int total) {
    return 'Lesen und Ändern erlaubt · $count von $total Befehlen';
  }

  @override
  String get mcpAccess => 'Was Assistenten dürfen';

  @override
  String get mcpAccessOff => 'Aus';

  @override
  String get mcpAccessRead => 'Lesen';

  @override
  String get mcpAccessReadWrite => 'Lesen & Ändern';

  @override
  String get mcpAccessOffHint => 'Assistenten bekommen keine Antwort.';

  @override
  String get mcpWriteLater =>
      'Befehle, die etwas ändern (beenden, anhalten, Priorität), kommen später – jeder aus, bis du ihn einschaltest, und jedes Mal in der App bestätigt.';

  @override
  String get mcpConnectAfter =>
      'Erlaube zuerst das Lesen – dann steht hier, wie du einen Assistenten verbindest.';

  @override
  String get eventTrackTitle => 'Ereignis-Spur';

  @override
  String get eventTrackHint =>
      'Eine Zeile pro Programm oder Art von Ereignis im Zeitraum der Diagramme. Balken zeigen, wann ein Programm lief, Striche einzelne Ereignisse. Zeig auf eine Zeile, um ihre Ereignisse in den Diagrammen zu sehen; klick auf einen Namen, um das Programm zu öffnen, auf einen Balken oder Strich, um zu diesem Moment zu springen.';

  @override
  String get eventsShownAll => 'Alle';

  @override
  String get eventsShownImportant => 'Wichtige';

  @override
  String get eventsShownOff => 'Aus';

  @override
  String get eventTrackNone => 'In diesem Zeitraum ist nichts passiert';

  @override
  String get eventTrackOff =>
      'Ereignisse sind in den Diagrammen ausgeblendet – die Liste unten zeigt sie weiter.';

  @override
  String eventRowCount(int count) {
    return '×$count';
  }

  @override
  String eventRowOpenHint(String name) {
    return '$name öffnen';
  }

  @override
  String eventRowShowHint(String name) {
    return '$name: das neueste zeigen';
  }

  @override
  String eventRowSemantics(String name, int count, String time) {
    return '$name, $count-mal, zuletzt um $time';
  }

  @override
  String get eventKindCpuSpike => 'CPU-Spitze';

  @override
  String get eventKindDiskBusy => 'Laufwerk ausgelastet';

  @override
  String get eventKindSwapping => 'Auslagern';

  @override
  String get eventKindSwapGrew => 'Auslagerung gewachsen';

  @override
  String get eventKindAntivirusScan => 'Virenscan';

  @override
  String get eventKindSystemUpdate => 'Systemupdate';

  @override
  String get eventKindSearchIndexing => 'Suchindizierung';

  @override
  String get eventKindMaintenance => 'Wartung';

  @override
  String get eventKindCrashReport => 'Absturz';

  @override
  String get storageSpaceTitle => 'Belegung im Verlauf';

  @override
  String get storageSpaceDay => '24 h';

  @override
  String get storageSpaceWeek => '7 Tage';

  @override
  String get storageSpaceMonth => '30 Tage';

  @override
  String get storageSpaceYear => '1 Jahr';

  @override
  String get storageSpaceAll => 'Alles';

  @override
  String get storageSpaceOpen => 'Größer zeigen und zoomen';

  @override
  String storageSpaceDialogTitle(String drive) {
    return 'Belegter Platz auf $drive';
  }

  @override
  String get storageSpaceZoomHint =>
      'Über das Diagramm ziehen, um hineinzuzoomen. Strg + Mausrad zoomt, das Mausrad bewegt durch die Zeit.';

  @override
  String get storageSpaceZoomHintTouch =>
      'Über das Diagramm ziehen, um hineinzuzoomen.';

  @override
  String get storageSpaceRecordingNote =>
      'GlassTask prüft jedes Laufwerk alle 5 Sekunden, solange die App oder ihr Hintergrunddienst läuft, und speichert einen Wert, wenn sich der freie Platz um 16 MB oder mehr geändert hat, mindestens alle 10 Minuten. Ältere Werte werden ausgedünnt: nach einem Tag einer pro Minute, nach 30 Tagen einer alle 10 Minuten, nach einem Jahr einer pro Stunde. Aufbewahrt bis zu zehn Jahre.';

  @override
  String get storageSpaceCollecting =>
      'Wird ab jetzt aufgezeichnet, solange die App läuft – schau später wieder rein.';

  @override
  String storageSpaceChange(String change, String time) {
    return '$change seit $time';
  }

  @override
  String storageSpaceSteady(String time) {
    return 'Unverändert seit $time';
  }

  @override
  String storageSpaceAt(String time, String used) {
    return '$time: $used belegt';
  }

  @override
  String storageSpaceSemantics(String from, String to, String time) {
    return 'Belegter Platz ging seit $time von $from auf $to';
  }

  @override
  String get storageAnalysingNow => 'Wird im Hintergrund analysiert …';

  @override
  String storageAnalysedAt(String time) {
    return 'Zuletzt analysiert $time';
  }

  @override
  String get storageAutoScan => 'Feste Laufwerke im Hintergrund analysieren';

  @override
  String get storageAutoScanOff => 'Aus';

  @override
  String get storageAutoScanHourly => 'Stündlich';

  @override
  String get storageAutoScanSixHours => 'Alle 6 h';

  @override
  String get storageAutoScanDaily => 'Täglich';

  @override
  String get storageAutoScanHint =>
      'Nur wenn der Computer nichts zu tun hat und nicht im Akkubetrieb läuft, mit niedrigster Priorität. Jede Analyse wird aufgehoben – so siehst du, welche Ordner wann gewachsen sind.';

  @override
  String get storageAutoScanHintNoBattery =>
      'Nur wenn der Computer nichts zu tun hat, mit niedrigster Priorität. Jede Analyse wird aufgehoben – so siehst du, welche Ordner wann gewachsen sind.';

  @override
  String storageGrowthSince(String from, String to, String change) {
    return 'Ordner $from → $to: $change';
  }

  @override
  String get storageGrowthLater =>
      'Nach der nächsten Analyse stehen hier die Ordner, die gewachsen sind.';

  @override
  String get storageHistoryAll => 'Neue Dateien und alle Veränderungen …';

  @override
  String get storageHistoryBack => 'Laufwerke';

  @override
  String storageHistoryTitle(String root) {
    return 'Veränderungen auf $root';
  }

  @override
  String get storageHistoryTooFew =>
      'Von diesem Laufwerk gibt es bisher nur eine Analyse. Nach der nächsten kannst du sie hier vergleichen.';

  @override
  String get storageHistoryCompare => 'Vergleichen';

  @override
  String storageHistoryWith(String time, String size) {
    return 'mit der neuesten Analyse ($time · $size)';
  }

  @override
  String storageHistoryChange(String change, String count) {
    return 'Insgesamt $change – die Ordner, die das erklären ($count):';
  }

  @override
  String storageFolderAt(String time, String size) {
    return '$time: $size';
  }

  @override
  String get storageFolderSmall => 'unter 16 MB';

  @override
  String storageFolderGrewMost(String change, String from, String to) {
    return 'Am stärksten gewachsen ($change) zwischen $from und $to';
  }

  @override
  String get storageFolderSteady => 'Zwischen den Analysen nicht gewachsen';

  @override
  String get storageHistoryTabFiles => 'Neue Dateien';

  @override
  String get storageHistoryTabFolders => 'Ordner im Vergleich';

  @override
  String get storageFilesSortRelevant => 'Relevant';

  @override
  String get storageFilesSortNewest => 'Neueste';

  @override
  String get storageFilesSortLargest => 'Größte';

  @override
  String get storageFilesSortRelevantHint =>
      'Große und neue Dateien zuerst: Ein großer Download von gestern kommt vor einer kleinen Datei von heute.';

  @override
  String get storageFilesSortNewestHint =>
      'Neueste zuerst, danach, wann eine Datei angelegt oder zuletzt geschrieben wurde.';

  @override
  String get storageFilesSortLargestHint =>
      'Größte zuerst, von den Dateien, die in den letzten 90 Tagen hinzukamen oder sich änderten.';

  @override
  String storageFilesSummary(int count, String size) {
    return '$count Dateien · $size';
  }

  @override
  String get storageFilesEmpty =>
      'Neue und geänderte Dateien ab 1 MB erscheinen hier nach der nächsten Analyse – mit dem Zeitpunkt, zu dem sie hinzukamen.';

  @override
  String get storageFilesToday => 'Heute';

  @override
  String get storageFilesYesterday => 'Gestern';

  @override
  String get storageFilesGone => 'gelöscht';

  @override
  String storageFilesMore(int count) {
    return '$count weitere zeigen';
  }

  @override
  String get storageFilesJustNow => 'gerade eben';

  @override
  String storageFilesMinutesAgo(int count) {
    return 'vor $count Min.';
  }

  @override
  String storageFilesHoursAgo(int count) {
    return 'vor $count Std.';
  }

  @override
  String get eventKindBigFile => 'Große neue Dateien';

  @override
  String get eventKindCacheGrew => 'Wachsende Caches';

  @override
  String eventBigFile(String name, String size) {
    return 'Große neue Datei: $name ($size)';
  }

  @override
  String eventCacheGrew(String size, String folder) {
    return 'Cache um $size gewachsen: $folder';
  }

  @override
  String get storageWatchFiles =>
      'Große neue Dateien und wachsende Caches sofort bemerken';

  @override
  String get storageWatchFilesHint =>
      'Das System meldet geänderte Dateien an die App – es wird nichts durchsucht. Dateien ab 100 MB und Caches, die in 15 Minuten um 256 MB wachsen, erscheinen mit Uhrzeit in der Ereignisspur; neue Dateien ab 1 MB in der Liste der neuen Dateien. Solange die App läuft; mit dem Hintergrunddienst auf ganzen Laufwerken, auch bei geschlossener App.';

  @override
  String get storageShowAnalysis => 'Analyse ansehen';

  @override
  String storageSummaryStored(String size, String files) {
    return '$size in $files Dateien';
  }

  @override
  String get storageAnalysisOf => 'Analyse';

  @override
  String get storageAnalysisNow => 'Gerade eben';

  @override
  String storageAnalysisNewest(String time, String size) {
    return '$time · $size (neueste)';
  }

  @override
  String storageStoredNote(String time) {
    return 'Gespeicherte Analyse vom $time – angezeigt, ohne das Laufwerk erneut zu lesen. Sie enthält die Ordner ab 16 MB; kleinere sind im übergeordneten Ordner zusammengefasst. Für alle Einzelheiten neu analysieren.';
  }

  @override
  String get storageSmallerHere => 'Dateien und kleinere Ordner';

  @override
  String get footprintTitle => 'GlassTask auf diesem Computer';

  @override
  String get footprintApp => 'Diese App';

  @override
  String get footprintAgent => 'Hintergrunddienst';

  @override
  String get footprintStored => 'Verlauf auf der Festplatte';

  @override
  String get footprintMeasuring => 'Wird gemessen …';

  @override
  String footprintLine(String cpu, String memory, String disk) {
    return 'CPU $cpu · Arbeitsspeicher $memory · Datenträger $disk/s';
  }

  @override
  String footprintNote(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'letzten $minutes Minuten',
      one: 'letzten Minute',
    );
    return 'Durchschnitt der $_temp0; CPU als Anteil am ganzen Computer. Am meisten arbeitet die App, solange ihr Fenster zu sehen ist: minimiert zeichnet sie nur noch auf.';
  }

  @override
  String get diskFlowTitle => 'Datenträgerfluss jetzt';

  @override
  String diskFlowAt(String time) {
    return 'Datenträgerfluss um $time';
  }

  @override
  String get diskFlowHint =>
      'Welche Laufwerke welchen Programmen Daten liefern (links) und welche Programme auf welche Laufwerke schreiben (rechts), gerade jetzt. Zeig in den Datenträger-Diagrammen oben auf einen Zeitpunkt, um den Fluss von damals zu sehen. Die Breite eines Bands ist seine Datenrate. Klick auf ein Programm zeigt seine Details. Die Speicherverwaltung hat einen eigenen Kasten: Was sie bei knappem Arbeitsspeicher auslagert (in die Auslagerungsdatei bzw. den Swap) und wieder einliest. Während diese App ein Laufwerk analysiert, steht das dabei. Wo Windows der App nicht sagt, was die Analyse liest (ohne Administratorrechte oder Hintergrunddienst), werden die nicht zugeordneten Lesezugriffe dieses Laufwerks der Analyse zugerechnet und mit ≈ markiert.';

  @override
  String diskFlowTotals(String read, String write) {
    return 'gelesen $read · geschrieben $write';
  }

  @override
  String get diskFlowIdle => 'Die Laufwerke sind im Leerlauf.';

  @override
  String get diskFlowOthers => 'Andere Programme';

  @override
  String diskFlowReadWrite(String read, String write) {
    return 'liest $read · schreibt $write';
  }

  @override
  String diskFlowBusy(String percent) {
    return '$percent ausgelastet';
  }

  @override
  String get diskFlowReads => 'Gelesen von';

  @override
  String get diskFlowWrites => 'Geschrieben auf';

  @override
  String get diskFlowEstimated =>
      'Mehrere Laufwerke sind aktiv. Das Betriebssystem sagt nicht, welches Laufwerk ein Programm nutzt, daher sind seine Bänder im Verhältnis des Datenverkehrs der Laufwerke aufgeteilt.';

  @override
  String diskFlowPaging(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Windows-Speicherverwaltung',
      'other': 'Auslagerung (Swap)',
    });
    return '$_temp0';
  }

  @override
  String get diskFlowOwnScan => 'GlassTask-Speicheranalyse';

  @override
  String diskFlowEstimate(String traffic) {
    return '≈ $traffic · geschätzt';
  }

  @override
  String diskFlowScanning(String traffic) {
    return 'Speicheranalyse · $traffic';
  }

  @override
  String diskFlowReads1(String rate) {
    return 'liest $rate';
  }

  @override
  String diskFlowWrites1(String rate) {
    return 'schreibt $rate';
  }

  @override
  String get ownDataTitle => 'Daten von GlassTask';

  @override
  String get ownDataHistory =>
      'Nutzungsverlauf (CPU, Arbeitsspeicher, Programme, Ereignisse)';

  @override
  String get ownDataStorageHistory =>
      'Speicherverlauf (Füllstände, Analysen, neue Dateien)';

  @override
  String get ownDataOther => 'Einstellungen und Sonstiges';

  @override
  String get ownDataNote =>
      'Nur auf diesem Computer gespeichert, nie gesendet. Wie lange der Nutzungsverlauf aufbewahrt wird, legst du in den Einstellungen fest.';

  @override
  String get ownDataOpen => 'Ordner öffnen';

  @override
  String get ownDataClear => 'Verlauf löschen …';

  @override
  String get ownDataClearTitle => 'Gespeicherten Verlauf löschen?';

  @override
  String get ownDataClearBody =>
      'Nutzungsverlauf und Speicherverlauf (gespeicherte Analysen, Füllstände, bemerkte Dateien) werden gelöscht. Die Einstellungen bleiben. Die Aufzeichnung beginnt gleich wieder.';

  @override
  String get ownDataClearConfirm => 'Löschen';

  @override
  String get ownDataCleared => 'Verlauf gelöscht.';

  @override
  String get storageTreemapLabel =>
      'Karte des Ordners: jedes Rechteck ist ein Unterordner, so groß wie der Platz, den er belegt.';

  @override
  String get storageTreemapHint =>
      'Jedes Rechteck ist ein Ordner, so groß wie der Platz, den er belegt. Zeig darauf für die Größe, klick zum Öffnen.';

  @override
  String get storageGrowthTitle => 'Wachstum zwischen den Analysen';

  @override
  String get storageGrowthHint =>
      'Jeder Balken ist die Änderung von einer Analyse zur nächsten, aufgeteilt nach den Ordnern, die sich am stärksten verändert haben. Zeige auf einen Balken oder tippe ihn an, um diesen Schritt zu sehen.';

  @override
  String storageGrowthStep(String from, String to, String change) {
    return '$from → $to: $change';
  }

  @override
  String get storageGrowthRest => 'Anderswo und kleinere Ordner';

  @override
  String get storageGrowthLabel =>
      'Diagramm, wie das Laufwerk zwischen den Analysen gewachsen ist';

  @override
  String storageGrowthOverall(String time, String change) {
    return 'Seit $time: $change';
  }

  @override
  String eventCpuSpikeSpread(String os, String percent) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'geschützte Systemprozesse (etwa Windows Update oder der Virenscanner)',
      'macos': 'Systemprozesse, in die diese App nicht hineinsehen darf (etwa die Spotlight-Indizierung oder Softwareupdates)',
      'other': 'Prozesse anderer Benutzer oder Kernel-Threads',
    });
    return 'CPU bei $percent – kein einzelnes sichtbares Programm; vermutlich $_temp0 oder viele kleine';
  }

  @override
  String get unattributedCpu => 'Keinem sichtbaren Prozess zuzuordnen';

  @override
  String unattributedCpuHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'geschützte Systemprozesse, in die diese App nicht hineinsehen darf (etwa Windows Update, der Virenscanner oder Systemdienste)',
      'macos': 'Systemprozesse, in die diese App nicht hineinsehen darf',
      'other':
          'Prozesse anderer Benutzer, in die diese App nicht hineinsehen darf',
    });
    return 'CPU-Zeit, die die hier gelisteten Prozesse nicht erklären: $_temp0, Prozesse, die zwischen zwei Messungen starteten und endeten, und der Kernel selbst.';
  }

  @override
  String get perCoreShow => 'Pro Kern';

  @override
  String get perCoreTotal => 'Gesamt';

  @override
  String get cpuByApp => 'Nach App';

  @override
  String get perCoreSwitchHint =>
      'Zwischen der Gesamtauslastung und einem Diagramm je logischem Prozessor umschalten';

  @override
  String get cpuAppsAveragedHint =>
      'Nach App zeigt das Chart Mittelwerte über jede Prozessliste (etwa einmal pro Sekunde), so ergeben die Apps immer genau die Linie. Für die Gesamtlast bei jeder Messung „Nach App“ ausschalten.';

  @override
  String get cpuByAppHint =>
      'Den Anteil jeder App unter der Gesamtlinie stapeln, beides je Prozessliste; aus: nur die Gesamtlinie, bei jeder Messung';

  @override
  String get perCoreLiveOnly =>
      'Pro Kern gibt es nur für den Live-Zeitraum, nicht für den gespeicherten Verlauf';

  @override
  String perCoreChartsLabel(int count) {
    return 'CPU-Auslastung jedes der $count logischen Prozessoren';
  }

  @override
  String get focusInCharts => 'In allen Diagrammen hervorheben';

  @override
  String get focusClear => 'Hervorhebung beenden';

  @override
  String focusChipLabel(String app) {
    return 'Hervorgehoben: $app';
  }

  @override
  String get focusChipHint =>
      'Die Fläche der App hebt sich in den gestapelten Diagrammen für CPU, Arbeitsspeicher, Datenträger und GPU ab (eine breite Linie, wo sie nicht unter den fünf gezeigten ist), ihre Zeilen heben sich in den Listen ab. Klicken beendet die Hervorhebung.';

  @override
  String get focusChipStoredHint =>
      'Längere Zeiträume zeigen Mittelwerte aus dem Verlauf: Die Fläche der App hebt sich ab, wo sie unter den fünf gezeigten Apps ist; ihre Zeilen heben sich in den Listen weiter ab. Klicken beendet die Hervorhebung.';

  @override
  String get stackTooltipTitle => 'Nach App';

  @override
  String get stackOther => 'Andere';

  @override
  String get stackOtherHint =>
      'Alle übrigen Apps zusammengezählt. Das Diagramm zeigt die fünf Apps einzeln, die im sichtbaren Zeitraum am meisten genutzt haben; sie behalten Platz und Farbe, wenn Sie ein wenig scrollen oder zoomen.';

  @override
  String get stackStoredHint =>
      'Der Verlauf speichert je Zeitpunkt nur die aktivsten Prozesse, daher können die Apps in längeren Zeiträumen zusammen unter der Linie der Gesamtlast bleiben.';

  @override
  String get stackLegendHint =>
      'Zeig hier auf eine App oder im Diagramm auf ihre Fläche, um sie in allen Diagrammen hervorzuheben. Ein Klick hält die Markierung fest (auch mehrere), ein zweiter löst sie.';

  @override
  String get stackNoApps => 'Im Zeitraum von keiner App genutzt';

  @override
  String get overviewSummary => 'Überblick';

  @override
  String get overviewSummaryHint =>
      'Verlauf von CPU und Arbeitsspeicher – eine Kachel oben zeigt alle Diagramme dazu.';

  @override
  String get overviewSectionHint =>
      'Alle Diagramme dazu; ein weiterer Klick auf die Kachel führt zurück.';

  @override
  String get overviewBack => 'Zurück zum Überblick';

  @override
  String get overviewShowDetails => 'Klicken für alle Diagramme';

  @override
  String get statusCalm => 'Alles ruhig';

  @override
  String get statusCalmDetail => 'Nichts bremst den Computer gerade.';

  @override
  String statusLevel(String level) {
    String _temp0 = intl.Intl.selectLogic(level, {
      'strained': 'Am Limit',
      'busy': 'Ausgelastet',
      'other': 'Alles ruhig',
    });
    return '$_temp0';
  }

  @override
  String statusTrafficLight(String level) {
    return 'Ampel: $level';
  }

  @override
  String statusWithCauses(String level, String causes) {
    return '$level: $causes';
  }

  @override
  String statusCalmWithNotes(String level, String notes) {
    return '$level – $notes';
  }

  @override
  String get statusExplainBusy => 'Der Computer reagiert eventuell langsamer.';

  @override
  String get statusExplainStrained =>
      'Das ist wahrscheinlich der Grund, warum der Computer langsam ist.';

  @override
  String statusAtMoment(String time) {
    return 'Um $time, im gewählten Moment';
  }

  @override
  String statusInRange(String from, String to) {
    return 'Von $from bis $to, im gezeigten Zeitraum';
  }

  @override
  String statusCauseCpu(String tense, String app, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$app nutzte $percent der CPU',
      'other': '$app nutzt $percent der CPU',
    });
    return '$_temp0';
  }

  @override
  String statusCauseCpuNoApp(String tense, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'der Prozessor war zu $percent ausgelastet',
      'other': 'der Prozessor ist zu $percent ausgelastet',
    });
    return '$_temp0';
  }

  @override
  String statusCauseDisk(
    String tense,
    String drive,
    String percent,
    String app,
  ) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$drive war zu $percent aktiv, vor allem durch $app',
      'other': '$drive ist zu $percent aktiv, vor allem durch $app',
    });
    return '$_temp0';
  }

  @override
  String statusCauseDiskNoApp(String tense, String drive, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$drive war zu $percent aktiv',
      'other': '$drive ist zu $percent aktiv',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemorySwapping(String tense, String app, String bytes) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'der Arbeitsspeicher war voll – $app belegte $bytes',
      'other': 'der Arbeitsspeicher ist voll – $app belegt $bytes',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemorySwappingNoApp(String tense) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'der Arbeitsspeicher war voll, das System lagerte aus',
      'other': 'der Arbeitsspeicher ist voll, das System lagert aus',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemoryTight(String tense, String app, String bytes) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'der Arbeitsspeicher war knapp – $app belegte $bytes',
      'other': 'der Arbeitsspeicher wird knapp – $app belegt $bytes',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemoryTightNoApp(String tense) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'der Arbeitsspeicher war knapp',
      'other': 'der Arbeitsspeicher wird knapp',
    });
    return '$_temp0';
  }

  @override
  String statusCauseGpu(String tense, String app, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$app lastete die Grafikkarte zu $percent aus',
      'other': '$app lastet die Grafikkarte zu $percent aus',
    });
    return '$_temp0';
  }

  @override
  String statusCauseGpuNoApp(String tense, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'die Grafikkarte war zu $percent ausgelastet',
      'other': 'die Grafikkarte ist zu $percent ausgelastet',
    });
    return '$_temp0';
  }

  @override
  String statusCauseNetwork(String tense, String rate) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'das Netzwerk übertrug $rate',
      'other': 'das Netzwerk überträgt $rate',
    });
    return '$_temp0';
  }

  @override
  String statusCauseCpuSpikes(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'der Prozessor war $count-mal am Limit, am stärksten um $time',
      one: 'der Prozessor war um $time am Limit',
    );
    return '$_temp0';
  }

  @override
  String statusCauseDiskSpells(int count, String drive, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$drive war $count-mal voll ausgelastet, am stärksten um $time',
      one: '$drive war um $time voll ausgelastet',
    );
    return '$_temp0';
  }

  @override
  String statusCauseSwapping(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'der Arbeitsspeicher reichte $count-mal nicht, zuerst um $time',
      one: 'der Arbeitsspeicher reichte um $time nicht',
    );
    return '$_temp0';
  }

  @override
  String statusCauseSwapGrowth(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count-mal wurde Arbeitsspeicher ausgelagert, zuerst um $time',
      one: 'um $time wurde Arbeitsspeicher ausgelagert',
    );
    return '$_temp0';
  }

  @override
  String statusCauseCrash(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Programme sind abgestürzt, zuletzt um $time',
      one: 'ein Programm ist um $time abgestürzt',
    );
    return '$_temp0';
  }

  @override
  String statusCauseBackground(String tense, String work, String time) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$work lief um $time',
      'other': '$work läuft',
    });
    return '$_temp0';
  }

  @override
  String get statusDiskGeneric => 'der Datenträger';

  @override
  String statusWork(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'antivirusScan': 'ein Virenscan',
      'systemUpdate': 'ein System-Update',
      'searchIndexing': 'die Suchindizierung',
      'other': 'die Systemwartung',
    });
    return '$_temp0';
  }

  @override
  String statusWorkShort(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'antivirusScan': 'Virenscan',
      'systemUpdate': 'System-Update',
      'searchIndexing': 'Suchindizierung',
      'other': 'Wartung',
    });
    return '$_temp0';
  }

  @override
  String statusAppDoing(String app, String work) {
    return '$app ($work)';
  }

  @override
  String statusCauseWithApp(String text, String app) {
    return '$text ($app)';
  }

  @override
  String statusOpenProcess(String process) {
    return 'Details zu $process anzeigen';
  }

  @override
  String get liveStatus => 'Live';

  @override
  String get momentHintHide => 'Hinweis ausblenden';

  @override
  String valueWithPeak(String value, String peak) {
    return '$value (Spitze $peak)';
  }

  @override
  String get networkReceived => 'Empfangen';

  @override
  String get networkSent => 'Gesendet';

  @override
  String get sensors => 'Sensoren';

  @override
  String get sensorsHint =>
      'Temperaturen, Lüfter, CPU-Takt und Akku – soweit dieser Computer sie ohne Treiber und ohne Administratorrechte meldet.';

  @override
  String get sensorsCardTitle => 'Alle Sensoren';

  @override
  String get sensorsNone =>
      'Dieser Computer meldet keine Temperaturen, Lüfter, Takt oder Akku. Das ist in virtuellen Maschinen üblich.';

  @override
  String sensorsNotReported(String list) {
    return 'Von diesem Computer nicht gemeldet: $list. „Was auf diesem Computer funktioniert“ erklärt, warum.';
  }

  @override
  String get temperatureTitle => 'Temperatur (heißester Sensor je Bauteil)';

  @override
  String get temperatureHint =>
      'Jede Linie ist der heißeste Sensor eines Bauteils – eine CPU hat einen je Kern. CPUs und Grafikkarten laufen bauartbedingt heiß; ab etwa 95 °C bremsen sie sich selbst, um abzukühlen (Throttling). Laufwerke bleiben unter etwa 70 °C.';

  @override
  String temperatureLimits(String high, String critical) {
    return 'hoch ab $high, kritisch ab $critical';
  }

  @override
  String temperatureCritical(String critical) {
    return 'kritisch ab $critical';
  }

  @override
  String get warmthWarm => 'warm';

  @override
  String get warmthHot => 'heiß';

  @override
  String get clockTitle => 'CPU-Takt';

  @override
  String get clockHint =>
      'Wie schnell die Kerne gerade laufen. CPUs takten im Leerlauf herunter, um Strom zu sparen, und unter Last hoch. Bleibt der Takt unter Volllast niedrig, ist die CPU womöglich zu heiß oder spart Akku.';

  @override
  String get clockAverage => 'Durchschnitt aller Kerne';

  @override
  String get clockFastest => 'Schnellster Kern';

  @override
  String clockOfMax(String current, String max) {
    return '$current (bis $max)';
  }

  @override
  String clockCores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Kerne',
      one: '1 Kern',
    );
    return '$_temp0';
  }

  @override
  String get fansTitle => 'Lüfter';

  @override
  String fanNumber(String number) {
    return 'Lüfter $number';
  }

  @override
  String rpm(String value) {
    return '$value U/min';
  }

  @override
  String get fansHint =>
      'Lüfter drehen schneller, je wärmer der Computer wird. Ein Lüfter mit 0 U/min ruht womöglich nur, solange es kühl ist (Lüfterstopp).';

  @override
  String get batteryTitle => 'Akku';

  @override
  String get batteryHint =>
      'Ladung des Akkus. Die Leistung sagt, wie schnell er geladen oder entladen wird; der Zustand, wie viel seiner ursprünglichen Kapazität übrig ist.';

  @override
  String get batteryCharging => 'lädt';

  @override
  String get batteryDischarging => 'im Akkubetrieb';

  @override
  String get batteryFull => 'voll';

  @override
  String get batteryNotCharging => 'angeschlossen, lädt nicht';

  @override
  String get batteryUnknown => 'Zustand unbekannt';

  @override
  String batteryPowerIn(String watts) {
    return '$watts in den Akku';
  }

  @override
  String batteryPowerOut(String watts) {
    return 'verbraucht $watts';
  }

  @override
  String batteryHealth(String percent) {
    return 'Zustand $percent';
  }

  @override
  String get batteryHealthHint =>
      'Kapazität bei voller Ladung im Vergleich zum neuen Akku. Akkus verlieren mit Alter und Ladezyklen Kapazität; unter etwa 80 % halten sie spürbar kürzer.';

  @override
  String sensorTileClock(String value) {
    return 'Takt $value';
  }

  @override
  String sensorTileBattery(String percent) {
    return 'Akku $percent';
  }

  @override
  String sensorTileFan(String value) {
    return 'Lüfter $value';
  }

  @override
  String get placeCpu => 'CPU';

  @override
  String get placeGpu => 'Grafikkarte';

  @override
  String get placeDrive => 'Laufwerk';

  @override
  String get placeBattery => 'Akku';

  @override
  String get placeSystem => 'System';

  @override
  String get placeWireless => 'WLAN';

  @override
  String get placeOther => 'Sensor';

  @override
  String get missingTemperatures => 'Temperaturen';

  @override
  String get missingFans => 'Lüfter';

  @override
  String get missingClock => 'CPU-Takt';

  @override
  String get missingBattery => 'Akku';

  @override
  String get capTemperatures => 'Temperaturen (CPU, Grafikkarte, Laufwerke)';

  @override
  String get capFans => 'Lüfterdrehzahlen';

  @override
  String get capCpuClock => 'Aktueller CPU-Takt je Kern';

  @override
  String get capBattery => 'Akku: Ladung, Leistung und Zustand';

  @override
  String get capReasonNoSensors =>
      'Dieser Computer meldet es nicht (üblich in virtuellen Maschinen und manchen Laptops).';

  @override
  String get capReasonNoBattery => 'Kein Akku gefunden.';

  @override
  String get capReasonNeedsElevatedService =>
      'Windows meldet das nur Programmen mit Administratorrechten oder über einen Hardwaretreiber. Geplant für den Hintergrunddienst mit erhöhten Rechten.';

  @override
  String get capReasonDriverFreeOnly =>
      'Nur, was Windows jedem Programm zeigt: Grafikkarte, Laufwerke und ACPI-Temperaturzonen, soweit dieser Computer sie meldet. Die eigenen Sensoren von CPU und Mainboard liest nur ein Hardwaretreiber, den GlassTask nicht installiert; Administratorrechte helfen hier nicht.';

  @override
  String get capReasonGpuFansOnly =>
      'Nur die Lüfter der Grafikkarte. Gehäuse- und CPU-Lüfter liest nur ein Hardwaretreiber, den GlassTask nicht installiert; Administratorrechte helfen hier nicht.';

  @override
  String get capReasonNeedsDriver =>
      'Windows bietet dafür keine Schnittstelle, auch nicht für Programme mit Administratorrechten. Nur ein Hardwaretreiber kann diese Sensoren lesen, und GlassTask installiert keinen: Store-Apps dürfen das nicht, und der verbreitete Treiber wird als unsicher blockiert.';

  @override
  String get otherSensors => 'Weitere Sensoren';

  @override
  String get temperaturesTitle => 'Temperaturen';

  @override
  String get systemLogTitle => 'Systemprotokoll';

  @override
  String get systemLogHint =>
      'Die Meldungen von Windows (Ereignisprotokoll: System und Anwendung) oder Linux (systemd-Journal) im Zeitraum der Diagramme. Zeige auf einen Eintrag, um seinen Zeitpunkt in jedem Diagramm zu sehen; zeige auf ein Diagramm, um die Einträge dieses Moments zu finden.';

  @override
  String get systemLogFilterErrors => 'Fehler';

  @override
  String get systemLogFilterWarnings => 'Warnungen';

  @override
  String get systemLogFilterAll => 'Alle';

  @override
  String get systemLogFilterHint =>
      'Fehler: Fehler und kritische Meldungen. Warnungen: auch Warnungen. Alle: auch Informationen.';

  @override
  String systemLogCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge',
      one: '1 Eintrag',
    );
    return '$_temp0';
  }

  @override
  String get systemLogNone => 'Keine Einträge in diesem Zeitraum.';

  @override
  String get systemLogLoading => 'Systemprotokoll wird gelesen …';

  @override
  String get systemLogUnavailable =>
      'Auf diesem Computer lässt sich kein Systemprotokoll lesen.';

  @override
  String get systemLogUserOnly =>
      'Nur deine eigenen Meldungen: Die des Systems erfordern die Mitgliedschaft in der Gruppe systemd-journal oder adm.';

  @override
  String systemLogTruncated(int count) {
    return 'Die neuesten $count werden gezeigt.';
  }

  @override
  String get systemLogLevelCritical => 'Kritisch';

  @override
  String get systemLogLevelError => 'Fehler';

  @override
  String get systemLogLevelWarning => 'Warnung';

  @override
  String get systemLogLevelInfo => 'Information';

  @override
  String systemLogEventId(int id) {
    return 'Ereignis-ID $id';
  }

  @override
  String get systemLogCopy => 'Meldung kopieren';

  @override
  String get systemLogCopied => 'Meldung kopiert.';

  @override
  String get systemLogNoMessage => '(keine Meldung)';

  @override
  String get systemLogEntryHint => 'Klicken, um die ganze Meldung zu zeigen.';

  @override
  String get pausedReminder =>
      'Die Diagramme sind angehalten – Klick geht zurück zu live.';

  @override
  String get compareTitle => 'Vergleich';

  @override
  String get compareOpen => 'Vergleich groß öffnen';

  @override
  String get compareEmpty =>
      'Ziehe Prozesse aus der Prozessliste hierher, um sie nebeneinander über die Zeit zu verfolgen.';

  @override
  String get compareDropHere =>
      'Hier ablegen, um diese App über die Zeit zu verfolgen.';

  @override
  String get compareDropMore => 'Ablegen fügt sie dem Vergleich hinzu';

  @override
  String get compareChartHint =>
      'Klick zeigt es groß. Steht still, solange die Maus darauf ist.';

  @override
  String get compareNotRunning => 'läuft nicht';

  @override
  String get compareDiskRead => 'Datenträger gelesen';

  @override
  String get compareDiskWrite => 'Datenträger geschrieben';

  @override
  String get compareHeld => 'Angehalten';

  @override
  String get compareDialogTitle => 'Prozesse vergleichen';

  @override
  String get compareDialogEmpty =>
      'Noch nichts zum Vergleichen. Ziehe Prozesse aus der Prozessliste in „Vergleich“ in der Live-Leiste oder wähle „Über die Zeit vergleichen“ im Menü eines Prozesses.';

  @override
  String get actionCompare => 'Über die Zeit vergleichen';

  @override
  String get actionCompareRemove => 'Aus dem Vergleich entfernen';

  @override
  String get compareShow => 'Anzeigen';

  @override
  String compareFull(int count) {
    return 'Der Vergleich fasst bis zu $count Apps – entferne zuerst eine.';
  }

  @override
  String compareRemove(String app) {
    return '$app aus dem Vergleich entfernen';
  }

  @override
  String compareHeldAt(String time) {
    return 'Angehalten bei $time, solange die Maus auf einem Diagramm ist – Aufzeichnung läuft weiter';
  }

  @override
  String compareAdded(String app) {
    return '$app ist im Vergleich';
  }

  @override
  String get popoverDragHint => 'Ziehen, um es zur Seite zu schieben';

  @override
  String heldByFlowStatus(String time) {
    return 'Angehalten bei $time, solange die Maus auf dem Datenträgerfluss ist – Aufzeichnung läuft weiter; die Linie in den Diagrammen zeigt seinen Moment';
  }

  @override
  String sensorsNotReportedShort(String list) {
    return 'Von diesem Computer nicht gemeldet: $list.';
  }

  @override
  String sensorsWhyLink(String page) {
    return 'Warum? $page';
  }

  @override
  String get pinnedHint => 'Prozess anklicken für Details';

  @override
  String sortingHeldAt(String time) {
    return 'Reihenfolge angehalten seit $time, solange die Maus auf der Liste oder ihrem Menü ist – die Werte aktualisieren sich weiter';
  }

  @override
  String tilesAt(String time) {
    return 'Werte von $time';
  }

  @override
  String get networkAppsTooltipTitle => 'Apps in diesem Moment';

  @override
  String get networkAppsIdle => 'Keine App hat etwas gesendet oder empfangen.';

  @override
  String get networkTotalsTitle =>
      'Empfangen und gesendet im gezeigten Zeitraum';

  @override
  String get networkTotalsAdaptersHint =>
      'Alles, was die Netzwerkadapter in diesem Zeitraum übertragen haben. Das kann mehr sein als alle Apps zusammen: Prozesse, die zwischen zwei Messungen endeten, Teile des Systems ohne eigenen Prozess und unter Linux UDP (zum Beispiel QUIC in Browsern) zählen nur hier.';

  @override
  String networkAppsUnavailable(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Verkehr pro App braucht Administratorrechte: GlassTask als Administrator starten oder den Hintergrunddienst in den Einstellungen installieren.',
      'linux': 'Verkehr pro App ist nicht verfügbar: Dieses System gibt seine Socket-Statistik nicht heraus.',
      'other': 'Verkehr pro App gibt es auf diesem System noch nicht.',
    });
    return '$_temp0';
  }

  @override
  String get capReasonAdminOrService =>
      'Windows meldet das nur Programmen mit Administratorrechten: GlassTask als Administrator starten oder den Hintergrunddienst installieren, der es für die App zählt.';

  @override
  String get capReasonTcpOnly =>
      'Nur TCP-Verbindungen: Linux zählt für UDP (zum Beispiel QUIC in Browsern) keine Bytes. Die Summen der Adapter enthalten alles.';

  @override
  String get capReasonOwnProcessesTcpOnly =>
      'Nur TCP-Verbindungen deiner eigenen Prozesse; die anderer Benutzer brauchen Root-Rechte oder den Hintergrunddienst. Linux zählt für UDP (zum Beispiel QUIC in Browsern) keine Bytes.';

  @override
  String get columnNetwork => 'Netzwerk';

  @override
  String get columnNetworkHint =>
      'Was der Prozess pro Sekunde über das Netzwerk empfangen und gesendet hat (Download + Upload). Leer, wo es nicht bekannt ist: unter Windows ohne Administratorrechte oder Hintergrunddienst, unter Linux bei Prozessen anderer Benutzer.';

  @override
  String get columnDiskHint =>
      'Was der Prozess pro Sekunde von den Laufwerken gelesen und auf sie geschrieben hat.';

  @override
  String get columnDiskAllIoHint =>
      'Unter Windows ohne Administratorrechte oder Hintergrunddienst zählt das alles, was der Prozess liest und schreibt – auch Netzwerk, Pipes und Geräte –, und zeigt deshalb nicht, wer das Laufwerk auslastet. Starte GlassTask als Administrator oder schalte den Hintergrunddienst ein, damit nur die Laufwerke zählen.';

  @override
  String diskReadWrite(String read, String write) {
    return 'Lesen $read · Schreiben $write';
  }

  @override
  String get columnNetReceived => 'Empfangen';

  @override
  String get columnNetSent => 'Gesendet';

  @override
  String get clockShow => 'Klicken für den Verlauf';

  @override
  String get clockHide => 'Klicken, um den Verlauf auszublenden';

  @override
  String get unattributedMemory => 'In keinem gelisteten Prozess';

  @override
  String unattributedMemoryHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'der Kernel und Treiber, komprimierter Speicher, geschützte Systemprozesse, in die diese App nicht hineinsehen darf, geänderte Dateidaten, die noch nicht zurückgeschrieben sind, und Speicher, den sich mehrere Prozesse teilen (jeder Prozess zeigt nur seinen privaten Speicher)',
      'macos': 'der Kernel, komprimierter und fest belegter Speicher und Systemprozesse, in die diese App nicht hineinsehen darf. Speicher, den sich mehrere Prozesse teilen, zählt bei jedem von ihnen, deshalb können die Prozesse zusammen auch mehr ergeben als die Gesamtbelegung',
      'other': 'der Kernel, seine Puffer und Slabs und Prozesse anderer Benutzer, in die diese App nicht hineinsehen darf. Speicher, den sich mehrere Prozesse teilen, zählt bei jedem von ihnen, deshalb können die Prozesse zusammen auch mehr ergeben als die Gesamtbelegung',
    });
    return 'Belegter Speicher, den die hier gelisteten Prozesse nicht erklären: $_temp0.';
  }

  @override
  String get miniViewEnter =>
      'Mini-Ansicht: ein kleines Fenster, das über anderen Apps bleibt';

  @override
  String get miniViewExit => 'Zurück zur vollen Ansicht';

  @override
  String get miniMemory => 'RAM';

  @override
  String get sensorTemperature => 'Temperatur';

  @override
  String get sensorFan => 'Lüfter';

  @override
  String get cpuSensorsTitle => 'CPU-Sensoren';

  @override
  String get missingCpuTemperature => 'CPU-Temperatur';

  @override
  String get autostartTitle => 'Autostart';

  @override
  String autostartLabel(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Mit Windows starten',
      'other': 'Bei der Anmeldung starten',
    });
    return '$_temp0';
  }

  @override
  String get autostartHint =>
      'Öffnet sich bei der Anmeldung minimiert – Diagramme und Verlauf laufen dann schon, wenn du sie brauchst.';

  @override
  String get autostartBlockedHint =>
      'In den Windows-Einstellungen ausgeschaltet. Nur dort lässt es sich wieder einschalten, unter Apps > Autostart.';

  @override
  String get autostartOpenSettings => 'Windows-Einstellungen öffnen';

  @override
  String get autostartPolicyHint => 'Von deinem Administrator festgelegt.';

  @override
  String autostartFailed(String message) {
    return 'Ließ sich nicht ändern: $message';
  }
}
