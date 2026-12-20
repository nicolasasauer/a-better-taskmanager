import 'dart:collection';

/// When this app's own storage analysis ran and on which folder: the
/// analysis reads a whole drive's file system tables, so the disk charts
/// can say that the load was this app's, also for a moment in the past.
///
/// Fed from two places: the storage page when the user starts an analysis
/// ([manualStarted], [manualEnded]) and, once per process list, the daily
/// analysis in the background ([noteDaily]).
class OwnScanLog {
  OwnScanLog({int Function()? now})
    : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final int Function() _now;

  /// Spans kept: far more than the process lists in memory cover.
  static const kept = 64;

  final _spans = Queue<_Span>();
  String? _manual;
  String? _daily;

  /// The analysis the user started on [root] now runs.
  void manualStarted(String root) {
    _manual = root;
    _update();
  }

  /// The analysis the user started ended (done, failed or cancelled).
  void manualEnded() {
    if (_manual == null) return;
    _manual = null;
    _update();
  }

  /// The folder the daily analysis reads now, `null` if none.
  void noteDaily(String? root) {
    if (root == _daily) return;
    _daily = root;
    _update();
  }

  void _update() {
    final root = _manual ?? _daily;
    final open = _spans.isNotEmpty && _spans.last.toMs == null
        ? _spans.last
        : null;
    if (open?.root == root) return;
    final now = _now();
    open?.toMs = now;
    if (root != null) {
      _spans.add(_Span(root, now));
      while (_spans.length > kept) {
        _spans.removeFirst();
      }
    }
  }

  /// The folder analysed at some time after [fromMs] up to [toMs], if any
  /// (the latest one where several were).
  String? rootDuring(int fromMs, int toMs) {
    for (final s in _spans.toList().reversed) {
      if (s.fromMs <= toMs && (s.toMs == null || s.toMs! > fromMs)) {
        return s.root;
      }
    }
    return null;
  }

  /// The folder analysed now, if any.
  String? get running => _manual ?? _daily;
}

class _Span {
  _Span(this.root, this.fromMs);

  final String root;
  final int fromMs;
  int? toMs;
}

/// This app's storage analyses.
final ownScans = OwnScanLog();

/// The drive in [driveNames] that holds [path], where the names tell: on
/// Windows they carry the drive letters (`0 C:`, `1 D: E:`). `null` where
/// none matches or the names carry no letters.
String? driveOfPath(String path, Iterable<String> driveNames) {
  final letter = RegExp(r'^([A-Za-z]):').firstMatch(path)?.group(1);
  if (letter == null) return null;
  final wanted = '${letter.toUpperCase()}:';
  for (final name in driveNames) {
    if (name.toUpperCase().split(RegExp(r'\s+')).contains(wanted)) {
      return name;
    }
  }
  return null;
}
