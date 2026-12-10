import 'dart:collection';

/// Keeps the values of the last [window], judged by each value's timestamp.
///
/// Unlike a count-based buffer this keeps covering the same time span when
/// the sampling interval changes.
class TimeWindow<T> {
  TimeWindow({required this.window, required this.timestampMsOf});

  final Duration window;
  final int Function(T value) timestampMsOf;
  final ListQueue<T> _items = ListQueue<T>();

  /// Adds [value] and drops everything older than [window] relative to it.
  /// Values with a timestamp before the newest one are ignored.
  void add(T value) {
    final ts = timestampMsOf(value);
    if (_items.isNotEmpty && ts < timestampMsOf(_items.last)) return;
    _items.addLast(value);
    final oldest = ts - window.inMilliseconds;
    while (_items.isNotEmpty && timestampMsOf(_items.first) < oldest) {
      _items.removeFirst();
    }
  }

  /// Forgets every value (e.g. after the clock was set back).
  void clear() => _items.clear();

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  T? get latest => _items.isEmpty ? null : _items.last;

  /// Values from oldest to newest.
  List<T> toList() => _items.toList(growable: false);
}
