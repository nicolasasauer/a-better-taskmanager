import 'dart:collection';

/// Fixed-capacity history of values: once full, adding drops the oldest one.
class SampleHistory<T> {
  SampleHistory(int capacity) : capacity = capacity < 1 ? 1 : capacity;

  final int capacity;
  final ListQueue<T> _items = ListQueue<T>();

  void add(T item) {
    if (_items.length == capacity) {
      _items.removeFirst();
    }
    _items.addLast(item);
  }

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  T? get latest => _items.isEmpty ? null : _items.last;

  /// Values from oldest to newest.
  List<T> toList() => _items.toList(growable: false);
}
