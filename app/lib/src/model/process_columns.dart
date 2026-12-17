import 'package:flutter/foundation.dart';

import 'process_arrangement.dart';

/// The columns of the process list besides the name, which always comes
/// first.
enum ProcessColumn {
  pid(ProcessSortKey.pid, 72),
  cpu(ProcessSortKey.cpu, 96),
  memory(ProcessSortKey.memory, 120),
  disk(ProcessSortKey.disk, 112),
  diskRead(ProcessSortKey.diskRead, 112),
  diskWrite(ProcessSortKey.diskWrite, 112),
  swap(ProcessSortKey.swap, 112),
  gpu(ProcessSortKey.gpu, 80),
  network(ProcessSortKey.network, 112),
  netReceived(ProcessSortKey.netReceived, 112),
  netSent(ProcessSortKey.netSent, 112),
  started(ProcessSortKey.started, 104);

  const ProcessColumn(this.sortKey, this.width);

  final ProcessSortKey sortKey;

  /// Width in logical pixels.
  final double width;

  /// Shown even where the window is narrow (if not hidden by the user):
  /// what the list is most often opened for.
  bool get essential => this == cpu || this == memory;
}

/// Which columns the process list shows, in which order.
///
/// Stored as text: the column names in order, hidden ones with a leading
/// `-`, e.g. `pid,cpu,memory,disk,swap,gpu,-diskRead,-diskWrite,-started`.
/// Unknown names are skipped and columns missing from the text (added in a
/// later version) take their default place and visibility, so a stored
/// layout never breaks the list.
@immutable
class ColumnLayout {
  const ColumnLayout(this.order, this.hidden);

  /// All columns, in display order.
  final List<ProcessColumn> order;
  final Set<ProcessColumn> hidden;

  /// The layout of a fresh installation: what the list showed before
  /// columns could be configured.
  static const defaults = ColumnLayout(
    [
      ProcessColumn.pid,
      ProcessColumn.cpu,
      ProcessColumn.memory,
      ProcessColumn.disk,
      ProcessColumn.network,
      ProcessColumn.swap,
      ProcessColumn.gpu,
      ProcessColumn.diskRead,
      ProcessColumn.diskWrite,
      ProcessColumn.netReceived,
      ProcessColumn.netSent,
      ProcessColumn.started,
    ],
    {
      ProcessColumn.diskRead,
      ProcessColumn.diskWrite,
      ProcessColumn.netReceived,
      ProcessColumn.netSent,
      ProcessColumn.started,
    },
  );

  /// Reads a stored layout; `null` or garbage gives [defaults].
  factory ColumnLayout.parse(String? stored) {
    if (stored == null || stored.trim().isEmpty) return defaults;
    final order = <ProcessColumn>[];
    final hidden = <ProcessColumn>{};
    for (final part in stored.split(',')) {
      final name = part.trim();
      final off = name.startsWith('-');
      final column = ProcessColumn.values
          .where((c) => c.name == (off ? name.substring(1) : name))
          .firstOrNull;
      if (column == null || order.contains(column)) continue;
      order.add(column);
      if (off) hidden.add(column);
    }
    if (order.isEmpty) return defaults;
    // Columns the stored text doesn't know yet: after the column they
    // follow by default, with their default visibility.
    for (final column in defaults.order) {
      if (order.contains(column)) continue;
      final i = defaults.order.indexOf(column);
      final before = defaults.order.take(i).where(order.contains).lastOrNull;
      order.insert(before == null ? 0 : order.indexOf(before) + 1, column);
      if (defaults.hidden.contains(column)) hidden.add(column);
    }
    return ColumnLayout(List.unmodifiable(order), Set.unmodifiable(hidden));
  }

  /// The stored form, see [ColumnLayout.parse].
  String encode() =>
      [for (final c in order) hidden.contains(c) ? '-${c.name}' : c.name]
          .join(',');

  /// The columns switched on, in order.
  List<ProcessColumn> get visible => [
    for (final c in order)
      if (!hidden.contains(c)) c,
  ];

  bool isVisible(ProcessColumn c) => !hidden.contains(c);

  /// [column] switched on or off.
  ColumnLayout withVisible(ProcessColumn column, bool visible) => ColumnLayout(
    order,
    Set.unmodifiable(
      visible ? ({...hidden}..remove(column)) : {...hidden, column},
    ),
  );

  /// [column] moved by [delta] places (negative: towards the name).
  ColumnLayout moved(ProcessColumn column, int delta) {
    final from = order.indexOf(column);
    final to = (from + delta).clamp(0, order.length - 1);
    if (from < 0 || from == to) return this;
    final list = [...order]..removeAt(from);
    list.insert(to, column);
    return ColumnLayout(List.unmodifiable(list), hidden);
  }

  bool get isDefault => encode() == defaults.encode();

  /// The columns that fit into [width] for the columns (the room left
  /// beside the name), in display order. Essential columns (CPU, memory)
  /// come first if switched on; the others follow in the user's order as
  /// long as there is room. Columns in [unavailable] (no data on this
  /// computer) are left out.
  List<ProcessColumn> fitting(
    double width, {
    Set<ProcessColumn> unavailable = const {},
  }) {
    final wanted = [
      for (final c in visible)
        if (!unavailable.contains(c)) c,
    ];
    final shown = <ProcessColumn>{};
    var used = 0.0;
    for (final c in wanted.where((c) => c.essential)) {
      shown.add(c);
      used += c.width;
    }
    for (final c in wanted.where((c) => !c.essential)) {
      if (used + c.width > width) break;
      shown.add(c);
      used += c.width;
    }
    return [
      for (final c in wanted)
        if (shown.contains(c)) c,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ColumnLayout && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}
