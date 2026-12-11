import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/connections.dart';
import '../model/monitor_controller.dart';
import '../rust/api/connections.dart';
import '../rust/api/monitor.dart';
import 'design.dart';

/// Open network connections and listening ports with their process: "who
/// talks to whom?".
///
/// Refreshed every [refreshInterval] while the page is visible. Rows keep a
/// stable order (by process), so they don't jump between refreshes.
class ConnectionsPage extends StatefulWidget {
  const ConnectionsPage({
    super.key,
    required this.controller,
    this.source = const RustConnectionSource(),
    this.processFilter,
    this.searchFocus,
    this.refreshInterval = const Duration(seconds: 2),
  });

  final MonitorController controller;
  final ConnectionSource source;

  /// PID to show connections of (set from the process list's menu), or
  /// `null` for all processes.
  final ValueNotifier<int?>? processFilter;

  /// Focus of the search field, so Ctrl+F can jump to it.
  final FocusNode? searchFocus;
  final Duration refreshInterval;

  @override
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  final _search = TextEditingController();
  late final ValueNotifier<int?> _pid =
      widget.processFilter ?? ValueNotifier(null);
  ConnectionFilter _filter = ConnectionFilter.active;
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
              final shown = arrangeConnections(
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
                    child: _Toolbar(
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
                  _Header(compact: compact),
                  const Divider(height: 1),
                  Expanded(
                    child: shown.isEmpty
                        ? Center(child: Text(l10n.noConnectionsMatch))
                        : ListView.builder(
                            key: const Key('connection-list'),
                            itemCount: shown.length,
                            itemExtent: 36,
                            itemBuilder: (context, i) => _Row(
                              connection: shown[i],
                              name: names[shown[i].pid],
                              compact: compact,
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
    );
  }
}

/// Search field and filters: one row on wide screens, the search field
/// above the filters on narrow ones.
class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.compact,
    required this.search,
    required this.controls,
  });

  final bool compact;
  final Widget search;
  final List<Widget> controls;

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
        // The filters need about 1000 px; beside them the search field
        // keeps a usable width only from here on.
        if (compact || constraints.maxWidth < 1280) {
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

class _Cols {
  static const pid = 72.0;
  static const protocol = 72.0;
  static const local = 200.0;
  static const remote = 240.0;
  static const state = 150.0;
  static const remoteCompact = 150.0;
  static const stateCompact = 130.0;
  static const padding = EdgeInsets.symmetric(horizontal: Space.lg);

  /// Space after each column, so neighbouring cells never touch.
  static const gap = EdgeInsets.only(right: Space.md);
}

class _Header extends StatelessWidget {
  const _Header({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.labelMedium;
    Widget cell(String text, [double? width]) {
      final t = Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm) + _Cols.gap,
        child: Text(text, style: style, overflow: TextOverflow.ellipsis),
      );
      return width == null
          ? Expanded(child: t)
          : SizedBox(width: width, child: t);
    }

    return Padding(
      padding: _Cols.padding,
      child: Row(
        children: [
          cell(l10n.columnName),
          if (!compact) cell(l10n.columnPid, _Cols.pid),
          if (!compact) cell(l10n.columnProtocol, _Cols.protocol),
          if (!compact) cell(l10n.columnLocal, _Cols.local),
          cell(l10n.columnRemote, compact ? _Cols.remoteCompact : _Cols.remote),
          cell(l10n.columnState, compact ? _Cols.stateCompact : _Cols.state),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.connection,
    required this.name,
    required this.compact,
  });

  final ConnectionInfo connection;
  final String? name;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final c = connection;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget cell(String text, double? width, {TextStyle? style}) {
      final t = Padding(
        padding: _Cols.gap,
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: style ?? theme.textTheme.bodyMedium,
        ),
      );
      return width == null
          ? Expanded(child: t)
          : SizedBox(width: width, child: t);
    }

    final Widget process = c.pid == null
        ? Expanded(
            child: Tooltip(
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
                  const SizedBox(width: Space.md),
                ],
              ),
            ),
          )
        : cell(name ?? '${c.pid}', null);
    return Padding(
      key: Key(
        'connection-${c.protocol.name}-${c.localAddress}-${c.localPort}'
        '-${c.remoteAddress}-${c.remotePort}',
      ),
      padding: _Cols.padding,
      child: Row(
        children: [
          process,
          if (!compact) cell(c.pid == null ? '' : '${c.pid}', _Cols.pid),
          if (!compact) cell(c.protocol.name.toUpperCase(), _Cols.protocol),
          if (!compact)
            cell(formatEndpoint(c.localAddress, c.localPort), _Cols.local),
          switch (reachOf(c)) {
            null => cell(
              c.remoteAddress == null
                  ? '–'
                  : formatEndpoint(c.remoteAddress!, c.remotePort!),
              compact ? _Cols.remoteCompact : _Cols.remote,
            ),
            final reach => SizedBox(
              width: compact ? _Cols.remoteCompact : _Cols.remote,
              child: _ReachLabel(reach: reach),
            ),
          },
          cell(
            stateLabel(l10n, c.state),
            compact ? _Cols.stateCompact : _Cols.state,
          ),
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
