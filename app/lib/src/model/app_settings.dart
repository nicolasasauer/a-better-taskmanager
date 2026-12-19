import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show Offset, ThemeMode;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'history.dart';
import 'process_arrangement.dart';
import 'process_columns.dart';
import 'system_log.dart' show SystemLogFilter;
import 'table_sort.dart';
import 'update_check.dart' show Release;

/// Where settings are kept: shared preferences in the app, a map in tests.
abstract interface class SettingsStore {
  String? read(String key);
  void write(String key, String value);
}

class _PrefsStore implements SettingsStore {
  _PrefsStore(this._prefs);
  final SharedPreferences _prefs;

  @override
  String? read(String key) => _prefs.getString(key);

  @override
  void write(String key, String value) => _prefs.setString(key, value);
}

class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([Map<String, String>? values]) : values = values ?? {};
  final Map<String, String> values;

  @override
  String? read(String key) => values[key];

  @override
  void write(String key, String value) => values[key] = value;
}

/// The user's choices that survive a restart: sampling interval, chart time
/// span, process view, sort order and columns, history retention.
///
/// Unknown or invalid stored values fall back to the defaults, so a
/// settings file from another version never breaks the app.
class AppSettings extends ChangeNotifier {
  AppSettings(this._store);

  /// Settings that are not stored anywhere (tests, previews).
  AppSettings.inMemory() : this(MemorySettingsStore());

  /// Loads the settings stored on this device.
  static Future<AppSettings> load() => loadFrom(
    open: () async => _PrefsStore(await SharedPreferences.getInstance()),
    setAside: _setAsideSettingsFile,
  );

  /// Opens the settings with [open]. If they can't be read (on Linux and
  /// Windows a file cut short, e.g. by a power loss, can't be parsed), the
  /// file is put aside with [setAside] and opened again; if that fails too,
  /// the app runs with settings kept in memory. Never throws: the app must
  /// start either way.
  @visibleForTesting
  static Future<AppSettings> loadFrom({
    required Future<SettingsStore> Function() open,
    required Future<void> Function() setAside,
  }) async {
    try {
      return AppSettings(await open());
    } catch (e) {
      debugPrint('Settings could not be read: $e');
    }
    try {
      await setAside();
      return AppSettings(await open());
    } catch (e) {
      debugPrint('Settings are kept in memory only: $e');
      return AppSettings.inMemory();
    }
  }

  /// Renames the settings file of shared_preferences (Linux, Windows) to
  /// `shared_preferences.json.damaged-<time>`.
  static Future<void> _setAsideSettingsFile() async {
    final dir = await getApplicationSupportDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}shared_preferences.json',
    );
    if (await file.exists()) {
      await file.rename(
        '${file.path}.damaged-${DateTime.now().millisecondsSinceEpoch}',
      );
    }
  }

  final SettingsStore _store;

  static const _sampleIntervalKey = 'sampleIntervalMs';
  static const _chartRangeKey = 'chartRangeMinutes';
  static const _processViewKey = 'processView';
  static const _sortKeyKey = 'processSortKey';
  static const _sortDescendingKey = 'processSortDescending';
  static const _columnsKey = 'processColumns';
  static const _historyFullKey = 'historyFullMinutes';
  static const _historyDownsampledKey = 'historyDownsampledMinutes';
  static const _livePanelKey = 'livePanel';
  static const _miniPositionKey = 'miniWindowPosition';
  static const _themeModeKey = 'themeMode';
  static const _lineStyleKey = 'chartLineStyle';
  static const _eventsShownKey = 'eventsShown';
  static const _systemLogFilterKey = 'systemLogFilter';
  static const _dailyScanKey = 'dailyStorageScan';
  static const _watchFilesKey = 'watchFiles';
  static const _cpuPerCoreKey = 'cpuPerCore';
  static const _cpuByAppKey = 'cpuByApp';
  static const _networkUploadAboveKey = 'networkUploadAbove';
  static const _networkSplitKey = 'networkSplit';
  static const _appColorsKey = 'appColors';
  static const _overviewSectionKey = 'overviewSection';
  static const _momentHintHiddenKey = 'momentHintHidden';
  static const _comparedAppsKey = 'comparedApps';
  static const _updateCheckKey = 'updateCheck';
  static const _updateCheckedAtKey = 'updateCheckedAtMs';
  static const _updateLatestKey = 'updateLatest';
  static const _updateSkippedKey = 'updateSkipped';

  T _enum<T extends Enum>(String key, List<T> values, T fallback) {
    final stored = _store.read(key);
    return values.where((v) => v.name == stored).firstOrNull ?? fallback;
  }

  int? _int(String key) => int.tryParse(_store.read(key) ?? '');

  void _set(String key, String value) {
    if (_store.read(key) == value) return;
    _store.write(key, value);
    notifyListeners();
  }

  /// Stored sampling interval, or `null` for the default.
  Duration? get sampleInterval {
    final ms = _int(_sampleIntervalKey);
    return ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
  }

  set sampleInterval(Duration? value) {
    if (value != null) _set(_sampleIntervalKey, '${value.inMilliseconds}');
  }

  /// Stored chart time span, or `null` for the default.
  Duration? get chartRange {
    final minutes = _int(_chartRangeKey);
    return minutes == null || minutes <= 0 ? null : Duration(minutes: minutes);
  }

  set chartRange(Duration? value) {
    if (value != null) _set(_chartRangeKey, '${value.inMinutes}');
  }

  ProcessView get processView =>
      _enum(_processViewKey, ProcessView.values, ProcessView.apps);
  set processView(ProcessView value) => _set(_processViewKey, value.name);

  ProcessSortKey get sortKey =>
      _enum(_sortKeyKey, ProcessSortKey.values, ProcessSortKey.cpu);
  set sortKey(ProcessSortKey value) => _set(_sortKeyKey, value.name);

  bool get sortDescending => _store.read(_sortDescendingKey) != 'false';
  set sortDescending(bool value) => _set(_sortDescendingKey, '$value');

  /// Which columns the process list shows, in which order.
  ColumnLayout get processColumns =>
      ColumnLayout.parse(_store.read(_columnsKey));
  set processColumns(ColumnLayout value) => _set(_columnsKey, value.encode());

  /// Light, dark, or following the system (the default).
  ThemeMode get themeMode =>
      _enum(_themeModeKey, ThemeMode.values, ThemeMode.system);
  set themeMode(ThemeMode value) => _set(_themeModeKey, value.name);

  /// How the charts join their points; smooth by default.
  ChartLineStyle get chartLineStyle =>
      _enum(_lineStyleKey, ChartLineStyle.values, ChartLineStyle.smooth);
  set chartLineStyle(ChartLineStyle value) => _set(_lineStyleKey, value.name);

  /// The column a table (by its name, e.g. `connections`) is sorted by;
  /// `null` for its default order.
  TableSort? tableSort(String table) =>
      TableSort.parse(_store.read('tableSort.$table'));
  void setTableSort(String table, TableSort sort) =>
      _set('tableSort.$table', '$sort');

  /// Whether the CPU chart shows one small chart per logical processor.
  bool get cpuPerCore => _store.read(_cpuPerCoreKey) == 'true';
  set cpuPerCore(bool value) => _set(_cpuPerCoreKey, '$value');

  /// Whether the CPU chart stacks the apps under its total (the default),
  /// or shows the total line alone.
  bool get cpuByApp => _store.read(_cpuByAppKey) != 'false';
  set cpuByApp(bool value) => _set(_cpuByAppKey, '$value');

  /// Whether the network chart draws the upload above the zero line and
  /// the download below it (the default; off: the other way round).
  bool get networkUploadAbove => _store.read(_networkUploadAboveKey) != 'false';
  set networkUploadAbove(bool value) => _set(_networkUploadAboveKey, '$value');

  /// Whether the network chart shows one chart per adapter.
  bool get networkSplit => _store.read(_networkSplitKey) == 'true';
  set networkSplit(bool value) => _set(_networkSplitKey, '$value');

  /// Which colour each app has (see `AppColorSlots`), as stored text.
  String? get appColors => _store.read(_appColorsKey);

  /// Stored without notifying listeners: new apps get their colour while
  /// the UI is being built, and nothing needs to redraw for it.
  set appColors(String? value) {
    if (value != null) _store.write(_appColorsKey, value);
  }

  /// Which part of the overview is shown: the summary or one resource.
  OverviewSection get overviewSection => _enum(
    _overviewSectionKey,
    OverviewSection.values,
    OverviewSection.summary,
  );
  set overviewSection(OverviewSection value) =>
      _set(_overviewSectionKey, value.name);

  /// Whether the hint on how to use the charts was put away.
  bool get momentHintHidden => _store.read(_momentHintHiddenKey) == 'true';
  set momentHintHidden(bool value) => _set(_momentHintHiddenKey, '$value');

  /// Which events the event track and the charts' markers show.
  EventsShown get eventsShown =>
      _enum(_eventsShownKey, EventsShown.values, EventsShown.all);
  set eventsShown(EventsShown value) => _set(_eventsShownKey, value.name);

  /// Which entries of the system log are listed (warnings and errors by
  /// default).
  SystemLogFilter get systemLogFilter => _enum(
    _systemLogFilterKey,
    SystemLogFilter.values,
    SystemLogFilter.warnings,
  );
  set systemLogFilter(SystemLogFilter value) =>
      _set(_systemLogFilterKey, value.name);

  /// How often the fixed drives are analysed in the background (off until
  /// the user chooses).
  AutoScan get autoScan => _store.read(_dailyScanKey) == 'true'
      ? AutoScan.daily
      : _enum(_dailyScanKey, AutoScan.values, AutoScan.off);
  set autoScan(AutoScan value) => _set(_dailyScanKey, value.name);

  /// Whether big new files and fast-growing caches are noticed as they
  /// appear (on by default).
  bool get watchFiles => _store.read(_watchFilesKey) != 'false';
  set watchFiles(bool value) => _set(_watchFilesKey, '$value');

  /// Whether the app looks for a new version once a day (on by default;
  /// not offered where the Store updates the app).
  bool get updateCheck => _store.read(_updateCheckKey) != 'false';
  set updateCheck(bool value) => _set(_updateCheckKey, '$value');

  /// When the newest release was last looked up (milliseconds since the
  /// epoch), or `null` if never.
  int? get updateCheckedAtMs => _int(_updateCheckedAtKey);
  set updateCheckedAtMs(int? value) {
    if (value != null) _set(_updateCheckedAtKey, '$value');
  }

  /// The newest release found then, or `null`.
  Release? get updateLatest {
    try {
      return Release.fromJson(jsonDecode(_store.read(_updateLatestKey) ?? ''));
    } catch (_) {
      return null;
    }
  }

  set updateLatest(Release? value) {
    if (value != null) _set(_updateLatestKey, jsonEncode(value.toJson()));
  }

  /// The release whose notice was put away ("Skip this version").
  String? get updateSkipped => _store.read(_updateSkippedKey);
  set updateSkipped(String? value) {
    if (value != null) _set(_updateSkippedKey, value);
  }

  /// The apps followed in the comparison charts, in their order.
  List<String> get comparedApps {
    try {
      final list = jsonDecode(_store.read(_comparedAppsKey) ?? '[]');
      return [
        for (final a in list as List)
          if (a is String && a.isNotEmpty) a,
      ];
    } catch (_) {
      return const [];
    }
  }

  set comparedApps(List<String> value) =>
      _set(_comparedAppsKey, jsonEncode(value));

  /// Whether the live panel with small charts is shown beside the pages.
  bool get livePanel => _store.read(_livePanelKey) != 'false';
  set livePanel(bool value) => _set(_livePanelKey, '$value');

  /// Where the mini view's window was last (screen pixels), or `null` for
  /// the top right corner of the screen.
  Offset? get miniWindowPosition {
    final parts = (_store.read(_miniPositionKey) ?? '').split(',');
    if (parts.length != 2) return null;
    final x = double.tryParse(parts[0]), y = double.tryParse(parts[1]);
    return x == null || y == null || !x.isFinite || !y.isFinite
        ? null
        : Offset(x, y);
  }

  set miniWindowPosition(Offset? value) => _set(
    _miniPositionKey,
    value == null ? '' : '${value.dx.round()},${value.dy.round()}',
  );

  /// How long history is kept on disk; values that are not offered fall
  /// back to the recommendation.
  HistoryRetention get historyRetention {
    Duration pick(String key, List<Duration> options, Duration fallback) {
      final minutes = _int(key);
      return options
              .where((d) => minutes != null && d.inMinutes == minutes)
              .firstOrNull ??
          fallback;
    }

    const r = HistoryRetention.recommended;
    return HistoryRetention(
      pick(_historyFullKey, HistoryRetention.fullOptions, r.full),
      pick(
        _historyDownsampledKey,
        HistoryRetention.downsampledOptions,
        r.downsampled,
      ),
    );
  }

  set historyRetention(HistoryRetention value) {
    _set(_historyFullKey, '${value.full.inMinutes}');
    _set(_historyDownsampledKey, '${value.downsampled.inMinutes}');
  }
}

/// How a chart joins its points.
enum ChartLineStyle {
  /// A curve through every point that never overshoots them.
  smooth,

  /// Straight lines from point to point.
  straight,

  /// Each value held until the next one.
  step,
}

/// Which events the event track and the charts' markers show.
enum EventsShown {
  /// Every event; programs starting and ending only in the track (and in
  /// the charts while their row is pointed at), so they don't crowd them.
  all,

  /// Only what usually explains load: scans, updates, crashes, spikes…
  important,

  /// No track and no markers (the list of events stays).
  off,
}

/// How often the fixed drives are analysed in the background.
enum AutoScan {
  off(0),
  hourly(1),
  sixHours(6),
  daily(24);

  const AutoScan(this.hours);

  /// 0: never.
  final int hours;
}

/// What the overview shows below its key figures.
enum OverviewSection {
  /// The answer to "what is going on?": CPU and memory, and the events.
  summary,

  /// Each resource with all its charts and devices.
  cpu,
  memory,

  /// Memory pressure: paging and the page file or swap, what does not fit
  /// in RAM.
  pressure,
  disk,
  network,
  gpu,

  /// Temperatures, fans, CPU clock and battery.
  sensors,
}
