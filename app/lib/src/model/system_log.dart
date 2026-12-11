import 'dart:async';

import 'package:flutter/foundation.dart';

import '../rust/api/system_log.dart';

export '../rust/api/system_log.dart'
    show SystemLogAccess, SystemLogEntry, SystemLogLevel, SystemLogResult;

/// Where the system log comes from: the Rust core in the app, a fake in
/// tests.
abstract interface class SystemLogSource {
  /// The entries between [fromMs] and [toMs] of at least [minLevel], the
  /// newest [limit], newest first.
  Future<SystemLogResult> read({
    required int fromMs,
    required int toMs,
    required SystemLogLevel minLevel,
    required int limit,
  });
}

class RustSystemLogSource implements SystemLogSource {
  const RustSystemLogSource();

  @override
  Future<SystemLogResult> read({
    required int fromMs,
    required int toMs,
    required SystemLogLevel minLevel,
    required int limit,
  }) => readSystemLog(
    fromMs: fromMs,
    toMs: toMs,
    minLevel: minLevel,
    limit: limit,
  );
}

/// Which entries the log panel lists: the least serious level shown.
enum SystemLogFilter {
  errors(SystemLogLevel.error),
  warnings(SystemLogLevel.warning),
  all(SystemLogLevel.info);

  const SystemLogFilter(this.minLevel);

  final SystemLogLevel minLevel;
}

/// The system log of the span the charts show, read again when the span
/// moves on: while live at most every [liveInterval], when scrolled back or
/// zoomed once the span settles.
class SystemLogFeed extends ChangeNotifier {
  SystemLogFeed(
    this.source, {
    this.limit = 300,
    this.liveInterval = const Duration(seconds: 5),
    this.settle = const Duration(milliseconds: 250),
  });

  final SystemLogSource source;

  /// Most entries read per span (the newest).
  final int limit;
  final Duration liveInterval;

  /// How long the span must stay put before it is read.
  final Duration settle;

  SystemLogFilter _filter = SystemLogFilter.warnings;
  SystemLogFilter get filter => _filter;

  /// What was read last; `null` before the first answer.
  SystemLogResult? get result => _result;
  SystemLogResult? _result;

  /// The span [result] is for.
  (int, int)? _readSpan;
  SystemLogFilter? _readFilter;

  Future<void>? _pending;
  Timer? _timer;
  (int, int, bool)? _wanted;
  DateTime? _readAt;
  bool _disposed = false;

  /// The entries of [result] inside [fromMs]–[toMs], newest first.
  List<SystemLogEntry> entriesIn(int fromMs, int toMs) => [
    for (final e in _result?.entries ?? const <SystemLogEntry>[])
      if (e.timestampMs >= fromMs && e.timestampMs <= toMs) e,
  ];

  set filter(SystemLogFilter value) {
    if (value == _filter) return;
    _filter = value;
    notifyListeners();
    if (_wanted case (final from, final to, final live)) {
      show(from, to, live: live, now: true);
    }
  }

  /// Shows the span [fromMs]–[toMs]; [live] while it follows the newest
  /// sample. Reads the log again where needed; [now] skips the wait.
  void show(int fromMs, int toMs, {required bool live, bool now = false}) {
    _wanted = (fromMs, toMs, live);
    if (!_needsRead(fromMs, toMs, live)) return;
    _timer?.cancel();
    if (now) {
      _timer = null;
      _read();
    } else {
      _timer = Timer(settle, () {
        _timer = null;
        _read();
      });
    }
  }

  bool _needsRead(int fromMs, int toMs, bool live) {
    final read = _readSpan;
    if (read == null || _readFilter != _filter) return true;
    final (rFrom, rTo) = read;
    final span = toMs - fromMs;
    if ((rTo - rFrom - span).abs() > span ~/ 50) return true;
    if (live) {
      // The span slides on with every sample: read its new end now and
      // then.
      final at = _readAt;
      return toMs > rTo &&
          (at == null || DateTime.now().difference(at) >= liveInterval);
    }
    return (fromMs - rFrom).abs() > span ~/ 50 ||
        (toMs - rTo).abs() > span ~/ 50;
  }

  void _read() {
    if (_pending != null) return; // Read again when this one is done.
    final (from, to, _) = _wanted!;
    final filter = _filter;
    final future = source
        .read(fromMs: from, toMs: to, minLevel: filter.minLevel, limit: limit)
        .then(
          (r) {
            if (_disposed) return;
            // Newest first, whatever the source's order.
            _result = SystemLogResult(
              entries: r.entries.toList()
                ..sort((a, b) => b.timestampMs.compareTo(a.timestampMs)),
              truncated: r.truncated,
              access: r.access,
            );
            _readSpan = (from, to);
            _readFilter = filter;
            _readAt = DateTime.now();
          },
          onError: (Object _) {
            if (_disposed) return;
            // Nothing readable: shown like a system without a log.
            _result = SystemLogResult(
              entries: const [],
              truncated: false,
              access: SystemLogAccess.unavailable,
            );
            _readSpan = (from, to);
            _readFilter = filter;
            _readAt = DateTime.now();
          },
        );
    _pending = future;
    future.whenComplete(() {
      _pending = null;
      if (_disposed) return;
      notifyListeners();
      // The span moved on while reading.
      if (_wanted case (final f, final t, final live)
          when _needsRead(f, t, live) && _timer == null) {
        if (!live || _readFilter != _filter) _read();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
