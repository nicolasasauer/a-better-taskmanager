import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/mcp.dart';
import '../model/capabilities.dart';
import '../model/connections.dart';
import '../model/file_locks.dart';
import '../model/history.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/process_icons.dart';
import '../model/services.dart';
import '../model/startup.dart';
import '../model/storage.dart';
import 'about.dart';
import 'capabilities_page.dart';
import 'connections_page.dart';
import 'dashboard_page.dart';
import 'file_locks_page.dart';
import 'live_panel.dart';
import 'processes_page.dart';
import 'settings_dialog.dart';
import 'startup_page.dart';
import 'storage_page.dart';

/// App frame: app bar with the sampling-interval menu, and navigation
/// between the overview, the process list, the connections, the file lock
/// lookup and the startup programs.
///
/// Keyboard: Ctrl+F jumps to the search of the process list (or of the
/// connections, when they are shown), Escape leaves it, and
/// Space pauses or resumes the charts on the overview (unless a control has
/// the focus, where Space keeps its usual meaning).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    required this.sampleInterval,
    required this.onSampleIntervalChanged,
    this.settings,
    this.history,
    this.connectionSource = const RustConnectionSource(),
    this.fileLockSource = const RustFileLockSource(),
    this.startupSource = const RustStartupSource(),
    this.serviceSource = const RustServiceSource(),
    this.storageSource = const RustStorageSource(),
    this.capabilitySource = const RustCapabilitySource(),
    this.processActions = const RustProcessActions(),
    this.processIconSource = const RustProcessIconSource(),
    this.onToggleTheme,
    this.themeMode,
    this.onThemeModeChanged,
    this.mcpSource,
    this.packageInfo = PackageInfo.fromPlatform,
  });

  final MonitorController controller;
  final AppSettings? settings;

  /// The local history; without it there are no settings to show.
  final HistoryService? history;
  final ConnectionSource connectionSource;
  final FileLockSource fileLockSource;
  final StartupSource startupSource;
  final ServiceSource serviceSource;
  final StorageSource storageSource;
  final CapabilitySource capabilitySource;
  final ProcessActions processActions;
  final ProcessIconSource processIconSource;

  /// Switches between light and dark, from the toggle's centre (global).
  final ValueChanged<Offset>? onToggleTheme;

  /// The chosen appearance and how to change it, for the settings.
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  /// The MCP server's settings, where the app can host one (desktop).
  final McpSource? mcpSource;

  /// Name and version of this build, for the About dialog.
  final Future<PackageInfo> Function() packageInfo;
  final Duration sampleInterval;
  final ValueChanged<Duration> onSampleIntervalChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _page = 0;
  final _searchFocus = FocusNode(debugLabel: 'process-search');
  final _rootFocus = FocusNode(debugLabel: 'home');
  final _connectionSearchFocus = FocusNode(debugLabel: 'connection-search');
  final _connectionsProcess = ValueNotifier<int?>(null);
  final _dashboard = GlobalKey<DashboardPageState>();
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late final _icons = ProcessIconCache(widget.processIconSource);

  @override
  void dispose() {
    _searchFocus.dispose();
    _rootFocus.dispose();
    _connectionSearchFocus.dispose();
    _connectionsProcess.dispose();
    _icons.dispose();
    super.dispose();
  }

  void _focusSearch() {
    final onConnections = _page == 2;
    if (!onConnections) setState(() => _page = 1);
    // The page becomes visible in this frame; focus right after it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => (onConnections ? _connectionSearchFocus : _searchFocus)
          .requestFocus(),
    );
  }

  Future<void> _openSettings(HistoryService history) async {
    final chosen = await showSettingsDialog(
      context,
      current: _settings.historyRetention,
      history: history,
      themeMode: widget.themeMode,
      onThemeMode: widget.onThemeModeChanged,
      mcp: widget.mcpSource,
    );
    if (chosen == null) return;
    _settings.historyRetention = chosen;
    history.setRetention(chosen);
  }

  /// Pages in the narrow bottom bar; the others are under "More".
  static const _barPages = 3;

  Future<void> _showMore(
    List<(IconData, IconData, String, String)> destinations,
  ) async {
    final page = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, (icon, selected, label, _)) in destinations.indexed)
              if (i >= _barPages)
                ListTile(
                  key: Key('nav-more-$i'),
                  leading: Icon(i == _page ? selected : icon),
                  title: Text(label),
                  selected: i == _page,
                  onTap: () => Navigator.pop(context, i),
                ),
          ],
        ),
      ),
    );
    if (page != null && mounted) setState(() => _page = page);
  }

  void _showConnections(int pid) {
    _connectionsProcess.value = pid;
    setState(() => _page = 2);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    if (event.logicalKey == LogicalKeyboardKey.space &&
        focused == _rootFocus &&
        _page == 0) {
      _dashboard.currentState?.togglePause();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        (focused == _searchFocus || focused == _connectionSearchFocus)) {
      _rootFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final destinations = [
      // The last entry is the label for the narrow bottom bar.
      (
        Icons.dashboard_outlined,
        Icons.dashboard,
        l10n.navOverview,
        l10n.navOverview,
      ),
      (
        Icons.list_alt_outlined,
        Icons.list_alt,
        l10n.navProcesses,
        l10n.navProcesses,
      ),
      (
        Icons.lan_outlined,
        Icons.lan,
        l10n.navConnections,
        l10n.navConnectionsShort,
      ),
      (
        Icons.lock_outline,
        Icons.lock,
        l10n.navFileLocks,
        l10n.navFileLocksShort,
      ),
      (
        Icons.rocket_launch_outlined,
        Icons.rocket_launch,
        l10n.navStartup,
        l10n.navStartup,
      ),
      (
        Icons.pie_chart_outline,
        Icons.pie_chart,
        l10n.navStorage,
        l10n.navStorage,
      ),
    ];
    final body = ListenableBuilder(
      listenable: widget.controller,
      builder: (context, child) {
        final error = widget.controller.error;
        return error != null ? ErrorView(error: error) : child!;
      },
      child: IndexedStack(
        index: _page,
        children: [
          // Hidden pages keep their state but don't run animations.
          for (final (i, page) in [
            DashboardPage(
              key: _dashboard,
              controller: widget.controller,
              settings: _settings,
              history: widget.history,
              onOpenProcesses: () => setState(() => _page = 1),
            ),
            ProcessesPage(
              controller: widget.controller,
              settings: _settings,
              searchFocus: _searchFocus,
              actions: widget.processActions,
              onShowConnections: _showConnections,
            ),
            ConnectionsPage(
              controller: widget.controller,
              source: widget.connectionSource,
              processFilter: _connectionsProcess,
              searchFocus: _connectionSearchFocus,
            ),
            FileLocksPage(
              controller: widget.controller,
              source: widget.fileLockSource,
              actions: widget.processActions,
            ),
            StartupPage(
              controller: widget.controller,
              source: widget.startupSource,
              actions: widget.processActions,
              serviceSource: widget.serviceSource,
            ),
            StoragePage(
              source: widget.storageSource,
              actions: widget.processActions,
            ),
          ].indexed)
            TickerMode(enabled: i == _page, child: page),
        ],
      ),
    );

    return ProcessIconScope(
      cache: _icons,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _focusSearch,
        },
        child: Focus(
          focusNode: _rootFocus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 640;
              // Beside every page but the overview, which shows it all.
              final panelFits =
                  constraints.maxWidth >= livePanelMinWindowWidth && _page != 0;
              final panel = panelFits && _settings.livePanel;
              return Scaffold(
                appBar: AppBar(
                  // Brand on wide windows; on a phone the page's name, as
                  // the bottom bar shows only short labels.
                  titleSpacing: 16,
                  title: Tooltip(
                    message: l10n.aboutTooltip,
                    child: InkWell(
                      key: const Key('about'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showAbout(
                        context,
                        actions: widget.processActions,
                        packageInfo: widget.packageInfo,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            'assets/icon/app_icon.png',
                            key: const Key('app-icon'),
                            width: 28,
                            height: 28,
                            filterQuality: FilterQuality.medium,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              wide ? l10n.appTitle : destinations[_page].$3,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    if (panelFits)
                      IconButton(
                        key: const Key('live-panel-toggle'),
                        tooltip: panel
                            ? l10n.livePanelHide
                            : l10n.livePanelShow,
                        isSelected: panel,
                        icon: const Icon(Icons.view_sidebar_outlined),
                        selectedIcon: const Icon(Icons.view_sidebar),
                        onPressed: () => setState(
                          () => _settings.livePanel = !_settings.livePanel,
                        ),
                      ),
                    if (widget.onToggleTheme case final toggle?)
                      Builder(
                        builder: (context) {
                          final dark =
                              Theme.of(context).brightness == Brightness.dark;
                          return IconButton(
                            key: const Key('theme-toggle'),
                            tooltip: dark
                                ? l10n.themeToLight
                                : l10n.themeToDark,
                            // The sun turns into the moon and back.
                            icon: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 300),
                              transitionBuilder: (child, animation) =>
                                  RotationTransition(
                                    turns: Tween(
                                      begin: 0.5,
                                      end: 1.0,
                                    ).animate(animation),
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                  ),
                              child: Icon(
                                dark
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                                key: ValueKey(dark),
                              ),
                            ),
                            onPressed: () {
                              final box =
                                  context.findRenderObject()! as RenderBox;
                              toggle(
                                box.localToGlobal(box.size.center(Offset.zero)),
                              );
                            },
                          );
                        },
                      ),
                    SampleIntervalMenu(
                      current: widget.sampleInterval,
                      onSelected: widget.onSampleIntervalChanged,
                    ),
                    IconButton(
                      key: const Key('capabilities'),
                      tooltip: l10n.capTitle,
                      icon: const Icon(Icons.fact_check_outlined),
                      onPressed: () => showCapabilitiesPage(
                        context,
                        source: widget.capabilitySource,
                      ),
                    ),
                    if (widget.history case final history?)
                      IconButton(
                        key: const Key('settings'),
                        tooltip: l10n.settingsTooltip,
                        icon: const Icon(Icons.settings_outlined),
                        onPressed: () => _openSettings(history),
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
                body: wide
                    ? Row(
                        children: [
                          NavigationRail(
                            selectedIndex: _page,
                            onDestinationSelected: (i) =>
                                setState(() => _page = i),
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              for (final (icon, selected, label, _)
                                  in destinations)
                                NavigationRailDestination(
                                  icon: Icon(icon),
                                  selectedIcon: Icon(selected),
                                  label: Text(label),
                                ),
                            ],
                          ),
                          const VerticalDivider(width: 1),
                          Expanded(
                            // Pages size themselves by the window; with the
                            // panel, they get the window less the panel.
                            child: panel
                                ? MediaQuery(
                                    data: MediaQuery.of(context).copyWith(
                                      size: Size(
                                        constraints.maxWidth -
                                            livePanelWidth -
                                            1,
                                        constraints.maxHeight,
                                      ),
                                    ),
                                    child: body,
                                  )
                                : body,
                          ),
                          if (panel) ...[
                            const VerticalDivider(width: 1),
                            LivePanel(
                              key: const Key('live-panel'),
                              controller: widget.controller,
                              onOpen: (chart) {
                                setState(() => _page = 0);
                                _dashboard.currentState?.showChart(chart);
                              },
                              onHide: () =>
                                  setState(() => _settings.livePanel = false),
                            ),
                          ],
                        ],
                      )
                    : body,
                bottomNavigationBar: wide
                    ? null
                    : NavigationBar(
                        // A phone shows the first pages and "More" for the
                        // rest, so the labels keep their room.
                        selectedIndex: _page < _barPages ? _page : _barPages,
                        onDestinationSelected: (i) => i < _barPages
                            ? setState(() => _page = i)
                            : _showMore(destinations),
                        destinations: [
                          for (final (icon, selected, label, short)
                              in destinations.take(_barPages))
                            NavigationDestination(
                              icon: Icon(icon),
                              selectedIcon: Icon(selected),
                              label: short,
                              tooltip: label,
                            ),
                          NavigationDestination(
                            key: const Key('nav-more'),
                            icon: const Icon(Icons.more_horiz),
                            label: l10n.navMore,
                          ),
                        ],
                      ),
              );
            },
          ),
        ),
      ),
    );
  }
}
