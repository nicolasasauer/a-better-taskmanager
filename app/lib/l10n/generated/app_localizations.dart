import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'GlassTask'**
  String get appTitle;

  /// No description provided for @cpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get cpu;

  /// No description provided for @memory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get memory;

  /// No description provided for @processes.
  ///
  /// In en, this message translates to:
  /// **'Processes'**
  String get processes;

  /// No description provided for @logicalCores.
  ///
  /// In en, this message translates to:
  /// **'Logical cores'**
  String get logicalCores;

  /// No description provided for @cpuUsageTitle.
  ///
  /// In en, this message translates to:
  /// **'CPU usage'**
  String get cpuUsageTitle;

  /// No description provided for @memoryUsageTitle.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get memoryUsageTitle;

  /// No description provided for @perCoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Usage per core'**
  String get perCoreTitle;

  /// No description provided for @coreLabel.
  ///
  /// In en, this message translates to:
  /// **'#{index}'**
  String coreLabel(int index);

  /// No description provided for @memoryUsedOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{used} of {total}'**
  String memoryUsedOfTotal(String used, String total);

  /// No description provided for @now.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get now;

  /// No description provided for @secondsAgo.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s ago'**
  String secondsAgo(int seconds);

  /// No description provided for @chartSemanticsLabel.
  ///
  /// In en, this message translates to:
  /// **'History of the last {seconds} seconds'**
  String chartSemanticsLabel(int seconds);

  /// No description provided for @tooltipValue.
  ///
  /// In en, this message translates to:
  /// **'{time} · {value}'**
  String tooltipValue(String time, String value);

  /// No description provided for @errorReadingSystemData.
  ///
  /// In en, this message translates to:
  /// **'Could not read system data.'**
  String get errorReadingSystemData;

  /// No description provided for @sampleIntervalTooltip.
  ///
  /// In en, this message translates to:
  /// **'Update interval'**
  String get sampleIntervalTooltip;

  /// No description provided for @sampleIntervalOption.
  ///
  /// In en, this message translates to:
  /// **'Every {milliseconds} ms'**
  String sampleIntervalOption(int milliseconds);

  /// The sampling interval on its button, e.g. 100 ms.
  ///
  /// In en, this message translates to:
  /// **'{milliseconds} ms'**
  String sampleIntervalShort(int milliseconds);

  /// No description provided for @sampleIntervalRecommended.
  ///
  /// In en, this message translates to:
  /// **'recommended'**
  String get sampleIntervalRecommended;

  /// No description provided for @sampleIntervalTaskManagerHint.
  ///
  /// In en, this message translates to:
  /// **'{os, select, macos{Activity Monitor: every 5 s by default, every 1 s at most} other{Windows Task Manager: 1000 ms by default, 500 ms at most}}'**
  String sampleIntervalTaskManagerHint(String os);

  /// No description provided for @navOverview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get navOverview;

  /// No description provided for @navProcesses.
  ///
  /// In en, this message translates to:
  /// **'Processes'**
  String get navProcesses;

  /// No description provided for @searchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search (Esc)'**
  String get searchClear;

  /// Where a search matched, shown after the process name
  ///
  /// In en, this message translates to:
  /// **'command line'**
  String get searchMatchCommandLine;

  /// Where a search matched, shown after the process name
  ///
  /// In en, this message translates to:
  /// **'publisher'**
  String get searchMatchPublisher;

  /// Where a search matched, shown after the process name
  ///
  /// In en, this message translates to:
  /// **'path'**
  String get searchMatchPath;

  /// Process list column: bytes read per second
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get columnDiskRead;

  /// Process list column: bytes written per second
  ///
  /// In en, this message translates to:
  /// **'Write'**
  String get columnDiskWrite;

  /// Process list column: when the process started
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get columnStarted;

  /// Button that opens the column settings of the process list
  ///
  /// In en, this message translates to:
  /// **'Columns'**
  String get columnsButton;

  /// No description provided for @columnsHint.
  ///
  /// In en, this message translates to:
  /// **'Name always comes first; top to bottom is left to right.'**
  String get columnsHint;

  /// No description provided for @columnMoveLeft.
  ///
  /// In en, this message translates to:
  /// **'Move {column} left'**
  String columnMoveLeft(String column);

  /// No description provided for @columnMoveRight.
  ///
  /// In en, this message translates to:
  /// **'Move {column} right'**
  String columnMoveRight(String column);

  /// No description provided for @columnsReset.
  ///
  /// In en, this message translates to:
  /// **'Reset to defaults'**
  String get columnsReset;

  /// Why a switched-on column isn't shown
  ///
  /// In en, this message translates to:
  /// **'No data on this computer'**
  String get columnNoData;

  /// Why a switched-on column isn't shown
  ///
  /// In en, this message translates to:
  /// **'Needs a wider window'**
  String get columnNoRoom;

  /// No description provided for @exportButton.
  ///
  /// In en, this message translates to:
  /// **'Export…'**
  String get exportButton;

  /// No description provided for @exportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export data'**
  String get exportTitle;

  /// No description provided for @exportIntro.
  ///
  /// In en, this message translates to:
  /// **'Save your data as a file for a spreadsheet or your own tools. Exporting is always free – the data is yours.'**
  String get exportIntro;

  /// No description provided for @exportProcesses.
  ///
  /// In en, this message translates to:
  /// **'Process list (now)'**
  String get exportProcesses;

  /// No description provided for @exportProcessesHint.
  ///
  /// In en, this message translates to:
  /// **'{count} processes: CPU, memory, disk, GPU, start time and program'**
  String exportProcessesHint(int count);

  /// No description provided for @exportSystemHistory.
  ///
  /// In en, this message translates to:
  /// **'System history'**
  String get exportSystemHistory;

  /// No description provided for @exportSystemHistoryHint.
  ///
  /// In en, this message translates to:
  /// **'CPU, memory, swap, paging, disk, network and GPU over time, average and peak'**
  String get exportSystemHistoryHint;

  /// No description provided for @exportProcessHistory.
  ///
  /// In en, this message translates to:
  /// **'Process history'**
  String get exportProcessHistory;

  /// No description provided for @exportProcessHistoryHint.
  ///
  /// In en, this message translates to:
  /// **'The busiest processes of every recorded moment'**
  String get exportProcessHistoryHint;

  /// No description provided for @exportRange.
  ///
  /// In en, this message translates to:
  /// **'Time range'**
  String get exportRange;

  /// No description provided for @exportRangeMinutes.
  ///
  /// In en, this message translates to:
  /// **'Last {count} minutes'**
  String exportRangeMinutes(int count);

  /// No description provided for @exportRangeHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Last hour} other{Last {count} hours}}'**
  String exportRangeHours(int count);

  /// No description provided for @exportRangeDays.
  ///
  /// In en, this message translates to:
  /// **'Last {count} days'**
  String exportRangeDays(int count);

  /// No description provided for @exportRangeAll.
  ///
  /// In en, this message translates to:
  /// **'Everything recorded'**
  String get exportRangeAll;

  /// No description provided for @exportOnlyMatching.
  ///
  /// In en, this message translates to:
  /// **'Only the {count} processes that match the search'**
  String exportOnlyMatching(int count);

  /// No description provided for @exportFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get exportFormat;

  /// No description provided for @exportCsvHint.
  ///
  /// In en, this message translates to:
  /// **'CSV: one row per line, comma-separated, the unit in each column name (e.g. memory_bytes). Opens in any spreadsheet.'**
  String get exportCsvHint;

  /// No description provided for @exportJsonHint.
  ///
  /// In en, this message translates to:
  /// **'JSON: the same table, plus what each column means and the time range covered.'**
  String get exportJsonHint;

  /// No description provided for @exportSave.
  ///
  /// In en, this message translates to:
  /// **'Save…'**
  String get exportSave;

  /// No description provided for @exportDone.
  ///
  /// In en, this message translates to:
  /// **'{rows, plural, =1{Exported 1 row to {file}.} other{Exported {rows} rows to {file}.}}'**
  String exportDone(int rows, String file);

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String exportFailed(String error);

  /// No description provided for @chartExportButton.
  ///
  /// In en, this message translates to:
  /// **'Export this chart\'s data…'**
  String get chartExportButton;

  /// No description provided for @chartExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export: {chart}'**
  String chartExportTitle(String chart);

  /// No description provided for @chartExportIntro.
  ///
  /// In en, this message translates to:
  /// **'Saves what the chart shows for {span}: every line and app, each in its own unit. The times inside the file are UTC.'**
  String chartExportIntro(String span);

  /// No description provided for @storedExportButton.
  ///
  /// In en, this message translates to:
  /// **'Export all stored data…'**
  String get storedExportButton;

  /// No description provided for @storedExportTitle.
  ///
  /// In en, this message translates to:
  /// **'Export all stored data'**
  String get storedExportTitle;

  /// No description provided for @storedExportIntro.
  ///
  /// In en, this message translates to:
  /// **'Saves everything the history holds, from the oldest recorded moment until now, as four files in a folder you choose:'**
  String get storedExportIntro;

  /// No description provided for @storedExportDevices.
  ///
  /// In en, this message translates to:
  /// **'Device history'**
  String get storedExportDevices;

  /// No description provided for @storedExportDevicesHint.
  ///
  /// In en, this message translates to:
  /// **'Each drive, network adapter, GPU engine and sensor over time, average and peak'**
  String get storedExportDevicesHint;

  /// No description provided for @storedExportEvents.
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get storedExportEvents;

  /// No description provided for @storedExportEventsHint.
  ///
  /// In en, this message translates to:
  /// **'CPU spikes, busy drives, swapping, big files and the other events of the timeline'**
  String get storedExportEventsHint;

  /// No description provided for @storedExportDone.
  ///
  /// In en, this message translates to:
  /// **'{files, plural, =1{1 file} other{{files} files}} with {rows, plural, =1{1 row} other{{rows} rows}} saved to {folder}.'**
  String storedExportDone(int files, int rows, String folder);

  /// No description provided for @searchProcessesHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, path, command line, publisher or PID (Ctrl+F)'**
  String get searchProcessesHint;

  /// No description provided for @processesShown.
  ///
  /// In en, this message translates to:
  /// **'{shown} of {total} processes'**
  String processesShown(int shown, int total);

  /// No description provided for @noProcessesMatch.
  ///
  /// In en, this message translates to:
  /// **'No process matches “{query}”.'**
  String noProcessesMatch(String query);

  /// No description provided for @columnName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get columnName;

  /// No description provided for @columnPid.
  ///
  /// In en, this message translates to:
  /// **'PID'**
  String get columnPid;

  /// No description provided for @columnCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get columnCpu;

  /// No description provided for @columnMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get columnMemory;

  /// No description provided for @columnDisk.
  ///
  /// In en, this message translates to:
  /// **'Disk'**
  String get columnDisk;

  /// No description provided for @columnGpu.
  ///
  /// In en, this message translates to:
  /// **'GPU'**
  String get columnGpu;

  /// No description provided for @perSecond.
  ///
  /// In en, this message translates to:
  /// **'{value}/s'**
  String perSecond(String value);

  /// No description provided for @processesLiveStatus.
  ///
  /// In en, this message translates to:
  /// **'Live – while the mouse is on the list, the order stays put so rows don\'t jump'**
  String get processesLiveStatus;

  /// No description provided for @viewList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get viewList;

  /// No description provided for @viewTree.
  ///
  /// In en, this message translates to:
  /// **'Tree'**
  String get viewTree;

  /// No description provided for @viewApps.
  ///
  /// In en, this message translates to:
  /// **'Apps'**
  String get viewApps;

  /// No description provided for @expand.
  ///
  /// In en, this message translates to:
  /// **'Expand'**
  String get expand;

  /// No description provided for @collapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get collapse;

  /// An application group: its name and the number of processes in it.
  ///
  /// In en, this message translates to:
  /// **'{name} ({count})'**
  String appGroupLabel(String name, int count);

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String minutesAgo(int minutes);

  /// No description provided for @timeRangeMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String timeRangeMinutes(int minutes);

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @backToLive.
  ///
  /// In en, this message translates to:
  /// **'Back to live'**
  String get backToLive;

  /// No description provided for @selectMomentHint.
  ///
  /// In en, this message translates to:
  /// **'Click a chart to see which processes were busy at that moment; the mouse wheel moves back in time, Ctrl + wheel or dragging across it zooms in.'**
  String get selectMomentHint;

  /// The hint on how to use the charts, on a touch screen (no mouse wheel).
  ///
  /// In en, this message translates to:
  /// **'Tap a chart to see which processes were busy at that moment; drag across it to zoom in.'**
  String get selectMomentHintTouch;

  /// What the slider under the time spans does: scrolls back through the history.
  ///
  /// In en, this message translates to:
  /// **'Position in the history'**
  String get timelineSliderLabel;

  /// After an app's name in a short list: how many processes it has (with a leading space).
  ///
  /// In en, this message translates to:
  /// **' ({count})'**
  String appGroupCount(int count);

  /// No description provided for @diskActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'Disk activity (all drives)'**
  String get diskActivityTitle;

  /// No description provided for @topProcessesAt.
  ///
  /// In en, this message translates to:
  /// **'Busiest processes at {time}'**
  String topProcessesAt(String time);

  /// No description provided for @noBusyProcesses.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get noBusyProcesses;

  /// No description provided for @chartTooltipProcesses.
  ///
  /// In en, this message translates to:
  /// **'Busiest processes'**
  String get chartTooltipProcesses;

  /// Heading of the processes in the memory chart's tooltip: those using the most memory.
  ///
  /// In en, this message translates to:
  /// **'Most memory'**
  String get chartTooltipProcessesMemory;

  /// Heading of the processes in the paging and swap charts' tooltips: those with the most memory moved out of RAM.
  ///
  /// In en, this message translates to:
  /// **'Most swapped out'**
  String get chartTooltipProcessesSwap;

  /// No description provided for @chartTooltipClickHint.
  ///
  /// In en, this message translates to:
  /// **'Click for details'**
  String get chartTooltipClickHint;

  /// After a process name in the chart tooltip: how many processes of that name were added up.
  ///
  /// In en, this message translates to:
  /// **'×{count}'**
  String chartTooltipCount(int count);

  /// No description provided for @unattributedDisk.
  ///
  /// In en, this message translates to:
  /// **'Not attributed to a process'**
  String get unattributedDisk;

  /// No description provided for @unattributedDiskHint.
  ///
  /// In en, this message translates to:
  /// **'Read or written on the drives but not charged to any process: usually files opened through memory mapping (an AI model or a game being loaded), the file cache writing back, or the system itself. Windows and Linux do not say which program caused it.'**
  String get unattributedDiskHint;

  /// A process that is this app itself.
  ///
  /// In en, this message translates to:
  /// **'{name} (this app)'**
  String ownProcessName(String name);

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @heldStatus.
  ///
  /// In en, this message translates to:
  /// **'Holding still at {time} while the mouse is on the chart – still recording; click to keep it'**
  String heldStatus(String time);

  /// No description provided for @pausedAt.
  ///
  /// In en, this message translates to:
  /// **'Paused at {time} – still recording'**
  String pausedAt(String time);

  /// No description provided for @actionEndProcess.
  ///
  /// In en, this message translates to:
  /// **'End process'**
  String get actionEndProcess;

  /// No description provided for @actionEndTree.
  ///
  /// In en, this message translates to:
  /// **'End process tree'**
  String get actionEndTree;

  /// No description provided for @actionEndGroup.
  ///
  /// In en, this message translates to:
  /// **'End all {count} processes'**
  String actionEndGroup(int count);

  /// No description provided for @actionPriority.
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get actionPriority;

  /// No description provided for @priorityLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get priorityLow;

  /// No description provided for @priorityBelowNormal.
  ///
  /// In en, this message translates to:
  /// **'Below normal'**
  String get priorityBelowNormal;

  /// No description provided for @priorityNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get priorityNormal;

  /// No description provided for @priorityAboveNormal.
  ///
  /// In en, this message translates to:
  /// **'Above normal'**
  String get priorityAboveNormal;

  /// No description provided for @priorityHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get priorityHigh;

  /// No description provided for @actionReveal.
  ///
  /// In en, this message translates to:
  /// **'Open file location'**
  String get actionReveal;

  /// No description provided for @actionCopyPath.
  ///
  /// In en, this message translates to:
  /// **'Copy path'**
  String get actionCopyPath;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get moreActions;

  /// No description provided for @confirmEndTitle.
  ///
  /// In en, this message translates to:
  /// **'End “{name}” (PID {pid})?'**
  String confirmEndTitle(String name, int pid);

  /// No description provided for @confirmEndGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'End all {count} “{name}” processes?'**
  String confirmEndGroupTitle(int count, String name);

  /// No description provided for @confirmEndBody.
  ///
  /// In en, this message translates to:
  /// **'Unsaved data in this program will be lost.'**
  String get confirmEndBody;

  /// No description provided for @confirmEndTreeBody.
  ///
  /// In en, this message translates to:
  /// **'This also ends {count, plural, =1{1 process} other{{count} processes}} it started.'**
  String confirmEndTreeBody(int count);

  /// No description provided for @criticalProcessWarning.
  ///
  /// In en, this message translates to:
  /// **'This is an essential system process. Ending it can crash or restart the computer.'**
  String get criticalProcessWarning;

  /// No description provided for @ownProcessWarning.
  ///
  /// In en, this message translates to:
  /// **'This is GlassTask itself – the app will close.'**
  String get ownProcessWarning;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @resultEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended {name}.'**
  String resultEnded(String name);

  /// No description provided for @resultEndedTree.
  ///
  /// In en, this message translates to:
  /// **'Ended {name} and the processes it started.'**
  String resultEndedTree(String name);

  /// No description provided for @resultEndedCount.
  ///
  /// In en, this message translates to:
  /// **'Ended {count} processes.'**
  String resultEndedCount(int count);

  /// No description provided for @resultGone.
  ///
  /// In en, this message translates to:
  /// **'{name} had already exited.'**
  String resultGone(String name);

  /// No description provided for @resultChanged.
  ///
  /// In en, this message translates to:
  /// **'{name} has exited and its process ID was reused by another process. Nothing was changed.'**
  String resultChanged(String name);

  /// No description provided for @resultAccessDenied.
  ///
  /// In en, this message translates to:
  /// **'Access to {name} was denied: it belongs to another user or is protected. Administrator rights are needed.'**
  String resultAccessDenied(String name);

  /// No description provided for @resultUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This isn\'t supported on this system.'**
  String get resultUnsupported;

  /// No description provided for @resultFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete the action for {name}: {message}'**
  String resultFailed(String name, String message);

  /// No description provided for @resultPrioritySet.
  ///
  /// In en, this message translates to:
  /// **'Priority of {name} set to “{priority}”.'**
  String resultPrioritySet(String name, String priority);

  /// No description provided for @resultPathCopied.
  ///
  /// In en, this message translates to:
  /// **'Path copied.'**
  String get resultPathCopied;

  /// No description provided for @pauseShortcutHint.
  ///
  /// In en, this message translates to:
  /// **'Pause or resume the charts (Space)'**
  String get pauseShortcutHint;

  /// No description provided for @memoryPressure.
  ///
  /// In en, this message translates to:
  /// **'Memory pressure'**
  String get memoryPressure;

  /// No description provided for @pressureRelaxed.
  ///
  /// In en, this message translates to:
  /// **'Relaxed'**
  String get pressureRelaxed;

  /// No description provided for @pressureTight.
  ///
  /// In en, this message translates to:
  /// **'Tight'**
  String get pressureTight;

  /// No description provided for @pressureSwapping.
  ///
  /// In en, this message translates to:
  /// **'Swapping'**
  String get pressureSwapping;

  /// No description provided for @pressureRelaxedHint.
  ///
  /// In en, this message translates to:
  /// **'Enough memory is available. A full cache is normal: the system hands cached memory to apps instantly when they need it.'**
  String get pressureRelaxedHint;

  /// No description provided for @pressureTightHint.
  ///
  /// In en, this message translates to:
  /// **'Little memory is left. If it runs out, the system starts moving memory to the disk and gets slower. Closing apps you don\'t need helps.'**
  String get pressureTightHint;

  /// No description provided for @pressureSwappingHint.
  ///
  /// In en, this message translates to:
  /// **'Memory is full, so the system is moving data to the disk right now. This makes the PC noticeably slower. Closing apps you don\'t need helps.'**
  String get pressureSwappingHint;

  /// No description provided for @swapUsage.
  ///
  /// In en, this message translates to:
  /// **'Swap: {used} / {total}'**
  String swapUsage(String used, String total);

  /// No description provided for @pageFileUsage.
  ///
  /// In en, this message translates to:
  /// **'Page file: {used} / {total}'**
  String pageFileUsage(String used, String total);

  /// No description provided for @noSwap.
  ///
  /// In en, this message translates to:
  /// **'No swap configured'**
  String get noSwap;

  /// No description provided for @noPageFile.
  ///
  /// In en, this message translates to:
  /// **'No page file'**
  String get noPageFile;

  /// No description provided for @commitUsage.
  ///
  /// In en, this message translates to:
  /// **'Committed: {used} / {limit}'**
  String commitUsage(String used, String limit);

  /// No description provided for @commitHint.
  ///
  /// In en, this message translates to:
  /// **'Committed memory is what apps have reserved. When it reaches the limit (RAM + page file), apps can fail to start or crash.'**
  String get commitHint;

  /// No description provided for @pagingTitle.
  ///
  /// In en, this message translates to:
  /// **'Paging between memory and disk'**
  String get pagingTitle;

  /// No description provided for @pagingTooltip.
  ///
  /// In en, this message translates to:
  /// **'to disk {out} · back to memory {inBytes}'**
  String pagingTooltip(String out, String inBytes);

  /// No description provided for @network.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get network;

  /// No description provided for @networkTitle.
  ///
  /// In en, this message translates to:
  /// **'Network (all adapters)'**
  String get networkTitle;

  /// No description provided for @noNetworkAdapters.
  ///
  /// In en, this message translates to:
  /// **'No network adapter found'**
  String get noNetworkAdapters;

  /// No description provided for @diskActiveTitle.
  ///
  /// In en, this message translates to:
  /// **'Disk active time (busiest drive)'**
  String get diskActiveTitle;

  /// No description provided for @diskActiveTooltip.
  ///
  /// In en, this message translates to:
  /// **'{percent} · {drive}'**
  String diskActiveTooltip(String percent, String drive);

  /// No description provided for @drivesIdle.
  ///
  /// In en, this message translates to:
  /// **'all drives idle'**
  String get drivesIdle;

  /// No description provided for @drivesTitle.
  ///
  /// In en, this message translates to:
  /// **'Drives'**
  String get drivesTitle;

  /// No description provided for @driveActivity.
  ///
  /// In en, this message translates to:
  /// **'Active {active} · Read {read} · Write {write}'**
  String driveActivity(String active, String read, String write);

  /// No description provided for @driveNumber.
  ///
  /// In en, this message translates to:
  /// **'Disk {number}'**
  String driveNumber(int number);

  /// No description provided for @driveNumberLetters.
  ///
  /// In en, this message translates to:
  /// **'Disk {number} ({letters})'**
  String driveNumberLetters(int number, String letters);

  /// No description provided for @diskActiveHint.
  ///
  /// In en, this message translates to:
  /// **'Active time is the share of time a drive was busy. At 100 % it can\'t keep up, and apps waiting for it feel slow – even if it transfers little data.'**
  String get diskActiveHint;

  /// No description provided for @logicalCoresCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 logical core} other{{count} logical cores}}'**
  String logicalCoresCount(int count);

  /// No description provided for @networkDown.
  ///
  /// In en, this message translates to:
  /// **'Down {rate}'**
  String networkDown(String rate);

  /// No description provided for @networkUp.
  ///
  /// In en, this message translates to:
  /// **'Up {rate}'**
  String networkUp(String rate);

  /// No description provided for @navConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get navConnections;

  /// No description provided for @searchConnectionsHint.
  ///
  /// In en, this message translates to:
  /// **'Search by process, address or port (Ctrl+F)'**
  String get searchConnectionsHint;

  /// No description provided for @connectionsActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get connectionsActive;

  /// No description provided for @connectionsListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get connectionsListening;

  /// No description provided for @connectionsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get connectionsAll;

  /// Screen reader label of a table's column header
  ///
  /// In en, this message translates to:
  /// **'Sort by {column}'**
  String tableSortBy(String column);

  /// No description provided for @tableSortedAscending.
  ///
  /// In en, this message translates to:
  /// **'{column}, sorted ascending'**
  String tableSortedAscending(String column);

  /// No description provided for @tableSortedDescending.
  ///
  /// In en, this message translates to:
  /// **'{column}, sorted descending'**
  String tableSortedDescending(String column);

  /// No description provided for @columnProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get columnProtocol;

  /// No description provided for @columnLocal.
  ///
  /// In en, this message translates to:
  /// **'Local address'**
  String get columnLocal;

  /// No description provided for @columnRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote address'**
  String get columnRemote;

  /// No description provided for @columnState.
  ///
  /// In en, this message translates to:
  /// **'State'**
  String get columnState;

  /// No description provided for @stateListen.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get stateListen;

  /// No description provided for @stateConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get stateConnecting;

  /// No description provided for @stateEstablished.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get stateEstablished;

  /// No description provided for @stateClosing.
  ///
  /// In en, this message translates to:
  /// **'Closing'**
  String get stateClosing;

  /// No description provided for @stateTimeWait.
  ///
  /// In en, this message translates to:
  /// **'Closed recently'**
  String get stateTimeWait;

  /// No description provided for @stateClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get stateClosed;

  /// No description provided for @stateUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get stateUnknown;

  /// No description provided for @ownerUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown process'**
  String get ownerUnknown;

  /// No description provided for @ownerUnknownHint.
  ///
  /// In en, this message translates to:
  /// **'This connection belongs to another user\'s process. The background service can show which one.'**
  String get ownerUnknownHint;

  /// No description provided for @connectionsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 connection} other{{count} connections}}'**
  String connectionsCount(int count);

  /// No description provided for @connectionsProcessFilter.
  ///
  /// In en, this message translates to:
  /// **'Process: {name} ({pid})'**
  String connectionsProcessFilter(String name, int pid);

  /// No description provided for @removeFilter.
  ///
  /// In en, this message translates to:
  /// **'Remove filter'**
  String get removeFilter;

  /// No description provided for @noConnectionsMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching connections'**
  String get noConnectionsMatch;

  /// No description provided for @actionShowConnections.
  ///
  /// In en, this message translates to:
  /// **'Show network connections'**
  String get actionShowConnections;

  /// No description provided for @listeningHint.
  ///
  /// In en, this message translates to:
  /// **'Listening ports wait for incoming connections from other programs or computers.'**
  String get listeningHint;

  /// Connections page: who can reach a listening port
  ///
  /// In en, this message translates to:
  /// **'Local only'**
  String get reachLocal;

  /// Connections page: who can reach a listening port (tooltip)
  ///
  /// In en, this message translates to:
  /// **'Only programs on this computer can connect (loopback address).'**
  String get reachLocalHint;

  /// Connections page: who can reach a listening port
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get reachNetwork;

  /// Connections page: who can reach a listening port (tooltip)
  ///
  /// In en, this message translates to:
  /// **'Other computers can connect too, unless a firewall blocks them.'**
  String get reachNetworkHint;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'GPU'**
  String get gpu;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'GPU usage (busiest engine)'**
  String get gpuUsageTitle;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Like the Windows Task Manager, a GPU\'s usage is that of its busiest engine (3D, copy, video …). If 3D stays near 100 % while gaming, the graphics card is the limit.'**
  String get gpuUsageHint;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'{percent} · {gpu} ({engine})'**
  String gpuTooltip(String percent, String gpu, String engine);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'no GPU active'**
  String get gpusIdle;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Graphics cards'**
  String get gpusTitle;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Dedicated memory: {used} of {total}'**
  String gpuDedicatedOfTotal(String used, String total);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Dedicated memory: {used}'**
  String gpuDedicatedUsed(String used);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Shared memory: {used} of {total}'**
  String gpuSharedOfTotal(String used, String total);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Shared memory: {used}'**
  String gpuSharedUsed(String used);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Dedicated memory (VRAM) is on the graphics card. Shared memory is main memory the GPU uses when VRAM runs out or on integrated graphics – it is much slower.'**
  String get gpuMemoryHint;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'{used} of {total} VRAM'**
  String gpuVram(String used, String total);

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'This driver doesn\'t report GPU usage.'**
  String get gpuNoEngineData;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'3D'**
  String get gpuEngineGraphics;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Compute'**
  String get gpuEngineCompute;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get gpuEngineCopy;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get gpuEngineVideo;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Video decode'**
  String get gpuEngineVideoDecode;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Video encode'**
  String get gpuEngineVideoEncode;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Video processing'**
  String get gpuEngineVideoProcessing;

  /// Dashboard: GPU
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get gpuEngineOther;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get eventsTitle;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Notable moments in the time span shown: load spikes, programs that started or ended, and background work such as virus scans or updates. They are also marked in the charts. Click one to see what was busy then.'**
  String get eventsHint;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Nothing notable in this time span'**
  String get eventsNone;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 event} other{{count} events}}'**
  String eventsCount(int count);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'CPU at {percent} – mostly {process}'**
  String eventCpuSpike(String percent, String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'{drive} fully busy'**
  String eventDiskBusy(String drive);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Memory short – swapping to disk began'**
  String get eventSwapping;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'{process} started'**
  String eventProcessStarted(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'{process} ended'**
  String eventProcessEnded(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Virus scan ({process})'**
  String eventAntivirusScan(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'System update ({process})'**
  String eventSystemUpdate(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Search indexing ({process})'**
  String eventSearchIndexing(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Maintenance task ({process})'**
  String eventMaintenance(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'A program crashed – error report by {process}'**
  String eventCrashReport(String process);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Show this moment'**
  String get eventShowHint;

  /// No description provided for @settingsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTooltip;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyLocalHint.
  ///
  /// In en, this message translates to:
  /// **'Kept only on this computer and never sent anywhere.'**
  String get historyLocalHint;

  /// No description provided for @historyFullLabel.
  ///
  /// In en, this message translates to:
  /// **'Full detail for'**
  String get historyFullLabel;

  /// No description provided for @historyFullHelp.
  ///
  /// In en, this message translates to:
  /// **'Every sample, as shown live.'**
  String get historyFullHelp;

  /// No description provided for @historyDownsampledLabel.
  ///
  /// In en, this message translates to:
  /// **'Minute summaries for'**
  String get historyDownsampledLabel;

  /// No description provided for @historyDownsampledHelp.
  ///
  /// In en, this message translates to:
  /// **'Average and peak of each minute, so short spikes stay visible.'**
  String get historyDownsampledHelp;

  /// No description provided for @durationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String durationMinutes(int count);

  /// No description provided for @durationHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hour} other{{count} hours}}'**
  String durationHours(int count);

  /// No description provided for @durationDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String durationDays(int count);

  /// No description provided for @historyOptionRecommended.
  ///
  /// In en, this message translates to:
  /// **'{option} (recommended)'**
  String historyOptionRecommended(String option);

  /// No description provided for @historyOptionSize.
  ///
  /// In en, this message translates to:
  /// **'about {size}'**
  String historyOptionSize(String size);

  /// No description provided for @historyEstimate.
  ///
  /// In en, this message translates to:
  /// **'Expected size: about {size}'**
  String historyEstimate(String size);

  /// No description provided for @historyEstimateSame.
  ///
  /// In en, this message translates to:
  /// **'Current setting'**
  String get historyEstimateSame;

  /// No description provided for @historyEstimateMore.
  ///
  /// In en, this message translates to:
  /// **'{size} more than now'**
  String historyEstimateMore(String size);

  /// No description provided for @historyEstimateLess.
  ///
  /// In en, this message translates to:
  /// **'{size} less than now'**
  String historyEstimateLess(String size);

  /// No description provided for @historyEstimateHint.
  ///
  /// In en, this message translates to:
  /// **'Estimated for the current update interval; the real size can differ by about 20%.'**
  String get historyEstimateHint;

  /// No description provided for @historyCurrentSize.
  ///
  /// In en, this message translates to:
  /// **'Uses {size} on disk now'**
  String historyCurrentSize(String size);

  /// No description provided for @historyCurrentSizeLoading.
  ///
  /// In en, this message translates to:
  /// **'Measuring the space used…'**
  String get historyCurrentSizeLoading;

  /// No description provided for @historyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'History is not available: {error}'**
  String historyUnavailable(String error);

  /// No description provided for @historyDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete history'**
  String get historyDelete;

  /// No description provided for @historyDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete the stored history?'**
  String get historyDeleteTitle;

  /// No description provided for @historyDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Everything recorded so far is removed. Recording goes on.'**
  String get historyDeleteBody;

  /// No description provided for @timeRangeHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String timeRangeHours(int hours);

  /// No description provided for @timeRangeDays.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}'**
  String timeRangeDays(int days);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String hoursAgo(int hours);

  /// No description provided for @daysAgo.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day ago} other{{days} days ago}}'**
  String daysAgo(int days);

  /// No description provided for @chartAverage.
  ///
  /// In en, this message translates to:
  /// **'Average'**
  String get chartAverage;

  /// No description provided for @chartPeak.
  ///
  /// In en, this message translates to:
  /// **'Peak'**
  String get chartPeak;

  /// No description provided for @chartLegendHint.
  ///
  /// In en, this message translates to:
  /// **'From the stored history: the area is the average of each span, the line its highest value.'**
  String get chartLegendHint;

  /// No description provided for @tooltipAveragePeak.
  ///
  /// In en, this message translates to:
  /// **'{time}\nAverage {average}\nPeak {peak}'**
  String tooltipAveragePeak(String time, String average, String peak);

  /// No description provided for @historyLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get historyLoading;

  /// No description provided for @chartRangeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Time span'**
  String get chartRangeTooltip;

  /// No description provided for @navFileLocks.
  ///
  /// In en, this message translates to:
  /// **'Locked files'**
  String get navFileLocks;

  /// No description provided for @fileLocksTitle.
  ///
  /// In en, this message translates to:
  /// **'Who is using this file?'**
  String get fileLocksTitle;

  /// No description provided for @fileLocksIntro.
  ///
  /// In en, this message translates to:
  /// **'Finds the programs that keep a file or folder open, so it can\'t be deleted, moved or renamed.'**
  String get fileLocksIntro;

  /// No description provided for @fileLocksPathLabel.
  ///
  /// In en, this message translates to:
  /// **'File or folder'**
  String get fileLocksPathLabel;

  /// No description provided for @fileLocksPathHint.
  ///
  /// In en, this message translates to:
  /// **'Path, or drop a file onto this page'**
  String get fileLocksPathHint;

  /// No description provided for @fileLocksChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose file…'**
  String get fileLocksChooseFile;

  /// No description provided for @fileLocksChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose folder…'**
  String get fileLocksChooseFolder;

  /// No description provided for @fileLocksCheck.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get fileLocksCheck;

  /// No description provided for @fileLocksCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get fileLocksCheckAgain;

  /// No description provided for @fileLocksDropHere.
  ///
  /// In en, this message translates to:
  /// **'Drop to check who is using it'**
  String get fileLocksDropHere;

  /// No description provided for @fileLocksIdle.
  ///
  /// In en, this message translates to:
  /// **'Drop a file or folder onto this page, choose one, or enter its path.'**
  String get fileLocksIdle;

  /// No description provided for @fileLocksChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get fileLocksChecking;

  /// No description provided for @fileLocksNotFound.
  ///
  /// In en, this message translates to:
  /// **'This file or folder doesn\'t exist.'**
  String get fileLocksNotFound;

  /// No description provided for @fileLocksFree.
  ///
  /// In en, this message translates to:
  /// **'No program is using it.'**
  String get fileLocksFree;

  /// No description provided for @fileLocksFreeHint.
  ///
  /// In en, this message translates to:
  /// **'If it still can\'t be deleted, check whether it is read-only and whether you may change it.'**
  String get fileLocksFreeHint;

  /// No description provided for @fileLocksUsers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 program is using it} other{{count} programs are using it}}'**
  String fileLocksUsers(int count);

  /// No description provided for @fileUseOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get fileUseOpen;

  /// No description provided for @fileUseWorkingDirectory.
  ///
  /// In en, this message translates to:
  /// **'Working folder'**
  String get fileUseWorkingDirectory;

  /// No description provided for @fileUseExecutable.
  ///
  /// In en, this message translates to:
  /// **'Running program'**
  String get fileUseExecutable;

  /// No description provided for @fileUseMapped.
  ///
  /// In en, this message translates to:
  /// **'Loaded into memory'**
  String get fileUseMapped;

  /// No description provided for @fileLocksPid.
  ///
  /// In en, this message translates to:
  /// **'PID {pid}'**
  String fileLocksPid(int pid);

  /// No description provided for @fileLocksService.
  ///
  /// In en, this message translates to:
  /// **'Service {name}'**
  String fileLocksService(String name);

  /// No description provided for @fileLocksCritical.
  ///
  /// In en, this message translates to:
  /// **'System process – ending it stops the computer'**
  String get fileLocksCritical;

  /// No description provided for @fileLocksUnchecked.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 process of another user could not be checked; that needs administrator rights.} other{{count} processes of other users could not be checked; that needs administrator rights.}}'**
  String fileLocksUnchecked(int count);

  /// No description provided for @fileLocksUncheckedSome.
  ///
  /// In en, this message translates to:
  /// **'Some processes of other users could not be checked; that needs administrator rights.'**
  String get fileLocksUncheckedSome;

  /// No description provided for @fileLocksTruncated.
  ///
  /// In en, this message translates to:
  /// **'Only the first {count} files of the folder were checked.'**
  String fileLocksTruncated(int count);

  /// No description provided for @fileLocksFolderNote.
  ///
  /// In en, this message translates to:
  /// **'Windows reports open files only: a program whose working folder is inside isn\'t found.'**
  String get fileLocksFolderNote;

  /// No description provided for @fileLocksError.
  ///
  /// In en, this message translates to:
  /// **'The check failed: {error}'**
  String fileLocksError(String error);

  /// No description provided for @navStartup.
  ///
  /// In en, this message translates to:
  /// **'Startup'**
  String get navStartup;

  /// No description provided for @startupTitle.
  ///
  /// In en, this message translates to:
  /// **'Programs that start with the computer'**
  String get startupTitle;

  /// No description provided for @startupIntro.
  ///
  /// In en, this message translates to:
  /// **'They start when you sign in and can make starting up slower. Switching one off doesn\'t uninstall it – it only stops it from starting by itself.'**
  String get startupIntro;

  /// No description provided for @startupSummary.
  ///
  /// In en, this message translates to:
  /// **'{on} of {total} start automatically'**
  String startupSummary(int on, int total);

  /// No description provided for @startupEmpty.
  ///
  /// In en, this message translates to:
  /// **'No programs start with the computer.'**
  String get startupEmpty;

  /// No description provided for @startupLoading.
  ///
  /// In en, this message translates to:
  /// **'Looking for startup programs…'**
  String get startupLoading;

  /// No description provided for @startupScopeUser.
  ///
  /// In en, this message translates to:
  /// **'Only you'**
  String get startupScopeUser;

  /// No description provided for @startupScopeAll.
  ///
  /// In en, this message translates to:
  /// **'All users'**
  String get startupScopeAll;

  /// No description provided for @startupRunning.
  ///
  /// In en, this message translates to:
  /// **'Running now · {memory}'**
  String startupRunning(String memory);

  /// No description provided for @startupNeedsAdmin.
  ///
  /// In en, this message translates to:
  /// **'Changing it needs administrator rights'**
  String get startupNeedsAdmin;

  /// No description provided for @startupSwitchLabel.
  ///
  /// In en, this message translates to:
  /// **'Start {name} automatically'**
  String startupSwitchLabel(String name);

  /// No description provided for @startupResultOn.
  ///
  /// In en, this message translates to:
  /// **'{name} now starts with the computer.'**
  String startupResultOn(String name);

  /// No description provided for @startupResultOff.
  ///
  /// In en, this message translates to:
  /// **'{name} no longer starts by itself.'**
  String startupResultOff(String name);

  /// No description provided for @startupResultGone.
  ///
  /// In en, this message translates to:
  /// **'{name} is no longer in the startup list.'**
  String startupResultGone(String name);

  /// No description provided for @startupResultDenied.
  ///
  /// In en, this message translates to:
  /// **'Changing {name} needs administrator rights.'**
  String startupResultDenied(String name);

  /// No description provided for @startupResultFailed.
  ///
  /// In en, this message translates to:
  /// **'{name} could not be changed: {error}'**
  String startupResultFailed(String name, String error);

  /// No description provided for @startupCopyCommand.
  ///
  /// In en, this message translates to:
  /// **'Copy command'**
  String get startupCopyCommand;

  /// No description provided for @startupCommandCopied.
  ///
  /// In en, this message translates to:
  /// **'Command copied.'**
  String get startupCommandCopied;

  /// No description provided for @startupRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get startupRefresh;

  /// No description provided for @navConnectionsShort.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get navConnectionsShort;

  /// No description provided for @navFileLocksShort.
  ///
  /// In en, this message translates to:
  /// **'Locked?'**
  String get navFileLocksShort;

  /// No description provided for @startupTabPrograms.
  ///
  /// In en, this message translates to:
  /// **'Programs'**
  String get startupTabPrograms;

  /// No description provided for @startupTabServices.
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get startupTabServices;

  /// No description provided for @servicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Background services'**
  String get servicesTitle;

  /// No description provided for @servicesIntro.
  ///
  /// In en, this message translates to:
  /// **'Services run in the background without a window, many of them for the system itself. Stopping one can make other things stop working.'**
  String get servicesIntro;

  /// No description provided for @servicesLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading the services…'**
  String get servicesLoading;

  /// No description provided for @servicesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Services can\'t be read here: {reason}'**
  String servicesUnavailable(String reason);

  /// No description provided for @servicesSearch.
  ///
  /// In en, this message translates to:
  /// **'Search services'**
  String get servicesSearch;

  /// No description provided for @servicesFilterRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get servicesFilterRunning;

  /// No description provided for @servicesFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get servicesFilterAll;

  /// No description provided for @servicesCount.
  ///
  /// In en, this message translates to:
  /// **'{shown} of {total} services'**
  String servicesCount(int shown, int total);

  /// No description provided for @servicesNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No service matches.'**
  String get servicesNoMatch;

  /// No description provided for @serviceRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get serviceRunning;

  /// No description provided for @serviceStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get serviceStopped;

  /// No description provided for @serviceStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get serviceStarting;

  /// No description provided for @serviceStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping…'**
  String get serviceStopping;

  /// No description provided for @servicePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get servicePaused;

  /// No description provided for @serviceFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get serviceFailed;

  /// No description provided for @serviceOther.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get serviceOther;

  /// No description provided for @serviceStartAutomatic.
  ///
  /// In en, this message translates to:
  /// **'Starts automatically'**
  String get serviceStartAutomatic;

  /// No description provided for @serviceStartDelayed.
  ///
  /// In en, this message translates to:
  /// **'Starts automatically, delayed'**
  String get serviceStartDelayed;

  /// No description provided for @serviceStartManual.
  ///
  /// In en, this message translates to:
  /// **'Starts when needed'**
  String get serviceStartManual;

  /// No description provided for @serviceStartDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get serviceStartDisabled;

  /// No description provided for @serviceUserService.
  ///
  /// In en, this message translates to:
  /// **'Your session'**
  String get serviceUserService;

  /// No description provided for @serviceStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get serviceStart;

  /// No description provided for @serviceStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get serviceStop;

  /// No description provided for @serviceRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart'**
  String get serviceRestart;

  /// No description provided for @serviceCopyName.
  ///
  /// In en, this message translates to:
  /// **'Copy service name'**
  String get serviceCopyName;

  /// No description provided for @serviceNameCopied.
  ///
  /// In en, this message translates to:
  /// **'Service name copied.'**
  String get serviceNameCopied;

  /// No description provided for @serviceConfirmStopTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop {name}?'**
  String serviceConfirmStopTitle(String name);

  /// No description provided for @serviceConfirmRestartTitle.
  ///
  /// In en, this message translates to:
  /// **'Restart {name}?'**
  String serviceConfirmRestartTitle(String name);

  /// No description provided for @serviceConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Programs and parts of the system that use this service may stop working until it runs again.'**
  String get serviceConfirmBody;

  /// No description provided for @serviceResultStarted.
  ///
  /// In en, this message translates to:
  /// **'{name} is starting.'**
  String serviceResultStarted(String name);

  /// No description provided for @serviceResultStopped.
  ///
  /// In en, this message translates to:
  /// **'{name} is stopping.'**
  String serviceResultStopped(String name);

  /// No description provided for @serviceResultRestarted.
  ///
  /// In en, this message translates to:
  /// **'{name} is restarting.'**
  String serviceResultRestarted(String name);

  /// No description provided for @serviceResultGone.
  ///
  /// In en, this message translates to:
  /// **'{name} no longer exists.'**
  String serviceResultGone(String name);

  /// No description provided for @serviceResultDenied.
  ///
  /// In en, this message translates to:
  /// **'Starting or stopping {name} needs administrator rights.'**
  String serviceResultDenied(String name);

  /// No description provided for @serviceResultFailed.
  ///
  /// In en, this message translates to:
  /// **'{name} could not be changed: {error}'**
  String serviceResultFailed(String name, String error);

  /// No description provided for @servicesNeedAdmin.
  ///
  /// In en, this message translates to:
  /// **'Starting and stopping services needs administrator rights.'**
  String get servicesNeedAdmin;

  /// No description provided for @navStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get navStorage;

  /// No description provided for @navMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get navMore;

  /// No description provided for @storageTitle.
  ///
  /// In en, this message translates to:
  /// **'What takes up space?'**
  String get storageTitle;

  /// No description provided for @storageIntro.
  ///
  /// In en, this message translates to:
  /// **'Reads the folders once, when you start it, at low priority – so the computer stays responsive meanwhile. Nothing is changed or deleted.'**
  String get storageIntro;

  /// No description provided for @storageVolumeFree.
  ///
  /// In en, this message translates to:
  /// **'{free} free of {total}'**
  String storageVolumeFree(String free, String total);

  /// No description provided for @storageAnalyze.
  ///
  /// In en, this message translates to:
  /// **'Analyse'**
  String get storageAnalyze;

  /// No description provided for @storageChooseFolder.
  ///
  /// In en, this message translates to:
  /// **'Analyse a folder…'**
  String get storageChooseFolder;

  /// No description provided for @storageScanning.
  ///
  /// In en, this message translates to:
  /// **'Reading folders… {files} files, {size}'**
  String storageScanning(String files, String size);

  /// No description provided for @storageCancel.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get storageCancel;

  /// No description provided for @storageCancelled.
  ///
  /// In en, this message translates to:
  /// **'Stopped early – the sizes are incomplete.'**
  String get storageCancelled;

  /// No description provided for @storageSummary.
  ///
  /// In en, this message translates to:
  /// **'{size} in {files} files · read in {duration}'**
  String storageSummary(String size, String files, String duration);

  /// No description provided for @storageUnreadable.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 folder could not be read (no permission).} other{{count} folders could not be read (no permission).}}'**
  String storageUnreadable(int count);

  /// No description provided for @storageFilesHere.
  ///
  /// In en, this message translates to:
  /// **'Files in this folder'**
  String get storageFilesHere;

  /// No description provided for @storageFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String storageFileCount(int count);

  /// No description provided for @storageEmptyFolder.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty.'**
  String get storageEmptyFolder;

  /// No description provided for @storageTabFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get storageTabFolders;

  /// No description provided for @storageTabLargest.
  ///
  /// In en, this message translates to:
  /// **'Largest files'**
  String get storageTabLargest;

  /// No description provided for @storageUp.
  ///
  /// In en, this message translates to:
  /// **'Up one level'**
  String get storageUp;

  /// No description provided for @storageOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open in file manager'**
  String get storageOpenFolder;

  /// No description provided for @storageNotFound.
  ///
  /// In en, this message translates to:
  /// **'This folder doesn\'t exist.'**
  String get storageNotFound;

  /// No description provided for @storageNotAFolder.
  ///
  /// In en, this message translates to:
  /// **'That is a file, not a folder.'**
  String get storageNotAFolder;

  /// No description provided for @storageFailed.
  ///
  /// In en, this message translates to:
  /// **'The analysis failed: {error}'**
  String storageFailed(String error);

  /// No description provided for @storageStale.
  ///
  /// In en, this message translates to:
  /// **'The result is no longer available. Analyse again.'**
  String get storageStale;

  /// No description provided for @storageNoVolumes.
  ///
  /// In en, this message translates to:
  /// **'No drives found. Analyse a folder instead.'**
  String get storageNoVolumes;

  /// No description provided for @storageNewScan.
  ///
  /// In en, this message translates to:
  /// **'Analyse something else'**
  String get storageNewScan;

  /// No description provided for @storageShare.
  ///
  /// In en, this message translates to:
  /// **'{percent} of this folder'**
  String storageShare(String percent);

  /// No description provided for @durationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count} s'**
  String durationSeconds(int count);

  /// No description provided for @capTitle.
  ///
  /// In en, this message translates to:
  /// **'What works on this computer'**
  String get capTitle;

  /// No description provided for @capIntro.
  ///
  /// In en, this message translates to:
  /// **'Checked live on this computer. Some features need more rights, others the optional background service.'**
  String get capIntro;

  /// No description provided for @capRunningElevated.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Running as administrator} other{Running as root}}'**
  String capRunningElevated(String os);

  /// No description provided for @capRunningStandard.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Running without administrator rights} other{Running without root rights}}'**
  String capRunningStandard(String os);

  /// No description provided for @capElevateHint.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Start the app as administrator (right-click, then “Run as administrator”) to unlock the features that need it.} other{Root rights unlock the features that need them. Running the whole app as root is not recommended.}}'**
  String capElevateHint(String os);

  /// No description provided for @capSummary.
  ///
  /// In en, this message translates to:
  /// **'{available} available · {partial} partly · {missing} not available'**
  String capSummary(int available, int partial, int missing);

  /// No description provided for @capCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get capCheckAgain;

  /// No description provided for @capAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get capAvailable;

  /// No description provided for @capPartial.
  ///
  /// In en, this message translates to:
  /// **'Partly'**
  String get capPartial;

  /// No description provided for @capMissing.
  ///
  /// In en, this message translates to:
  /// **'Not available'**
  String get capMissing;

  /// No description provided for @capReasonNeedsAdmin.
  ///
  /// In en, this message translates to:
  /// **'Needs {os, select, windows{administrator} other{root}} rights.'**
  String capReasonNeedsAdmin(String os);

  /// No description provided for @capReasonSomeNeedAdmin.
  ///
  /// In en, this message translates to:
  /// **'Some items need {os, select, windows{administrator} other{root}} rights.'**
  String capReasonSomeNeedAdmin(String os);

  /// No description provided for @capReasonOwnProcessesOnly.
  ///
  /// In en, this message translates to:
  /// **'Only for your own processes; other users\' processes need root rights.'**
  String get capReasonOwnProcessesOnly;

  /// No description provided for @capReasonUserServicesOnly.
  ///
  /// In en, this message translates to:
  /// **'Only your own user services; system services need root rights.'**
  String get capReasonUserServicesOnly;

  /// No description provided for @capReasonDriverDependent.
  ///
  /// In en, this message translates to:
  /// **'Depends on the graphics driver; not every driver reports usage per process.'**
  String get capReasonDriverDependent;

  /// No description provided for @capReasonNoGpu.
  ///
  /// In en, this message translates to:
  /// **'No supported graphics card found.'**
  String get capReasonNoGpu;

  /// No description provided for @capReasonNoServiceManager.
  ///
  /// In en, this message translates to:
  /// **'No service manager found on this system.'**
  String get capReasonNoServiceManager;

  /// No description provided for @capReasonNeedsService.
  ///
  /// In en, this message translates to:
  /// **'Needs the optional background service, which isn\'t installed.'**
  String get capReasonNeedsService;

  /// No description provided for @capSystemTotals.
  ///
  /// In en, this message translates to:
  /// **'CPU, memory and swap totals'**
  String get capSystemTotals;

  /// No description provided for @capProcessList.
  ///
  /// In en, this message translates to:
  /// **'Process list with CPU and memory'**
  String get capProcessList;

  /// No description provided for @capOtherProcessDetails.
  ///
  /// In en, this message translates to:
  /// **'Path and command line of other users\' processes'**
  String get capOtherProcessDetails;

  /// No description provided for @capDiskIoPerProcess.
  ///
  /// In en, this message translates to:
  /// **'Disk reads and writes per process'**
  String get capDiskIoPerProcess;

  /// No description provided for @capConnectionsPerProcess.
  ///
  /// In en, this message translates to:
  /// **'Network connections per process'**
  String get capConnectionsPerProcess;

  /// No description provided for @capFileLocks.
  ///
  /// In en, this message translates to:
  /// **'Which program is using a file'**
  String get capFileLocks;

  /// No description provided for @capGpuPerProcess.
  ///
  /// In en, this message translates to:
  /// **'GPU usage per process'**
  String get capGpuPerProcess;

  /// No description provided for @capEndOtherProcesses.
  ///
  /// In en, this message translates to:
  /// **'End other users\' processes'**
  String get capEndOtherProcesses;

  /// No description provided for @capServicesView.
  ///
  /// In en, this message translates to:
  /// **'View services'**
  String get capServicesView;

  /// No description provided for @capServicesControl.
  ///
  /// In en, this message translates to:
  /// **'Start and stop services'**
  String get capServicesControl;

  /// No description provided for @capStartupChange.
  ///
  /// In en, this message translates to:
  /// **'Switch startup programs on and off'**
  String get capStartupChange;

  /// No description provided for @capStorageScan.
  ///
  /// In en, this message translates to:
  /// **'Storage analysis (reads the folders)'**
  String get capStorageScan;

  /// No description provided for @capStorageFast.
  ///
  /// In en, this message translates to:
  /// **'Fast storage analysis and space history'**
  String get capStorageFast;

  /// No description provided for @capFileLevelIo.
  ///
  /// In en, this message translates to:
  /// **'Which file is being read or written'**
  String get capFileLevelIo;

  /// No description provided for @capBandwidthPerProcess.
  ///
  /// In en, this message translates to:
  /// **'Bandwidth per process'**
  String get capBandwidthPerProcess;

  /// No description provided for @capBackgroundHistory.
  ///
  /// In en, this message translates to:
  /// **'Record history while the app is closed'**
  String get capBackgroundHistory;

  /// No description provided for @capFileChangesAnytime.
  ///
  /// In en, this message translates to:
  /// **'Notice big new files on whole drives, also while the app is closed'**
  String get capFileChangesAnytime;

  /// No description provided for @capRemoteAccess.
  ///
  /// In en, this message translates to:
  /// **'Remote access from a phone'**
  String get capRemoteAccess;

  /// No description provided for @capTitleShort.
  ///
  /// In en, this message translates to:
  /// **'This computer'**
  String get capTitleShort;

  /// No description provided for @storageTabChanges.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get storageTabChanges;

  /// No description provided for @storageChangesSince.
  ///
  /// In en, this message translates to:
  /// **'Since {date}: {delta}'**
  String storageChangesSince(String date, String delta);

  /// No description provided for @storageChangesTotals.
  ///
  /// In en, this message translates to:
  /// **'{before} then, {after} now'**
  String storageChangesTotals(String before, String after);

  /// No description provided for @storageChangesFirst.
  ///
  /// In en, this message translates to:
  /// **'This first analysis of the folder is now remembered. Analyse it again later – in a few days, say – to see which folders grew and where caches filled up.'**
  String get storageChangesFirst;

  /// No description provided for @storageChangesNone.
  ///
  /// In en, this message translates to:
  /// **'No folder changed by more than {size} since then.'**
  String storageChangesNone(String size);

  /// No description provided for @storageChangesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Earlier analyses are kept with the history, which is not available.'**
  String get storageChangesUnavailable;

  /// No description provided for @storageChangesPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Only folder paths and sizes are kept, on this computer; deleting the history deletes them too.'**
  String get storageChangesPrivacy;

  /// No description provided for @storageChangeNew.
  ///
  /// In en, this message translates to:
  /// **'new'**
  String get storageChangeNew;

  /// No description provided for @storageChangeGone.
  ///
  /// In en, this message translates to:
  /// **'gone'**
  String get storageChangeGone;

  /// No description provided for @storageChangeCache.
  ///
  /// In en, this message translates to:
  /// **'cache'**
  String get storageChangeCache;

  /// No description provided for @storageChangeCacheHint.
  ///
  /// In en, this message translates to:
  /// **'A cache or temporary folder: programs fill it on their own, and it can usually be cleaned up.'**
  String get storageChangeCacheHint;

  /// No description provided for @storageTabCleanup.
  ///
  /// In en, this message translates to:
  /// **'Clean up'**
  String get storageTabCleanup;

  /// No description provided for @cleanupIntro.
  ///
  /// In en, this message translates to:
  /// **'Suggestions only – nothing is removed until you choose it, and everything goes to the recycle bin first.'**
  String get cleanupIntro;

  /// No description provided for @cleanupTotal.
  ///
  /// In en, this message translates to:
  /// **'Up to {size} can be freed here'**
  String cleanupTotal(String size);

  /// No description provided for @cleanupNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing to clean up found in this folder.'**
  String get cleanupNothing;

  /// No description provided for @cleanupBrowserCache.
  ///
  /// In en, this message translates to:
  /// **'{name} cache'**
  String cleanupBrowserCache(String name);

  /// No description provided for @cleanupBrowserCacheWhat.
  ///
  /// In en, this message translates to:
  /// **'Copies of web pages and images the browser keeps to load sites faster.'**
  String get cleanupBrowserCacheWhat;

  /// No description provided for @cleanupBrowserCacheAfter.
  ///
  /// In en, this message translates to:
  /// **'The browser downloads them again, so the first page loads are a bit slower. Close the browser first, otherwise files in use stay.'**
  String get cleanupBrowserCacheAfter;

  /// No description provided for @cleanupThumbnails.
  ///
  /// In en, this message translates to:
  /// **'Thumbnail cache'**
  String get cleanupThumbnails;

  /// No description provided for @cleanupThumbnailsWhat.
  ///
  /// In en, this message translates to:
  /// **'Small preview images of your pictures and videos.'**
  String get cleanupThumbnailsWhat;

  /// No description provided for @cleanupThumbnailsAfter.
  ///
  /// In en, this message translates to:
  /// **'They are created again when you open a folder.'**
  String get cleanupThumbnailsAfter;

  /// No description provided for @cleanupPackageCache.
  ///
  /// In en, this message translates to:
  /// **'{name} download cache'**
  String cleanupPackageCache(String name);

  /// No description provided for @cleanupPackageCacheWhat.
  ///
  /// In en, this message translates to:
  /// **'Packages a developer tool downloaded once and keeps in case they\'re needed again.'**
  String get cleanupPackageCacheWhat;

  /// No description provided for @cleanupPackageCacheAfter.
  ///
  /// In en, this message translates to:
  /// **'They are downloaded again when a project needs them.'**
  String get cleanupPackageCacheAfter;

  /// No description provided for @cleanupTemp.
  ///
  /// In en, this message translates to:
  /// **'Temporary files'**
  String get cleanupTemp;

  /// No description provided for @cleanupTempWhat.
  ///
  /// In en, this message translates to:
  /// **'Files programs created for short-term use and left behind more than a day ago.'**
  String get cleanupTempWhat;

  /// No description provided for @cleanupTempAfter.
  ///
  /// In en, this message translates to:
  /// **'Nothing is lost. Newer files and files still in use are skipped.'**
  String get cleanupTempAfter;

  /// No description provided for @cleanupCrashDumps.
  ///
  /// In en, this message translates to:
  /// **'Crash reports'**
  String get cleanupCrashDumps;

  /// No description provided for @cleanupCrashDumpsWhat.
  ///
  /// In en, this message translates to:
  /// **'Memory dumps and reports written when programs crashed.'**
  String get cleanupCrashDumpsWhat;

  /// No description provided for @cleanupCrashDumpsAfter.
  ///
  /// In en, this message translates to:
  /// **'They are only needed to analyse those crashes.'**
  String get cleanupCrashDumpsAfter;

  /// No description provided for @cleanupWindowsUpdate.
  ///
  /// In en, this message translates to:
  /// **'Windows Update downloads'**
  String get cleanupWindowsUpdate;

  /// No description provided for @cleanupWindowsUpdateWhat.
  ///
  /// In en, this message translates to:
  /// **'Update files Windows has already installed.'**
  String get cleanupWindowsUpdateWhat;

  /// No description provided for @cleanupWindowsUpdateAfter.
  ///
  /// In en, this message translates to:
  /// **'Windows downloads them again if it needs them.'**
  String get cleanupWindowsUpdateAfter;

  /// No description provided for @cleanupRecycleBin.
  ///
  /// In en, this message translates to:
  /// **'Recycle bin'**
  String get cleanupRecycleBin;

  /// No description provided for @cleanupRecycleBinWhat.
  ///
  /// In en, this message translates to:
  /// **'Files you deleted earlier.'**
  String get cleanupRecycleBinWhat;

  /// No description provided for @cleanupRecycleBinAfter.
  ///
  /// In en, this message translates to:
  /// **'Emptying it removes them for good – this can\'t be undone.'**
  String get cleanupRecycleBinAfter;

  /// No description provided for @cleanupBuildFolder.
  ///
  /// In en, this message translates to:
  /// **'Build output of “{name}”'**
  String cleanupBuildFolder(String name);

  /// No description provided for @cleanupBuildFolderWhat.
  ///
  /// In en, this message translates to:
  /// **'The {folder} folder of a project that hasn\'t changed for {days} days.'**
  String cleanupBuildFolderWhat(String folder, int days);

  /// No description provided for @cleanupBuildFolderAfter.
  ///
  /// In en, this message translates to:
  /// **'The next build of the project creates it again and takes longer.'**
  String get cleanupBuildFolderAfter;

  /// No description provided for @cleanupMove.
  ///
  /// In en, this message translates to:
  /// **'Move to recycle bin'**
  String get cleanupMove;

  /// No description provided for @cleanupEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty recycle bin'**
  String get cleanupEmpty;

  /// No description provided for @cleanupNeedsAdmin.
  ///
  /// In en, this message translates to:
  /// **'Needs administrator rights.'**
  String get cleanupNeedsAdmin;

  /// No description provided for @cleanupConfirmMove.
  ///
  /// In en, this message translates to:
  /// **'Move to the recycle bin?'**
  String get cleanupConfirmMove;

  /// No description provided for @cleanupConfirmMoveBody.
  ///
  /// In en, this message translates to:
  /// **'{what} ({size}). You can restore it from the recycle bin.'**
  String cleanupConfirmMoveBody(String what, String size);

  /// No description provided for @cleanupConfirmEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty the recycle bin?'**
  String get cleanupConfirmEmpty;

  /// No description provided for @cleanupConfirmEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'{size} are removed for good. This can\'t be undone.'**
  String cleanupConfirmEmptyBody(String size);

  /// No description provided for @cleanupDone.
  ///
  /// In en, this message translates to:
  /// **'Moved to the recycle bin. Empty it to free the space.'**
  String get cleanupDone;

  /// No description provided for @cleanupEmptied.
  ///
  /// In en, this message translates to:
  /// **'Recycle bin emptied.'**
  String get cleanupEmptied;

  /// No description provided for @cleanupPartly.
  ///
  /// In en, this message translates to:
  /// **'{moved} moved; {failed} are in use and stayed.'**
  String cleanupPartly(int moved, int failed);

  /// No description provided for @cleanupGone.
  ///
  /// In en, this message translates to:
  /// **'Already gone.'**
  String get cleanupGone;

  /// No description provided for @cleanupDenied.
  ///
  /// In en, this message translates to:
  /// **'Not allowed – this needs more rights.'**
  String get cleanupDenied;

  /// No description provided for @cleanupOutdated.
  ///
  /// In en, this message translates to:
  /// **'This result is no longer current – analyse again.'**
  String get cleanupOutdated;

  /// No description provided for @cleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t clean this up.'**
  String get cleanupFailed;

  /// No description provided for @capReasonServiceStopped.
  ///
  /// In en, this message translates to:
  /// **'The background service is installed but not running.'**
  String get capReasonServiceStopped;

  /// No description provided for @capReasonPlanned.
  ///
  /// In en, this message translates to:
  /// **'Planned for a later version of the background service.'**
  String get capReasonPlanned;

  /// No description provided for @agentTitle.
  ///
  /// In en, this message translates to:
  /// **'Background service'**
  String get agentTitle;

  /// No description provided for @agentExplain.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Records the system history while the app is closed, and notices big new files on whole drives and counts each app\'s network traffic, so you can look back at what happened. It runs in the background with administrator rights at low priority; installing asks for them once.} other{Records the system history while the app is closed, and notices big new files on whole drives and counts each app\'s network traffic, so you can look back at what happened. It runs in the background with root rights at low priority; installing asks for them once.}}'**
  String agentExplain(String os);

  /// No description provided for @agentRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get agentRunning;

  /// No description provided for @agentStopped.
  ///
  /// In en, this message translates to:
  /// **'Installed, but not running'**
  String get agentStopped;

  /// No description provided for @agentNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get agentNotInstalled;

  /// No description provided for @agentInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get agentInstall;

  /// No description provided for @agentReinstall.
  ///
  /// In en, this message translates to:
  /// **'Start again'**
  String get agentReinstall;

  /// No description provided for @agentRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get agentRemove;

  /// No description provided for @agentNotBundled.
  ///
  /// In en, this message translates to:
  /// **'This build doesn\'t include the background service.'**
  String get agentNotBundled;

  /// No description provided for @agentDeclined.
  ///
  /// In en, this message translates to:
  /// **'Nothing changed – the request for more rights was declined.'**
  String get agentDeclined;

  /// No description provided for @agentFailed.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work: {message}'**
  String agentFailed(String message);

  /// No description provided for @agentRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove the background service?'**
  String get agentRemoveTitle;

  /// No description provided for @agentRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'It stops, and the history it recorded is deleted. The history the app records while it\'s open stays.'**
  String get agentRemoveBody;

  /// A zoomed-into time span.
  ///
  /// In en, this message translates to:
  /// **'{from} – {to}'**
  String zoomedTo(String from, String to);

  /// No description provided for @zoomedStatus.
  ///
  /// In en, this message translates to:
  /// **'Zoomed in: {span}'**
  String zoomedStatus(String span);

  /// Button that leaves the zoom and shows the whole chosen time span.
  ///
  /// In en, this message translates to:
  /// **'Whole span'**
  String get zoomReset;

  /// Stat tile: active time of the busiest drive.
  ///
  /// In en, this message translates to:
  /// **'Disk'**
  String get disk;

  /// Heading of the narrow panel with small live charts beside the pages.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get livePanelTitle;

  /// No description provided for @livePanelHide.
  ///
  /// In en, this message translates to:
  /// **'Hide the live panel'**
  String get livePanelHide;

  /// No description provided for @livePanelShow.
  ///
  /// In en, this message translates to:
  /// **'Show the live panel'**
  String get livePanelShow;

  /// No description provided for @appearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceTitle;

  /// No description provided for @appearanceHint.
  ///
  /// In en, this message translates to:
  /// **'Applied right away. “System” follows the light or dark setting of your computer.'**
  String get appearanceHint;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeToDark.
  ///
  /// In en, this message translates to:
  /// **'Switch to dark mode'**
  String get themeToDark;

  /// No description provided for @themeToLight.
  ///
  /// In en, this message translates to:
  /// **'Switch to light mode'**
  String get themeToLight;

  /// Dashboard: chart title
  ///
  /// In en, this message translates to:
  /// **'Swap in use'**
  String get swapChartTitle;

  /// Dashboard: chart title (Windows)
  ///
  /// In en, this message translates to:
  /// **'Page file in use'**
  String get pageFileChartTitle;

  /// Dashboard: chart tooltip
  ///
  /// In en, this message translates to:
  /// **'How much memory is moved out to the swap space on disk, over time. Click a moment to see whose memory it is.'**
  String get swapChartHint;

  /// Dashboard: chart tooltip (Windows)
  ///
  /// In en, this message translates to:
  /// **'How much of the page file on disk is in use, over time. Click a moment to see which programs have memory outside RAM.'**
  String get pageFileChartHint;

  /// Dashboard: swap chart hover value
  ///
  /// In en, this message translates to:
  /// **'{used} of {total}'**
  String swapTooltip(String used, String total);

  /// Process list column: memory in swap
  ///
  /// In en, this message translates to:
  /// **'Swap'**
  String get columnSwap;

  /// Process list column (Windows): private memory outside the working set
  ///
  /// In en, this message translates to:
  /// **'Not in RAM'**
  String get columnNotInRam;

  /// Tooltip of the swap column
  ///
  /// In en, this message translates to:
  /// **'Memory of the process that is in the swap space on disk.'**
  String get swapColumnHint;

  /// Tooltip of the not-in-RAM column (Windows)
  ///
  /// In en, this message translates to:
  /// **'Private memory of the program that is not in RAM: moved to the page file, compressed, or reserved but never used. Windows doesn\'t say how much of it is in the page file, so this is the most it can be.'**
  String get notInRamHint;

  /// Top processes: no process has memory in swap
  ///
  /// In en, this message translates to:
  /// **'Nothing swapped out'**
  String get noSwappedProcesses;

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Swap grew by {amount}'**
  String eventSwapGrew(String amount);

  /// Dashboard: events
  ///
  /// In en, this message translates to:
  /// **'Swap grew by {amount} – most from {process} (+{processAmount})'**
  String eventSwapGrewBy(String amount, String process, String processAmount);

  /// Process menu
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get actionDetails;

  /// Process menu: search the web for the program name
  ///
  /// In en, this message translates to:
  /// **'Search the web'**
  String get actionLookUp;

  /// Process details: header
  ///
  /// In en, this message translates to:
  /// **'PID {pid}'**
  String detailsPid(String pid);

  /// Process details: state
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get stateRunning;

  /// Process details: state
  ///
  /// In en, this message translates to:
  /// **'Suspended'**
  String get stateSuspended;

  /// Process details: state (Linux zombie)
  ///
  /// In en, this message translates to:
  /// **'Ended, not yet cleaned up'**
  String get stateZombie;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'This process has ended.'**
  String get detailsEnded;

  /// Process details: value still loading
  ///
  /// In en, this message translates to:
  /// **'Reading…'**
  String get detailsLoading;

  /// Process details: value the system doesn't reveal
  ///
  /// In en, this message translates to:
  /// **'Not readable'**
  String get detailsNotReadable;

  /// Process details: tooltip
  ///
  /// In en, this message translates to:
  /// **'The system only shows this for your own processes, or with administrator rights.'**
  String get detailsNotReadableHint;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Program file'**
  String get detailsPath;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Command line'**
  String get detailsCommandLine;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Working folder'**
  String get detailsWorkingDir;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get detailsUser;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Started'**
  String get detailsStarted;

  /// Process details: parent process
  ///
  /// In en, this message translates to:
  /// **'Started by'**
  String get detailsParent;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'{name} (PID {pid})'**
  String detailsParentValue(String name, String pid);

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get detailsThreads;

  /// Process details (Windows)
  ///
  /// In en, this message translates to:
  /// **'Handles'**
  String get detailsHandles;

  /// Process details (Linux)
  ///
  /// In en, this message translates to:
  /// **'Open files'**
  String get detailsOpenFiles;

  /// Process details (Windows)
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get detailsDescription;

  /// Process details (Windows)
  ///
  /// In en, this message translates to:
  /// **'Company'**
  String get detailsCompany;

  /// Process details (Windows)
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get detailsVersion;

  /// Process details (Windows)
  ///
  /// In en, this message translates to:
  /// **'Signature'**
  String get detailsSignature;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Signed by {signer}'**
  String signatureValid(String signer);

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Signed'**
  String get signatureValidNoName;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Not signed'**
  String get signatureUnsigned;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Signature not valid'**
  String get signatureInvalid;

  /// Process details: tooltip
  ///
  /// In en, this message translates to:
  /// **'Checked by Windows, without going online. A valid signature says who published the program and that the file hasn\'t been changed since. Many harmless programs are not signed.'**
  String get signatureHint;

  /// Process details: history charts
  ///
  /// In en, this message translates to:
  /// **'Last {minutes} min'**
  String detailsHistory(String minutes);

  /// Process details: current value
  ///
  /// In en, this message translates to:
  /// **'Now: {value}'**
  String detailsNow(String value);

  /// Process details: snack bar
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get detailsCopied;

  /// Process details: tooltip of the clickable working folder
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get detailsOpenFolder;

  /// Tooltip of copy buttons
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Suspend'**
  String get actionSuspend;

  /// Process details
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get actionResume;

  /// Process details: tooltip
  ///
  /// In en, this message translates to:
  /// **'Pauses the program: it keeps its memory and open files and continues where it stopped when resumed. While paused it doesn\'t respond.'**
  String get suspendHint;

  /// Snack bar
  ///
  /// In en, this message translates to:
  /// **'{name} is suspended.'**
  String resultSuspended(String name);

  /// Snack bar
  ///
  /// In en, this message translates to:
  /// **'{name} runs again.'**
  String resultResumed(String name);

  /// Process details: affinity
  ///
  /// In en, this message translates to:
  /// **'CPU cores…'**
  String get actionAffinity;

  /// Affinity dialog
  ///
  /// In en, this message translates to:
  /// **'Cores {name} may use'**
  String affinityTitle(String name);

  /// Affinity dialog
  ///
  /// In en, this message translates to:
  /// **'Fewer cores for this program leave more for others. The system forgets this when the program restarts.'**
  String get affinityHint;

  /// Affinity dialog
  ///
  /// In en, this message translates to:
  /// **'All cores'**
  String get affinityAll;

  /// Affinity dialog
  ///
  /// In en, this message translates to:
  /// **'Core {n}'**
  String affinityCore(String n);

  /// Affinity dialog
  ///
  /// In en, this message translates to:
  /// **'Choose at least one core.'**
  String get affinityNone;

  /// Snack bar
  ///
  /// In en, this message translates to:
  /// **'The cores of {name} can\'t be read.'**
  String affinityUnreadable(String name);

  /// Snack bar
  ///
  /// In en, this message translates to:
  /// **'{name} now uses {count} of {total} cores.'**
  String resultAffinitySet(String name, String count, String total);

  /// Dialog button
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// Process details: section
  ///
  /// In en, this message translates to:
  /// **'CPU cores'**
  String get detailsCores;

  /// Process details: CPU use as a number of cores
  ///
  /// In en, this message translates to:
  /// **'≈ {busy} of {total} cores busy'**
  String coresBusy(String busy, String total);

  /// Process details: tooltip
  ///
  /// In en, this message translates to:
  /// **'Each square is a logical core: the fuller it is, the more of it this process used in the last second. Faded cores are not allowed for it (see CPU cores…).'**
  String get coresActivityHint;

  /// Process details: note when the cores a process ran on are unknown
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Windows tells which cores a process runs on only with administrator rights; shown are the cores it may use.} macos{macOS doesn\'t tell which cores a process runs on; shown are the cores it may use.} other{For another user\'s process, Linux tells which cores it runs on only with root rights; shown are the cores it may use.}}'**
  String coresUnknownHint(String os);

  /// Process details: tooltip of one core
  ///
  /// In en, this message translates to:
  /// **'Core {n}: {percent}'**
  String coreUse(String n, String percent);

  /// Process details: tooltip of one core (Windows)
  ///
  /// In en, this message translates to:
  /// **'Core {n}: allowed'**
  String coreAllowed(String n);

  /// Process details: tooltip of one core
  ///
  /// In en, this message translates to:
  /// **'Core {n}: not allowed'**
  String coreNotAllowed(String n);

  /// Tooltip of the app icon and title
  ///
  /// In en, this message translates to:
  /// **'About GlassTask'**
  String get aboutTooltip;

  /// About dialog
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// About dialog
  ///
  /// In en, this message translates to:
  /// **'Version {version} (build {build})'**
  String aboutVersionBuild(String version, String build);

  /// About dialog
  ///
  /// In en, this message translates to:
  /// **'Free software under the MIT or Apache 2.0 licence, at your choice.'**
  String get aboutLicense;

  /// About dialog
  ///
  /// In en, this message translates to:
  /// **'A task manager that explains what your computer is doing.'**
  String get aboutDescription;

  /// About dialog: link
  ///
  /// In en, this message translates to:
  /// **'Source code on GitHub'**
  String get aboutSource;

  /// Settings: section and dialog title
  ///
  /// In en, this message translates to:
  /// **'AI assistants (MCP)'**
  String get mcpTitle;

  /// Settings: MCP state
  ///
  /// In en, this message translates to:
  /// **'Off – assistants get no answer'**
  String get mcpSettingsOff;

  /// Settings: MCP state
  ///
  /// In en, this message translates to:
  /// **'Reading allowed · {count} of {total} commands'**
  String mcpSettingsOn(int count, int total);

  /// MCP dialog: intro
  ///
  /// In en, this message translates to:
  /// **'An AI assistant on this computer (for example Claude Desktop or Claude Code) can ask this task manager what is going on – now and earlier. It stays off until you allow it.'**
  String get mcpIntro;

  /// MCP dialog: master switch subtitle
  ///
  /// In en, this message translates to:
  /// **'System, processes and the history – nothing is ended, changed or deleted.'**
  String get mcpReadHint;

  /// MCP dialog: list of commands
  ///
  /// In en, this message translates to:
  /// **'Commands'**
  String get mcpCommands;

  /// MCP dialog: commands summary
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} allowed'**
  String mcpCommandsCount(int count, int total);

  /// MCP dialog: privacy note
  ///
  /// In en, this message translates to:
  /// **'What a command reads goes to the AI service the assistant uses – for example process names, command lines and file paths. Turn off what it shouldn\'t see.'**
  String get mcpPrivacy;

  /// MCP dialog: section title
  ///
  /// In en, this message translates to:
  /// **'Connect an assistant'**
  String get mcpConnect;

  /// MCP dialog: config hint
  ///
  /// In en, this message translates to:
  /// **'Claude Desktop and other apps – add this to their MCP configuration (claude_desktop_config.json):'**
  String get mcpConnectDesktop;

  /// MCP dialog: command hint
  ///
  /// In en, this message translates to:
  /// **'Claude Code – run in a terminal:'**
  String get mcpConnectCode;

  /// MCP dialog: copy button tooltip
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get mcpCopy;

  /// MCP dialog: after copying
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get mcpCopied;

  /// MCP dialog: no server
  ///
  /// In en, this message translates to:
  /// **'This build doesn\'t include the MCP server (tm-mcp). It comes with every release: the Windows zip and app package, the Linux archive and the macOS app.'**
  String get mcpNoServer;

  /// MCP dialog: error
  ///
  /// In en, this message translates to:
  /// **'Could not save: {error}'**
  String mcpSaveFailed(String error);

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'System overview'**
  String get mcpToolSystemOverview;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'CPU, memory, drives, network and GPU now, and the busiest processes'**
  String get mcpToolSystemOverviewHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Processes'**
  String get mcpToolListProcesses;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Running processes with their CPU, memory, disk and GPU use'**
  String get mcpToolListProcessesHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Process details'**
  String get mcpToolProcessDetails;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Command line, user, working folder and publisher of one process'**
  String get mcpToolProcessDetailsHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Network connections'**
  String get mcpToolNetworkConnections;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Open connections and ports, with the addresses and the process'**
  String get mcpToolNetworkConnectionsHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get mcpToolHistory;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'CPU, memory, disk, network and GPU over the stored time'**
  String get mcpToolHistoryHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Processes at a moment'**
  String get mcpToolProcessesAt;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Which processes were busiest at a moment in the history'**
  String get mcpToolProcessesAtHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get mcpToolEvents;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'CPU spikes, busy drives, crashes, scans and updates the app recorded'**
  String get mcpToolEventsHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Who uses a file'**
  String get mcpToolFileUsers;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Which processes have a given file or folder open'**
  String get mcpToolFileUsersHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Startup programs'**
  String get mcpToolStartupPrograms;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'What starts with the computer, with its command'**
  String get mcpToolStartupProgramsHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Services'**
  String get mcpToolServices;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'System services with their state and start mode'**
  String get mcpToolServicesHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Storage overview'**
  String get mcpToolStorageOverview;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'How full each drive is, how that changed, and when each drive or folder was last analysed'**
  String get mcpToolStorageOverviewHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Storage: folders by size'**
  String get mcpToolStorageFolders;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'The folder tree of the last analysis, level by level, with the largest files (names and paths of your folders)'**
  String get mcpToolStorageFoldersHint;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Storage: what grew'**
  String get mcpToolStorageChanges;

  /// MCP command
  ///
  /// In en, this message translates to:
  /// **'Which folders grew or shrank between analyses, and larger files added lately'**
  String get mcpToolStorageChangesHint;

  /// Button in the header that jumps to the process search (Ctrl+F is shown beside it).
  ///
  /// In en, this message translates to:
  /// **'Search processes'**
  String get searchShortcut;

  /// The keyboard shortcut of the search, as printed on the keyboard.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+F'**
  String get searchShortcutKey;

  /// Settings: heading of the choice how chart lines join their points.
  ///
  /// In en, this message translates to:
  /// **'Chart lines'**
  String get chartLinesTitle;

  /// No description provided for @chartLineSmooth.
  ///
  /// In en, this message translates to:
  /// **'Smooth'**
  String get chartLineSmooth;

  /// No description provided for @chartLineStraight.
  ///
  /// In en, this message translates to:
  /// **'Straight'**
  String get chartLineStraight;

  /// No description provided for @chartLineStep.
  ///
  /// In en, this message translates to:
  /// **'Steps'**
  String get chartLineStep;

  /// No description provided for @chartLinesHint.
  ///
  /// In en, this message translates to:
  /// **'Smooth lines pass through every measured value and never above or below it. Steps hold each value until the next one.'**
  String get chartLinesHint;

  /// Button in the header when a newer release exists
  ///
  /// In en, this message translates to:
  /// **'Update {version}'**
  String updateAvailableChip(String version);

  /// No description provided for @updateAvailableTooltip.
  ///
  /// In en, this message translates to:
  /// **'A new version is available'**
  String get updateAvailableTooltip;

  /// Title of the update notice
  ///
  /// In en, this message translates to:
  /// **'Version {version} is available'**
  String updateDialogTitle(String version);

  /// No description provided for @updateDialogCurrent.
  ///
  /// In en, this message translates to:
  /// **'You have version {current}. Nothing is downloaded by itself: the button opens the release page on GitHub.'**
  String updateDialogCurrent(String current);

  /// No description provided for @updateDialogNotes.
  ///
  /// In en, this message translates to:
  /// **'What\'s new'**
  String get updateDialogNotes;

  /// Shown when a release has no notes
  ///
  /// In en, this message translates to:
  /// **'The release page lists what changed.'**
  String get updateDialogNoNotes;

  /// No description provided for @updateSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip this version'**
  String get updateSkip;

  /// No description provided for @updateLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get updateLater;

  /// No description provided for @updateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open download page'**
  String get updateOpen;

  /// Settings section
  ///
  /// In en, this message translates to:
  /// **'Updates'**
  String get updateCheckTitle;

  /// Switch in the settings
  ///
  /// In en, this message translates to:
  /// **'Look for new versions'**
  String get updateCheckLabel;

  /// No description provided for @updateCheckHint.
  ///
  /// In en, this message translates to:
  /// **'Once a day the app asks GitHub for the newest release and shows a notice if there is one. Nothing is downloaded or installed by itself.'**
  String get updateCheckHint;

  /// Beside a process in the busiest processes of a past moment that is no longer running.
  ///
  /// In en, this message translates to:
  /// **'ended'**
  String get processEnded;

  /// No description provided for @showProcessDetails.
  ///
  /// In en, this message translates to:
  /// **'Show details'**
  String get showProcessDetails;

  /// No description provided for @diskActivePerDriveTitle.
  ///
  /// In en, this message translates to:
  /// **'Disk active time (per drive)'**
  String get diskActivePerDriveTitle;

  /// Network chart: the sum of all adapters, drawn as a faint area behind them
  ///
  /// In en, this message translates to:
  /// **'All adapters'**
  String get networkAllAdapters;

  /// No description provided for @networkFlipHint.
  ///
  /// In en, this message translates to:
  /// **'{above, select, upload{Upload above the zero line, download below. Click to swap.} other{Download above the zero line, upload below. Click to swap.}}'**
  String networkFlipHint(String above);

  /// No description provided for @networkCombined.
  ///
  /// In en, this message translates to:
  /// **'Together'**
  String get networkCombined;

  /// Network chart: the sum, where there are virtual adapters (WSL, a VPN) that it leaves out
  ///
  /// In en, this message translates to:
  /// **'Physical adapters'**
  String get networkPhysicalAdapters;

  /// No description provided for @networkVirtualHint.
  ///
  /// In en, this message translates to:
  /// **'Virtual adapters (such as WSL\'s, a virtual machine\'s or a VPN\'s) aren\'t part of the total: their traffic either also passes a physical adapter and would count twice, or stays on this computer.'**
  String get networkVirtualHint;

  /// No description provided for @networkSplit.
  ///
  /// In en, this message translates to:
  /// **'Per adapter'**
  String get networkSplit;

  /// No description provided for @networkSplitHint.
  ///
  /// In en, this message translates to:
  /// **'All adapters in one chart, or one chart each. The faint area behind is the sum of all physical adapters.'**
  String get networkSplitHint;

  /// No description provided for @networkSplitOne.
  ///
  /// In en, this message translates to:
  /// **'There is only one adapter to show.'**
  String get networkSplitOne;

  /// No description provided for @networkPerAdapterTitle.
  ///
  /// In en, this message translates to:
  /// **'Network (per adapter)'**
  String get networkPerAdapterTitle;

  /// No description provided for @gpuPerEngineTitle.
  ///
  /// In en, this message translates to:
  /// **'GPU usage (per engine)'**
  String get gpuPerEngineTitle;

  /// Legend: one line for the drives beyond the four shown on their own (their highest value).
  ///
  /// In en, this message translates to:
  /// **'Other drives'**
  String get otherDrives;

  /// No description provided for @otherAdapters.
  ///
  /// In en, this message translates to:
  /// **'Other adapters'**
  String get otherAdapters;

  /// No description provided for @otherEngines.
  ///
  /// In en, this message translates to:
  /// **'Other engines'**
  String get otherEngines;

  /// Legend: a drive or adapter that was unplugged within the chart's time span.
  ///
  /// In en, this message translates to:
  /// **'removed'**
  String get deviceRemoved;

  /// Chart tooltip, stored history: one device's average and highest value in the span.
  ///
  /// In en, this message translates to:
  /// **'{device}: {average} (peak {peak})'**
  String deviceAveragePeak(String device, String average, String peak);

  /// Settings: MCP state
  ///
  /// In en, this message translates to:
  /// **'Reading and changing allowed · {count} of {total} commands'**
  String mcpSettingsWrite(int count, int total);

  /// MCP dialog: access level heading
  ///
  /// In en, this message translates to:
  /// **'What assistants may do'**
  String get mcpAccess;

  /// MCP access level
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get mcpAccessOff;

  /// MCP access level
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get mcpAccessRead;

  /// MCP access level
  ///
  /// In en, this message translates to:
  /// **'Read & write'**
  String get mcpAccessReadWrite;

  /// MCP dialog: hint when off
  ///
  /// In en, this message translates to:
  /// **'Assistants get no answer.'**
  String get mcpAccessOffHint;

  /// MCP dialog: why read & write can't be chosen yet
  ///
  /// In en, this message translates to:
  /// **'Commands that change something (end, suspend, priority) come later – each one off until you turn it on, and confirmed in the app every time.'**
  String get mcpWriteLater;

  /// MCP dialog: connect section while off
  ///
  /// In en, this message translates to:
  /// **'Allow reading first – then this shows how to connect an assistant.'**
  String get mcpConnectAfter;

  /// Overview: heading of the event track
  ///
  /// In en, this message translates to:
  /// **'Event track'**
  String get eventTrackTitle;

  /// Overview: event track info
  ///
  /// In en, this message translates to:
  /// **'One row per program or kind of event in the time span of the charts. Bars show when a program ran, marks single events. Point at a row to see its events in the charts; click a name to open the program, a bar or mark to go to that moment.'**
  String get eventTrackHint;

  /// Event track: show all events
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get eventsShownAll;

  /// Event track: only important events (scans, updates, crashes, spikes)
  ///
  /// In en, this message translates to:
  /// **'Important'**
  String get eventsShownImportant;

  /// Event track: no track and no markers
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get eventsShownOff;

  /// Event track: empty
  ///
  /// In en, this message translates to:
  /// **'Nothing happened in this time span'**
  String get eventTrackNone;

  /// Event track: turned off
  ///
  /// In en, this message translates to:
  /// **'Events are hidden in the charts – the list below still has them.'**
  String get eventTrackOff;

  /// Event track: how often (runs of a program, events of a kind)
  ///
  /// In en, this message translates to:
  /// **'×{count}'**
  String eventRowCount(int count);

  /// Event track: tooltip of a row's name
  ///
  /// In en, this message translates to:
  /// **'Open {name}'**
  String eventRowOpenHint(String name);

  /// Event track: tooltip of a row's name when nothing can be opened
  ///
  /// In en, this message translates to:
  /// **'{name}: show the newest one'**
  String eventRowShowHint(String name);

  /// Event track: screen reader text of a row
  ///
  /// In en, this message translates to:
  /// **'{name}, {count} times, last at {time}'**
  String eventRowSemantics(String name, int count, String time);

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'CPU spike'**
  String get eventKindCpuSpike;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Drive fully busy'**
  String get eventKindDiskBusy;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Swapping'**
  String get eventKindSwapping;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Swap grew'**
  String get eventKindSwapGrew;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Virus scan'**
  String get eventKindAntivirusScan;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'System update'**
  String get eventKindSystemUpdate;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Search indexing'**
  String get eventKindSearchIndexing;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get eventKindMaintenance;

  /// Event track row
  ///
  /// In en, this message translates to:
  /// **'Crash'**
  String get eventKindCrashReport;

  /// No description provided for @storageSpaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Used space over time'**
  String get storageSpaceTitle;

  /// No description provided for @storageSpaceDay.
  ///
  /// In en, this message translates to:
  /// **'24 h'**
  String get storageSpaceDay;

  /// No description provided for @storageSpaceWeek.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get storageSpaceWeek;

  /// No description provided for @storageSpaceMonth.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get storageSpaceMonth;

  /// No description provided for @storageSpaceYear.
  ///
  /// In en, this message translates to:
  /// **'1 year'**
  String get storageSpaceYear;

  /// Range choice for a drive's used space: everything recorded, up to ten years.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get storageSpaceAll;

  /// Tooltip of the button that opens a drive's used space over time in a large, zoomable view.
  ///
  /// In en, this message translates to:
  /// **'Show larger and zoom in'**
  String get storageSpaceOpen;

  /// Title of the large view of a drive's used space over time.
  ///
  /// In en, this message translates to:
  /// **'Used space on {drive}'**
  String storageSpaceDialogTitle(String drive);

  /// No description provided for @storageSpaceZoomHint.
  ///
  /// In en, this message translates to:
  /// **'Drag across the chart to zoom in. Ctrl + wheel zooms, the wheel moves through time.'**
  String get storageSpaceZoomHint;

  /// No description provided for @storageSpaceZoomHintTouch.
  ///
  /// In en, this message translates to:
  /// **'Drag across the chart to zoom in.'**
  String get storageSpaceZoomHintTouch;

  /// No description provided for @storageSpaceRecordingNote.
  ///
  /// In en, this message translates to:
  /// **'GlassTask checks every drive every 5 seconds while it or its background service runs, and keeps a value when the free space changed by 16 MB or more, at least every 10 minutes. Older values are thinned: one a minute after a day, one every 10 minutes after 30 days, one an hour after a year. Kept for up to ten years.'**
  String get storageSpaceRecordingNote;

  /// No description provided for @storageSpaceCollecting.
  ///
  /// In en, this message translates to:
  /// **'Recorded from now on while the app runs – check back later.'**
  String get storageSpaceCollecting;

  /// No description provided for @storageSpaceChange.
  ///
  /// In en, this message translates to:
  /// **'{change} since {time}'**
  String storageSpaceChange(String change, String time);

  /// No description provided for @storageSpaceSteady.
  ///
  /// In en, this message translates to:
  /// **'Unchanged since {time}'**
  String storageSpaceSteady(String time);

  /// No description provided for @storageSpaceAt.
  ///
  /// In en, this message translates to:
  /// **'{time}: {used} used'**
  String storageSpaceAt(String time, String used);

  /// No description provided for @storageSpaceSemantics.
  ///
  /// In en, this message translates to:
  /// **'Used space went from {from} to {to} since {time}'**
  String storageSpaceSemantics(String from, String to, String time);

  /// No description provided for @storageAnalysingNow.
  ///
  /// In en, this message translates to:
  /// **'Being analysed in the background…'**
  String get storageAnalysingNow;

  /// No description provided for @storageAnalysedAt.
  ///
  /// In en, this message translates to:
  /// **'Last analysed {time}'**
  String storageAnalysedAt(String time);

  /// No description provided for @storageAutoScan.
  ///
  /// In en, this message translates to:
  /// **'Analyse fixed drives in the background'**
  String get storageAutoScan;

  /// No description provided for @storageAutoScanOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get storageAutoScanOff;

  /// No description provided for @storageAutoScanHourly.
  ///
  /// In en, this message translates to:
  /// **'Hourly'**
  String get storageAutoScanHourly;

  /// No description provided for @storageAutoScanSixHours.
  ///
  /// In en, this message translates to:
  /// **'Every 6 h'**
  String get storageAutoScanSixHours;

  /// No description provided for @storageAutoScanDaily.
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get storageAutoScanDaily;

  /// No description provided for @storageAutoScanHint.
  ///
  /// In en, this message translates to:
  /// **'Only while the computer is idle and not running on battery, at the lowest priority. Each analysis is kept, so you see which folders grew and when.'**
  String get storageAutoScanHint;

  /// No description provided for @storageAutoScanHintNoBattery.
  ///
  /// In en, this message translates to:
  /// **'Only while the computer is idle, at the lowest priority. Each analysis is kept, so you see which folders grew and when.'**
  String get storageAutoScanHintNoBattery;

  /// No description provided for @storageGrowthSince.
  ///
  /// In en, this message translates to:
  /// **'Folders {from} → {to}: {change}'**
  String storageGrowthSince(String from, String to, String change);

  /// No description provided for @storageGrowthLater.
  ///
  /// In en, this message translates to:
  /// **'After the next analysis, the folders that grew show here.'**
  String get storageGrowthLater;

  /// No description provided for @storageHistoryAll.
  ///
  /// In en, this message translates to:
  /// **'New files and all changes…'**
  String get storageHistoryAll;

  /// No description provided for @storageHistoryBack.
  ///
  /// In en, this message translates to:
  /// **'Drives'**
  String get storageHistoryBack;

  /// No description provided for @storageHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Changes on {root}'**
  String storageHistoryTitle(String root);

  /// No description provided for @storageHistoryTooFew.
  ///
  /// In en, this message translates to:
  /// **'There is only one analysis of this drive so far. After the next one, you can compare them here.'**
  String get storageHistoryTooFew;

  /// No description provided for @storageHistoryCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get storageHistoryCompare;

  /// No description provided for @storageHistoryWith.
  ///
  /// In en, this message translates to:
  /// **'with the newest analysis ({time} · {size})'**
  String storageHistoryWith(String time, String size);

  /// No description provided for @storageHistoryChange.
  ///
  /// In en, this message translates to:
  /// **'{change} in total – the folders that explain it ({count}):'**
  String storageHistoryChange(String change, String count);

  /// No description provided for @storageFolderAt.
  ///
  /// In en, this message translates to:
  /// **'{time}: {size}'**
  String storageFolderAt(String time, String size);

  /// No description provided for @storageFolderSmall.
  ///
  /// In en, this message translates to:
  /// **'under 16 MB'**
  String get storageFolderSmall;

  /// No description provided for @storageFolderGrewMost.
  ///
  /// In en, this message translates to:
  /// **'Grew most ({change}) between {from} and {to}'**
  String storageFolderGrewMost(String change, String from, String to);

  /// No description provided for @storageFolderSteady.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t grow between the analyses'**
  String get storageFolderSteady;

  /// No description provided for @storageHistoryTabFiles.
  ///
  /// In en, this message translates to:
  /// **'New files'**
  String get storageHistoryTabFiles;

  /// No description provided for @storageHistoryTabFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders compared'**
  String get storageHistoryTabFolders;

  /// No description provided for @storageFilesSortRelevant.
  ///
  /// In en, this message translates to:
  /// **'Relevant'**
  String get storageFilesSortRelevant;

  /// No description provided for @storageFilesSortNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get storageFilesSortNewest;

  /// No description provided for @storageFilesSortLargest.
  ///
  /// In en, this message translates to:
  /// **'Largest'**
  String get storageFilesSortLargest;

  /// No description provided for @storageFilesSortRelevantHint.
  ///
  /// In en, this message translates to:
  /// **'Large and recent files first: a big download from yesterday comes before a small file from today.'**
  String get storageFilesSortRelevantHint;

  /// No description provided for @storageFilesSortNewestHint.
  ///
  /// In en, this message translates to:
  /// **'Newest first, by when a file was created or last written.'**
  String get storageFilesSortNewestHint;

  /// No description provided for @storageFilesSortLargestHint.
  ///
  /// In en, this message translates to:
  /// **'Largest first, of the files added or changed in the last 90 days.'**
  String get storageFilesSortLargestHint;

  /// No description provided for @storageFilesSummary.
  ///
  /// In en, this message translates to:
  /// **'{count} files · {size}'**
  String storageFilesSummary(int count, String size);

  /// No description provided for @storageFilesEmpty.
  ///
  /// In en, this message translates to:
  /// **'New and changed files of 1 MB or more appear here after the next analysis, with when they came in.'**
  String get storageFilesEmpty;

  /// No description provided for @storageFilesToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get storageFilesToday;

  /// No description provided for @storageFilesYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get storageFilesYesterday;

  /// No description provided for @storageFilesGone.
  ///
  /// In en, this message translates to:
  /// **'deleted'**
  String get storageFilesGone;

  /// No description provided for @storageFilesMore.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more'**
  String storageFilesMore(int count);

  /// No description provided for @storageFilesJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get storageFilesJustNow;

  /// No description provided for @storageFilesMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String storageFilesMinutesAgo(int count);

  /// No description provided for @storageFilesHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} h ago'**
  String storageFilesHoursAgo(int count);

  /// No description provided for @eventKindBigFile.
  ///
  /// In en, this message translates to:
  /// **'Big new files'**
  String get eventKindBigFile;

  /// No description provided for @eventKindCacheGrew.
  ///
  /// In en, this message translates to:
  /// **'Growing caches'**
  String get eventKindCacheGrew;

  /// No description provided for @eventBigFile.
  ///
  /// In en, this message translates to:
  /// **'New big file: {name} ({size})'**
  String eventBigFile(String name, String size);

  /// No description provided for @eventCacheGrew.
  ///
  /// In en, this message translates to:
  /// **'Cache grew by {size}: {folder}'**
  String eventCacheGrew(String size, String folder);

  /// No description provided for @storageWatchFiles.
  ///
  /// In en, this message translates to:
  /// **'Notice big new files and growing caches right away'**
  String get storageWatchFiles;

  /// No description provided for @storageWatchFilesHint.
  ///
  /// In en, this message translates to:
  /// **'The system reports changed files to the app – nothing is scanned. Files of 100 MB or more and caches that grow by 256 MB within 15 minutes appear in the event track, with the time; new files of 1 MB or more in the list of new files. While the app runs; with the background service on whole drives, also while the app is closed.'**
  String get storageWatchFilesHint;

  /// No description provided for @storageShowAnalysis.
  ///
  /// In en, this message translates to:
  /// **'Show analysis'**
  String get storageShowAnalysis;

  /// No description provided for @storageSummaryStored.
  ///
  /// In en, this message translates to:
  /// **'{size} in {files} files'**
  String storageSummaryStored(String size, String files);

  /// No description provided for @storageAnalysisOf.
  ///
  /// In en, this message translates to:
  /// **'Analysis'**
  String get storageAnalysisOf;

  /// No description provided for @storageAnalysisNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get storageAnalysisNow;

  /// No description provided for @storageAnalysisNewest.
  ///
  /// In en, this message translates to:
  /// **'{time} · {size} (newest)'**
  String storageAnalysisNewest(String time, String size);

  /// No description provided for @storageStoredNote.
  ///
  /// In en, this message translates to:
  /// **'Saved analysis from {time} – shown without reading the drive again. It kept the folders of 16 MB or more; smaller ones are summed up in their parent folder. Analyse again for every detail.'**
  String storageStoredNote(String time);

  /// No description provided for @storageSmallerHere.
  ///
  /// In en, this message translates to:
  /// **'Files and smaller folders'**
  String get storageSmallerHere;

  /// Heading in the About dialog: what GlassTask itself costs.
  ///
  /// In en, this message translates to:
  /// **'GlassTask on this computer'**
  String get footprintTitle;

  /// Row label: the GlassTask app.
  ///
  /// In en, this message translates to:
  /// **'This app'**
  String get footprintApp;

  /// Row label: GlassTask's optional background service (tm-agent).
  ///
  /// In en, this message translates to:
  /// **'Background service'**
  String get footprintAgent;

  /// Row label: size of the history database.
  ///
  /// In en, this message translates to:
  /// **'History on disk'**
  String get footprintStored;

  /// Shown until the app has measured itself.
  ///
  /// In en, this message translates to:
  /// **'Measuring…'**
  String get footprintMeasuring;

  /// CPU share, memory and disk rate of a process.
  ///
  /// In en, this message translates to:
  /// **'CPU {cpu} · memory {memory} · disk {disk}/s'**
  String footprintLine(String cpu, String memory, String disk);

  /// Explains the footprint figures.
  ///
  /// In en, this message translates to:
  /// **'Average over the last {minutes, plural, =1{minute} other{{minutes} minutes}}; CPU as a share of the whole computer. The app works hardest while its window is shown: when it is minimised, it only keeps recording.'**
  String footprintNote(int minutes);

  /// Card title: disk traffic as flows between drives and programs.
  ///
  /// In en, this message translates to:
  /// **'Disk flow now'**
  String get diskFlowTitle;

  /// Card title while it shows the disk traffic of a past moment, pointed at or selected in a disk chart.
  ///
  /// In en, this message translates to:
  /// **'Disk flow at {time}'**
  String diskFlowAt(String time);

  /// Explains the disk flow card.
  ///
  /// In en, this message translates to:
  /// **'Which drives deliver data to which programs (left) and which programs write to which drives (right), right now. Point at a moment in the disk charts above to see the flow then. The width of a band is its data rate. Click a program for its details. The memory manager has its own box: what it writes out of memory (to the page file or swap) and reads back in when memory runs short. While this app analyses a drive, it says so; where Windows doesn\'t tell the app what the analysis reads (without administrator rights or the background service), the drive\'s unattributed reads are put down to the analysis, marked ≈.'**
  String get diskFlowHint;

  /// Totals of all drives.
  ///
  /// In en, this message translates to:
  /// **'read {read} · written {write}'**
  String diskFlowTotals(String read, String write);

  /// Shown when no drive reads or writes.
  ///
  /// In en, this message translates to:
  /// **'The drives are idle.'**
  String get diskFlowIdle;

  /// Node for the remaining programs.
  ///
  /// In en, this message translates to:
  /// **'Other programs'**
  String get diskFlowOthers;

  /// What a program reads and writes.
  ///
  /// In en, this message translates to:
  /// **'reads {read} · writes {write}'**
  String diskFlowReadWrite(String read, String write);

  /// How busy a drive is.
  ///
  /// In en, this message translates to:
  /// **'{percent} busy'**
  String diskFlowBusy(String percent);

  /// Heading of the left column (drives read from).
  ///
  /// In en, this message translates to:
  /// **'Read from'**
  String get diskFlowReads;

  /// Heading of the right column (drives written to).
  ///
  /// In en, this message translates to:
  /// **'Written to'**
  String get diskFlowWrites;

  /// Note when the split between drives is estimated.
  ///
  /// In en, this message translates to:
  /// **'Several drives are busy. The operating system doesn\'t say which drive a program uses, so its bands are split in proportion to each drive\'s traffic.'**
  String get diskFlowEstimated;

  /// Disk flow node: the memory manager moving memory to and from the drives (page file, swap), which no process is charged for.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Windows memory manager} other{Swap}}'**
  String diskFlowPaging(String os);

  /// Disk flow node: this app's own storage analysis, estimated because the per-process counters miss its reads.
  ///
  /// In en, this message translates to:
  /// **'GlassTask storage analysis'**
  String get diskFlowOwnScan;

  /// What an estimated node reads, e.g. '≈ reads 12 MB/s · estimated'.
  ///
  /// In en, this message translates to:
  /// **'≈ {traffic} · estimated'**
  String diskFlowEstimate(String traffic);

  /// This app's own process in the disk flow while its storage analysis runs.
  ///
  /// In en, this message translates to:
  /// **'Storage analysis · {traffic}'**
  String diskFlowScanning(String traffic);

  /// What a program only reads or only writes.
  ///
  /// In en, this message translates to:
  /// **'reads {rate}'**
  String diskFlowReads1(String rate);

  /// What a program only reads or only writes.
  ///
  /// In en, this message translates to:
  /// **'writes {rate}'**
  String diskFlowWrites1(String rate);

  /// Card on the storage page: what GlassTask stores itself.
  ///
  /// In en, this message translates to:
  /// **'GlassTask\'s own data'**
  String get ownDataTitle;

  /// Row: size of the usage history.
  ///
  /// In en, this message translates to:
  /// **'Usage history (CPU, memory, programs, events)'**
  String get ownDataHistory;

  /// Row: size of the storage history.
  ///
  /// In en, this message translates to:
  /// **'Storage history (fill levels, analyses, new files)'**
  String get ownDataStorageHistory;

  /// Row: everything else in the data folder.
  ///
  /// In en, this message translates to:
  /// **'Settings and other'**
  String get ownDataOther;

  /// Explains the own data card.
  ///
  /// In en, this message translates to:
  /// **'Stored only on this computer, never sent anywhere. How long the usage history is kept is set in the settings.'**
  String get ownDataNote;

  /// Button: show the data folder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get ownDataOpen;

  /// Button: delete the stored history.
  ///
  /// In en, this message translates to:
  /// **'Delete history…'**
  String get ownDataClear;

  /// Confirmation dialog title.
  ///
  /// In en, this message translates to:
  /// **'Delete the stored history?'**
  String get ownDataClearTitle;

  /// Confirmation dialog text.
  ///
  /// In en, this message translates to:
  /// **'The usage history and the storage history (stored analyses, fill levels, noticed files) are deleted. The settings stay. Recording starts again right away.'**
  String get ownDataClearBody;

  /// Confirm button.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get ownDataClearConfirm;

  /// Shown after deleting.
  ///
  /// In en, this message translates to:
  /// **'History deleted.'**
  String get ownDataCleared;

  /// Semantics label of the folder treemap.
  ///
  /// In en, this message translates to:
  /// **'Map of the folder: each rectangle is a sub-folder, as large as the space it takes.'**
  String get storageTreemapLabel;

  /// Caption above the treemap while nothing is pointed at.
  ///
  /// In en, this message translates to:
  /// **'Each rectangle is a folder, as large as the space it takes. Point at one for its size; click to open it.'**
  String get storageTreemapHint;

  /// No description provided for @storageGrowthTitle.
  ///
  /// In en, this message translates to:
  /// **'Growth between analyses'**
  String get storageGrowthTitle;

  /// No description provided for @storageGrowthHint.
  ///
  /// In en, this message translates to:
  /// **'Each bar is the change from one analysis to the next, split by the folders that changed the most. Point at a bar or tap it for that step.'**
  String get storageGrowthHint;

  /// No description provided for @storageGrowthStep.
  ///
  /// In en, this message translates to:
  /// **'{from} → {to}: {change}'**
  String storageGrowthStep(String from, String to, String change);

  /// No description provided for @storageGrowthRest.
  ///
  /// In en, this message translates to:
  /// **'Elsewhere and smaller folders'**
  String get storageGrowthRest;

  /// No description provided for @storageGrowthLabel.
  ///
  /// In en, this message translates to:
  /// **'Chart of how the drive grew between analyses'**
  String get storageGrowthLabel;

  /// No description provided for @storageGrowthOverall.
  ///
  /// In en, this message translates to:
  /// **'Since {time}: {change}'**
  String storageGrowthOverall(String time, String change);

  /// No description provided for @eventCpuSpikeSpread.
  ///
  /// In en, this message translates to:
  /// **'CPU at {percent} – no single visible program; likely {os, select, windows{protected system processes (such as Windows Update or the virus scanner)} macos{system processes this app may not look into (such as Spotlight indexing or software updates)} other{other users\' processes or kernel threads}} or many small ones'**
  String eventCpuSpikeSpread(String os, String percent);

  /// No description provided for @unattributedCpu.
  ///
  /// In en, this message translates to:
  /// **'Not explained by a visible process'**
  String get unattributedCpu;

  /// No description provided for @unattributedCpuHint.
  ///
  /// In en, this message translates to:
  /// **'CPU time the processes listed here don\'t account for: {os, select, windows{protected system processes this app may not look into (for example Windows Update, the virus scanner or system services)} macos{system processes this app may not look into} other{processes of other users this app may not look into}}, processes that started and ended between two readings, and the kernel itself.'**
  String unattributedCpuHint(String os);

  /// No description provided for @perCoreShow.
  ///
  /// In en, this message translates to:
  /// **'Per core'**
  String get perCoreShow;

  /// No description provided for @perCoreTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get perCoreTotal;

  /// No description provided for @cpuByApp.
  ///
  /// In en, this message translates to:
  /// **'By app'**
  String get cpuByApp;

  /// No description provided for @perCoreSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'Switch between the total and one chart per logical processor'**
  String get perCoreSwitchHint;

  /// No description provided for @cpuAppsAveragedHint.
  ///
  /// In en, this message translates to:
  /// **'By app, the chart shows averages over each process list (about once a second), so the apps always add up to the line. Switch \"By app\" off for the total as read on every tick.'**
  String get cpuAppsAveragedHint;

  /// No description provided for @cpuByAppHint.
  ///
  /// In en, this message translates to:
  /// **'Stack each app\'s share under the total line, both per process list; off: the total line alone, read on every tick'**
  String get cpuByAppHint;

  /// No description provided for @perCoreLiveOnly.
  ///
  /// In en, this message translates to:
  /// **'Per core is shown for the live span only, not for the stored history'**
  String get perCoreLiveOnly;

  /// No description provided for @perCoreChartsLabel.
  ///
  /// In en, this message translates to:
  /// **'CPU usage of each of the {count} logical processors'**
  String perCoreChartsLabel(int count);

  /// Menu item and button that highlights an app (all its processes) in every chart and list.
  ///
  /// In en, this message translates to:
  /// **'Highlight in all charts'**
  String get focusInCharts;

  /// Ends the highlight of an app.
  ///
  /// In en, this message translates to:
  /// **'Stop highlighting'**
  String get focusClear;

  /// Chip under the timeline while an app is highlighted; clicking it ends the highlight.
  ///
  /// In en, this message translates to:
  /// **'Highlighted: {app}'**
  String focusChipLabel(String app);

  /// Tooltip of the highlight chip in live spans.
  ///
  /// In en, this message translates to:
  /// **'The app\'s area stands out in the stacked CPU, memory, disk and GPU charts (a wide line where it isn\'t among the five shown), and its rows stand out in the lists. Click to stop highlighting.'**
  String get focusChipHint;

  /// Tooltip of the highlight chip in stored (longer) spans.
  ///
  /// In en, this message translates to:
  /// **'Longer spans show averages from the history: the app\'s area stands out where it is among the five apps shown; its rows still stand out in the lists. Click to stop highlighting.'**
  String get focusChipStoredHint;

  /// Heading of a stacked chart's tooltip: the apps' shares at the pointed-at moment, as stacked.
  ///
  /// In en, this message translates to:
  /// **'By app'**
  String get stackTooltipTitle;

  /// The grey layer of a stacked chart: all apps not shown on their own, added up.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get stackOther;

  /// Tooltip of 'Other' in a stacked chart's legend.
  ///
  /// In en, this message translates to:
  /// **'All other apps added up. The chart shows the five apps that used the most in the visible span on their own; they keep their place and colour while you scroll or zoom a little.'**
  String get stackOtherHint;

  /// Added to the tooltip of 'Other' in stored (longer) spans.
  ///
  /// In en, this message translates to:
  /// **'The history keeps only the busiest processes of each moment, so in longer spans the apps can add up to less than the total line.'**
  String get stackStoredHint;

  /// Tooltip of an app in a stacked chart's legend.
  ///
  /// In en, this message translates to:
  /// **'Point at an app here or at its area in a chart to highlight it in all charts. Click to keep it highlighted (several at once); click again to let go.'**
  String get stackLegendHint;

  /// Legend of a stacked chart while no app used the resource in the visible span (e.g. an idle disk).
  ///
  /// In en, this message translates to:
  /// **'No app used it in this span'**
  String get stackNoApps;

  /// No description provided for @overviewSummary.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get overviewSummary;

  /// No description provided for @overviewSummaryHint.
  ///
  /// In en, this message translates to:
  /// **'CPU and memory over time – a tile above shows all charts of its resource.'**
  String get overviewSummaryHint;

  /// No description provided for @overviewSectionHint.
  ///
  /// In en, this message translates to:
  /// **'All charts of this resource; its tile again goes back.'**
  String get overviewSectionHint;

  /// No description provided for @overviewBack.
  ///
  /// In en, this message translates to:
  /// **'Back to the summary'**
  String get overviewBack;

  /// No description provided for @overviewShowDetails.
  ///
  /// In en, this message translates to:
  /// **'Click for all its charts'**
  String get overviewShowDetails;

  /// No description provided for @statusCalm.
  ///
  /// In en, this message translates to:
  /// **'All quiet'**
  String get statusCalm;

  /// No description provided for @statusCalmDetail.
  ///
  /// In en, this message translates to:
  /// **'Nothing is slowing the computer down.'**
  String get statusCalmDetail;

  /// No description provided for @statusLevel.
  ///
  /// In en, this message translates to:
  /// **'{level, select, strained{At its limit} busy{Busy} other{All quiet}}'**
  String statusLevel(String level);

  /// No description provided for @statusTrafficLight.
  ///
  /// In en, this message translates to:
  /// **'Status: {level}'**
  String statusTrafficLight(String level);

  /// No description provided for @statusWithCauses.
  ///
  /// In en, this message translates to:
  /// **'{level}: {causes}'**
  String statusWithCauses(String level, String causes);

  /// No description provided for @statusCalmWithNotes.
  ///
  /// In en, this message translates to:
  /// **'{level} – {notes}'**
  String statusCalmWithNotes(String level, String notes);

  /// No description provided for @statusExplainBusy.
  ///
  /// In en, this message translates to:
  /// **'The computer may react more slowly.'**
  String get statusExplainBusy;

  /// No description provided for @statusExplainStrained.
  ///
  /// In en, this message translates to:
  /// **'This is probably why the computer is slow.'**
  String get statusExplainStrained;

  /// No description provided for @statusAtMoment.
  ///
  /// In en, this message translates to:
  /// **'At {time}, the moment you picked'**
  String statusAtMoment(String time);

  /// No description provided for @statusInRange.
  ///
  /// In en, this message translates to:
  /// **'From {from} to {to}, the span shown'**
  String statusInRange(String from, String to);

  /// No description provided for @statusCauseCpu.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{{app} used {percent} CPU} other{{app} uses {percent} CPU}}'**
  String statusCauseCpu(String tense, String app, String percent);

  /// No description provided for @statusCauseCpuNoApp.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{the processor was {percent} busy} other{the processor is {percent} busy}}'**
  String statusCauseCpuNoApp(String tense, String percent);

  /// No description provided for @statusCauseDisk.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{{drive} was {percent} active, mostly {app}} other{{drive} is {percent} active, mostly {app}}}'**
  String statusCauseDisk(
    String tense,
    String drive,
    String percent,
    String app,
  );

  /// No description provided for @statusCauseDiskNoApp.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{{drive} was {percent} active} other{{drive} is {percent} active}}'**
  String statusCauseDiskNoApp(String tense, String drive, String percent);

  /// No description provided for @statusCauseMemorySwapping.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{memory was full – {app} used {bytes}} other{memory is full – {app} uses {bytes}}}'**
  String statusCauseMemorySwapping(String tense, String app, String bytes);

  /// No description provided for @statusCauseMemorySwappingNoApp.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{memory was full, the system moved it to the disk} other{memory is full, the system moves it to the disk}}'**
  String statusCauseMemorySwappingNoApp(String tense);

  /// No description provided for @statusCauseMemoryTight.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{memory was tight – {app} used {bytes}} other{memory is getting tight – {app} uses {bytes}}}'**
  String statusCauseMemoryTight(String tense, String app, String bytes);

  /// No description provided for @statusCauseMemoryTightNoApp.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{memory was tight} other{memory is getting tight}}'**
  String statusCauseMemoryTightNoApp(String tense);

  /// No description provided for @statusCauseGpu.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{{app} kept the graphics card {percent} busy} other{{app} keeps the graphics card {percent} busy}}'**
  String statusCauseGpu(String tense, String app, String percent);

  /// No description provided for @statusCauseGpuNoApp.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{the graphics card was {percent} busy} other{the graphics card is {percent} busy}}'**
  String statusCauseGpuNoApp(String tense, String percent);

  /// No description provided for @statusCauseNetwork.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{the network moved {rate}} other{the network moves {rate}}}'**
  String statusCauseNetwork(String tense, String rate);

  /// No description provided for @statusCauseCpuSpikes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{the processor was at its limit at {time}} other{the processor was at its limit {count} times, hardest at {time}}}'**
  String statusCauseCpuSpikes(int count, String time);

  /// No description provided for @statusCauseDiskSpells.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{drive} was fully busy at {time}} other{{drive} was fully busy {count} times, hardest at {time}}}'**
  String statusCauseDiskSpells(int count, String drive, String time);

  /// No description provided for @statusCauseSwapping.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{memory ran out at {time}} other{memory ran out {count} times, first at {time}}}'**
  String statusCauseSwapping(int count, String time);

  /// No description provided for @statusCauseSwapGrowth.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{memory was moved to the disk at {time}} other{memory was moved to the disk {count} times, first at {time}}}'**
  String statusCauseSwapGrowth(int count, String time);

  /// No description provided for @statusCauseCrash.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{a program crashed at {time}} other{{count} programs crashed, the last at {time}}}'**
  String statusCauseCrash(int count, String time);

  /// No description provided for @statusCauseBackground.
  ///
  /// In en, this message translates to:
  /// **'{tense, select, past{{work} ran at {time}} other{{work} is running}}'**
  String statusCauseBackground(String tense, String work, String time);

  /// No description provided for @statusDiskGeneric.
  ///
  /// In en, this message translates to:
  /// **'the disk'**
  String get statusDiskGeneric;

  /// No description provided for @statusWork.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, antivirusScan{a virus scan} systemUpdate{a system update} searchIndexing{search indexing} other{system maintenance}}'**
  String statusWork(String kind);

  /// No description provided for @statusWorkShort.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, antivirusScan{virus scan} systemUpdate{system update} searchIndexing{search indexing} other{maintenance}}'**
  String statusWorkShort(String kind);

  /// No description provided for @statusAppDoing.
  ///
  /// In en, this message translates to:
  /// **'{app} ({work})'**
  String statusAppDoing(String app, String work);

  /// No description provided for @statusCauseWithApp.
  ///
  /// In en, this message translates to:
  /// **'{text} ({app})'**
  String statusCauseWithApp(String text, String app);

  /// No description provided for @statusOpenProcess.
  ///
  /// In en, this message translates to:
  /// **'Show the details of {process}'**
  String statusOpenProcess(String process);

  /// No description provided for @liveStatus.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get liveStatus;

  /// No description provided for @momentHintHide.
  ///
  /// In en, this message translates to:
  /// **'Hide this hint'**
  String get momentHintHide;

  /// No description provided for @valueWithPeak.
  ///
  /// In en, this message translates to:
  /// **'{value} (peak {peak})'**
  String valueWithPeak(String value, String peak);

  /// No description provided for @networkReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get networkReceived;

  /// No description provided for @networkSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get networkSent;

  /// No description provided for @sensors.
  ///
  /// In en, this message translates to:
  /// **'Sensors'**
  String get sensors;

  /// No description provided for @sensorsHint.
  ///
  /// In en, this message translates to:
  /// **'Temperatures, fans, CPU clock and battery – as far as this computer reports them without a driver or administrator rights.'**
  String get sensorsHint;

  /// No description provided for @sensorsCardTitle.
  ///
  /// In en, this message translates to:
  /// **'All sensors'**
  String get sensorsCardTitle;

  /// No description provided for @sensorsNone.
  ///
  /// In en, this message translates to:
  /// **'This computer reports no temperatures, fans, clock or battery. That is common in virtual machines.'**
  String get sensorsNone;

  /// No description provided for @sensorsNotReported.
  ///
  /// In en, this message translates to:
  /// **'Not reported by this computer: {list}. “What works on this computer” says why.'**
  String sensorsNotReported(String list);

  /// No description provided for @temperatureTitle.
  ///
  /// In en, this message translates to:
  /// **'Temperature (hottest sensor per component)'**
  String get temperatureTitle;

  /// No description provided for @temperatureHint.
  ///
  /// In en, this message translates to:
  /// **'Each line is the hottest sensor of a component – a CPU has one per core. CPUs and graphics cards run hot by design; from about 95 °C they slow themselves down to cool off (throttling). Drives stay below about 70 °C.'**
  String get temperatureHint;

  /// No description provided for @temperatureLimits.
  ///
  /// In en, this message translates to:
  /// **'high from {high}, critical at {critical}'**
  String temperatureLimits(String high, String critical);

  /// No description provided for @temperatureCritical.
  ///
  /// In en, this message translates to:
  /// **'critical at {critical}'**
  String temperatureCritical(String critical);

  /// No description provided for @warmthWarm.
  ///
  /// In en, this message translates to:
  /// **'warm'**
  String get warmthWarm;

  /// No description provided for @warmthHot.
  ///
  /// In en, this message translates to:
  /// **'hot'**
  String get warmthHot;

  /// No description provided for @clockTitle.
  ///
  /// In en, this message translates to:
  /// **'CPU clock'**
  String get clockTitle;

  /// No description provided for @clockHint.
  ///
  /// In en, this message translates to:
  /// **'How fast the cores run right now. CPUs slow down when idle to save power and speed up under load. A clock that stays low under full load can mean the CPU is too hot or saving battery.'**
  String get clockHint;

  /// No description provided for @clockAverage.
  ///
  /// In en, this message translates to:
  /// **'Average of all cores'**
  String get clockAverage;

  /// No description provided for @clockFastest.
  ///
  /// In en, this message translates to:
  /// **'Fastest core'**
  String get clockFastest;

  /// No description provided for @clockOfMax.
  ///
  /// In en, this message translates to:
  /// **'{current} (up to {max})'**
  String clockOfMax(String current, String max);

  /// No description provided for @clockCores.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 core} other{{count} cores}}'**
  String clockCores(int count);

  /// No description provided for @fansTitle.
  ///
  /// In en, this message translates to:
  /// **'Fans'**
  String get fansTitle;

  /// No description provided for @fanNumber.
  ///
  /// In en, this message translates to:
  /// **'Fan {number}'**
  String fanNumber(String number);

  /// No description provided for @rpm.
  ///
  /// In en, this message translates to:
  /// **'{value} RPM'**
  String rpm(String value);

  /// No description provided for @fansHint.
  ///
  /// In en, this message translates to:
  /// **'Fans speed up as the computer gets warmer. A fan at 0 RPM may simply be resting while it\'s cool (fan stop).'**
  String get fansHint;

  /// No description provided for @batteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Battery'**
  String get batteryTitle;

  /// No description provided for @batteryHint.
  ///
  /// In en, this message translates to:
  /// **'Charge of the battery. The power says how fast it is being charged or drained; the health how much of its capacity when new is left.'**
  String get batteryHint;

  /// No description provided for @batteryCharging.
  ///
  /// In en, this message translates to:
  /// **'charging'**
  String get batteryCharging;

  /// No description provided for @batteryDischarging.
  ///
  /// In en, this message translates to:
  /// **'on battery'**
  String get batteryDischarging;

  /// No description provided for @batteryFull.
  ///
  /// In en, this message translates to:
  /// **'full'**
  String get batteryFull;

  /// No description provided for @batteryNotCharging.
  ///
  /// In en, this message translates to:
  /// **'plugged in, not charging'**
  String get batteryNotCharging;

  /// No description provided for @batteryUnknown.
  ///
  /// In en, this message translates to:
  /// **'state unknown'**
  String get batteryUnknown;

  /// No description provided for @batteryPowerIn.
  ///
  /// In en, this message translates to:
  /// **'{watts} into the battery'**
  String batteryPowerIn(String watts);

  /// No description provided for @batteryPowerOut.
  ///
  /// In en, this message translates to:
  /// **'drawing {watts}'**
  String batteryPowerOut(String watts);

  /// No description provided for @batteryHealth.
  ///
  /// In en, this message translates to:
  /// **'health {percent}'**
  String batteryHealth(String percent);

  /// No description provided for @batteryHealthHint.
  ///
  /// In en, this message translates to:
  /// **'Capacity when full, compared with when the battery was new. Batteries lose capacity with age and charge cycles; below about 80 % they run noticeably shorter.'**
  String get batteryHealthHint;

  /// No description provided for @sensorTileClock.
  ///
  /// In en, this message translates to:
  /// **'Clock {value}'**
  String sensorTileClock(String value);

  /// No description provided for @sensorTileBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery {percent}'**
  String sensorTileBattery(String percent);

  /// No description provided for @sensorTileFan.
  ///
  /// In en, this message translates to:
  /// **'Fan {value}'**
  String sensorTileFan(String value);

  /// No description provided for @placeCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get placeCpu;

  /// No description provided for @placeGpu.
  ///
  /// In en, this message translates to:
  /// **'Graphics card'**
  String get placeGpu;

  /// No description provided for @placeDrive.
  ///
  /// In en, this message translates to:
  /// **'Drive'**
  String get placeDrive;

  /// No description provided for @placeBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery'**
  String get placeBattery;

  /// No description provided for @placeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get placeSystem;

  /// No description provided for @placeWireless.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi'**
  String get placeWireless;

  /// No description provided for @placeOther.
  ///
  /// In en, this message translates to:
  /// **'Sensor'**
  String get placeOther;

  /// No description provided for @missingTemperatures.
  ///
  /// In en, this message translates to:
  /// **'temperatures'**
  String get missingTemperatures;

  /// No description provided for @missingFans.
  ///
  /// In en, this message translates to:
  /// **'fans'**
  String get missingFans;

  /// No description provided for @missingClock.
  ///
  /// In en, this message translates to:
  /// **'CPU clock'**
  String get missingClock;

  /// No description provided for @missingBattery.
  ///
  /// In en, this message translates to:
  /// **'battery'**
  String get missingBattery;

  /// No description provided for @capTemperatures.
  ///
  /// In en, this message translates to:
  /// **'Temperatures (CPU, graphics card, drives)'**
  String get capTemperatures;

  /// No description provided for @capFans.
  ///
  /// In en, this message translates to:
  /// **'Fan speeds'**
  String get capFans;

  /// No description provided for @capCpuClock.
  ///
  /// In en, this message translates to:
  /// **'Current CPU clock per core'**
  String get capCpuClock;

  /// No description provided for @capBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery charge, power and health'**
  String get capBattery;

  /// No description provided for @capReasonNoSensors.
  ///
  /// In en, this message translates to:
  /// **'This computer doesn\'t report it (common in virtual machines and some laptops).'**
  String get capReasonNoSensors;

  /// No description provided for @capReasonNoBattery.
  ///
  /// In en, this message translates to:
  /// **'No battery found.'**
  String get capReasonNoBattery;

  /// No description provided for @capReasonNeedsElevatedService.
  ///
  /// In en, this message translates to:
  /// **'Windows reports this only to programs with administrator rights or through a hardware driver. Planned for the background service with elevated rights.'**
  String get capReasonNeedsElevatedService;

  /// No description provided for @capReasonDriverFreeOnly.
  ///
  /// In en, this message translates to:
  /// **'Only what Windows shares with every program: the graphics card, drives and ACPI thermal zones, where this computer reports them. The CPU\'s and mainboard\'s own sensors can only be read through a hardware driver, which GlassTask doesn\'t install; administrator rights don\'t help here.'**
  String get capReasonDriverFreeOnly;

  /// No description provided for @capReasonGpuFansOnly.
  ///
  /// In en, this message translates to:
  /// **'Only the graphics card\'s fans. Case and CPU fans can only be read through a hardware driver, which GlassTask doesn\'t install; administrator rights don\'t help here.'**
  String get capReasonGpuFansOnly;

  /// No description provided for @capReasonNeedsDriver.
  ///
  /// In en, this message translates to:
  /// **'Windows has no interface for these sensors, not even for programs with administrator rights. Only a hardware driver can read them, and GlassTask doesn\'t install one: Store apps can\'t, and the common driver is blocked as unsafe.'**
  String get capReasonNeedsDriver;

  /// No description provided for @otherSensors.
  ///
  /// In en, this message translates to:
  /// **'Other sensors'**
  String get otherSensors;

  /// No description provided for @temperaturesTitle.
  ///
  /// In en, this message translates to:
  /// **'Temperatures'**
  String get temperaturesTitle;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'System log'**
  String get systemLogTitle;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'The messages of Windows (event log: System and Application) or Linux (systemd journal) in the span the charts show. Point at an entry to see its moment in every chart; point at a chart to find the entries of that moment.'**
  String get systemLogHint;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Errors'**
  String get systemLogFilterErrors;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get systemLogFilterWarnings;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get systemLogFilterAll;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Errors: errors and critical messages. Warnings: also warnings. All: also information.'**
  String get systemLogFilterHint;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry} other{{count} entries}}'**
  String systemLogCount(int count);

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'No entries in this span.'**
  String get systemLogNone;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Reading the system log…'**
  String get systemLogLoading;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'No system log can be read on this computer.'**
  String get systemLogUnavailable;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Only your own messages: the system\'s messages need membership in the group systemd-journal or adm.'**
  String get systemLogUserOnly;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Showing the newest {count}.'**
  String systemLogTruncated(int count);

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get systemLogLevelCritical;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get systemLogLevelError;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get systemLogLevelWarning;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Information'**
  String get systemLogLevelInfo;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Event ID {id}'**
  String systemLogEventId(int id);

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Copy message'**
  String get systemLogCopy;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Message copied.'**
  String get systemLogCopied;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'(no message)'**
  String get systemLogNoMessage;

  /// Dashboard: system log panel
  ///
  /// In en, this message translates to:
  /// **'Click to show the whole message.'**
  String get systemLogEntryHint;

  /// No description provided for @pausedReminder.
  ///
  /// In en, this message translates to:
  /// **'The charts are paused – click to go back to live.'**
  String get pausedReminder;

  /// Heading of the process comparison in the live panel
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get compareTitle;

  /// No description provided for @compareOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the comparison large'**
  String get compareOpen;

  /// No description provided for @compareEmpty.
  ///
  /// In en, this message translates to:
  /// **'Drag processes here from the process list to follow them side by side over time.'**
  String get compareEmpty;

  /// No description provided for @compareDropHere.
  ///
  /// In en, this message translates to:
  /// **'Drop here to follow this app over time.'**
  String get compareDropHere;

  /// No description provided for @compareDropMore.
  ///
  /// In en, this message translates to:
  /// **'Drop to add it to the comparison'**
  String get compareDropMore;

  /// No description provided for @compareChartHint.
  ///
  /// In en, this message translates to:
  /// **'Click to see it large. Holds still while the mouse is on it.'**
  String get compareChartHint;

  /// Process comparison: an app that had no process running at that moment
  ///
  /// In en, this message translates to:
  /// **'not running'**
  String get compareNotRunning;

  /// Process comparison: title of the chart of what each app read from the drives per second
  ///
  /// In en, this message translates to:
  /// **'Disk read'**
  String get compareDiskRead;

  /// Process comparison: title of the chart of what each app wrote to the drives per second
  ///
  /// In en, this message translates to:
  /// **'Disk written'**
  String get compareDiskWrite;

  /// No description provided for @compareHeld.
  ///
  /// In en, this message translates to:
  /// **'Holding still'**
  String get compareHeld;

  /// No description provided for @compareDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Compare processes'**
  String get compareDialogTitle;

  /// No description provided for @compareDialogEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to compare yet. Drag processes from the process list into “Compare” in the live panel, or choose “Compare over time” in a process\'s menu.'**
  String get compareDialogEmpty;

  /// No description provided for @actionCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare over time'**
  String get actionCompare;

  /// No description provided for @actionCompareRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from the comparison'**
  String get actionCompareRemove;

  /// No description provided for @compareShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get compareShow;

  /// Process comparison
  ///
  /// In en, this message translates to:
  /// **'The comparison holds up to {count} apps – remove one first.'**
  String compareFull(int count);

  /// Process comparison
  ///
  /// In en, this message translates to:
  /// **'Remove {app} from the comparison'**
  String compareRemove(String app);

  /// Process comparison
  ///
  /// In en, this message translates to:
  /// **'Holding still at {time} while the mouse is on a chart – still recording'**
  String compareHeldAt(String time);

  /// Process comparison
  ///
  /// In en, this message translates to:
  /// **'{app} is in the comparison'**
  String compareAdded(String app);

  /// No description provided for @popoverDragHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to move it aside'**
  String get popoverDragHint;

  /// No description provided for @heldByFlowStatus.
  ///
  /// In en, this message translates to:
  /// **'Holding still at {time} while the mouse is on the disk flow – still recording; the line in the charts marks its moment'**
  String heldByFlowStatus(String time);

  /// No description provided for @sensorsNotReportedShort.
  ///
  /// In en, this message translates to:
  /// **'Not reported by this computer: {list}.'**
  String sensorsNotReportedShort(String list);

  /// Link under the missing sensors to the capabilities page
  ///
  /// In en, this message translates to:
  /// **'Why? {page}'**
  String sensorsWhyLink(String page);

  /// Last line of a chart tooltip once a click pinned it: its process rows can be clicked.
  ///
  /// In en, this message translates to:
  /// **'Click a process for its details'**
  String get pinnedHint;

  /// Status line above the process list while its order is frozen
  ///
  /// In en, this message translates to:
  /// **'Order held since {time} while the mouse is on the list or its menu – the values still update'**
  String sortingHeldAt(String time);

  /// Label on the dashboard tiles while they show a moment instead of now
  ///
  /// In en, this message translates to:
  /// **'Values at {time}'**
  String tilesAt(String time);

  /// No description provided for @networkAppsTooltipTitle.
  ///
  /// In en, this message translates to:
  /// **'Apps at this moment'**
  String get networkAppsTooltipTitle;

  /// No description provided for @networkAppsIdle.
  ///
  /// In en, this message translates to:
  /// **'No app sent or received anything.'**
  String get networkAppsIdle;

  /// No description provided for @networkTotalsTitle.
  ///
  /// In en, this message translates to:
  /// **'Received and sent in the span shown'**
  String get networkTotalsTitle;

  /// No description provided for @networkTotalsAdaptersHint.
  ///
  /// In en, this message translates to:
  /// **'Everything the network adapters carried in this span. It can be more than the apps together: processes that ended between two readings, parts of the system without a process of their own and, on Linux, UDP (for example QUIC in browsers) are counted here only.'**
  String get networkTotalsAdaptersHint;

  /// No description provided for @networkAppsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Traffic per app needs administrator rights: start GlassTask as administrator, or install the background service in the settings.} linux{Traffic per app isn\'t available: this system doesn\'t share its socket statistics.} other{Traffic per app isn\'t available on this system yet.}}'**
  String networkAppsUnavailable(String os);

  /// No description provided for @capReasonAdminOrService.
  ///
  /// In en, this message translates to:
  /// **'Windows reports it only to programs with administrator rights: start GlassTask as administrator, or install the background service, which counts it for the app.'**
  String get capReasonAdminOrService;

  /// No description provided for @capReasonTcpOnly.
  ///
  /// In en, this message translates to:
  /// **'TCP connections only: Linux counts no bytes for UDP (for example QUIC in browsers). The adapter totals include everything.'**
  String get capReasonTcpOnly;

  /// No description provided for @capReasonOwnProcessesTcpOnly.
  ///
  /// In en, this message translates to:
  /// **'TCP connections of your own processes only; other users\' processes need root rights or the background service. Linux counts no bytes for UDP (for example QUIC in browsers).'**
  String get capReasonOwnProcessesTcpOnly;

  /// No description provided for @columnNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get columnNetwork;

  /// No description provided for @columnNetworkHint.
  ///
  /// In en, this message translates to:
  /// **'What the process received and sent over the network, per second (download + upload). Empty where it isn\'t known: on Windows without administrator rights or the background service; on Linux for other users\' processes.'**
  String get columnNetworkHint;

  /// No description provided for @columnDiskHint.
  ///
  /// In en, this message translates to:
  /// **'What the process read from and wrote to the drives, per second.'**
  String get columnDiskHint;

  /// No description provided for @columnDiskAllIoHint.
  ///
  /// In en, this message translates to:
  /// **'On Windows without administrator rights or the background service, this counts everything the process reads and writes – network, pipes and devices too – so it doesn\'t show who keeps the drive busy. Run GlassTask as administrator or turn on the background service to count only the drives.'**
  String get columnDiskAllIoHint;

  /// Tooltip on a process's disk rate: how it splits into reading and writing.
  ///
  /// In en, this message translates to:
  /// **'Read {read} · Write {write}'**
  String diskReadWrite(String read, String write);

  /// No description provided for @columnNetReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get columnNetReceived;

  /// No description provided for @columnNetSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get columnNetSent;

  /// No description provided for @clockShow.
  ///
  /// In en, this message translates to:
  /// **'click to show its chart'**
  String get clockShow;

  /// No description provided for @clockHide.
  ///
  /// In en, this message translates to:
  /// **'click to hide its chart'**
  String get clockHide;

  /// No description provided for @unattributedMemory.
  ///
  /// In en, this message translates to:
  /// **'Not in a listed process'**
  String get unattributedMemory;

  /// No description provided for @unattributedMemoryHint.
  ///
  /// In en, this message translates to:
  /// **'Memory in use that the processes listed here don\'t account for: {os, select, windows{the kernel and drivers, compressed memory, protected system processes this app may not look into, changed file data not yet written back, and memory that several processes share (each is shown with its private memory only)} macos{the kernel, compressed and wired memory, and system processes this app may not look into. Memory that several processes share is counted for each of them, so the processes can also add up to more than the total} other{the kernel, its buffers and slabs, and processes of other users this app may not look into. Memory that several processes share is counted for each of them, so the processes can also add up to more than the total}}.'**
  String unattributedMemoryHint(String os);

  /// Tooltip of the header button that shrinks the app to a small, frameless window above all other windows.
  ///
  /// In en, this message translates to:
  /// **'Mini view: a small window that stays on top of other apps'**
  String get miniViewEnter;

  /// No description provided for @miniViewExit.
  ///
  /// In en, this message translates to:
  /// **'Back to the full view'**
  String get miniViewExit;

  /// Short label for memory in the small mini view window; screen readers read the full word.
  ///
  /// In en, this message translates to:
  /// **'RAM'**
  String get miniMemory;

  /// Label of a temperature row on the CPU and GPU pages
  ///
  /// In en, this message translates to:
  /// **'Temperature'**
  String get sensorTemperature;

  /// Label of a graphics card's fan row
  ///
  /// In en, this message translates to:
  /// **'Fan'**
  String get sensorFan;

  /// Card on the CPU page with its temperature and clock
  ///
  /// In en, this message translates to:
  /// **'CPU sensors'**
  String get cpuSensorsTitle;

  /// Fills {list} of sensorsNotReportedShort on the CPU page
  ///
  /// In en, this message translates to:
  /// **'CPU temperature'**
  String get missingCpuTemperature;

  /// Settings section: whether the app itself starts when the user signs in.
  ///
  /// In en, this message translates to:
  /// **'Startup'**
  String get autostartTitle;

  /// Switch in the settings that starts the app at sign-in.
  ///
  /// In en, this message translates to:
  /// **'{os, select, windows{Start with Windows} other{Start when I sign in}}'**
  String autostartLabel(String os);

  /// No description provided for @autostartHint.
  ///
  /// In en, this message translates to:
  /// **'Opens minimised when you sign in, so charts and history are already running when you need them.'**
  String get autostartHint;

  /// The user switched the app's startup task off in Windows Settings; apps can't switch it on again themselves.
  ///
  /// In en, this message translates to:
  /// **'Switched off in Windows\' settings. Only there can it be switched on again, under Apps > Startup.'**
  String get autostartBlockedHint;

  /// No description provided for @autostartOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Windows settings'**
  String get autostartOpenSettings;

  /// No description provided for @autostartPolicyHint.
  ///
  /// In en, this message translates to:
  /// **'Set by your administrator.'**
  String get autostartPolicyHint;

  /// No description provided for @autostartFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t be changed: {message}'**
  String autostartFailed(String message);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
