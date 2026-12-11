import 'package:flutter/foundation.dart';

/// Which column a table is sorted by, and which way.
@immutable
class TableSort {
  const TableSort(this.column, {this.descending = false});

  /// The column's id (see `TableColumn.id`).
  final String column;
  final bool descending;

  /// Stored as text: the column id, with a leading `-` when descending.
  static TableSort? parse(String? text) {
    if (text == null || text.isEmpty || text == '-') return null;
    return text.startsWith('-')
        ? TableSort(text.substring(1), descending: true)
        : TableSort(text);
  }

  @override
  String toString() => descending ? '-$column' : column;

  /// Sorted by [column]: the other way round if it already is, else
  /// [column] in its first direction.
  TableSort toggled(String column, {bool descendingFirst = false}) =>
      column == this.column
      ? TableSort(column, descending: !descending)
      : TableSort(column, descending: descendingFirst);

  @override
  bool operator ==(Object other) =>
      other is TableSort &&
      other.column == column &&
      other.descending == descending;

  @override
  int get hashCode => Object.hash(column, descending);
}

/// [rows] sorted by [compare] ([descending] reverses it); rows it calls
/// equal keep the order of [tiebreak], or failing that their order in
/// [rows], so equal rows never swap places between refreshes.
List<T> sortRows<T>(
  Iterable<T> rows,
  int Function(T a, T b) compare, {
  bool descending = false,
  int Function(T a, T b)? tiebreak,
}) {
  final indexed = rows.indexed.toList();
  indexed.sort((a, b) {
    var c = compare(a.$2, b.$2);
    if (descending) c = -c;
    if (c != 0) return c;
    if (tiebreak != null) {
      c = tiebreak(a.$2, b.$2);
      if (c != 0) return c;
    }
    return a.$1.compareTo(b.$1);
  });
  return [for (final (_, row) in indexed) row];
}
