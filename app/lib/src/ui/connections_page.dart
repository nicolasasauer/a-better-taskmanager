import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/connections.dart';
import '../model/monitor_controller.dart';
import '../model/table_sort.dart';
import '../rust/api/connections.dart';
import '../rust/api/monitor.dart';
import 'design.dart';
import 'sortable_table.dart';

/// Open network connections and listening ports with their process: "who
/// talks to whom?".
///
/// Refreshed every [refreshInterval] while the page is visible. Sorted by
/// the column clicked (kept in [settings]); rows that column calls equal
/// keep a stable order (by process), so they don't jump between refreshes.
class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({
    super.key,
    required this.controller,
    this.source = const RustConnectionSource(),
    this.processFilter,
    this.searchFocus,
    this.settings,
    this.refreshInterval = const Duration(seconds: 2),
  });

  final MonitorController controller;
  final ConnectionSource source;

  /// PID to show connections of (set from the process list's menu), or
  /// `null` for all processes.
  final ValueNotifier<int?>? processFilter;

  /// Focus of the search field, so Ctrl+F can jump to it.
  final FocusNode? searchFocus;

  /// Where the sort is kept; `null` keeps it for this page only.
  final AppSettings? settings;
  final Duration refreshInterval;

  /// Its name for [SortableTable] and the stored sort.
  static const table = 'connections';

  /// The order of a fresh installation: by process.
  static const defaultSort = TableSort('name');

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  final _search = TextEditingController();
  late final ValueNotifier<int?> _pid =
      widget.processFilter ?? ValueNotifier(null);
  ConnectionFilter _filter = ConnectionFilter.active;
  late TableSort _sort =
      widget.settings?.tableSort(ConnectionsPage.table) ??
      ConnectionsPage.defaultSort;
  List<ConnectionInfo>? _connections;
  Timer? _timer;
  ValueListenable<TickerModeData>? _visible;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Only poll while the page is shown (hidden pages have tickers off).
    final visible = TickerMode.getValuesNotifier(context);
    if (visible != _visible) {
      _visible?.removeListener(_onVisibility);
      _visible = visible..addListener(_onVisibility);
      _onVisibility();
    }
  }

  void _onVisibility() {
    _timer?.cancel();
    _timer = null;
    if (_visible?.value.enabled ?? false) {
      _refresh();
      _timer = Timer.periodic(widget.refreshInterval, (_) => _refresh());
    }
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final list = await widget.source.list();
      if (mounted) setState(() => _connections = list);
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _visible?.removeListener(_onVisibility);
    _search.dispose();
    if (widget.processFilter == null) _pid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final connections = _connections;
    if (connections == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // The full columns need about 770 px plus room for the name.
    final compact = MediaQuery.sizeOf(context).width < 860;
    return ValueListenableBuilder<int?>(
      valueListenable: _pid,
      builder: (context, pid, _) =>
          ValueListenableBuilder<List<ProcessSample>?>(
            valueListenable: widget.controller.processes,
            builder: (context, processes, _) {
              final names = {
                for (final p in processes ?? const <ProcessSample>[])
                  p.pid: p.name,
              };
              final shown = filterConnections(
                connections,
                names: names,
                filter: _filter,
                query: _search.text,
                pid: pid,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.lg,
                      Space.lg,
                      Space.lg,
                      Space.sm,
                    ),
                    child: TableToolbar(
                      compact: compact,
                      search: TextField(
                        key: const Key('connection-search'),
                        controller: _search,
                        focusNode: widget.searchFocus,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: l10n.searchConnectionsHint,
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      controls: [
                        SegmentedToggle<ConnectionFilter>(
                          key: const Key('connection-filter'),
                          options: [
                            ToggleOption(
                              ConnectionFilter.active,
                              l10n.connectionsActive,
                            ),
                            ToggleOption(
                              ConnectionFilter.listening,
                              l10n.connectionsListening,
                            ),
                            ToggleOption(
                              ConnectionFilter.all,
                              l10n.connectionsAll,
                            ),
                          ],
                          selected: _filter,
                          onChanged: (v) => setState(() => _filter = v),
                        ),
                        if (pid != null)
                          InputChip(
                            key: const Key('connection-process-filter'),
                            label: Text(
                              l10n.connectionsProcessFilter(
                                names[pid] ?? '?',
                                pid,
                              ),
                            ),
                            onDeleted: () => _pid.value = null,
                            deleteButtonTooltipMessage: l10n.removeFilter,
                          ),
                        Text(
                          l10n.connectionsCount(shown.length),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SortableTable<ConnectionInfo>(
                      name: 'connection',
                      rows: shown,
                      columns: _columns(context, names, compact),
                      sort: _sort,
                      onSort: (sort) {
                        setState(() => _sort = sort);
                        widget.settings?.setTableSort(
                          ConnectionsPage.table,
                          sort,
                        );
                      },
                      tiebreak: ConnectionOrder(names).stable,
                      compact: compact,
                      rowKey: (c) => Key(
                        'connection-${c.protocol.name}-${c.localAddress}'
                        '-${c.localPort}-${c.remoteAddress}-${c.remotePort}',
                      ),
                      empty: Text(l10n.noConnectionsMatch),
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }
}

extension on _ConnectionsPageState {
  /// The list's columns: process, PID, protocol, both ends and the state;
  /// compact, the process, the remote end and the state.
  List<TableColumn<ConnectionInfo>> _columns(
    BuildContext context,
    Map<int, String> names,
    bool compact,
  ) {
    final l10n = AppLocalizations.of(context);
    final order = ConnectionOrder(names);
    Widget text(BuildContext context, String text, {bool muted = false}) {
      final theme = Theme.of(context);
      return Text(
        text,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: muted
            ? theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              )
            : theme.textTheme.bodyMedium,
      );
    }

    return [
      TableColumn(
        id: 'name',
        label: l10n.columnName,
        essential: true,
        compare: order.name,
        cell: (context, c) => c.pid == null
            ? const _UnknownOwner()
            : text(context, names[c.pid] ?? '${c.pid}'),
      ),
      TableColumn(
        id: 'pid',
        label: l10n.columnPid,
        width: 72,
        compare: order.pid,
        cell: (context, c) => text(context, c.pid == null ? '' : '${c.pid}'),
      ),
      TableColumn(
        id: 'protocol',
        label: l10n.columnProtocol,
        width: 88,
        compare: order.protocol,
        cell: (context, c) => text(context, c.protocol.name.toUpperCase()),
      ),
      TableColumn(
        id: 'local',
        label: l10n.columnLocal,
        width: 200,
        compare: order.local,
        cell: (context, c) =>
            text(context, formatEndpoint(c.localAddress, c.localPort)),
      ),
      TableColumn(
        id: 'remote',
        label: l10n.columnRemote,
        width: 240,
        compactWidth: 150,
        essential: true,
        compare: order.remote,
        cell: (context, c) => switch (reachOf(c)) {
          null => text(
            context,
            c.remoteAddress == null
                ? '–'
                : formatEndpoint(c.remoteAddress!, c.remotePort!),
          ),
          final reach => _ReachLabel(reach: reach),
        },
      ),
      TableColumn(
        id: 'state',
        label: l10n.columnState,
        width: 150,
        compactWidth: 130,
        essential: true,
        compare: order.state,
        cell: (context, c) => text(context, stateLabel(l10n, c.state)),
      ),
    ];
  }
}

/// The process of another user, which the system doesn't name: explained
/// instead of left blank.
class _UnknownOwner extends StatelessWidget {
  const _UnknownOwner();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Tooltip(
      message: l10n.ownerUnknownHint,
      child: Row(
        children: [
          Flexible(
            child: Text(
              l10n.ownerUnknown,
              style: muted,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.xs),
          Icon(Icons.info_outline, size: 16, color: muted?.color),
        ],
      ),
    );
  }
}

/// Who can reach a listening port, with an icon so it isn't told by
/// colour or wording alone; the tooltip explains it.
class _ReachLabel extends StatelessWidget {
  const _ReachLabel({required this.reach});

  final Reach reach;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final (icon, label, hint) = switch (reach) {
      Reach.local => (
        Icons.computer_outlined,
        l10n.reachLocal,
        l10n.reachLocalHint,
      ),
      Reach.network => (Icons.public, l10n.reachNetwork, l10n.reachNetworkHint),
    };
    return Tooltip(
      message: hint,
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: Space.iconGap),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

String stateLabel(AppLocalizations l10n, NetState s) => switch (s) {
  NetState.listen => l10n.stateListen,
  NetState.synSent || NetState.synReceived => l10n.stateConnecting,
  NetState.established => l10n.stateEstablished,
  NetState.finWait1 ||
  NetState.finWait2 ||
  NetState.closeWait ||
  NetState.closing ||
  NetState.lastAck => l10n.stateClosing,
  NetState.timeWait => l10n.stateTimeWait,
  NetState.closed => l10n.stateClosed,
  NetState.unknown => l10n.stateUnknown,
};
