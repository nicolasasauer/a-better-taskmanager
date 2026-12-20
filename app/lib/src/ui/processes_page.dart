import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/export.dart';
import '../model/fuzzy_match.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/process_arrangement.dart';
import '../model/process_columns.dart';
import '../model/process_search.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';
import 'compare_panel.dart';
import 'design.dart';
import 'export_dialog.dart';
import 'hold_status.dart';
import 'process_colors.dart';
import 'process_details_sheet.dart';
import 'process_icon.dart';
import 'process_menu.dart';
import 'shown_listenable_builder.dart';

/// Searchable, sortable list of all processes, as a flat list, a process
/// tree, or grouped by application.
///
/// The search is fuzzy (see [ProcessSearch]): it covers name, path, command
/// line, publisher and PID, tolerates typos and highlights what matched; it
/// filters without reordering. Escape clears it. The columns can be chosen
/// and ordered (remembered in [AppSettings]), and the list can be exported.
///
/// While the pointer is over the list, the row order is frozen (values keep
/// updating), so rows don't jump away while the user is aiming at one.
///
/// Actions on a process are offered on right-click, long-press, the "more"
/// button at the end of each row, and the Delete key for the selected row.
/// A double-click or Enter opens the details of a process.
/// Height of a row in the process list.
const double _rowExtent = 36;

class ProcessesPage extends StatefulWidget {
  const ProcessesPage({
    super.key,
    required this.controller,
    this.actions = const RustProcessActions(),
    this.settings,
    this.searchFocus,
    this.onShowConnections,
    this.searchDetails,
    this.exporter = const RustExporter(),
    this.pickExportPath,
  });

  final MonitorController controller;
  final ProcessActions actions;

  /// Where view and sort order are remembered.
  final AppSettings? settings;

  /// Focus of the search field, so Ctrl+F can jump to it.
  final FocusNode? searchFocus;

  /// Opens the network connections of a process.
  final ValueChanged<int>? onShowConnections;

  /// Command lines and publishers for the search; read from the system if
  /// not given.
  final ProcessSearchDetails? searchDetails;

  /// Writes exports.
  final Exporter exporter;

  /// Asks where to save an export (the system's save dialog if not given).
  final ExportPathPicker? pickExportPath;

  @override
  State<ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends State<ProcessesPage> {
  final _search = TextEditingController();
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late ProcessSortKey _sortKey = _settings.sortKey;
  late bool _descending = _settings.sortDescending;
  late ProcessView _view = _settings.processView;
  late ColumnLayout _columns = _settings.processColumns;
  late final ProcessSearchDetails _details =
      widget.searchDetails ?? ProcessSearchDetails();
  final _columnsMenu = MenuController();
  late final FocusNode _searchFocus =
      widget.searchFocus ?? FocusNode(debugLabel: 'process-search');
  final Set<String> _collapsed = {};
  final Set<String> _expandedGroups = {};
  bool _hovering = false;
  List<String>? _frozenOrder;

  /// When the order last froze.
  int? _frozenAtMs;

  /// A menu or the details opened from the list are over it: the order
  /// stays as it was, though the mouse has left the list.
  int _heldOpen = 0;

  /// Keeps the order frozen while [open] is shown above the list.
  Future<void> _holdWhile(Future<void> open) async {
    setState(() {
      _heldOpen++;
      _frozenOrder ??= [for (final r in _lastShown) r.key];
    });
    try {
      await open;
    } finally {
      if (mounted) {
        _heldOpen--;
        // The mouse back over the list keeps it frozen; the pointer's
        // enter comes after the next frame, so look then.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _heldOpen == 0 && !_hovering) {
            setState(() => _frozenOrder = null);
          }
        });
      }
    }
  }

  bool _refreezeAfterSort = false;
  List<ProcessRow> _lastShown = const [];
  String? _selectedKey;
  final _listFocus = FocusNode(debugLabel: 'process-list');

  @override
  void initState() {
    super.initState();
    _details.addListener(_onDetails);
    // Reading command lines and publishers starts when the search is
    // entered, so they are mostly there by the first letter.
    _searchFocus.addListener(_onSearchFocus);
  }

  void _onDetails() {
    if (mounted && _search.text.trim().isNotEmpty) setState(() {});
  }

  void _onSearchFocus() {
    if (!_searchFocus.hasFocus) return;
    final processes = widget.controller.processes.value;
    if (processes != null) _details.update(processes);
  }

  void _setColumns(ColumnLayout layout) {
    setState(() => _columns = layout);
    _settings.processColumns = layout;
  }

  /// Escape in the search field: clears the text; when it's empty already,
  /// the shell moves the focus back to the page. Down: on to the list, with
  /// its first row selected (keyboard-only use, usability principle 6).
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowDown &&
        _lastShown.isNotEmpty) {
      _moveSelection(1);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _search.text.isEmpty) {
      return KeyEventResult.ignored;
    }
    _clearSearch();
    return KeyEventResult.handled;
  }

  void _clearSearch() {
    setState(_search.clear);
  }

  /// All processes in the list's sort order (for an export).
  List<ProcessSample> _ordered(ProcessSearch search) {
    final processes = widget.controller.processes.value ?? const [];
    return [
      for (final r in buildProcessRows(
        processes,
        search: search,
        sortKey: _sortKey,
        descending: _descending,
      ))
        ?r.process,
    ];
  }

  Future<void> _export(ProcessSearch search) => showExportDialog(
    context,
    processes: () => _ordered(ProcessSearch.empty),
    matching: search.isEmpty ? null : () => _ordered(search),
    exporter: widget.exporter,
    pickPath: widget.pickExportPath ?? pickExportPathWithSystemDialog,
  );

  @override
  void dispose() {
    _details.removeListener(_onDetails);
    if (widget.searchDetails == null) _details.dispose();
    _searchFocus.removeListener(_onSearchFocus);
    if (widget.searchFocus == null) _searchFocus.dispose();
    _search.dispose();
    _listFocus.dispose();
    _listScroll.dispose();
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
      if (hovering) {
        _frozenOrder ??= [for (final r in _lastShown) r.key];
      } else if (_heldOpen == 0) {
        _frozenOrder = null;
      }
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
    _holdWhile(
      showProcessDetails(
        context,
        process: process,
        controller: widget.controller,
        actions: widget.actions,
        onShowConnections: widget.onShowConnections,
      ),
    );
  }

  final _listScroll = ScrollController();

  /// Up/Down in the list: the row above or below the selected one (the
  /// first without a selection), scrolled into view.
  void _moveSelection(int by) {
    if (_lastShown.isEmpty) return;
    final at = _lastShown.indexWhere((r) => r.key == _selectedKey);
    final next = at < 0 ? 0 : (at + by).clamp(0, _lastShown.length - 1);
    setState(() => _selectedKey = _lastShown[next].key);
    _listFocus.requestFocus();
    if (_listScroll.hasClients) {
      final position = _listScroll.position;
      final top = next * _rowExtent;
      if (top < position.pixels) {
        _listScroll.jumpTo(top);
      } else if (top + _rowExtent >
          position.pixels + position.viewportDimension) {
        _listScroll.jumpTo(
          (top + _rowExtent - position.viewportDimension).clamp(
            0,
            position.maxScrollExtent,
          ),
        );
      }
    }
  }

  /// Enter: details of the selected process.
  void _detailsOfSelected() {
    final row = _lastShown.where((r) => r.key == _selectedKey).firstOrNull;
    _showDetails(row?.process);
  }

  Future<void> _openMenu(ProcessRow row, Offset position) async {
    setState(() => _selectedKey = row.key);
    await _holdWhile(
      showProcessMenu(
        context,
        position: position,
        row: row,
        all: widget.controller.processes.value ?? const [],
        actions: widget.actions,
        onShowConnections: widget.onShowConnections,
        onShowDetails: _showDetails,
        focusedApp: widget.controller.focusedApp.value,
        onFocus: widget.controller.toggleFocus,
        compared: widget.controller.isCompared(row.iconName),
        onCompare: _toggleCompare,
      ),
    );
  }

  /// The menu's "Compare over time": adds the app to the comparison (and
  /// says so, with a way to see it), or takes it out again.
  void _toggleCompare(String app) {
    final controller = widget.controller;
    if (controller.isCompared(app)) {
      controller.removeFromCompare(app);
      return;
    }
    final l10n = AppLocalizations.of(context);
    final added = controller.addToCompare(app);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added
                ? l10n.compareAdded(app)
                : l10n.compareFull(MonitorController.maxComparedApps),
          ),
          action: added
              ? SnackBarAction(
                  label: l10n.compareShow,
                  onPressed: () =>
                      showCompareDialog(context, controller: controller),
                )
              : null,
        ),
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
    // Holds still while not seen, e.g. behind the comparison.
    return ShownListenableBuilder(
      listenable: widget.controller.processes,
      builder: (context) {
        final processes = widget.controller.processes.value;
        if (widget.controller.error != null) {
          return const SizedBox.shrink();
        }
        if (processes == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final query = _search.text;
        final search = ProcessSearch(query, details: _details.of);
        if (!search.isEmpty) _details.update(processes);
        final shown = buildProcessRows(
          processes,
          view: _view,
          search: search,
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
        // Since when the order holds still, for the status line.
        if (_frozenOrder == null) {
          _frozenAtMs = null;
        } else {
          _frozenAtMs ??= widget.controller.latest?.timestampMs;
        }
        final locale = Localizations.localeOf(context).toLanguageTag();
        final unavailable = {
          if (!processes.any((p) => p.gpuPercent != null)) ProcessColumn.gpu,
          if (!processes.any((p) => p.swapBytes != null)) ProcessColumn.swap,
          // Windows without administrator rights or the service.
          if (!processes.any((p) => p.netReceivedBytesPerSec != null)) ...[
            ProcessColumn.network,
            ProcessColumn.netReceived,
            ProcessColumn.netSent,
          ],
        };
        final memoryTotal = widget.controller.latest?.memoryTotalBytes ?? 0;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Room for the view labels and the count beside the search.
            final compact = width < 840;
            // A phone: no program icon and no "⋮" (long-press opens the
            // menu), and no empty expander slot in the flat list, so the
            // name keeps room to be read (design review P6).
            final narrow = width < Breakpoints.medium;
            final layout = _RowLayout(
              narrow: narrow,
              expanders: !narrow || _view != ProcessView.list,
            );
            final columns = _columns.fitting(
              width - layout.fixed - (narrow ? 120 : _Cols.minName),
              unavailable: unavailable,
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
                  child: _toolbar(
                    l10n,
                    width: width,
                    compact: compact,
                    search: search,
                    count: l10n.processesShown(
                      processes.where(search.matches).length,
                      processes.length,
                    ),
                    columns: columns,
                    unavailable: unavailable,
                  ),
                ),
                // Live, or since when the order holds still: always there,
                // so the list doesn't move when it changes.
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.lg,
                    0,
                    Space.lg,
                    Space.xs,
                  ),
                  child: HoldStatus(
                    key: const Key('process-hold-status'),
                    held: _frozenAtMs != null,
                    heldText: _frozenAtMs == null
                        ? ''
                        : l10n.sortingHeldAt(
                            formatClockTime(_frozenAtMs!, locale),
                          ),
                    // Says up front what the mouse does to the list, so no
                    // tooltip has to cover the column headers.
                    liveText: l10n.processesLiveStatus,
                    heldKey: const Key('sorting-paused'),
                    maxLines: 1,
                  ),
                ),
                GestureDetector(
                  // A right-click on the header opens the column settings.
                  onSecondaryTapUp: (d) =>
                      _columnsMenu.open(position: d.localPosition),
                  child: _HeaderRow(
                    layout: layout,
                    columns: columns,
                    sortKey: _sortKey,
                    descending: _descending,
                    onSort: _sortBy,
                    diskAllIo: widget.controller.processDiskAllIo.value,
                  ),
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
                              const SingleActivator(
                                LogicalKeyboardKey.arrowDown,
                              ): () =>
                                  _moveSelection(1),
                              const SingleActivator(
                                LogicalKeyboardKey.arrowUp,
                              ): () =>
                                  _moveSelection(-1),
                            },
                            child: Focus(
                              focusNode: _listFocus,
                              child: ValueListenableBuilder<String?>(
                                // The highlighted app's rows stand out.
                                valueListenable: widget.controller.focusedApp,
                                builder: (context, focused, _) =>
                                    ListView.builder(
                                      key: const Key('process-list'),
                                      controller: _listScroll,
                                      itemCount: shown.length,
                                      itemExtent: _rowExtent,
                                      itemBuilder: (context, i) => _ProcessRow(
                                        layout: layout,
                                        row: shown[i],
                                        columns: columns,
                                        search: search,
                                        details: _details.of,
                                        memoryTotal: memoryTotal,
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
      },
    );
  }

  /// Search, view, columns, export and the count in one row; on narrow
  /// windows the search gets a row of its own, so there is room to type.
  Widget _toolbar(
    AppLocalizations l10n, {
    required double width,
    required bool compact,
    required ProcessSearch search,
    required String count,
    required List<ProcessColumn> columns,
    required Set<ProcessColumn> unavailable,
  }) {
    final controls = [
      _viewButtons(l10n, compact),
      const SizedBox(width: Space.xs),
      _columnsButton(l10n, columns, unavailable),
      IconButton(
        key: const Key('process-export'),
        // As high as the field and the toggle beside it (V2).
        constraints: BoxConstraints.tightFor(
          width: ControlSize.of(context),
          height: ControlSize.of(context),
        ),
        padding: EdgeInsets.zero,
        iconSize: 20,
        tooltip: l10n.exportButton,
        icon: const Icon(Icons.file_download_outlined),
        onPressed: () => _export(search),
      ),
    ];
    final countText = Text(
      count,
      key: const Key('process-count'),
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodySmall,
    );
    if (width < 600) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _searchField(l10n),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              ...controls,
              const SizedBox(width: Space.sm),
              Expanded(child: countText),
            ],
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: _searchField(l10n)),
        const SizedBox(width: Space.md),
        ...controls,
        if (!compact) ...[const SizedBox(width: Space.sm), countText],
      ],
    );
  }

  Widget _searchField(AppLocalizations l10n) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _onSearchKey,
    child: TextField(
      key: const Key('process-search'),
      controller: _search,
      focusNode: _searchFocus,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search, size: 18),
        hintText: l10n.searchProcessesHint,
        isDense: true,
        // As high as the toggles and buttons beside it (V2).
        constraints: BoxConstraints.tightFor(height: ControlSize.of(context)),
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.md),
        border: const OutlineInputBorder(),
        // Always there, so the field doesn't change size while typing.
        suffixIcon: IconButton(
          key: const Key('process-search-clear'),
          tooltip: l10n.searchClear,
          icon: const Icon(Icons.close, size: 18),
          onPressed: _search.text.isEmpty ? null : _clearSearch,
        ),
      ),
    ),
  );

  Widget _viewButtons(AppLocalizations l10n, bool compact) =>
      SegmentedToggle<ProcessView>(
        key: const Key('process-view'),
        compact: compact,
        options: [
          ToggleOption(ProcessView.list, l10n.viewList, icon: Icons.view_list),
          ToggleOption(
            ProcessView.tree,
            l10n.viewTree,
            icon: Icons.account_tree,
          ),
          ToggleOption(ProcessView.apps, l10n.viewApps, icon: Icons.apps),
        ],
        selected: _view,
        onChanged: _setView,
      );

  Widget _columnsButton(
    AppLocalizations l10n,
    List<ProcessColumn> shown,
    Set<ProcessColumn> unavailable,
  ) => MenuAnchor(
    controller: _columnsMenu,
    alignmentOffset: const Offset(0, 4),
    menuChildren: [
      _ColumnEditor(
        layout: _columns,
        shown: shown.toSet(),
        unavailable: unavailable,
        onChanged: _setColumns,
      ),
    ],
    builder: (context, controller, _) => IconButton(
      key: const Key('process-columns'),
      constraints: BoxConstraints.tightFor(
        width: ControlSize.of(context),
        height: ControlSize.of(context),
      ),
      padding: EdgeInsets.zero,
      iconSize: 20,
      tooltip: l10n.columnsButton,
      icon: const Icon(Icons.view_column_outlined),
      isSelected: controller.isOpen,
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
    ),
  );
}

/// The label of a column, as in the header.
String columnLabel(
  AppLocalizations l10n,
  ProcessColumn c, {
  bool windows = false,
}) => switch (c) {
  ProcessColumn.pid => l10n.columnPid,
  ProcessColumn.cpu => l10n.columnCpu,
  ProcessColumn.memory => l10n.columnMemory,
  ProcessColumn.disk => l10n.columnDisk,
  ProcessColumn.diskRead => l10n.columnDiskRead,
  ProcessColumn.diskWrite => l10n.columnDiskWrite,
  ProcessColumn.swap => windows ? l10n.columnNotInRam : l10n.columnSwap,
  ProcessColumn.gpu => l10n.columnGpu,
  ProcessColumn.network => l10n.columnNetwork,
  ProcessColumn.netReceived => l10n.columnNetReceived,
  ProcessColumn.netSent => l10n.columnNetSent,
  ProcessColumn.started => l10n.columnStarted,
};

/// Switch columns on and off, order them, or go back to the defaults.
/// Columns that are on but not shown say why.
class _ColumnEditor extends StatelessWidget {
  const _ColumnEditor({
    required this.layout,
    required this.shown,
    required this.unavailable,
    required this.onChanged,
  });

  final ColumnLayout layout;
  final Set<ProcessColumn> shown;
  final Set<ProcessColumn> unavailable;
  final ValueChanged<ColumnLayout> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final windows = theme.platform == TargetPlatform.windows;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final order = layout.order;
    return SizedBox(
      width: 320,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.sm,
          Space.sm,
          Space.sm,
          Space.xs,
        ),
        child: Column(
          key: const Key('column-editor'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.sm),
              child: Text(
                l10n.columnsButton,
                style: theme.textTheme.titleSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.sm,
                Space.xxs,
                Space.sm,
                Space.iconGap,
              ),
              child: Text(l10n.columnsHint, style: muted),
            ),
            for (final (i, c) in order.indexed)
              Row(
                key: Key('column-${c.name}'),
                children: [
                  Checkbox(
                    key: Key('column-toggle-${c.name}'),
                    value: layout.isVisible(c),
                    onChanged: (v) => onChanged(layout.withVisible(c, v!)),
                    semanticLabel: columnLabel(l10n, c, windows: windows),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(columnLabel(l10n, c, windows: windows)),
                        // The reason a column that is on isn't shown;
                        // empty space otherwise, so rows keep their height.
                        Text(
                          !layout.isVisible(c) || shown.contains(c)
                              ? ''
                              : unavailable.contains(c)
                              ? l10n.columnNoData
                              : l10n.columnNoRoom,
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('column-left-${c.name}'),
                    tooltip: l10n.columnMoveLeft(
                      columnLabel(l10n, c, windows: windows),
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    onPressed: i == 0
                        ? null
                        : () => onChanged(layout.moved(c, -1)),
                  ),
                  IconButton(
                    key: Key('column-right-${c.name}'),
                    tooltip: l10n.columnMoveRight(
                      columnLabel(l10n, c, windows: windows),
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.arrow_downward, size: 18),
                    onPressed: i == order.length - 1
                        ? null
                        : () => onChanged(layout.moved(c, 1)),
                  ),
                ],
              ),
            const Divider(),
            TextButton.icon(
              key: const Key('columns-reset'),
              onPressed: layout.isDefault
                  ? null
                  : () => onChanged(ColumnLayout.defaults),
              icon: const Icon(Icons.restart_alt),
              label: Text(l10n.columnsReset),
            ),
          ],
        ),
      ),
    );
  }
}

/// Which fixed parts a row has, shared by the header and the rows.
@immutable
class _RowLayout {
  const _RowLayout({required this.narrow, required this.expanders});

  /// A phone: no program icon, no "⋮".
  final bool narrow;

  /// Rows can be expanded (tree and apps views, or any wide window, so the
  /// names stay where they are when switching views there).
  final bool expanders;

  double get toggle => expanders ? _Cols.toggle : 0;
  double get icon => narrow ? 0 : _Cols.icon;
  double get menu => narrow ? 0 : _Cols.menu;

  /// Everything in a row besides the name and the configurable columns.
  double get fixed => 32 + toggle + icon + _Cols.swatch + menu;
}

/// Column widths shared by the header and the rows (see
/// [ProcessColumn.width] for the configurable ones).
class _Cols {
  static const indent = 16.0;
  static const toggle = 28.0;

  /// The program icon and its gap to the name.
  static const icon = 26.0;

  /// The app's colour dot and its gap to the name.
  static const swatch = 14.0;
  static const menu = 36.0;
  static const padding = EdgeInsets.symmetric(horizontal: Space.lg);

  /// Room the name keeps before optional columns are left out.
  static const minName = 200.0;
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.layout,
    required this.columns,
    required this.sortKey,
    required this.descending,
    required this.onSort,
    this.diskAllIo = false,
  });

  final _RowLayout layout;
  final List<ProcessColumn> columns;
  final ProcessSortKey sortKey;
  final bool descending;
  final ValueChanged<ProcessSortKey> onSort;

  /// The disk columns count all I/O, not only the drives (see
  /// [MonitorController.processDiskAllIo]): their tooltip says so.
  final bool diskAllIo;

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
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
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
          SizedBox(width: layout.toggle + layout.icon + _Cols.swatch),
          cell(l10n.columnName, ProcessSortKey.name),
          for (final c in columns)
            cell(
              columnLabel(l10n, c, windows: windows),
              c.sortKey,
              width: c.width,
              tooltip: switch (c) {
                ProcessColumn.swap =>
                  windows ? l10n.notInRamHint : l10n.swapColumnHint,
                ProcessColumn.network ||
                ProcessColumn.netReceived ||
                ProcessColumn.netSent => l10n.columnNetworkHint,
                ProcessColumn.disk ||
                ProcessColumn.diskRead ||
                ProcessColumn.diskWrite =>
                  diskAllIo ? l10n.columnDiskAllIoHint : l10n.columnDiskHint,
                _ => null,
              },
            ),
          SizedBox(width: layout.menu),
        ],
      ),
    );
  }
}

class _ProcessRow extends StatelessWidget {
  const _ProcessRow({
    required this.layout,
    required this.row,
    required this.columns,
    required this.search,
    required this.details,
    required this.memoryTotal,
    required this.selected,
    this.focused = false,
    required this.onToggle,
    required this.onSelect,
    required this.onMenu,
  });

  /// The row belongs to the app highlighted in all charts.
  final bool focused;

  final _RowLayout layout;

  final ProcessRow row;
  final List<ProcessColumn> columns;

  /// The active search, for highlighting what matched.
  final ProcessSearch search;
  final SearchDetails? Function(ProcessSample p) details;
  final int memoryTotal;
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
    final name = r.isGroup
        ? l10n.appGroupLabel(r.label, r.childCount)
        : r.label;

    // Equally wide digits, so values don't wiggle while they change (L4).
    final figures = text?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget right(String value) => Text(
      value,
      textAlign: TextAlign.right,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      style: figures,
    );
    String rate(int bytes) =>
        bytes == 0 ? '–' : l10n.perSecond(formatBytes(bytes, locale));

    Widget cell(ProcessColumn c) => switch (c) {
      ProcessColumn.pid => right(r.pid?.toString() ?? ''),
      ProcessColumn.cpu => _BarCell(
        fraction: r.cpuPercent / 100,
        color: colors.cpu,
        label: formatPercentPrecise(r.cpuPercent, locale),
      ),
      ProcessColumn.memory => _BarCell(
        fraction: memoryTotal == 0 ? 0 : r.memoryBytes / memoryTotal,
        color: colors.memory,
        label: formatBytes(r.memoryBytes, locale),
      ),
      // How it splits into reading and writing, without switching on two
      // more columns.
      ProcessColumn.disk when r.diskBytesPerSec > 0 => Tooltip(
        message: l10n.diskReadWrite(
          rate(r.diskReadBytesPerSec),
          rate(r.diskWriteBytesPerSec),
        ),
        child: right(rate(r.diskBytesPerSec)),
      ),
      ProcessColumn.disk => right(rate(r.diskBytesPerSec)),
      ProcessColumn.diskRead => right(rate(r.diskReadBytesPerSec)),
      ProcessColumn.diskWrite => right(rate(r.diskWriteBytesPerSec)),
      ProcessColumn.swap => right(
        r.swapBytes == null || r.swapBytes == 0
            ? '–'
            : formatBytes(r.swapBytes!, locale),
      ),
      ProcessColumn.gpu => right(
        r.gpuPercent == null
            ? '–'
            : formatPercentPrecise(r.gpuPercent!, locale),
      ),
      ProcessColumn.network => right(rate(r.networkBytesPerSec ?? 0)),
      ProcessColumn.netReceived => right(rate(r.netReceivedBytesPerSec ?? 0)),
      ProcessColumn.netSent => right(rate(r.netSentBytesPerSec ?? 0)),
      ProcessColumn.started => right(_startedLabel(r.startTimeS, locale)),
    };

    final scheme = Theme.of(context).colorScheme;
    final nameStyle = focused
        ? text?.copyWith(fontWeight: FontWeight.w700)
        : r.isGroup
        ? text?.copyWith(fontWeight: FontWeight.w500)
        : text;
    // Dragged into the comparison in the live panel, it is followed there
    // over time.
    return ProcessDragSource(
      app: r.iconName,
      child: Material(
        key: Key('row-${r.key}'),
        // The accent marks the selection, as everywhere (V7).
        color: selected
            ? scheme.primary.withValues(alpha: 0.14)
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
                    width: layout.toggle,
                    child: r.expandable && layout.expanders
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
                  if (!layout.narrow) ...[
                    ProcessIcon(name: r.iconName, exePath: r.iconExePath),
                    const SizedBox(width: _Cols.icon - 18),
                  ],
                  ProcessSwatch(name: r.iconName),
                  const SizedBox(width: _Cols.swatch - 8),
                  Expanded(
                    child: search.isEmpty
                        ? Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: nameStyle,
                          )
                        : _MatchedName(
                            name: name,
                            row: r,
                            search: search,
                            details: details,
                            style: nameStyle,
                          ),
                  ),
                  for (final c in columns)
                    SizedBox(width: c.width, child: cell(c)),
                  if (!layout.narrow)
                    SizedBox(
                      width: _Cols.menu,
                      child: Builder(
                        builder: (context) => IconButton(
                          key: Key('row-menu-${r.key}'),
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          tooltip: l10n.moreActions,
                          color: AppTokens.of(context).muted,
                          icon: const Icon(Icons.more_vert),
                          onPressed: () {
                            final box =
                                context.findRenderObject()! as RenderBox;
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
      ),
    );
  }
}

/// When a process started: the time today, else the date.
String _startedLabel(int? startTimeS, String locale) {
  if (startTimeS == null || startTimeS <= 0) return '–';
  final ms = startTimeS * 1000;
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final today =
      at.year == now.year && at.month == now.month && at.day == now.day;
  return today ? formatTimeOfDay(ms, locale) : formatShortDate(ms, locale);
}

/// The name with the matched letters highlighted; where the match was in
/// the publisher, command line or path instead, a short excerpt of it
/// follows the name, so it is clear why the row is listed.
class _MatchedName extends StatelessWidget {
  const _MatchedName({
    required this.name,
    required this.row,
    required this.search,
    required this.details,
    required this.style,
  });

  final String name;
  final ProcessRow row;
  final ProcessSearch search;
  final SearchDetails? Function(ProcessSample p) details;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final highlight = style?.copyWith(
      fontWeight: FontWeight.w700,
      backgroundColor: theme.colorScheme.tertiaryContainer,
      color: theme.colorScheme.onTertiaryContainer,
    );
    final p = row.process;
    final match = p == null ? null : search.match(p);
    final nameRanges = p == null
        // A group row: its label leads the shown name.
        ? (name.startsWith(row.label)
              ? search.rangesIn(row.label)
              : const <MatchRange>[])
        : match?.name ?? const <MatchRange>[];
    final spans = highlightedSpans(name, nameRanges, style, highlight);

    if (match != null && !match.allInName) {
      final extra = details(p!);
      final muted = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final mutedHighlight = muted?.copyWith(
        fontWeight: FontWeight.w700,
        backgroundColor: theme.colorScheme.tertiaryContainer,
        color: theme.colorScheme.onTertiaryContainer,
      );
      final (label, text, ranges) = match.publisher.isNotEmpty
          ? (l10n.searchMatchPublisher, extra?.publisher ?? '', match.publisher)
          : match.commandLine.isNotEmpty
          ? (
              l10n.searchMatchCommandLine,
              extra?.commandLine ?? '',
              match.commandLine,
            )
          : match.path.isNotEmpty
          ? (l10n.searchMatchPath, p.exePath ?? '', match.path)
          : (null, '', const <MatchRange>[]);
      if (label != null) {
        final (excerpt, shifted) = excerptAround(text, ranges);
        spans
          ..add(TextSpan(text: '  ·  $label: ', style: muted))
          ..addAll(highlightedSpans(excerpt, shifted, muted, mutedHighlight));
      }
    }
    return Text.rich(
      TextSpan(children: spans),
      key: Key('name-${row.key}'),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }
}

/// [text] as spans, with [ranges] in [highlight].
List<InlineSpan> highlightedSpans(
  String text,
  List<MatchRange> ranges,
  TextStyle? style,
  TextStyle? highlight,
) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final (start, end) in ranges) {
    if (start < at || end > text.length) continue;
    if (start > at) {
      spans.add(TextSpan(text: text.substring(at, start), style: style));
    }
    spans.add(TextSpan(text: text.substring(start, end), style: highlight));
    at = end;
  }
  if (at < text.length) {
    spans.add(TextSpan(text: text.substring(at), style: style));
  }
  return spans;
}

/// A short piece of a long [text] around the first of [ranges], with the
/// ranges moved to match; `…` marks what was cut.
(String, List<MatchRange>) excerptAround(
  String text,
  List<MatchRange> ranges, {
  int before = 24,
  int length = 80,
}) {
  if (ranges.isEmpty || text.length <= length) return (text, ranges);
  final start = (ranges.first.$1 - before).clamp(0, text.length);
  final end = (start + length).clamp(0, text.length);
  final lead = start > 0 ? '…' : '';
  final shift = lead.length - start;
  return (
    '$lead${text.substring(start, end)}${end < text.length ? '…' : ''}',
    [
      for (final (a, b) in ranges)
        if (a >= start && b <= end) (a + shift, b + shift),
    ],
  );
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

  static const _barHeight = 3.0;
  static const _barGap = 2.0;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    // The bar hangs below the value without lifting it: the value stays on
    // the same line as the other cells of the row (V9).
    return Padding(
      padding: const EdgeInsets.only(left: Space.md),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          const SizedBox(height: _barGap + _barHeight),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: _barGap),
          ClipRRect(
            borderRadius: BorderRadius.circular(Space.xxs),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1).toDouble(),
              minHeight: _barHeight,
              color: color,
              backgroundColor: colors.grid,
            ),
          ),
        ],
      ),
    );
  }
}
