import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/process_arrangement.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'process_colors.dart';
import 'process_details_sheet.dart';
import 'process_icon.dart';
import 'process_menu.dart';

/// Searchable, sortable list of all processes, as a flat list, a process
/// tree, or grouped by application.
///
/// While the pointer is over the list, the row order is frozen (values keep
/// updating), so rows don't jump away while the user is aiming at one.
///
/// Actions on a process are offered on right-click, long-press, the "more"
/// button at the end of each row, and the Delete key for the selected row.
/// A double-click or Enter opens the details of a process.
class ProcessesPage extends StatefulWidget {
  const ProcessesPage({
    super.key,
    required this.controller,
    this.actions = const RustProcessActions(),
    this.settings,
    this.searchFocus,
    this.onShowConnections,
  });

  final MonitorController controller;
  final ProcessActions actions;

  /// Where view and sort order are remembered.
  final AppSettings? settings;

  /// Focus of the search field, so Ctrl+F can jump to it.
  final FocusNode? searchFocus;

  /// Opens the network connections of a process.
  final ValueChanged<int>? onShowConnections;

  @override
  State<ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends State<ProcessesPage> {
  final _search = TextEditingController();
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late ProcessSortKey _sortKey = _settings.sortKey;
  late bool _descending = _settings.sortDescending;
  late ProcessView _view = _settings.processView;
  final Set<String> _collapsed = {};
  final Set<String> _expandedGroups = {};
  bool _hovering = false;
  List<String>? _frozenOrder;
  bool _refreezeAfterSort = false;
  List<ProcessRow> _lastShown = const [];
  String? _selectedKey;
  final _listFocus = FocusNode(debugLabel: 'process-list');

  @override
  void dispose() {
    _search.dispose();
    _listFocus.dispose();
    _doubleClickTimer?.cancel();
    super.dispose();
  }

  void _sortBy(ProcessSortKey key) {
    setState(() {
      if (_sortKey == key) {
        _descending = !_descending;
      } else {
        _sortKey = key;
        // Text columns ascending, numbers descending (biggest first).
        _descending = key != ProcessSortKey.name;
      }
      _settings
        ..sortKey = _sortKey
        ..sortDescending = _descending;
      // An explicit sort always applies; while hovering, the new order is
      // frozen again right after it has been computed.
      _frozenOrder = null;
      _refreezeAfterSort = _hovering;
    });
  }

  void _setHovering(bool hovering) {
    setState(() {
      _hovering = hovering;
      _frozenOrder = hovering ? [for (final r in _lastShown) r.key] : null;
    });
  }

  void _setView(ProcessView view) {
    setState(() {
      _view = view;
      _settings.processView = view;
      _frozenOrder = null;
      _refreezeAfterSort = _hovering;
    });
  }

  /// The row clicked last, while a second click would still count as a
  /// double-click.
  String? _doubleClickKey;
  Timer? _doubleClickTimer;

  /// Selects [row]; a second click on the same row within the double-click
  /// time opens its details. (Not an `onDoubleTap`, which would delay every
  /// single click.)
  void _select(ProcessRow row) {
    final again = row.key == _doubleClickKey;
    _doubleClickTimer?.cancel();
    _doubleClickKey = again ? null : row.key;
    if (!again) {
      _doubleClickTimer = Timer(
        kDoubleTapTimeout,
        () => _doubleClickKey = null,
      );
    }
    setState(() => _selectedKey = row.key);
    _listFocus.requestFocus();
    if (again) _showDetails(row.process);
  }

  void _showDetails(ProcessSample? process) {
    if (process == null) return;
    showProcessDetails(
      context,
      process: process,
      controller: widget.controller,
      actions: widget.actions,
      onShowConnections: widget.onShowConnections,
    );
  }

  /// Enter: details of the selected process.
  void _detailsOfSelected() {
    final row = _lastShown.where((r) => r.key == _selectedKey).firstOrNull;
    _showDetails(row?.process);
  }

  Future<void> _openMenu(ProcessRow row, Offset position) async {
    setState(() => _selectedKey = row.key);
    await showProcessMenu(
      context,
      position: position,
      row: row,
      all: widget.controller.processes.value ?? const [],
      actions: widget.actions,
      onShowConnections: widget.onShowConnections,
      onShowDetails: _showDetails,
      focusedApp: widget.controller.focusedApp.value,
      onFocus: widget.controller.toggleFocus,
    );
  }

  /// Delete key: end the selected process (after confirmation).
  Future<void> _endSelected() async {
    final row = _lastShown.where((r) => r.key == _selectedKey).firstOrNull;
    if (row == null) return;
    final all = widget.controller.processes.value ?? const [];
    final members = processesOf(row, all);
    if (members.isEmpty) return;
    final confirmed = await confirmEnd(
      context,
      members: members,
      isGroup: row.isGroup,
      descendants: 0,
    );
    if (!confirmed || !mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final outcomes = [for (final p in members) await widget.actions.end(p)];
    final failed = outcomes
        .where((o) => o.status != ActionStatus.done)
        .firstOrNull;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            failed != null
                ? outcomeMessage(l10n, failed, members.first.name)
                : row.isGroup
                ? l10n.resultEndedCount(outcomes.length)
                : l10n.resultEnded(members.first.name),
          ),
        ),
      );
  }

  void _toggle(ProcessRow row) {
    setState(() {
      if (row.isGroup) {
        if (!_expandedGroups.remove(row.key)) _expandedGroups.add(row.key);
      } else {
        if (!_collapsed.remove(row.key)) _collapsed.add(row.key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<List<ProcessSample>?>(
      valueListenable: widget.controller.processes,
      builder: (context, processes, _) {
        if (widget.controller.error != null) {
          return const SizedBox.shrink();
        }
        if (processes == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final query = _search.text;
        final shown = buildProcessRows(
          processes,
          view: _view,
          query: query,
          sortKey: _sortKey,
          descending: _descending,
          frozenOrder: _frozenOrder,
          collapsed: _collapsed,
          expandedGroups: _expandedGroups,
        );
        if (_refreezeAfterSort) {
          _frozenOrder = [for (final r in shown) r.key];
          _refreezeAfterSort = false;
        }
        _lastShown = shown;
        final showGpu = processes.any((p) => p.gpuPercent != null);
        // Swapped memory needs room; it is left out before PID and disk.
        final showSwap =
            processes.any((p) => p.swapBytes != null) &&
            MediaQuery.sizeOf(context).width >= swapColumnWidth;
        final memoryTotal = widget.controller.latest?.memoryTotalBytes ?? 0;
        final compact = MediaQuery.sizeOf(context).width < 720;
        // A phone shows name, CPU and memory only.
        final narrow = MediaQuery.sizeOf(context).width < 600;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('process-search'),
                      controller: _search,
                      focusNode: widget.searchFocus,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: l10n.searchProcessesHint,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  SegmentedButton<ProcessView>(
                    key: const Key('process-view'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ProcessView.list,
                        icon: const Icon(Icons.view_list),
                        label: compact ? null : Text(l10n.viewList),
                        tooltip: compact ? l10n.viewList : null,
                      ),
                      ButtonSegment(
                        value: ProcessView.tree,
                        icon: const Icon(Icons.account_tree),
                        label: compact ? null : Text(l10n.viewTree),
                        tooltip: compact ? l10n.viewTree : null,
                      ),
                      ButtonSegment(
                        value: ProcessView.apps,
                        icon: const Icon(Icons.apps),
                        label: compact ? null : Text(l10n.viewApps),
                        tooltip: compact ? l10n.viewApps : null,
                      ),
                    ],
                    selected: {_view},
                    onSelectionChanged: (s) => _setView(s.single),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 16),
                    Text(
                      l10n.processesShown(
                        processes.where((p) => matchesQuery(p, query)).length,
                        processes.length,
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            _HeaderRow(
              sortKey: _sortKey,
              descending: _descending,
              onSort: _sortBy,
              showGpu: showGpu && !narrow,
              showSwap: showSwap,
              showDetails: !narrow,
              frozen: _hovering,
            ),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(l10n.noProcessesMatch(_search.text)))
                  : MouseRegion(
                      onEnter: (_) => _setHovering(true),
                      onExit: (_) => _setHovering(false),
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(LogicalKeyboardKey.delete):
                              _endSelected,
                          const SingleActivator(LogicalKeyboardKey.enter):
                              _detailsOfSelected,
                        },
                        child: Focus(
                          focusNode: _listFocus,
                          child: ValueListenableBuilder<String?>(
                            // The highlighted app's rows stand out.
                            valueListenable: widget.controller.focusedApp,
                            builder: (context, focused, _) => ListView.builder(
                              key: const Key('process-list'),
                              itemCount: shown.length,
                              itemExtent: 36,
                              itemBuilder: (context, i) => _ProcessRow(
                                row: shown[i],
                                memoryTotal: memoryTotal,
                                showGpu: showGpu && !narrow,
                                showSwap: showSwap,
                                showDetails: !narrow,
                                selected: shown[i].key == _selectedKey,
                                focused:
                                    focused != null &&
                                    sameApp(shown[i].iconName, focused),
                                onToggle: _toggle,
                                onSelect: _select,
                                onMenu: _openMenu,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Window width from which the process list shows swapped memory.
const swapColumnWidth = 900.0;

/// Column widths shared by the header and the rows.
class _Cols {
  static const pid = 72.0;
  static const cpu = 96.0;
  static const memory = 120.0;
  static const disk = 112.0;
  static const gpu = 80.0;
  static const swap = 112.0;
  static const indent = 16.0;
  static const toggle = 28.0;

  /// The program icon and its gap to the name.
  static const icon = 26.0;

  /// The app's colour dot and its gap to the name.
  static const swatch = 14.0;
  static const menu = 36.0;
  static const padding = EdgeInsets.symmetric(horizontal: 16);
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.sortKey,
    required this.descending,
    required this.onSort,
    required this.showGpu,
    required this.showSwap,
    required this.showDetails,
    required this.frozen,
  });

  final ProcessSortKey sortKey;
  final bool descending;
  final ValueChanged<ProcessSortKey> onSort;
  final bool showGpu;
  final bool showSwap;

  /// The PID and disk columns.
  final bool showDetails;
  final bool frozen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final windows = Theme.of(context).platform == TargetPlatform.windows;
    Widget cell(
      String label,
      ProcessSortKey key, {
      double? width,
      String? tooltip,
    }) {
      final active = key == sortKey;
      final text = Theme.of(context).textTheme.labelMedium;
      final content = InkWell(
        key: Key('sort-${key.name}'),
        onTap: () => onSort(key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisAlignment: width == null
                ? MainAxisAlignment.start
                : MainAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: active
                      ? text?.copyWith(fontWeight: FontWeight.bold)
                      : text,
                ),
              ),
              if (active)
                Icon(
                  descending ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 14,
                ),
            ],
          ),
        ),
      );
      final withTooltip = tooltip == null
          ? content
          : Tooltip(message: tooltip, child: content);
      return width == null
          ? Expanded(child: withTooltip)
          : SizedBox(width: width, child: withTooltip);
    }

    return Padding(
      padding: _Cols.padding,
      child: Row(
        children: [
          const SizedBox(width: _Cols.toggle + _Cols.icon + _Cols.swatch),
          cell(l10n.columnName, ProcessSortKey.name),
          if (frozen)
            Tooltip(
              message: l10n.sortingPausedTooltip,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    const Icon(Icons.pause, size: 14),
                    const SizedBox(width: 2),
                    Text(
                      l10n.sortingPaused,
                      key: const Key('sorting-paused'),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            ),
          if (showDetails)
            cell(l10n.columnPid, ProcessSortKey.pid, width: _Cols.pid),
          cell(l10n.columnCpu, ProcessSortKey.cpu, width: _Cols.cpu),
          cell(l10n.columnMemory, ProcessSortKey.memory, width: _Cols.memory),
          if (showDetails)
            cell(l10n.columnDisk, ProcessSortKey.disk, width: _Cols.disk),
          if (showSwap)
            cell(
              windows ? l10n.columnNotInRam : l10n.columnSwap,
              ProcessSortKey.swap,
              width: _Cols.swap,
              tooltip: windows ? l10n.notInRamHint : l10n.swapColumnHint,
            ),
          if (showGpu)
            cell(l10n.columnGpu, ProcessSortKey.gpu, width: _Cols.gpu),
          const SizedBox(width: _Cols.menu),
        ],
      ),
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({
    required this.row,
    required this.memoryTotal,
    required this.showGpu,
    required this.showSwap,
    required this.showDetails,
    required this.selected,
    this.focused = false,
    required this.onToggle,
    required this.onSelect,
    required this.onMenu,
  });

  /// The row belongs to the app highlighted in all charts.
  final bool focused;

  final ProcessRow row;
  final int memoryTotal;
  final bool showGpu;
  final bool showSwap;

  /// The PID and disk columns.
  final bool showDetails;
  final bool selected;
  final ValueChanged<ProcessRow> onToggle;
  final ValueChanged<ProcessRow> onSelect;
  final void Function(ProcessRow row, Offset globalPosition) onMenu;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final text = Theme.of(context).textTheme.bodyMedium;
    final r = row;
    final disk = r.diskBytesPerSec;
    final gpu = r.gpuPercent;
    final swap = r.swapBytes;
    final name = r.isGroup
        ? l10n.appGroupLabel(r.label, r.childCount)
        : r.label;

    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: Key('row-${r.key}'),
      color: selected
          ? scheme.secondaryContainer
          : focused
          ? ProcessColors.of(context, r.iconName).withValues(alpha: 0.14)
          : Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(r),
        onSecondaryTapUp: (d) => onMenu(r, d.globalPosition),
        onLongPress: () {
          final box = context.findRenderObject()! as RenderBox;
          onMenu(r, box.localToGlobal(box.size.centerLeft(Offset.zero)));
        },
        child: Tooltip(
          message: r.exePath ?? r.label,
          waitDuration: const Duration(milliseconds: 600),
          child: Padding(
            padding: _Cols.padding,
            child: Row(
              children: [
                SizedBox(width: r.depth * _Cols.indent),
                SizedBox(
                  width: _Cols.toggle,
                  child: r.expandable
                      ? IconButton(
                          key: Key('toggle-${r.key}'),
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          tooltip: r.expanded ? l10n.collapse : l10n.expand,
                          onPressed: () => onToggle(r),
                          icon: Icon(
                            r.expanded
                                ? Icons.expand_more
                                : Icons.chevron_right,
                          ),
                        )
                      : null,
                ),
                ProcessIcon(name: r.iconName, exePath: r.iconExePath),
                const SizedBox(width: _Cols.icon - 18),
                ProcessSwatch(name: r.iconName),
                const SizedBox(width: _Cols.swatch - 8),
                Expanded(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: focused
                        ? text?.copyWith(fontWeight: FontWeight.w700)
                        : r.isGroup
                        ? text?.copyWith(fontWeight: FontWeight.w500)
                        : text,
                  ),
                ),
                if (showDetails)
                  SizedBox(
                    width: _Cols.pid,
                    child: Text(
                      r.pid?.toString() ?? '',
                      textAlign: TextAlign.right,
                      style: text,
                    ),
                  ),
                SizedBox(
                  width: _Cols.cpu,
                  child: _BarCell(
                    fraction: r.cpuPercent / 100,
                    color: colors.cpu,
                    label: formatPercentPrecise(r.cpuPercent, locale),
                  ),
                ),
                SizedBox(
                  width: _Cols.memory,
                  child: _BarCell(
                    fraction: memoryTotal == 0
                        ? 0
                        : r.memoryBytes / memoryTotal,
                    color: colors.memory,
                    label: formatBytes(r.memoryBytes, locale),
                  ),
                ),
                if (showDetails)
                  SizedBox(
                    width: _Cols.disk,
                    child: Text(
                      disk == 0
                          ? '–'
                          : l10n.perSecond(formatBytes(disk, locale)),
                      textAlign: TextAlign.right,
                      style: text,
                    ),
                  ),
                if (showSwap)
                  SizedBox(
                    width: _Cols.swap,
                    child: Text(
                      swap == null || swap == 0
                          ? '–'
                          : formatBytes(swap, locale),
                      textAlign: TextAlign.right,
                      style: text,
                    ),
                  ),
                if (showGpu)
                  SizedBox(
                    width: _Cols.gpu,
                    child: Text(
                      gpu == null ? '–' : formatPercentPrecise(gpu, locale),
                      textAlign: TextAlign.right,
                      style: text,
                    ),
                  ),
                SizedBox(
                  width: _Cols.menu,
                  child: Builder(
                    builder: (context) => IconButton(
                      key: Key('row-menu-${r.key}'),
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: l10n.moreActions,
                      icon: const Icon(Icons.more_vert),
                      onPressed: () {
                        final box = context.findRenderObject()! as RenderBox;
                        onMenu(
                          r,
                          box.localToGlobal(box.size.center(Offset.zero)),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A right-aligned value with a thin bar underneath showing its share.
class _BarCell extends StatelessWidget {
  const _BarCell({
    required this.fraction,
    required this.color,
    required this.label,
  });

  final double fraction;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 2),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1).toDouble(),
              minHeight: 3,
              color: color,
              backgroundColor: colors.grid,
            ),
          ),
        ],
      ),
    );
  }
}
