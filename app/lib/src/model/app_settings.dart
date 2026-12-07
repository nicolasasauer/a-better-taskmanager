import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'process_arrangement.dart';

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
/// span, process view and sort order.
///
/// Unknown or invalid stored values fall back to the defaults, so a
/// settings file from another version never breaks the app.
class AppSettings extends ChangeNotifier {
  AppSettings(this._store);

  /// Settings that are not stored anywhere (tests, previews).
  AppSettings.inMemory() : this(MemorySettingsStore());

  /// Loads the settings stored on this device.
  static Future<AppSettings> load() async =>
      AppSettings(_PrefsStore(await SharedPreferences.getInstance()));

  final SettingsStore _store;

  static const _sampleIntervalKey = 'sampleIntervalMs';
  static const _chartRangeKey = 'chartRangeMinutes';
  static const _processViewKey = 'processView';
  static const _sortKeyKey = 'processSortKey';
  static const _sortDescendingKey = 'processSortDescending';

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
      _enum(_processViewKey, ProcessView.values, ProcessView.list);
  set processView(ProcessView value) => _set(_processViewKey, value.name);

  ProcessSortKey get sortKey =>
      _enum(_sortKeyKey, ProcessSortKey.values, ProcessSortKey.cpu);
  set sortKey(ProcessSortKey value) => _set(_sortKeyKey, value.name);

  bool get sortDescending => _store.read(_sortDescendingKey) != 'false';
  set sortDescending(bool value) => _set(_sortDescendingKey, '$value');
}
