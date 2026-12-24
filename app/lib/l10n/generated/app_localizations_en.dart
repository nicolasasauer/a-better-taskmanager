// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'GlassTask';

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
  String sampleIntervalShort(int milliseconds) {
    return '$milliseconds ms';
  }

  @override
  String get sampleIntervalRecommended => 'recommended';

  @override
  String sampleIntervalTaskManagerHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'macos': 'Activity Monitor: every 5 s by default, every 1 s at most',
      'other': 'Windows Task Manager: 1000 ms by default, 500 ms at most',
    });
    return '$_temp0';
  }

  @override
  String get navOverview => 'Overview';

  @override
  String get navProcesses => 'Processes';

  @override
  String get searchClear => 'Clear search (Esc)';

  @override
  String get searchMatchCommandLine => 'command line';

  @override
  String get searchMatchPublisher => 'publisher';

  @override
  String get searchMatchPath => 'path';

  @override
  String get columnDiskRead => 'Read';

  @override
  String get columnDiskWrite => 'Write';

  @override
  String get columnStarted => 'Started';

  @override
  String get columnsButton => 'Columns';

  @override
  String get columnsHint =>
      'Name always comes first; top to bottom is left to right.';

  @override
  String columnMoveLeft(String column) {
    return 'Move $column left';
  }

  @override
  String columnMoveRight(String column) {
    return 'Move $column right';
  }

  @override
  String get columnsReset => 'Reset to defaults';

  @override
  String get columnNoData => 'No data on this computer';

  @override
  String get columnNoRoom => 'Needs a wider window';

  @override
  String get exportButton => 'Export…';

  @override
  String get exportTitle => 'Export data';

  @override
  String get exportIntro =>
      'Save your data as a file for a spreadsheet or your own tools. Exporting is always free – the data is yours.';

  @override
  String get exportProcesses => 'Process list (now)';

  @override
  String exportProcessesHint(int count) {
    return '$count processes: CPU, memory, disk, GPU, start time and program';
  }

  @override
  String get exportSystemHistory => 'System history';

  @override
  String get exportSystemHistoryHint =>
      'CPU, memory, swap, paging, disk, network and GPU over time, average and peak';

  @override
  String get exportProcessHistory => 'Process history';

  @override
  String get exportProcessHistoryHint =>
      'The busiest processes of every recorded moment';

  @override
  String get exportRange => 'Time range';

  @override
  String exportRangeMinutes(int count) {
    return 'Last $count minutes';
  }

  @override
  String exportRangeHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Last $count hours',
      one: 'Last hour',
    );
    return '$_temp0';
  }

  @override
  String exportRangeDays(int count) {
    return 'Last $count days';
  }

  @override
  String get exportRangeAll => 'Everything recorded';

  @override
  String exportOnlyMatching(int count) {
    return 'Only the $count processes that match the search';
  }

  @override
  String get exportFormat => 'Format';

  @override
  String get exportCsvHint =>
      'CSV: one row per line, comma-separated, the unit in each column name (e.g. memory_bytes). Opens in any spreadsheet.';

  @override
  String get exportJsonHint =>
      'JSON: the same table, plus what each column means and the time range covered.';

  @override
  String get exportSave => 'Save…';

  @override
  String exportDone(int rows, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      rows,
      locale: localeName,
      other: 'Exported $rows rows to $file.',
      one: 'Exported 1 row to $file.',
    );
    return '$_temp0';
  }

  @override
  String exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get chartExportButton => 'Export this chart\'s data…';

  @override
  String chartExportTitle(String chart) {
    return 'Export: $chart';
  }

  @override
  String chartExportIntro(String span) {
    return 'Saves what the chart shows for $span: every line and app, each in its own unit. The times inside the file are UTC.';
  }

  @override
  String get storedExportButton => 'Export all stored data…';

  @override
  String get storedExportTitle => 'Export all stored data';

  @override
  String get storedExportIntro =>
      'Saves everything the history holds, from the oldest recorded moment until now, as four files in a folder you choose:';

  @override
  String get storedExportDevices => 'Device history';

  @override
  String get storedExportDevicesHint =>
      'Each drive, network adapter, GPU engine and sensor over time, average and peak';

  @override
  String get storedExportEvents => 'Events';

  @override
  String get storedExportEventsHint =>
      'CPU spikes, busy drives, swapping, big files and the other events of the timeline';

  @override
  String storedExportDone(int files, int rows, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files files',
      one: '1 file',
    );
    String _temp1 = intl.Intl.pluralLogic(
      rows,
      locale: localeName,
      other: '$rows rows',
      one: '1 row',
    );
    return '$_temp0 with $_temp1 saved to $folder.';
  }

  @override
  String get searchProcessesHint =>
      'Search name, path, command line, publisher or PID (Ctrl+F)';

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
  String get processesLiveStatus =>
      'Live – while the mouse is on the list, the order stays put so rows don\'t jump';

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
      'Click a chart to see which processes were busy at that moment; the mouse wheel moves back in time, Ctrl + wheel or dragging across it zooms in.';

  @override
  String get selectMomentHintTouch =>
      'Tap a chart to see which processes were busy at that moment; drag across it to zoom in.';

  @override
  String get timelineSliderLabel => 'Position in the history';

  @override
  String appGroupCount(int count) {
    return ' ($count)';
  }

  @override
  String get diskActivityTitle => 'Disk activity (all drives)';

  @override
  String topProcessesAt(String time) {
    return 'Busiest processes at $time';
  }

  @override
  String get noBusyProcesses => 'None';

  @override
  String get chartTooltipProcesses => 'Busiest processes';

  @override
  String get chartTooltipProcessesMemory => 'Most memory';

  @override
  String get chartTooltipProcessesSwap => 'Most swapped out';

  @override
  String get chartTooltipClickHint => 'Click for details';

  @override
  String chartTooltipCount(int count) {
    return '×$count';
  }

  @override
  String get unattributedDisk => 'Not attributed to a process';

  @override
  String get unattributedDiskHint =>
      'Read or written on the drives but not charged to any process: usually files opened through memory mapping (an AI model or a game being loaded), the file cache writing back, or the system itself. Windows and Linux do not say which program caused it.';

  @override
  String ownProcessName(String name) {
    return '$name (this app)';
  }

  @override
  String get close => 'Close';

  @override
  String heldStatus(String time) {
    return 'Holding still at $time while the mouse is on the chart – still recording; click to keep it';
  }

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
      'This is GlassTask itself – the app will close.';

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
    return 'Swap: $used / $total';
  }

  @override
  String pageFileUsage(String used, String total) {
    return 'Page file: $used / $total';
  }

  @override
  String get noSwap => 'No swap configured';

  @override
  String get noPageFile => 'No page file';

  @override
  String commitUsage(String used, String limit) {
    return 'Committed: $used / $limit';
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

  @override
  String get network => 'Network';

  @override
  String get networkTitle => 'Network (all adapters)';

  @override
  String get noNetworkAdapters => 'No network adapter found';

  @override
  String get diskActiveTitle => 'Disk active time (busiest drive)';

  @override
  String diskActiveTooltip(String percent, String drive) {
    return '$percent · $drive';
  }

  @override
  String get drivesIdle => 'all drives idle';

  @override
  String get drivesTitle => 'Drives';

  @override
  String driveActivity(String active, String read, String write) {
    return 'Active $active · Read $read · Write $write';
  }

  @override
  String driveNumber(int number) {
    return 'Disk $number';
  }

  @override
  String driveNumberLetters(int number, String letters) {
    return 'Disk $number ($letters)';
  }

  @override
  String get diskActiveHint =>
      'Active time is the share of time a drive was busy. At 100 % it can\'t keep up, and apps waiting for it feel slow – even if it transfers little data.';

  @override
  String logicalCoresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count logical cores',
      one: '1 logical core',
    );
    return '$_temp0';
  }

  @override
  String networkDown(String rate) {
    return 'Down $rate';
  }

  @override
  String networkUp(String rate) {
    return 'Up $rate';
  }

  @override
  String get navConnections => 'Connections';

  @override
  String get searchConnectionsHint =>
      'Search by process, address or port (Ctrl+F)';

  @override
  String get connectionsActive => 'Active';

  @override
  String get connectionsListening => 'Listening';

  @override
  String get connectionsAll => 'All';

  @override
  String tableSortBy(String column) {
    return 'Sort by $column';
  }

  @override
  String tableSortedAscending(String column) {
    return '$column, sorted ascending';
  }

  @override
  String tableSortedDescending(String column) {
    return '$column, sorted descending';
  }

  @override
  String get columnProtocol => 'Protocol';

  @override
  String get columnLocal => 'Local address';

  @override
  String get columnRemote => 'Remote address';

  @override
  String get columnState => 'State';

  @override
  String get stateListen => 'Listening';

  @override
  String get stateConnecting => 'Connecting';

  @override
  String get stateEstablished => 'Connected';

  @override
  String get stateClosing => 'Closing';

  @override
  String get stateTimeWait => 'Closed recently';

  @override
  String get stateClosed => 'Closed';

  @override
  String get stateUnknown => 'Unknown';

  @override
  String get ownerUnknown => 'Unknown process';

  @override
  String get ownerUnknownHint =>
      'This connection belongs to another user\'s process. The background service can show which one.';

  @override
  String connectionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count connections',
      one: '1 connection',
    );
    return '$_temp0';
  }

  @override
  String connectionsProcessFilter(String name, int pid) {
    return 'Process: $name ($pid)';
  }

  @override
  String get removeFilter => 'Remove filter';

  @override
  String get noConnectionsMatch => 'No matching connections';

  @override
  String get actionShowConnections => 'Show network connections';

  @override
  String get listeningHint =>
      'Listening ports wait for incoming connections from other programs or computers.';

  @override
  String get reachLocal => 'Local only';

  @override
  String get reachLocalHint =>
      'Only programs on this computer can connect (loopback address).';

  @override
  String get reachNetwork => 'Network';

  @override
  String get reachNetworkHint =>
      'Other computers can connect too, unless a firewall blocks them.';

  @override
  String get gpu => 'GPU';

  @override
  String get gpuUsageTitle => 'GPU usage (busiest engine)';

  @override
  String get gpuUsageHint =>
      'Like the Windows Task Manager, a GPU\'s usage is that of its busiest engine (3D, copy, video …). If 3D stays near 100 % while gaming, the graphics card is the limit.';

  @override
  String gpuTooltip(String percent, String gpu, String engine) {
    return '$percent · $gpu ($engine)';
  }

  @override
  String get gpusIdle => 'no GPU active';

  @override
  String get gpusTitle => 'Graphics cards';

  @override
  String gpuDedicatedOfTotal(String used, String total) {
    return 'Dedicated memory: $used of $total';
  }

  @override
  String gpuDedicatedUsed(String used) {
    return 'Dedicated memory: $used';
  }

  @override
  String gpuSharedOfTotal(String used, String total) {
    return 'Shared memory: $used of $total';
  }

  @override
  String gpuSharedUsed(String used) {
    return 'Shared memory: $used';
  }

  @override
  String get gpuMemoryHint =>
      'Dedicated memory (VRAM) is on the graphics card. Shared memory is main memory the GPU uses when VRAM runs out or on integrated graphics – it is much slower.';

  @override
  String gpuVram(String used, String total) {
    return '$used of $total VRAM';
  }

  @override
  String get gpuNoEngineData => 'This driver doesn\'t report GPU usage.';

  @override
  String get gpuEngineGraphics => '3D';

  @override
  String get gpuEngineCompute => 'Compute';

  @override
  String get gpuEngineCopy => 'Copy';

  @override
  String get gpuEngineVideo => 'Video';

  @override
  String get gpuEngineVideoDecode => 'Video decode';

  @override
  String get gpuEngineVideoEncode => 'Video encode';

  @override
  String get gpuEngineVideoProcessing => 'Video processing';

  @override
  String get gpuEngineOther => 'Other';

  @override
  String get eventsTitle => 'Events';

  @override
  String get eventsHint =>
      'Notable moments in the time span shown: load spikes, programs that started or ended, and background work such as virus scans or updates. They are also marked in the charts. Click one to see what was busy then.';

  @override
  String get eventsNone => 'Nothing notable in this time span';

  @override
  String eventsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count events',
      one: '1 event',
    );
    return '$_temp0';
  }

  @override
  String eventCpuSpike(String percent, String process) {
    return 'CPU at $percent – mostly $process';
  }

  @override
  String eventDiskBusy(String drive) {
    return '$drive fully busy';
  }

  @override
  String get eventSwapping => 'Memory short – swapping to disk began';

  @override
  String eventProcessStarted(String process) {
    return '$process started';
  }

  @override
  String eventProcessEnded(String process) {
    return '$process ended';
  }

  @override
  String eventAntivirusScan(String process) {
    return 'Virus scan ($process)';
  }

  @override
  String eventSystemUpdate(String process) {
    return 'System update ($process)';
  }

  @override
  String eventSearchIndexing(String process) {
    return 'Search indexing ($process)';
  }

  @override
  String eventMaintenance(String process) {
    return 'Maintenance task ($process)';
  }

  @override
  String eventCrashReport(String process) {
    return 'A program crashed – error report by $process';
  }

  @override
  String get eventShowHint => 'Show this moment';

  @override
  String get settingsTooltip => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get save => 'Save';

  @override
  String get historyTitle => 'History';

  @override
  String get historyLocalHint =>
      'Kept only on this computer and never sent anywhere.';

  @override
  String get historyFullLabel => 'Full detail for';

  @override
  String get historyFullHelp => 'Every sample, as shown live.';

  @override
  String get historyDownsampledLabel => 'Minute summaries for';

  @override
  String get historyDownsampledHelp =>
      'Average and peak of each minute, so short spikes stay visible.';

  @override
  String durationMinutes(int count) {
    return '$count min';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours',
      one: '1 hour',
    );
    return '$_temp0';
  }

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String historyOptionRecommended(String option) {
    return '$option (recommended)';
  }

  @override
  String historyOptionSize(String size) {
    return 'about $size';
  }

  @override
  String historyEstimate(String size) {
    return 'Expected size: about $size';
  }

  @override
  String get historyEstimateSame => 'Current setting';

  @override
  String historyEstimateMore(String size) {
    return '$size more than now';
  }

  @override
  String historyEstimateLess(String size) {
    return '$size less than now';
  }

  @override
  String get historyEstimateHint =>
      'Estimated for the current update interval; the real size can differ by about 20%.';

  @override
  String historyCurrentSize(String size) {
    return 'Uses $size on disk now';
  }

  @override
  String get historyCurrentSizeLoading => 'Measuring the space used…';

  @override
  String historyUnavailable(String error) {
    return 'History is not available: $error';
  }

  @override
  String get historyDelete => 'Delete history';

  @override
  String get historyDeleteTitle => 'Delete the stored history?';

  @override
  String get historyDeleteBody =>
      'Everything recorded so far is removed. Recording goes on.';

  @override
  String timeRangeHours(int hours) {
    return '$hours h';
  }

  @override
  String timeRangeDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(int hours) {
    return '$hours h ago';
  }

  @override
  String daysAgo(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String get chartAverage => 'Average';

  @override
  String get chartPeak => 'Peak';

  @override
  String get chartLegendHint =>
      'From the stored history: the area is the average of each span, the line its highest value.';

  @override
  String tooltipAveragePeak(String time, String average, String peak) {
    return '$time\nAverage $average\nPeak $peak';
  }

  @override
  String get historyLoading => 'Loading…';

  @override
  String get chartRangeTooltip => 'Time span';

  @override
  String get navFileLocks => 'Locked files';

  @override
  String get fileLocksTitle => 'Who is using this file?';

  @override
  String get fileLocksIntro =>
      'Finds the programs that keep a file or folder open, so it can\'t be deleted, moved or renamed.';

  @override
  String get fileLocksPathLabel => 'File or folder';

  @override
  String get fileLocksPathHint => 'Path, or drop a file onto this page';

  @override
  String get fileLocksChooseFile => 'Choose file…';

  @override
  String get fileLocksChooseFolder => 'Choose folder…';

  @override
  String get fileLocksCheck => 'Check';

  @override
  String get fileLocksCheckAgain => 'Check again';

  @override
  String get fileLocksDropHere => 'Drop to check who is using it';

  @override
  String get fileLocksIdle =>
      'Drop a file or folder onto this page, choose one, or enter its path.';

  @override
  String get fileLocksChecking => 'Checking…';

  @override
  String get fileLocksNotFound => 'This file or folder doesn\'t exist.';

  @override
  String get fileLocksFree => 'No program is using it.';

  @override
  String get fileLocksFreeHint =>
      'If it still can\'t be deleted, check whether it is read-only and whether you may change it.';

  @override
  String fileLocksUsers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count programs are using it',
      one: '1 program is using it',
    );
    return '$_temp0';
  }

  @override
  String get fileUseOpen => 'Open';

  @override
  String get fileUseWorkingDirectory => 'Working folder';

  @override
  String get fileUseExecutable => 'Running program';

  @override
  String get fileUseMapped => 'Loaded into memory';

  @override
  String fileLocksPid(int pid) {
    return 'PID $pid';
  }

  @override
  String fileLocksService(String name) {
    return 'Service $name';
  }

  @override
  String get fileLocksCritical =>
      'System process – ending it stops the computer';

  @override
  String fileLocksUnchecked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count processes of other users could not be checked; that needs administrator rights.',
      one: '1 process of another user could not be checked; that needs administrator rights.',
    );
    return '$_temp0';
  }

  @override
  String get fileLocksUncheckedSome =>
      'Some processes of other users could not be checked; that needs administrator rights.';

  @override
  String fileLocksTruncated(int count) {
    return 'Only the first $count files of the folder were checked.';
  }

  @override
  String get fileLocksFolderNote =>
      'Windows reports open files only: a program whose working folder is inside isn\'t found.';

  @override
  String fileLocksError(String error) {
    return 'The check failed: $error';
  }

  @override
  String get navStartup => 'Startup';

  @override
  String get startupTitle => 'Programs that start with the computer';

  @override
  String get startupIntro =>
      'They start when you sign in and can make starting up slower. Switching one off doesn\'t uninstall it – it only stops it from starting by itself.';

  @override
  String startupSummary(int on, int total) {
    return '$on of $total start automatically';
  }

  @override
  String get startupEmpty => 'No programs start with the computer.';

  @override
  String get startupLoading => 'Looking for startup programs…';

  @override
  String get startupScopeUser => 'Only you';

  @override
  String get startupScopeAll => 'All users';

  @override
  String startupRunning(String memory) {
    return 'Running now · $memory';
  }

  @override
  String get startupNeedsAdmin => 'Changing it needs administrator rights';

  @override
  String startupSwitchLabel(String name) {
    return 'Start $name automatically';
  }

  @override
  String startupResultOn(String name) {
    return '$name now starts with the computer.';
  }

  @override
  String startupResultOff(String name) {
    return '$name no longer starts by itself.';
  }

  @override
  String startupResultGone(String name) {
    return '$name is no longer in the startup list.';
  }

  @override
  String startupResultDenied(String name) {
    return 'Changing $name needs administrator rights.';
  }

  @override
  String startupResultFailed(String name, String error) {
    return '$name could not be changed: $error';
  }

  @override
  String get startupCopyCommand => 'Copy command';

  @override
  String get startupCommandCopied => 'Command copied.';

  @override
  String get startupRefresh => 'Refresh';

  @override
  String get navConnectionsShort => 'Network';

  @override
  String get navFileLocksShort => 'Locked?';

  @override
  String get startupTabPrograms => 'Programs';

  @override
  String get startupTabServices => 'Services';

  @override
  String get servicesTitle => 'Background services';

  @override
  String get servicesIntro =>
      'Services run in the background without a window, many of them for the system itself. Stopping one can make other things stop working.';

  @override
  String get servicesLoading => 'Reading the services…';

  @override
  String servicesUnavailable(String reason) {
    return 'Services can\'t be read here: $reason';
  }

  @override
  String get servicesSearch => 'Search services';

  @override
  String get servicesFilterRunning => 'Running';

  @override
  String get servicesFilterAll => 'All';

  @override
  String servicesCount(int shown, int total) {
    return '$shown of $total services';
  }

  @override
  String get servicesNoMatch => 'No service matches.';

  @override
  String get serviceRunning => 'Running';

  @override
  String get serviceStopped => 'Stopped';

  @override
  String get serviceStarting => 'Starting…';

  @override
  String get serviceStopping => 'Stopping…';

  @override
  String get servicePaused => 'Paused';

  @override
  String get serviceFailed => 'Failed';

  @override
  String get serviceOther => 'Unknown';

  @override
  String get serviceStartAutomatic => 'Starts automatically';

  @override
  String get serviceStartDelayed => 'Starts automatically, delayed';

  @override
  String get serviceStartManual => 'Starts when needed';

  @override
  String get serviceStartDisabled => 'Disabled';

  @override
  String get serviceUserService => 'Your session';

  @override
  String get serviceStart => 'Start';

  @override
  String get serviceStop => 'Stop';

  @override
  String get serviceRestart => 'Restart';

  @override
  String get serviceCopyName => 'Copy service name';

  @override
  String get serviceNameCopied => 'Service name copied.';

  @override
  String serviceConfirmStopTitle(String name) {
    return 'Stop $name?';
  }

  @override
  String serviceConfirmRestartTitle(String name) {
    return 'Restart $name?';
  }

  @override
  String get serviceConfirmBody =>
      'Programs and parts of the system that use this service may stop working until it runs again.';

  @override
  String serviceResultStarted(String name) {
    return '$name is starting.';
  }

  @override
  String serviceResultStopped(String name) {
    return '$name is stopping.';
  }

  @override
  String serviceResultRestarted(String name) {
    return '$name is restarting.';
  }

  @override
  String serviceResultGone(String name) {
    return '$name no longer exists.';
  }

  @override
  String serviceResultDenied(String name) {
    return 'Starting or stopping $name needs administrator rights.';
  }

  @override
  String serviceResultFailed(String name, String error) {
    return '$name could not be changed: $error';
  }

  @override
  String get servicesNeedAdmin =>
      'Starting and stopping services needs administrator rights.';

  @override
  String get navStorage => 'Storage';

  @override
  String get navMore => 'More';

  @override
  String get storageTitle => 'What takes up space?';

  @override
  String get storageIntro =>
      'Reads the folders once, when you start it, at low priority – so the computer stays responsive meanwhile. Nothing is changed or deleted.';

  @override
  String storageVolumeFree(String free, String total) {
    return '$free free of $total';
  }

  @override
  String get storageAnalyze => 'Analyse';

  @override
  String get storageChooseFolder => 'Analyse a folder…';

  @override
  String storageScanning(String files, String size) {
    return 'Reading folders… $files files, $size';
  }

  @override
  String get storageCancel => 'Stop';

  @override
  String get storageCancelled => 'Stopped early – the sizes are incomplete.';

  @override
  String storageSummary(String size, String files, String duration) {
    return '$size in $files files · read in $duration';
  }

  @override
  String storageUnreadable(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString folders could not be read (no permission).',
      one: '1 folder could not be read (no permission).',
    );
    return '$_temp0';
  }

  @override
  String get storageFilesHere => 'Files in this folder';

  @override
  String storageFileCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get storageEmptyFolder => 'This folder is empty.';

  @override
  String get storageTabFolders => 'Folders';

  @override
  String get storageTabLargest => 'Largest files';

  @override
  String get storageUp => 'Up one level';

  @override
  String get storageOpenFolder => 'Open in file manager';

  @override
  String get storageNotFound => 'This folder doesn\'t exist.';

  @override
  String get storageNotAFolder => 'That is a file, not a folder.';

  @override
  String storageFailed(String error) {
    return 'The analysis failed: $error';
  }

  @override
  String get storageStale =>
      'The result is no longer available. Analyse again.';

  @override
  String get storageNoVolumes => 'No drives found. Analyse a folder instead.';

  @override
  String get storageNewScan => 'Analyse something else';

  @override
  String storageShare(String percent) {
    return '$percent of this folder';
  }

  @override
  String durationSeconds(int count) {
    return '$count s';
  }

  @override
  String get capTitle => 'What works on this computer';

  @override
  String get capIntro =>
      'Checked live on this computer. Some features need more rights, others the optional background service.';

  @override
  String capRunningElevated(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Running as administrator',
      'other': 'Running as root',
    });
    return '$_temp0';
  }

  @override
  String capRunningStandard(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Running without administrator rights',
      'other': 'Running without root rights',
    });
    return '$_temp0';
  }

  @override
  String capElevateHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Start the app as administrator (right-click, then “Run as administrator”) to unlock the features that need it.',
      'other': 'Root rights unlock the features that need them. Running the whole app as root is not recommended.',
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

    return '$availableString available · $partialString partly · $missingString not available';
  }

  @override
  String get capCheckAgain => 'Check again';

  @override
  String get capAvailable => 'Available';

  @override
  String get capPartial => 'Partly';

  @override
  String get capMissing => 'Not available';

  @override
  String capReasonNeedsAdmin(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'administrator',
      'other': 'root',
    });
    return 'Needs $_temp0 rights.';
  }

  @override
  String capReasonSomeNeedAdmin(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'administrator',
      'other': 'root',
    });
    return 'Some items need $_temp0 rights.';
  }

  @override
  String get capReasonOwnProcessesOnly =>
      'Only for your own processes; other users\' processes need root rights.';

  @override
  String get capReasonUserServicesOnly =>
      'Only your own user services; system services need root rights.';

  @override
  String get capReasonDriverDependent =>
      'Depends on the graphics driver; not every driver reports usage per process.';

  @override
  String get capReasonNoGpu => 'No supported graphics card found.';

  @override
  String get capReasonNoServiceManager =>
      'No service manager found on this system.';

  @override
  String get capReasonNeedsService =>
      'Needs the optional background service, which isn\'t installed.';

  @override
  String get capSystemTotals => 'CPU, memory and swap totals';

  @override
  String get capProcessList => 'Process list with CPU and memory';

  @override
  String get capOtherProcessDetails =>
      'Path and command line of other users\' processes';

  @override
  String get capDiskIoPerProcess => 'Disk reads and writes per process';

  @override
  String get capConnectionsPerProcess => 'Network connections per process';

  @override
  String get capFileLocks => 'Which program is using a file';

  @override
  String get capGpuPerProcess => 'GPU usage per process';

  @override
  String get capEndOtherProcesses => 'End other users\' processes';

  @override
  String get capServicesView => 'View services';

  @override
  String get capServicesControl => 'Start and stop services';

  @override
  String get capStartupChange => 'Switch startup programs on and off';

  @override
  String get capStorageScan => 'Storage analysis (reads the folders)';

  @override
  String get capStorageFast => 'Fast storage analysis and space history';

  @override
  String get capFileLevelIo => 'Which file is being read or written';

  @override
  String get capBandwidthPerProcess => 'Bandwidth per process';

  @override
  String get capBackgroundHistory => 'Record history while the app is closed';

  @override
  String get capFileChangesAnytime =>
      'Notice big new files on whole drives, also while the app is closed';

  @override
  String get capRemoteAccess => 'Remote access from a phone';

  @override
  String get capTitleShort => 'This computer';

  @override
  String get storageTabChanges => 'Changes';

  @override
  String storageChangesSince(String date, String delta) {
    return 'Since $date: $delta';
  }

  @override
  String storageChangesTotals(String before, String after) {
    return '$before then, $after now';
  }

  @override
  String get storageChangesFirst =>
      'This first analysis of the folder is now remembered. Analyse it again later – in a few days, say – to see which folders grew and where caches filled up.';

  @override
  String storageChangesNone(String size) {
    return 'No folder changed by more than $size since then.';
  }

  @override
  String get storageChangesUnavailable =>
      'Earlier analyses are kept with the history, which is not available.';

  @override
  String get storageChangesPrivacy =>
      'Only folder paths and sizes are kept, on this computer; deleting the history deletes them too.';

  @override
  String get storageChangeNew => 'new';

  @override
  String get storageChangeGone => 'gone';

  @override
  String get storageChangeCache => 'cache';

  @override
  String get storageChangeCacheHint =>
      'A cache or temporary folder: programs fill it on their own, and it can usually be cleaned up.';

  @override
  String get storageTabCleanup => 'Clean up';

  @override
  String get cleanupIntro =>
      'Suggestions only – nothing is removed until you choose it, and everything goes to the recycle bin first.';

  @override
  String cleanupTotal(String size) {
    return 'Up to $size can be freed here';
  }

  @override
  String get cleanupNothing => 'Nothing to clean up found in this folder.';

  @override
  String cleanupBrowserCache(String name) {
    return '$name cache';
  }

  @override
  String get cleanupBrowserCacheWhat =>
      'Copies of web pages and images the browser keeps to load sites faster.';

  @override
  String get cleanupBrowserCacheAfter =>
      'The browser downloads them again, so the first page loads are a bit slower. Close the browser first, otherwise files in use stay.';

  @override
  String get cleanupThumbnails => 'Thumbnail cache';

  @override
  String get cleanupThumbnailsWhat =>
      'Small preview images of your pictures and videos.';

  @override
  String get cleanupThumbnailsAfter =>
      'They are created again when you open a folder.';

  @override
  String cleanupPackageCache(String name) {
    return '$name download cache';
  }

  @override
  String get cleanupPackageCacheWhat =>
      'Packages a developer tool downloaded once and keeps in case they\'re needed again.';

  @override
  String get cleanupPackageCacheAfter =>
      'They are downloaded again when a project needs them.';

  @override
  String get cleanupTemp => 'Temporary files';

  @override
  String get cleanupTempWhat =>
      'Files programs created for short-term use and left behind more than a day ago.';

  @override
  String get cleanupTempAfter =>
      'Nothing is lost. Newer files and files still in use are skipped.';

  @override
  String get cleanupCrashDumps => 'Crash reports';

  @override
  String get cleanupCrashDumpsWhat =>
      'Memory dumps and reports written when programs crashed.';

  @override
  String get cleanupCrashDumpsAfter =>
      'They are only needed to analyse those crashes.';

  @override
  String get cleanupWindowsUpdate => 'Windows Update downloads';

  @override
  String get cleanupWindowsUpdateWhat =>
      'Update files Windows has already installed.';

  @override
  String get cleanupWindowsUpdateAfter =>
      'Windows downloads them again if it needs them.';

  @override
  String get cleanupRecycleBin => 'Recycle bin';

  @override
  String get cleanupRecycleBinWhat => 'Files you deleted earlier.';

  @override
  String get cleanupRecycleBinAfter =>
      'Emptying it removes them for good – this can\'t be undone.';

  @override
  String cleanupBuildFolder(String name) {
    return 'Build output of “$name”';
  }

  @override
  String cleanupBuildFolderWhat(String folder, int days) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);

    return 'The $folder folder of a project that hasn\'t changed for $daysString days.';
  }

  @override
  String get cleanupBuildFolderAfter =>
      'The next build of the project creates it again and takes longer.';

  @override
  String get cleanupMove => 'Move to recycle bin';

  @override
  String get cleanupEmpty => 'Empty recycle bin';

  @override
  String get cleanupNeedsAdmin => 'Needs administrator rights.';

  @override
  String get cleanupConfirmMove => 'Move to the recycle bin?';

  @override
  String cleanupConfirmMoveBody(String what, String size) {
    return '$what ($size). You can restore it from the recycle bin.';
  }

  @override
  String get cleanupConfirmEmpty => 'Empty the recycle bin?';

  @override
  String cleanupConfirmEmptyBody(String size) {
    return '$size are removed for good. This can\'t be undone.';
  }

  @override
  String get cleanupDone =>
      'Moved to the recycle bin. Empty it to free the space.';

  @override
  String get cleanupEmptied => 'Recycle bin emptied.';

  @override
  String cleanupPartly(int moved, int failed) {
    final intl.NumberFormat movedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String movedString = movedNumberFormat.format(moved);
    final intl.NumberFormat failedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String failedString = failedNumberFormat.format(failed);

    return '$movedString moved; $failedString are in use and stayed.';
  }

  @override
  String get cleanupGone => 'Already gone.';

  @override
  String get cleanupDenied => 'Not allowed – this needs more rights.';

  @override
  String get cleanupOutdated =>
      'This result is no longer current – analyse again.';

  @override
  String get cleanupFailed => 'Couldn\'t clean this up.';

  @override
  String get capReasonServiceStopped =>
      'The background service is installed but not running.';

  @override
  String get capReasonPlanned =>
      'Planned for a later version of the background service.';

  @override
  String get agentTitle => 'Background service';

  @override
  String agentExplain(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Records the system history while the app is closed, and notices big new files on whole drives and counts each app\'s network traffic, so you can look back at what happened. It runs in the background with administrator rights at low priority; installing asks for them once.',
      'other': 'Records the system history while the app is closed, and notices big new files on whole drives and counts each app\'s network traffic, so you can look back at what happened. It runs in the background with root rights at low priority; installing asks for them once.',
    });
    return '$_temp0';
  }

  @override
  String get agentRunning => 'Running';

  @override
  String get agentStopped => 'Installed, but not running';

  @override
  String get agentNotInstalled => 'Not installed';

  @override
  String get agentInstall => 'Install';

  @override
  String get agentReinstall => 'Start again';

  @override
  String get agentRemove => 'Remove';

  @override
  String get agentNotBundled =>
      'This build doesn\'t include the background service.';

  @override
  String get agentDeclined =>
      'Nothing changed – the request for more rights was declined.';

  @override
  String agentFailed(String message) {
    return 'That didn\'t work: $message';
  }

  @override
  String get agentRemoveTitle => 'Remove the background service?';

  @override
  String get agentRemoveBody =>
      'It stops, and the history it recorded is deleted. The history the app records while it\'s open stays.';

  @override
  String zoomedTo(String from, String to) {
    return '$from – $to';
  }

  @override
  String zoomedStatus(String span) {
    return 'Zoomed in: $span';
  }

  @override
  String get zoomReset => 'Whole span';

  @override
  String get disk => 'Disk';

  @override
  String get livePanelTitle => 'Live';

  @override
  String get livePanelHide => 'Hide the live panel';

  @override
  String get livePanelShow => 'Show the live panel';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceHint =>
      'Applied right away. “System” follows the light or dark setting of your computer.';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeToDark => 'Switch to dark mode';

  @override
  String get themeToLight => 'Switch to light mode';

  @override
  String get swapChartTitle => 'Swap in use';

  @override
  String get pageFileChartTitle => 'Page file in use';

  @override
  String get swapChartHint =>
      'How much memory is moved out to the swap space on disk, over time. Click a moment to see whose memory it is.';

  @override
  String get pageFileChartHint =>
      'How much of the page file on disk is in use, over time. Click a moment to see which programs have memory outside RAM.';

  @override
  String swapTooltip(String used, String total) {
    return '$used of $total';
  }

  @override
  String get columnSwap => 'Swap';

  @override
  String get columnNotInRam => 'Not in RAM';

  @override
  String get swapColumnHint =>
      'Memory of the process that is in the swap space on disk.';

  @override
  String get notInRamHint =>
      'Private memory of the program that is not in RAM: moved to the page file, compressed, or reserved but never used. Windows doesn\'t say how much of it is in the page file, so this is the most it can be.';

  @override
  String get noSwappedProcesses => 'Nothing swapped out';

  @override
  String eventSwapGrew(String amount) {
    return 'Swap grew by $amount';
  }

  @override
  String eventSwapGrewBy(String amount, String process, String processAmount) {
    return 'Swap grew by $amount – most from $process (+$processAmount)';
  }

  @override
  String get actionDetails => 'Details';

  @override
  String get actionLookUp => 'Search the web';

  @override
  String detailsPid(String pid) {
    return 'PID $pid';
  }

  @override
  String get stateRunning => 'Running';

  @override
  String get stateSuspended => 'Suspended';

  @override
  String get stateZombie => 'Ended, not yet cleaned up';

  @override
  String get detailsEnded => 'This process has ended.';

  @override
  String get detailsLoading => 'Reading…';

  @override
  String get detailsNotReadable => 'Not readable';

  @override
  String get detailsNotReadableHint =>
      'The system only shows this for your own processes, or with administrator rights.';

  @override
  String get detailsPath => 'Program file';

  @override
  String get detailsCommandLine => 'Command line';

  @override
  String get detailsWorkingDir => 'Working folder';

  @override
  String get detailsUser => 'User';

  @override
  String get detailsStarted => 'Started';

  @override
  String get detailsParent => 'Started by';

  @override
  String detailsParentValue(String name, String pid) {
    return '$name (PID $pid)';
  }

  @override
  String get detailsThreads => 'Threads';

  @override
  String get detailsHandles => 'Handles';

  @override
  String get detailsOpenFiles => 'Open files';

  @override
  String get detailsDescription => 'Description';

  @override
  String get detailsCompany => 'Company';

  @override
  String get detailsVersion => 'Version';

  @override
  String get detailsSignature => 'Signature';

  @override
  String signatureValid(String signer) {
    return 'Signed by $signer';
  }

  @override
  String get signatureValidNoName => 'Signed';

  @override
  String get signatureUnsigned => 'Not signed';

  @override
  String get signatureInvalid => 'Signature not valid';

  @override
  String get signatureHint =>
      'Checked by Windows, without going online. A valid signature says who published the program and that the file hasn\'t been changed since. Many harmless programs are not signed.';

  @override
  String detailsHistory(String minutes) {
    return 'Last $minutes min';
  }

  @override
  String detailsNow(String value) {
    return 'Now: $value';
  }

  @override
  String get detailsCopied => 'Copied.';

  @override
  String get detailsOpenFolder => 'Open folder';

  @override
  String get copy => 'Copy';

  @override
  String get actionSuspend => 'Suspend';

  @override
  String get actionResume => 'Resume';

  @override
  String get suspendHint =>
      'Pauses the program: it keeps its memory and open files and continues where it stopped when resumed. While paused it doesn\'t respond.';

  @override
  String resultSuspended(String name) {
    return '$name is suspended.';
  }

  @override
  String resultResumed(String name) {
    return '$name runs again.';
  }

  @override
  String get actionAffinity => 'CPU cores…';

  @override
  String affinityTitle(String name) {
    return 'Cores $name may use';
  }

  @override
  String get affinityHint =>
      'Fewer cores for this program leave more for others. The system forgets this when the program restarts.';

  @override
  String get affinityAll => 'All cores';

  @override
  String affinityCore(String n) {
    return 'Core $n';
  }

  @override
  String get affinityNone => 'Choose at least one core.';

  @override
  String affinityUnreadable(String name) {
    return 'The cores of $name can\'t be read.';
  }

  @override
  String resultAffinitySet(String name, String count, String total) {
    return '$name now uses $count of $total cores.';
  }

  @override
  String get apply => 'Apply';

  @override
  String get detailsCores => 'CPU cores';

  @override
  String coresBusy(String busy, String total) {
    return '≈ $busy of $total cores busy';
  }

  @override
  String get coresActivityHint =>
      'Each square is a logical core: the fuller it is, the more of it this process used in the last second. Faded cores are not allowed for it (see CPU cores…).';

  @override
  String coresUnknownHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Windows tells which cores a process runs on only with administrator rights; shown are the cores it may use.',
      'macos': 'macOS doesn\'t tell which cores a process runs on; shown are the cores it may use.',
      'other': 'For another user\'s process, Linux tells which cores it runs on only with root rights; shown are the cores it may use.',
    });
    return '$_temp0';
  }

  @override
  String coreUse(String n, String percent) {
    return 'Core $n: $percent';
  }

  @override
  String coreAllowed(String n) {
    return 'Core $n: allowed';
  }

  @override
  String coreNotAllowed(String n) {
    return 'Core $n: not allowed';
  }

  @override
  String get aboutTooltip => 'About GlassTask';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String aboutVersionBuild(String version, String build) {
    return 'Version $version (build $build)';
  }

  @override
  String get aboutLicense =>
      'Free software under the MIT or Apache 2.0 licence, at your choice.';

  @override
  String get aboutDescription =>
      'A task manager that explains what your computer is doing.';

  @override
  String get aboutSource => 'Source code on GitHub';

  @override
  String get mcpTitle => 'AI assistants (MCP)';

  @override
  String get mcpSettingsOff => 'Off – assistants get no answer';

  @override
  String mcpSettingsOn(int count, int total) {
    return 'Reading allowed · $count of $total commands';
  }

  @override
  String get mcpIntro =>
      'An AI assistant on this computer (for example Claude Desktop or Claude Code) can ask this task manager what is going on – now and earlier. It stays off until you allow it.';

  @override
  String get mcpReadHint =>
      'System, processes and the history – nothing is ended, changed or deleted.';

  @override
  String get mcpCommands => 'Commands';

  @override
  String mcpCommandsCount(int count, int total) {
    return '$count of $total allowed';
  }

  @override
  String get mcpPrivacy =>
      'What a command reads goes to the AI service the assistant uses – for example process names, command lines and file paths. Turn off what it shouldn\'t see.';

  @override
  String get mcpConnect => 'Connect an assistant';

  @override
  String get mcpConnectDesktop =>
      'Claude Desktop and other apps – add this to their MCP configuration (claude_desktop_config.json):';

  @override
  String get mcpConnectCode => 'Claude Code – run in a terminal:';

  @override
  String get mcpCopy => 'Copy';

  @override
  String get mcpCopied => 'Copied';

  @override
  String get mcpNoServer =>
      'This build doesn\'t include the MCP server (tm-mcp). It comes with every release: the Windows zip and app package, the Linux archive and the macOS app.';

  @override
  String mcpSaveFailed(String error) {
    return 'Could not save: $error';
  }

  @override
  String get mcpToolSystemOverview => 'System overview';

  @override
  String get mcpToolSystemOverviewHint =>
      'CPU, memory, drives, network and GPU now, and the busiest processes';

  @override
  String get mcpToolListProcesses => 'Processes';

  @override
  String get mcpToolListProcessesHint =>
      'Running processes with their CPU, memory, disk and GPU use';

  @override
  String get mcpToolProcessDetails => 'Process details';

  @override
  String get mcpToolProcessDetailsHint =>
      'Command line, user, working folder and publisher of one process';

  @override
  String get mcpToolNetworkConnections => 'Network connections';

  @override
  String get mcpToolNetworkConnectionsHint =>
      'Open connections and ports, with the addresses and the process';

  @override
  String get mcpToolHistory => 'History';

  @override
  String get mcpToolHistoryHint =>
      'CPU, memory, disk, network and GPU over the stored time';

  @override
  String get mcpToolProcessesAt => 'Processes at a moment';

  @override
  String get mcpToolProcessesAtHint =>
      'Which processes were busiest at a moment in the history';

  @override
  String get mcpToolEvents => 'Events';

  @override
  String get mcpToolEventsHint =>
      'CPU spikes, busy drives, crashes, scans and updates the app recorded';

  @override
  String get mcpToolFileUsers => 'Who uses a file';

  @override
  String get mcpToolFileUsersHint =>
      'Which processes have a given file or folder open';

  @override
  String get mcpToolStartupPrograms => 'Startup programs';

  @override
  String get mcpToolStartupProgramsHint =>
      'What starts with the computer, with its command';

  @override
  String get mcpToolServices => 'Services';

  @override
  String get mcpToolServicesHint =>
      'System services with their state and start mode';

  @override
  String get mcpToolStorageOverview => 'Storage overview';

  @override
  String get mcpToolStorageOverviewHint =>
      'How full each drive is, how that changed, and when each drive or folder was last analysed';

  @override
  String get mcpToolStorageFolders => 'Storage: folders by size';

  @override
  String get mcpToolStorageFoldersHint =>
      'The folder tree of the last analysis, level by level, with the largest files (names and paths of your folders)';

  @override
  String get mcpToolStorageChanges => 'Storage: what grew';

  @override
  String get mcpToolStorageChangesHint =>
      'Which folders grew or shrank between analyses, and larger files added lately';

  @override
  String get searchShortcut => 'Search processes';

  @override
  String get searchShortcutKey => 'Ctrl+F';

  @override
  String get chartLinesTitle => 'Chart lines';

  @override
  String get chartLineSmooth => 'Smooth';

  @override
  String get chartLineStraight => 'Straight';

  @override
  String get chartLineStep => 'Steps';

  @override
  String get chartLinesHint =>
      'Smooth lines pass through every measured value and never above or below it. Steps hold each value until the next one.';

  @override
  String updateAvailableChip(String version) {
    return 'Update $version';
  }

  @override
  String get updateAvailableTooltip => 'A new version is available';

  @override
  String updateDialogTitle(String version) {
    return 'Version $version is available';
  }

  @override
  String updateDialogCurrent(String current) {
    return 'You have version $current. Nothing is downloaded by itself: the button opens the release page on GitHub.';
  }

  @override
  String get updateDialogNotes => 'What\'s new';

  @override
  String get updateDialogNoNotes => 'The release page lists what changed.';

  @override
  String get updateSkip => 'Skip this version';

  @override
  String get updateLater => 'Later';

  @override
  String get updateOpen => 'Open download page';

  @override
  String get updateCheckTitle => 'Updates';

  @override
  String get updateCheckLabel => 'Look for new versions';

  @override
  String get updateCheckHint =>
      'Once a day the app asks GitHub for the newest release and shows a notice if there is one. Nothing is downloaded or installed by itself.';

  @override
  String get processEnded => 'ended';

  @override
  String get showProcessDetails => 'Show details';

  @override
  String get diskActivePerDriveTitle => 'Disk active time (per drive)';

  @override
  String get networkAllAdapters => 'All adapters';

  @override
  String networkFlipHint(String above) {
    String _temp0 = intl.Intl.selectLogic(above, {
      'upload': 'Upload above the zero line, download below. Click to swap.',
      'other': 'Download above the zero line, upload below. Click to swap.',
    });
    return '$_temp0';
  }

  @override
  String get networkCombined => 'Together';

  @override
  String get networkPhysicalAdapters => 'Physical adapters';

  @override
  String get networkVirtualHint =>
      'Virtual adapters (such as WSL\'s, a virtual machine\'s or a VPN\'s) aren\'t part of the total: their traffic either also passes a physical adapter and would count twice, or stays on this computer.';

  @override
  String get networkSplit => 'Per adapter';

  @override
  String get networkSplitHint =>
      'All adapters in one chart, or one chart each. The faint area behind is the sum of all physical adapters.';

  @override
  String get networkSplitOne => 'There is only one adapter to show.';

  @override
  String get networkPerAdapterTitle => 'Network (per adapter)';

  @override
  String get gpuPerEngineTitle => 'GPU usage (per engine)';

  @override
  String get otherDrives => 'Other drives';

  @override
  String get otherAdapters => 'Other adapters';

  @override
  String get otherEngines => 'Other engines';

  @override
  String get deviceRemoved => 'removed';

  @override
  String deviceAveragePeak(String device, String average, String peak) {
    return '$device: $average (peak $peak)';
  }

  @override
  String mcpSettingsWrite(int count, int total) {
    return 'Reading and changing allowed · $count of $total commands';
  }

  @override
  String get mcpAccess => 'What assistants may do';

  @override
  String get mcpAccessOff => 'Off';

  @override
  String get mcpAccessRead => 'Read';

  @override
  String get mcpAccessReadWrite => 'Read & write';

  @override
  String get mcpAccessOffHint => 'Assistants get no answer.';

  @override
  String get mcpWriteLater =>
      'Commands that change something (end, suspend, priority) come later – each one off until you turn it on, and confirmed in the app every time.';

  @override
  String get mcpConnectAfter =>
      'Allow reading first – then this shows how to connect an assistant.';

  @override
  String get eventTrackTitle => 'Event track';

  @override
  String get eventTrackHint =>
      'One row per program or kind of event in the time span of the charts. Bars show when a program ran, marks single events. Point at a row to see its events in the charts; click a name to open the program, a bar or mark to go to that moment.';

  @override
  String get eventsShownAll => 'All';

  @override
  String get eventsShownImportant => 'Important';

  @override
  String get eventsShownOff => 'Off';

  @override
  String get eventTrackNone => 'Nothing happened in this time span';

  @override
  String get eventTrackOff =>
      'Events are hidden in the charts – the list below still has them.';

  @override
  String eventRowCount(int count) {
    return '×$count';
  }

  @override
  String eventRowOpenHint(String name) {
    return 'Open $name';
  }

  @override
  String eventRowShowHint(String name) {
    return '$name: show the newest one';
  }

  @override
  String eventRowSemantics(String name, int count, String time) {
    return '$name, $count times, last at $time';
  }

  @override
  String get eventKindCpuSpike => 'CPU spike';

  @override
  String get eventKindDiskBusy => 'Drive fully busy';

  @override
  String get eventKindSwapping => 'Swapping';

  @override
  String get eventKindSwapGrew => 'Swap grew';

  @override
  String get eventKindAntivirusScan => 'Virus scan';

  @override
  String get eventKindSystemUpdate => 'System update';

  @override
  String get eventKindSearchIndexing => 'Search indexing';

  @override
  String get eventKindMaintenance => 'Maintenance';

  @override
  String get eventKindCrashReport => 'Crash';

  @override
  String get storageSpaceTitle => 'Used space over time';

  @override
  String get storageSpaceDay => '24 h';

  @override
  String get storageSpaceWeek => '7 days';

  @override
  String get storageSpaceMonth => '30 days';

  @override
  String get storageSpaceYear => '1 year';

  @override
  String get storageSpaceAll => 'All';

  @override
  String get storageSpaceOpen => 'Show larger and zoom in';

  @override
  String storageSpaceDialogTitle(String drive) {
    return 'Used space on $drive';
  }

  @override
  String get storageSpaceZoomHint =>
      'Drag across the chart to zoom in. Ctrl + wheel zooms, the wheel moves through time.';

  @override
  String get storageSpaceZoomHintTouch => 'Drag across the chart to zoom in.';

  @override
  String get storageSpaceRecordingNote =>
      'GlassTask checks every drive every 5 seconds while it or its background service runs, and keeps a value when the free space changed by 16 MB or more, at least every 10 minutes. Older values are thinned: one a minute after a day, one every 10 minutes after 30 days, one an hour after a year. Kept for up to ten years.';

  @override
  String get storageSpaceCollecting =>
      'Recorded from now on while the app runs – check back later.';

  @override
  String storageSpaceChange(String change, String time) {
    return '$change since $time';
  }

  @override
  String storageSpaceSteady(String time) {
    return 'Unchanged since $time';
  }

  @override
  String storageSpaceAt(String time, String used) {
    return '$time: $used used';
  }

  @override
  String storageSpaceSemantics(String from, String to, String time) {
    return 'Used space went from $from to $to since $time';
  }

  @override
  String get storageAnalysingNow => 'Being analysed in the background…';

  @override
  String storageAnalysedAt(String time) {
    return 'Last analysed $time';
  }

  @override
  String get storageAutoScan => 'Analyse fixed drives in the background';

  @override
  String get storageAutoScanOff => 'Off';

  @override
  String get storageAutoScanHourly => 'Hourly';

  @override
  String get storageAutoScanSixHours => 'Every 6 h';

  @override
  String get storageAutoScanDaily => 'Daily';

  @override
  String get storageAutoScanHint =>
      'Only while the computer is idle and not running on battery, at the lowest priority. Each analysis is kept, so you see which folders grew and when.';

  @override
  String get storageAutoScanHintNoBattery =>
      'Only while the computer is idle, at the lowest priority. Each analysis is kept, so you see which folders grew and when.';

  @override
  String storageGrowthSince(String from, String to, String change) {
    return 'Folders $from → $to: $change';
  }

  @override
  String get storageGrowthLater =>
      'After the next analysis, the folders that grew show here.';

  @override
  String get storageHistoryAll => 'New files and all changes…';

  @override
  String get storageHistoryBack => 'Drives';

  @override
  String storageHistoryTitle(String root) {
    return 'Changes on $root';
  }

  @override
  String get storageHistoryTooFew =>
      'There is only one analysis of this drive so far. After the next one, you can compare them here.';

  @override
  String get storageHistoryCompare => 'Compare';

  @override
  String storageHistoryWith(String time, String size) {
    return 'with the newest analysis ($time · $size)';
  }

  @override
  String storageHistoryChange(String change, String count) {
    return '$change in total – the folders that explain it ($count):';
  }

  @override
  String storageFolderAt(String time, String size) {
    return '$time: $size';
  }

  @override
  String get storageFolderSmall => 'under 16 MB';

  @override
  String storageFolderGrewMost(String change, String from, String to) {
    return 'Grew most ($change) between $from and $to';
  }

  @override
  String get storageFolderSteady => 'Didn\'t grow between the analyses';

  @override
  String get storageHistoryTabFiles => 'New files';

  @override
  String get storageHistoryTabFolders => 'Folders compared';

  @override
  String get storageFilesSortRelevant => 'Relevant';

  @override
  String get storageFilesSortNewest => 'Newest';

  @override
  String get storageFilesSortLargest => 'Largest';

  @override
  String get storageFilesSortRelevantHint =>
      'Large and recent files first: a big download from yesterday comes before a small file from today.';

  @override
  String get storageFilesSortNewestHint =>
      'Newest first, by when a file was created or last written.';

  @override
  String get storageFilesSortLargestHint =>
      'Largest first, of the files added or changed in the last 90 days.';

  @override
  String storageFilesSummary(int count, String size) {
    return '$count files · $size';
  }

  @override
  String get storageFilesEmpty =>
      'New and changed files of 1 MB or more appear here after the next analysis, with when they came in.';

  @override
  String get storageFilesToday => 'Today';

  @override
  String get storageFilesYesterday => 'Yesterday';

  @override
  String get storageFilesGone => 'deleted';

  @override
  String storageFilesMore(int count) {
    return 'Show $count more';
  }

  @override
  String get storageFilesJustNow => 'just now';

  @override
  String storageFilesMinutesAgo(int count) {
    return '$count min ago';
  }

  @override
  String storageFilesHoursAgo(int count) {
    return '$count h ago';
  }

  @override
  String get eventKindBigFile => 'Big new files';

  @override
  String get eventKindCacheGrew => 'Growing caches';

  @override
  String eventBigFile(String name, String size) {
    return 'New big file: $name ($size)';
  }

  @override
  String eventCacheGrew(String size, String folder) {
    return 'Cache grew by $size: $folder';
  }

  @override
  String get storageWatchFiles =>
      'Notice big new files and growing caches right away';

  @override
  String get storageWatchFilesHint =>
      'The system reports changed files to the app – nothing is scanned. Files of 100 MB or more and caches that grow by 256 MB within 15 minutes appear in the event track, with the time; new files of 1 MB or more in the list of new files. While the app runs; with the background service on whole drives, also while the app is closed.';

  @override
  String get storageShowAnalysis => 'Show analysis';

  @override
  String storageSummaryStored(String size, String files) {
    return '$size in $files files';
  }

  @override
  String get storageAnalysisOf => 'Analysis';

  @override
  String get storageAnalysisNow => 'Just now';

  @override
  String storageAnalysisNewest(String time, String size) {
    return '$time · $size (newest)';
  }

  @override
  String storageStoredNote(String time) {
    return 'Saved analysis from $time – shown without reading the drive again. It kept the folders of 16 MB or more; smaller ones are summed up in their parent folder. Analyse again for every detail.';
  }

  @override
  String get storageSmallerHere => 'Files and smaller folders';

  @override
  String get footprintTitle => 'GlassTask on this computer';

  @override
  String get footprintApp => 'This app';

  @override
  String get footprintAgent => 'Background service';

  @override
  String get footprintStored => 'History on disk';

  @override
  String get footprintMeasuring => 'Measuring…';

  @override
  String footprintLine(String cpu, String memory, String disk) {
    return 'CPU $cpu · memory $memory · disk $disk/s';
  }

  @override
  String footprintNote(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes',
      one: 'minute',
    );
    return 'Average over the last $_temp0; CPU as a share of the whole computer. The app works hardest while its window is shown: when it is minimised, it only keeps recording.';
  }

  @override
  String get diskFlowTitle => 'Disk flow now';

  @override
  String diskFlowAt(String time) {
    return 'Disk flow at $time';
  }

  @override
  String get diskFlowHint =>
      'Which drives deliver data to which programs (left) and which programs write to which drives (right), right now. Point at a moment in the disk charts above to see the flow then. The width of a band is its data rate. Click a program for its details. The memory manager has its own box: what it writes out of memory (to the page file or swap) and reads back in when memory runs short. While this app analyses a drive, it says so; where Windows doesn\'t tell the app what the analysis reads (without administrator rights or the background service), the drive\'s unattributed reads are put down to the analysis, marked ≈.';

  @override
  String diskFlowTotals(String read, String write) {
    return 'read $read · written $write';
  }

  @override
  String get diskFlowIdle => 'The drives are idle.';

  @override
  String get diskFlowOthers => 'Other programs';

  @override
  String diskFlowReadWrite(String read, String write) {
    return 'reads $read · writes $write';
  }

  @override
  String diskFlowBusy(String percent) {
    return '$percent busy';
  }

  @override
  String get diskFlowReads => 'Read from';

  @override
  String get diskFlowWrites => 'Written to';

  @override
  String get diskFlowEstimated =>
      'Several drives are busy. The operating system doesn\'t say which drive a program uses, so its bands are split in proportion to each drive\'s traffic.';

  @override
  String diskFlowPaging(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Windows memory manager',
      'other': 'Swap',
    });
    return '$_temp0';
  }

  @override
  String get diskFlowOwnScan => 'GlassTask storage analysis';

  @override
  String diskFlowEstimate(String traffic) {
    return '≈ $traffic · estimated';
  }

  @override
  String diskFlowScanning(String traffic) {
    return 'Storage analysis · $traffic';
  }

  @override
  String diskFlowReads1(String rate) {
    return 'reads $rate';
  }

  @override
  String diskFlowWrites1(String rate) {
    return 'writes $rate';
  }

  @override
  String get ownDataTitle => 'GlassTask\'s own data';

  @override
  String get ownDataHistory => 'Usage history (CPU, memory, programs, events)';

  @override
  String get ownDataStorageHistory =>
      'Storage history (fill levels, analyses, new files)';

  @override
  String get ownDataOther => 'Settings and other';

  @override
  String get ownDataNote =>
      'Stored only on this computer, never sent anywhere. How long the usage history is kept is set in the settings.';

  @override
  String get ownDataOpen => 'Open folder';

  @override
  String get ownDataClear => 'Delete history…';

  @override
  String get ownDataClearTitle => 'Delete the stored history?';

  @override
  String get ownDataClearBody =>
      'The usage history and the storage history (stored analyses, fill levels, noticed files) are deleted. The settings stay. Recording starts again right away.';

  @override
  String get ownDataClearConfirm => 'Delete';

  @override
  String get ownDataCleared => 'History deleted.';

  @override
  String get storageTreemapLabel =>
      'Map of the folder: each rectangle is a sub-folder, as large as the space it takes.';

  @override
  String get storageTreemapHint =>
      'Each rectangle is a folder, as large as the space it takes. Point at one for its size; click to open it.';

  @override
  String get storageGrowthTitle => 'Growth between analyses';

  @override
  String get storageGrowthHint =>
      'Each bar is the change from one analysis to the next, split by the folders that changed the most. Point at a bar or tap it for that step.';

  @override
  String storageGrowthStep(String from, String to, String change) {
    return '$from → $to: $change';
  }

  @override
  String get storageGrowthRest => 'Elsewhere and smaller folders';

  @override
  String get storageGrowthLabel =>
      'Chart of how the drive grew between analyses';

  @override
  String storageGrowthOverall(String time, String change) {
    return 'Since $time: $change';
  }

  @override
  String eventCpuSpikeSpread(String os, String percent) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'protected system processes (such as Windows Update or the virus scanner)',
      'macos': 'system processes this app may not look into (such as Spotlight indexing or software updates)',
      'other': 'other users\' processes or kernel threads',
    });
    return 'CPU at $percent – no single visible program; likely $_temp0 or many small ones';
  }

  @override
  String get unattributedCpu => 'Not explained by a visible process';

  @override
  String unattributedCpuHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'protected system processes this app may not look into (for example Windows Update, the virus scanner or system services)',
      'macos': 'system processes this app may not look into',
      'other': 'processes of other users this app may not look into',
    });
    return 'CPU time the processes listed here don\'t account for: $_temp0, processes that started and ended between two readings, and the kernel itself.';
  }

  @override
  String get perCoreShow => 'Per core';

  @override
  String get perCoreTotal => 'Total';

  @override
  String get cpuByApp => 'By app';

  @override
  String get perCoreSwitchHint =>
      'Switch between the total and one chart per logical processor';

  @override
  String get cpuAppsAveragedHint =>
      'By app, the chart shows averages over each process list (about once a second), so the apps always add up to the line. Switch \"By app\" off for the total as read on every tick.';

  @override
  String get cpuByAppHint =>
      'Stack each app\'s share under the total line, both per process list; off: the total line alone, read on every tick';

  @override
  String get perCoreLiveOnly =>
      'Per core is shown for the live span only, not for the stored history';

  @override
  String perCoreChartsLabel(int count) {
    return 'CPU usage of each of the $count logical processors';
  }

  @override
  String get focusInCharts => 'Highlight in all charts';

  @override
  String get focusClear => 'Stop highlighting';

  @override
  String focusChipLabel(String app) {
    return 'Highlighted: $app';
  }

  @override
  String get focusChipHint =>
      'The app\'s area stands out in the stacked CPU, memory, disk and GPU charts (a wide line where it isn\'t among the five shown), and its rows stand out in the lists. Click to stop highlighting.';

  @override
  String get focusChipStoredHint =>
      'Longer spans show averages from the history: the app\'s area stands out where it is among the five apps shown; its rows still stand out in the lists. Click to stop highlighting.';

  @override
  String get stackTooltipTitle => 'By app';

  @override
  String get stackOther => 'Other';

  @override
  String get stackOtherHint =>
      'All other apps added up. The chart shows the five apps that used the most in the visible span on their own; they keep their place and colour while you scroll or zoom a little.';

  @override
  String get stackStoredHint =>
      'The history keeps only the busiest processes of each moment, so in longer spans the apps can add up to less than the total line.';

  @override
  String get stackLegendHint =>
      'Point at an app here or at its area in a chart to highlight it in all charts. Click to keep it highlighted (several at once); click again to let go.';

  @override
  String get stackNoApps => 'No app used it in this span';

  @override
  String get overviewSummary => 'Summary';

  @override
  String get overviewSummaryHint =>
      'CPU and memory over time – a tile above shows all charts of its resource.';

  @override
  String get overviewSectionHint =>
      'All charts of this resource; its tile again goes back.';

  @override
  String get overviewBack => 'Back to the summary';

  @override
  String get overviewShowDetails => 'Click for all its charts';

  @override
  String get statusCalm => 'All quiet';

  @override
  String get statusCalmDetail => 'Nothing is slowing the computer down.';

  @override
  String statusLevel(String level) {
    String _temp0 = intl.Intl.selectLogic(level, {
      'strained': 'At its limit',
      'busy': 'Busy',
      'other': 'All quiet',
    });
    return '$_temp0';
  }

  @override
  String statusTrafficLight(String level) {
    return 'Status: $level';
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
  String get statusExplainBusy => 'The computer may react more slowly.';

  @override
  String get statusExplainStrained =>
      'This is probably why the computer is slow.';

  @override
  String statusAtMoment(String time) {
    return 'At $time, the moment you picked';
  }

  @override
  String statusInRange(String from, String to) {
    return 'From $from to $to, the span shown';
  }

  @override
  String statusCauseCpu(String tense, String app, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$app used $percent CPU',
      'other': '$app uses $percent CPU',
    });
    return '$_temp0';
  }

  @override
  String statusCauseCpuNoApp(String tense, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'the processor was $percent busy',
      'other': 'the processor is $percent busy',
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
      'past': '$drive was $percent active, mostly $app',
      'other': '$drive is $percent active, mostly $app',
    });
    return '$_temp0';
  }

  @override
  String statusCauseDiskNoApp(String tense, String drive, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$drive was $percent active',
      'other': '$drive is $percent active',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemorySwapping(String tense, String app, String bytes) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'memory was full – $app used $bytes',
      'other': 'memory is full – $app uses $bytes',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemorySwappingNoApp(String tense) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'memory was full, the system moved it to the disk',
      'other': 'memory is full, the system moves it to the disk',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemoryTight(String tense, String app, String bytes) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'memory was tight – $app used $bytes',
      'other': 'memory is getting tight – $app uses $bytes',
    });
    return '$_temp0';
  }

  @override
  String statusCauseMemoryTightNoApp(String tense) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'memory was tight',
      'other': 'memory is getting tight',
    });
    return '$_temp0';
  }

  @override
  String statusCauseGpu(String tense, String app, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$app kept the graphics card $percent busy',
      'other': '$app keeps the graphics card $percent busy',
    });
    return '$_temp0';
  }

  @override
  String statusCauseGpuNoApp(String tense, String percent) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'the graphics card was $percent busy',
      'other': 'the graphics card is $percent busy',
    });
    return '$_temp0';
  }

  @override
  String statusCauseNetwork(String tense, String rate) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': 'the network moved $rate',
      'other': 'the network moves $rate',
    });
    return '$_temp0';
  }

  @override
  String statusCauseCpuSpikes(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'the processor was at its limit $count times, hardest at $time',
      one: 'the processor was at its limit at $time',
    );
    return '$_temp0';
  }

  @override
  String statusCauseDiskSpells(int count, String drive, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$drive was fully busy $count times, hardest at $time',
      one: '$drive was fully busy at $time',
    );
    return '$_temp0';
  }

  @override
  String statusCauseSwapping(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'memory ran out $count times, first at $time',
      one: 'memory ran out at $time',
    );
    return '$_temp0';
  }

  @override
  String statusCauseSwapGrowth(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'memory was moved to the disk $count times, first at $time',
      one: 'memory was moved to the disk at $time',
    );
    return '$_temp0';
  }

  @override
  String statusCauseCrash(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count programs crashed, the last at $time',
      one: 'a program crashed at $time',
    );
    return '$_temp0';
  }

  @override
  String statusCauseBackground(String tense, String work, String time) {
    String _temp0 = intl.Intl.selectLogic(tense, {
      'past': '$work ran at $time',
      'other': '$work is running',
    });
    return '$_temp0';
  }

  @override
  String get statusDiskGeneric => 'the disk';

  @override
  String statusWork(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'antivirusScan': 'a virus scan',
      'systemUpdate': 'a system update',
      'searchIndexing': 'search indexing',
      'other': 'system maintenance',
    });
    return '$_temp0';
  }

  @override
  String statusWorkShort(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'antivirusScan': 'virus scan',
      'systemUpdate': 'system update',
      'searchIndexing': 'search indexing',
      'other': 'maintenance',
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
    return 'Show the details of $process';
  }

  @override
  String get liveStatus => 'Live';

  @override
  String get momentHintHide => 'Hide this hint';

  @override
  String valueWithPeak(String value, String peak) {
    return '$value (peak $peak)';
  }

  @override
  String get networkReceived => 'Received';

  @override
  String get networkSent => 'Sent';

  @override
  String get sensors => 'Sensors';

  @override
  String get sensorsHint =>
      'Temperatures, fans, CPU clock and battery – as far as this computer reports them without a driver or administrator rights.';

  @override
  String get sensorsCardTitle => 'All sensors';

  @override
  String get sensorsNone =>
      'This computer reports no temperatures, fans, clock or battery. That is common in virtual machines.';

  @override
  String sensorsNotReported(String list) {
    return 'Not reported by this computer: $list. “What works on this computer” says why.';
  }

  @override
  String get temperatureTitle => 'Temperature (hottest sensor per component)';

  @override
  String get temperatureHint =>
      'Each line is the hottest sensor of a component – a CPU has one per core. CPUs and graphics cards run hot by design; from about 95 °C they slow themselves down to cool off (throttling). Drives stay below about 70 °C.';

  @override
  String temperatureLimits(String high, String critical) {
    return 'high from $high, critical at $critical';
  }

  @override
  String temperatureCritical(String critical) {
    return 'critical at $critical';
  }

  @override
  String get warmthWarm => 'warm';

  @override
  String get warmthHot => 'hot';

  @override
  String get clockTitle => 'CPU clock';

  @override
  String get clockHint =>
      'How fast the cores run right now. CPUs slow down when idle to save power and speed up under load. A clock that stays low under full load can mean the CPU is too hot or saving battery.';

  @override
  String get clockAverage => 'Average of all cores';

  @override
  String get clockFastest => 'Fastest core';

  @override
  String clockOfMax(String current, String max) {
    return '$current (up to $max)';
  }

  @override
  String clockCores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cores',
      one: '1 core',
    );
    return '$_temp0';
  }

  @override
  String get fansTitle => 'Fans';

  @override
  String fanNumber(String number) {
    return 'Fan $number';
  }

  @override
  String rpm(String value) {
    return '$value RPM';
  }

  @override
  String get fansHint =>
      'Fans speed up as the computer gets warmer. A fan at 0 RPM may simply be resting while it\'s cool (fan stop).';

  @override
  String get batteryTitle => 'Battery';

  @override
  String get batteryHint =>
      'Charge of the battery. The power says how fast it is being charged or drained; the health how much of its capacity when new is left.';

  @override
  String get batteryCharging => 'charging';

  @override
  String get batteryDischarging => 'on battery';

  @override
  String get batteryFull => 'full';

  @override
  String get batteryNotCharging => 'plugged in, not charging';

  @override
  String get batteryUnknown => 'state unknown';

  @override
  String batteryPowerIn(String watts) {
    return '$watts into the battery';
  }

  @override
  String batteryPowerOut(String watts) {
    return 'drawing $watts';
  }

  @override
  String batteryHealth(String percent) {
    return 'health $percent';
  }

  @override
  String get batteryHealthHint =>
      'Capacity when full, compared with when the battery was new. Batteries lose capacity with age and charge cycles; below about 80 % they run noticeably shorter.';

  @override
  String sensorTileClock(String value) {
    return 'Clock $value';
  }

  @override
  String sensorTileBattery(String percent) {
    return 'Battery $percent';
  }

  @override
  String sensorTileFan(String value) {
    return 'Fan $value';
  }

  @override
  String get placeCpu => 'CPU';

  @override
  String get placeGpu => 'Graphics card';

  @override
  String get placeDrive => 'Drive';

  @override
  String get placeBattery => 'Battery';

  @override
  String get placeSystem => 'System';

  @override
  String get placeWireless => 'Wi-Fi';

  @override
  String get placeOther => 'Sensor';

  @override
  String get missingTemperatures => 'temperatures';

  @override
  String get missingFans => 'fans';

  @override
  String get missingClock => 'CPU clock';

  @override
  String get missingBattery => 'battery';

  @override
  String get capTemperatures => 'Temperatures (CPU, graphics card, drives)';

  @override
  String get capFans => 'Fan speeds';

  @override
  String get capCpuClock => 'Current CPU clock per core';

  @override
  String get capBattery => 'Battery charge, power and health';

  @override
  String get capReasonNoSensors =>
      'This computer doesn\'t report it (common in virtual machines and some laptops).';

  @override
  String get capReasonNoBattery => 'No battery found.';

  @override
  String get capReasonNeedsElevatedService =>
      'Windows reports this only to programs with administrator rights or through a hardware driver. Planned for the background service with elevated rights.';

  @override
  String get capReasonDriverFreeOnly =>
      'Only what Windows shares with every program: the graphics card, drives and ACPI thermal zones, where this computer reports them. The CPU\'s and mainboard\'s own sensors can only be read through a hardware driver, which GlassTask doesn\'t install; administrator rights don\'t help here.';

  @override
  String get capReasonGpuFansOnly =>
      'Only the graphics card\'s fans. Case and CPU fans can only be read through a hardware driver, which GlassTask doesn\'t install; administrator rights don\'t help here.';

  @override
  String get capReasonNeedsDriver =>
      'Windows has no interface for these sensors, not even for programs with administrator rights. Only a hardware driver can read them, and GlassTask doesn\'t install one: Store apps can\'t, and the common driver is blocked as unsafe.';

  @override
  String get otherSensors => 'Other sensors';

  @override
  String get temperaturesTitle => 'Temperatures';

  @override
  String get systemLogTitle => 'System log';

  @override
  String get systemLogHint =>
      'The messages of Windows (event log: System and Application) or Linux (systemd journal) in the span the charts show. Point at an entry to see its moment in every chart; point at a chart to find the entries of that moment.';

  @override
  String get systemLogFilterErrors => 'Errors';

  @override
  String get systemLogFilterWarnings => 'Warnings';

  @override
  String get systemLogFilterAll => 'All';

  @override
  String get systemLogFilterHint =>
      'Errors: errors and critical messages. Warnings: also warnings. All: also information.';

  @override
  String systemLogCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return '$_temp0';
  }

  @override
  String get systemLogNone => 'No entries in this span.';

  @override
  String get systemLogLoading => 'Reading the system log…';

  @override
  String get systemLogUnavailable =>
      'No system log can be read on this computer.';

  @override
  String get systemLogUserOnly =>
      'Only your own messages: the system\'s messages need membership in the group systemd-journal or adm.';

  @override
  String systemLogTruncated(int count) {
    return 'Showing the newest $count.';
  }

  @override
  String get systemLogLevelCritical => 'Critical';

  @override
  String get systemLogLevelError => 'Error';

  @override
  String get systemLogLevelWarning => 'Warning';

  @override
  String get systemLogLevelInfo => 'Information';

  @override
  String systemLogEventId(int id) {
    return 'Event ID $id';
  }

  @override
  String get systemLogCopy => 'Copy message';

  @override
  String get systemLogCopied => 'Message copied.';

  @override
  String get systemLogNoMessage => '(no message)';

  @override
  String get systemLogEntryHint => 'Click to show the whole message.';

  @override
  String get pausedReminder =>
      'The charts are paused – click to go back to live.';

  @override
  String get compareTitle => 'Compare';

  @override
  String get compareOpen => 'Open the comparison large';

  @override
  String get compareEmpty =>
      'Drag processes here from the process list to follow them side by side over time.';

  @override
  String get compareDropHere => 'Drop here to follow this app over time.';

  @override
  String get compareDropMore => 'Drop to add it to the comparison';

  @override
  String get compareChartHint =>
      'Click to see it large. Holds still while the mouse is on it.';

  @override
  String get compareNotRunning => 'not running';

  @override
  String get compareDiskRead => 'Disk read';

  @override
  String get compareDiskWrite => 'Disk written';

  @override
  String get compareHeld => 'Holding still';

  @override
  String get compareDialogTitle => 'Compare processes';

  @override
  String get compareDialogEmpty =>
      'Nothing to compare yet. Drag processes from the process list into “Compare” in the live panel, or choose “Compare over time” in a process\'s menu.';

  @override
  String get actionCompare => 'Compare over time';

  @override
  String get actionCompareRemove => 'Remove from the comparison';

  @override
  String get compareShow => 'Show';

  @override
  String compareFull(int count) {
    return 'The comparison holds up to $count apps – remove one first.';
  }

  @override
  String compareRemove(String app) {
    return 'Remove $app from the comparison';
  }

  @override
  String compareHeldAt(String time) {
    return 'Holding still at $time while the mouse is on a chart – still recording';
  }

  @override
  String compareAdded(String app) {
    return '$app is in the comparison';
  }

  @override
  String get popoverDragHint => 'Drag to move it aside';

  @override
  String heldByFlowStatus(String time) {
    return 'Holding still at $time while the mouse is on the disk flow – still recording; the line in the charts marks its moment';
  }

  @override
  String sensorsNotReportedShort(String list) {
    return 'Not reported by this computer: $list.';
  }

  @override
  String sensorsWhyLink(String page) {
    return 'Why? $page';
  }

  @override
  String get pinnedHint => 'Click a process for its details';

  @override
  String sortingHeldAt(String time) {
    return 'Order held since $time while the mouse is on the list or its menu – the values still update';
  }

  @override
  String tilesAt(String time) {
    return 'Values at $time';
  }

  @override
  String get networkAppsTooltipTitle => 'Apps at this moment';

  @override
  String get networkAppsIdle => 'No app sent or received anything.';

  @override
  String get networkTotalsTitle => 'Received and sent in the span shown';

  @override
  String get networkTotalsAdaptersHint =>
      'Everything the network adapters carried in this span. It can be more than the apps together: processes that ended between two readings, parts of the system without a process of their own and, on Linux, UDP (for example QUIC in browsers) are counted here only.';

  @override
  String networkAppsUnavailable(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Traffic per app needs administrator rights: start GlassTask as administrator, or install the background service in the settings.',
      'linux': 'Traffic per app isn\'t available: this system doesn\'t share its socket statistics.',
      'other': 'Traffic per app isn\'t available on this system yet.',
    });
    return '$_temp0';
  }

  @override
  String get capReasonAdminOrService =>
      'Windows reports it only to programs with administrator rights: start GlassTask as administrator, or install the background service, which counts it for the app.';

  @override
  String get capReasonTcpOnly =>
      'TCP connections only: Linux counts no bytes for UDP (for example QUIC in browsers). The adapter totals include everything.';

  @override
  String get capReasonOwnProcessesTcpOnly =>
      'TCP connections of your own processes only; other users\' processes need root rights or the background service. Linux counts no bytes for UDP (for example QUIC in browsers).';

  @override
  String get columnNetwork => 'Network';

  @override
  String get columnNetworkHint =>
      'What the process received and sent over the network, per second (download + upload). Empty where it isn\'t known: on Windows without administrator rights or the background service; on Linux for other users\' processes.';

  @override
  String get columnDiskHint =>
      'What the process read from and wrote to the drives, per second.';

  @override
  String get columnDiskAllIoHint =>
      'On Windows without administrator rights or the background service, this counts everything the process reads and writes – network, pipes and devices too – so it doesn\'t show who keeps the drive busy. Run GlassTask as administrator or turn on the background service to count only the drives.';

  @override
  String diskReadWrite(String read, String write) {
    return 'Read $read · Write $write';
  }

  @override
  String get columnNetReceived => 'Received';

  @override
  String get columnNetSent => 'Sent';

  @override
  String get clockShow => 'click to show its chart';

  @override
  String get clockHide => 'click to hide its chart';

  @override
  String get unattributedMemory => 'Not in a listed process';

  @override
  String unattributedMemoryHint(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'the kernel and drivers, compressed memory, protected system processes this app may not look into, changed file data not yet written back, and memory that several processes share (each is shown with its private memory only)',
      'macos': 'the kernel, compressed and wired memory, and system processes this app may not look into. Memory that several processes share is counted for each of them, so the processes can also add up to more than the total',
      'other': 'the kernel, its buffers and slabs, and processes of other users this app may not look into. Memory that several processes share is counted for each of them, so the processes can also add up to more than the total',
    });
    return 'Memory in use that the processes listed here don\'t account for: $_temp0.';
  }

  @override
  String get miniViewEnter =>
      'Mini view: a small window that stays on top of other apps';

  @override
  String get miniViewExit => 'Back to the full view';

  @override
  String get miniMemory => 'RAM';

  @override
  String get sensorTemperature => 'Temperature';

  @override
  String get sensorFan => 'Fan';

  @override
  String get cpuSensorsTitle => 'CPU sensors';

  @override
  String get missingCpuTemperature => 'CPU temperature';

  @override
  String get autostartTitle => 'Startup';

  @override
  String autostartLabel(String os) {
    String _temp0 = intl.Intl.selectLogic(os, {
      'windows': 'Start with Windows',
      'other': 'Start when I sign in',
    });
    return '$_temp0';
  }

  @override
  String get autostartHint =>
      'Opens minimised when you sign in, so charts and history are already running when you need them.';

  @override
  String get autostartBlockedHint =>
      'Switched off in Windows\' settings. Only there can it be switched on again, under Apps > Startup.';

  @override
  String get autostartOpenSettings => 'Open Windows settings';

  @override
  String get autostartPolicyHint => 'Set by your administrator.';

  @override
  String autostartFailed(String message) {
    return 'Couldn\'t be changed: $message';
  }
}
