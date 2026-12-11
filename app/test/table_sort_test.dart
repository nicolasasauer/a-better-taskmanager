import 'package:a_better_taskmanager/src/model/table_sort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a sort is stored as text and read back', () {
    for (final sort in const [
      TableSort('name'),
      TableSort('remote', descending: true),
    ]) {
      expect(TableSort.parse('$sort'), sort);
    }
    expect(TableSort.parse(null), isNull);
    expect(TableSort.parse(''), isNull);
    expect('${const TableSort('pid', descending: true)}', '-pid');
  });

  test('clicking the sorted column reverses it, another starts fresh', () {
    const sort = TableSort('name');
    expect(sort.toggled('name'), const TableSort('name', descending: true));
    expect(sort.toggled('pid'), const TableSort('pid'));
    expect(
      sort.toggled('cpu', descendingFirst: true),
      const TableSort('cpu', descending: true),
    );
  });

  test('rows that compare equal keep their tiebreak, then given order', () {
    final rows = [('b', 1), ('a', 2), ('b', 0), ('a', 1)];
    int byLetter((String, int) x, (String, int) y) => x.$1.compareTo(y.$1);
    expect(sortRows(rows, byLetter), [('a', 2), ('a', 1), ('b', 1), ('b', 0)]);
    expect(
      sortRows(
        rows,
        byLetter,
        descending: true,
        tiebreak: (x, y) => x.$2 - y.$2,
      ),
      [('b', 0), ('b', 1), ('a', 1), ('a', 2)],
      reason: 'the tiebreak is not reversed',
    );
  });
}
