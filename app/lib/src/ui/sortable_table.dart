import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/table_sort.dart';
import 'design.dart';

/// One column of a [SortableTable].
@immutable
class TableColumn<T> {
  const TableColumn({
    required this.id,
    required this.label,
    required this.cell,
    this.width,
    this.compactWidth,
    this.compare,
    this.descendingFirst = false,
    this.essential = false,
    this.alignEnd = false,
    this.tooltip,
  });

  /// Names the column in the stored sort and in keys (`<table>-sort-<id>`).
  final String id;
  final String label;

  /// The cell of [row]; laid out in the column's width.
  final Widget Function(BuildContext context, T row) cell;

  /// Width in logical pixels; `null` takes the room the others leave (one
  /// such column per table, usually the name).
  final double? width;

  /// Width in a compact table, where it differs from [width].
  final double? compactWidth;

  /// Orders two rows by this column; `null` for a column that can't be
  /// sorted by.
  final int Function(T a, T b)? compare;

  /// The first click sorts the largest first (amounts, times) rather than
  /// A to Z.
  final bool descendingFirst;

  /// Shown in a compact table too.
  final bool essential;

  /// Numbers line up on the right.
  final bool alignEnd;

  /// Explains the column, on its header.
  final String? tooltip;

  double? widthIn({required bool compact}) =>
      compact ? compactWidth ?? width : width;
}

/// A list with a header of columns that sorts by the column clicked (again:
/// the other way round), rows of fixed height so nothing jumps, and fewer
/// columns where [compact]. The rows come filtered; the table sorts them
/// with [sortRows], so equal rows keep their [tiebreak] order.
class SortableTable<T> extends StatelessWidget {
  const SortableTable({
    super.key,
    required this.name,
    required this.rows,
    required this.columns,
    required this.sort,
    required this.onSort,
    required this.rowKey,
    this.tiebreak,
    this.compact = false,
    this.rowHeight = 36,
    this.empty,
  });

  /// Prefix of the keys: `<name>-list`, `<name>-sort-<column>`.
  final String name;
  final List<T> rows;
  final List<TableColumn<T>> columns;
  final TableSort sort;
  final ValueChanged<TableSort> onSort;
  final Key Function(T row) rowKey;
  final int Function(T a, T b)? tiebreak;
  final bool compact;
  final double rowHeight;

  /// Shown instead of the rows when there are none.
  final Widget? empty;

  static const padding = EdgeInsets.symmetric(horizontal: Space.lg);

  /// Space after each column, so neighbouring cells never touch.
  static const gap = EdgeInsets.only(right: Space.md);

  /// The columns shown: in a compact table only the essential ones.
  List<TableColumn<T>> get shownColumns => [
    for (final c in columns)
      if (!compact || c.essential) c,
  ];

  /// [rows] in the order of [sort] (an unknown column: as they come, by
  /// [tiebreak]).
  List<T> get sortedRows {
    final column = columns.where((c) => c.id == sort.column).firstOrNull;
    final compare = column?.compare ?? tiebreak;
    if (compare == null) return rows;
    return sortRows(
      rows,
      compare,
      descending: column?.compare != null && sort.descending,
      tiebreak: tiebreak,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = shownColumns;
    final sorted = sortedRows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header<T>(table: this, columns: shown),
        const Divider(height: 1),
        Expanded(
          child: sorted.isEmpty && empty != null
              ? Center(child: empty)
              : ListView.builder(
                  key: Key('$name-list'),
                  itemCount: sorted.length,
                  itemExtent: rowHeight,
                  itemBuilder: (context, i) {
                    final row = sorted[i];
                    return Padding(
                      key: rowKey(row),
                      padding: padding,
                      child: Row(
                        children: [
                          for (final c in shown)
                            _sized(
                              c.widthIn(compact: compact),
                              Padding(
                                padding: gap,
                                child: Align(
                                  alignment: c.alignEnd
                                      ? AlignmentDirectional.centerEnd
                                      : AlignmentDirectional.centerStart,
                                  child: c.cell(context, row),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

Widget _sized(double? width, Widget child) => width == null
    ? Expanded(child: child)
    : SizedBox(width: width, child: child);

class _Header<T> extends StatelessWidget {
  const _Header({required this.table, required this.columns});

  final SortableTable<T> table;
  final List<TableColumn<T>> columns;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.labelMedium;
    final sort = table.sort;
    Widget cell(TableColumn<T> c) {
      final active = c.compare != null && c.id == sort.column;
      final label = Row(
        mainAxisAlignment: c.alignEnd
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Flexible(
            child: Text(
              c.label,
              overflow: TextOverflow.ellipsis,
              style: active
                  ? style?.copyWith(fontWeight: FontWeight.bold)
                  : style,
            ),
          ),
          // Always the room of the arrow, so the label doesn't move when
          // the sort changes.
          SizedBox(
            width: 18,
            child: active
                ? Icon(
                    sort.descending ? Icons.arrow_downward : Icons.arrow_upward,
                    size: 14,
                  )
                : null,
          ),
        ],
      );
      final compare = c.compare;
      Widget content = Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: label,
      );
      if (compare != null) {
        content = Semantics(
          button: true,
          label: active
              ? (sort.descending
                    ? l10n.tableSortedDescending(c.label)
                    : l10n.tableSortedAscending(c.label))
              : l10n.tableSortBy(c.label),
          excludeSemantics: true,
          child: InkWell(
            key: Key('${table.name}-sort-${c.id}'),
            onTap: () => table.onSort(
              sort.toggled(c.id, descendingFirst: c.descendingFirst),
            ),
            child: content,
          ),
        );
      }
      if (c.tooltip != null) {
        content = Tooltip(message: c.tooltip, child: content);
      }
      return _sized(
        c.widthIn(compact: table.compact),
        Padding(padding: SortableTable.gap, child: content),
      );
    }

    return Padding(
      padding: SortableTable.padding,
      child: Row(children: [for (final c in columns) cell(c)]),
    );
  }
}

/// Search field and filters above a table: one row on wide screens, the
/// search field above the filters on narrow ones.
class TableToolbar extends StatelessWidget {
  const TableToolbar({
    super.key,
    required this.compact,
    required this.search,
    required this.controls,
    this.besideFrom = 1280,
  });

  final bool compact;
  final Widget search;
  final List<Widget> controls;

  /// Width from which the filters fit beside a usable search field.
  final double besideFrom;

  @override
  Widget build(BuildContext context) {
    final wrapped = Wrap(
      spacing: Space.lg,
      runSpacing: Space.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: controls,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (compact || constraints.maxWidth < besideFrom) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              search,
              const SizedBox(height: Space.sm),
              wrapped,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: search),
            const SizedBox(width: Space.lg),
            wrapped,
          ],
        );
      },
    );
  }
}
