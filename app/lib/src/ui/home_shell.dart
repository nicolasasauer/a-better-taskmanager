import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/system_log.dart';
import '../model/own_scans.dart';
import '../model/app_settings.dart';
import '../model/autostart.dart';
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
import '../model/update_check.dart';
import '../model/window_mode.dart';
import 'about.dart';
import 'app_theme.dart';
import 'breadcrumbs.dart';
import 'capabilities_page.dart';
import 'connections_page.dart';
import 'dashboard_page.dart';
import 'file_locks_page.dart';
import 'live_panel.dart';
import 'mini_overview.dart';
import 'process_colors.dart';
import 'process_details_sheet.dart';
import 'processes_page.dart';
import 'settings_dialog.dart';
import 'startup_page.dart';
import 'storage_page.dart';
import 'update_notice.dart';
import 'design.dart';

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
    this.autostartSource,
    this.systemLogSource,
    this.packageInfo = PackageInfo.fromPlatform,
    this.updateChecker,
    this.windowMode,
  });

  final MonitorController controller;
  final AppSettings? settings;

  /// The local history; without it there are no settings to show.
  final HistoryService? history;
  final ConnectionSource connectionSource;

  /// The system log beside the overview's charts; `null` where there is
  /// none to read.
  final SystemLogSource? systemLogSource;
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

  /// Starting the app at sign-in, where the system allows it (Windows,
  /// Linux).
  final AutostartSource? autostartSource;

  /// Looks for new releases, where the app doesn't update itself; `null`
  /// shows neither a notice nor the setting.
  final UpdateChecker? updateChecker;

  /// Switches the window to the mini view and back; `null` where the app
  /// can't change its own window (phones, tests).
  final WindowMode? windowMode;

  /// Name and version of this build, for the About dialog.
  final Future<PackageInfo> Function() packageInfo;
  final Duration sampleInterval;
  final ValueChanged<Duration> onSampleIntervalChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _page = 0;

  /// Keeps the pages (and their state) when the layout around them changes,
  /// e.g. between the narrow and the wide window.
  final _pagesKey = GlobalKey(debugLabel: 'pages');
  final _searchFocus = FocusNode(debugLabel: 'process-search');
  final _rootFocus = FocusNode(debugLabel: 'home');
  final _connectionSearchFocus = FocusNode(debugLabel: 'connection-search');
  final _connectionsProcess = ValueNotifier<int?>(null);
  final _dashboard = GlobalKey<DashboardPageState>();
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();
  late final bool? _hasBattery = widget.storageSource.hasBattery();
  late final _icons = ProcessIconCache(
    widget.processIconSource,
    onIcon: ProcessColors.learnIcon,
  );

  /// Apps whose icon was asked for to take their colour from it.
  final _iconsAsked = <String>{};

  /// Steps the current page has opened below itself.
  final _trail = ValueNotifier<List<Crumb>>(const []);

  @override
  void initState() {
    super.initState();
    // The comparison is kept between restarts.
    final compared = widget.controller.comparedApps;
    compared.value = List.unmodifiable(
      _settings.comparedApps.take(MonitorController.maxComparedApps),
    );
    compared.addListener(_storeCompared);
    widget.controller.processes.addListener(_readIcons);
    widget.controller.processes.addListener(_noteDailyScan);
  }

  /// Notes the daily analysis once per process list, so the disk charts
  /// can tell its load from other programs'.
  void _noteDailyScan() =>
      ownScans.noteDaily(widget.storageSource.dailyScanRunning());

  /// Reads the icons of the running apps, a few per process list and the
  /// biggest first, so that the charts can draw each app in the colour of
  /// its icon, not only the rows on screen in the process list.
  void _readIcons() {
    final list = widget.controller.processes.value;
    if (list == null) return;
    final waiting = [
      for (final p in list)
        if (p.exePath != null &&
            !_iconsAsked.contains(p.name.toLowerCase()) &&
            ProcessColors.slots.iconColorOf(p.name) == null)
          p,
    ]..sort((a, b) => b.memoryBytes.compareTo(a.memoryBytes));
    for (final p in waiting.take(32)) {
      if (_iconsAsked.add(p.name.toLowerCase())) _icons.load(p.name, p.exePath);
    }
  }

  /// Whether the window is the mini window (or turning into it).
  bool _mini = false;

  /// The window on its way between the full and the mini view, if it is.
  _WindowMove? _move;

  /// The size of the full view, kept for its pages while the window is
  /// small, so that they keep their layout and state.
  Size? _fullSize;

  Future<void> _enterMini(WindowMode mode) async {
    if (_mini || _move != null) return;
    // The full view holds still while the window gets ready.
    setState(() => _move = const _WindowMove.hold(showsMini: false));
    WindowChange? change;
    try {
      change = await mode.enterMini(
        miniWindowSize,
        position: _settings.miniWindowPosition,
      );
    } catch (e) {
      debugPrint('The mini view could not be opened: $e');
    }
    if (!mounted) return;
    await _run(mode, change, entering: true);
  }

  Future<void> _exitMini() async {
    final mode = widget.windowMode;
    if (!_mini || _move != null || mode == null) return;
    setState(() => _move = const _WindowMove.hold(showsMini: true));
    WindowChange? change;
    try {
      change = await mode.exitMini();
      if (change.miniPosition case final at?) {
        _settings.miniWindowPosition = at;
      }
    } catch (e) {
      debugPrint('The full view could not be restored: $e');
    }
    if (!mounted) return;
    await _run(mode, change ?? const WindowChange(), entering: false);
    _rootFocus.requestFocus();
  }

  /// Moves the window as [change] says, if it moves in steps, then
  /// settles in the full view or the mini view.
  Future<void> _run(
    WindowMode mode,
    WindowChange? change, {
    required bool entering,
  }) async {
    if (change == null) {
      // The window didn't change: stay in the full view.
      setState(() => _move = null);
      return;
    }
    if (change.animated) {
      setState(() {
        _mini = true;
        _move = _WindowMove(change.from!, change.to!, entering: entering);
      });
      try {
        await mode.animate();
      } catch (e) {
        debugPrint('The window could not move: $e');
      }
      if (!mounted) return;
    }
    setState(() {
      _mini = entering;
      _move = null;
    });
  }

  void _storeCompared() =>
      _settings.comparedApps = widget.controller.comparedApps.value;

  void _go(int page) => setState(() {
    _page = page;
    _trail.value = const [];
  });

  @override
  void dispose() {
    widget.controller.comparedApps.removeListener(_storeCompared);
    widget.controller.processes.removeListener(_readIcons);
    widget.controller.processes.removeListener(_noteDailyScan);
    _searchFocus.dispose();
    _rootFocus.dispose();
    _connectionSearchFocus.dispose();
    _connectionsProcess.dispose();
    _icons.dispose();
    _trail.dispose();
    super.dispose();
  }

  void _focusSearch() {
    final onConnections = _page == 2;
    if (!onConnections) _go(1);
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
      lineStyle: _settings.chartLineStyle,
      onLineStyle: (style) => _settings.chartLineStyle = style,
      mcp: widget.mcpSource,
      updateCheck: switch (widget.updateChecker) {
        final c? when c.supported => _settings.updateCheck,
        _ => null,
      },
      onUpdateCheck: (on) => _settings.updateCheck = on,
      autostart: widget.autostartSource,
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
    if (page != null && mounted) _go(page);
  }

  void _showConnections(int pid) {
    _connectionsProcess.value = pid;
    _go(2);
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
    // Escape closes the busiest processes of a moment on the overview.
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _page == 0 &&
        (_dashboard.currentState?.closeMoment() ?? false)) {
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
    final body = _ErrorOr(
      controller: widget.controller,
      child: IndexedStack(
        key: _pagesKey,
        index: _page,
        children: [
          // Hidden pages keep their state but don't run animations.
          for (final (i, page) in [
            DashboardPage(
              key: _dashboard,
              controller: widget.controller,
              settings: _settings,
              history: widget.history,
              systemLog: widget.systemLogSource,
              hasBattery: _hasBattery,
              onOpenProcesses: () => _go(1),
              onOpenCapabilities: () => showCapabilitiesPage(
                context,
                source: widget.capabilitySource,
              ),
              onOpenProcess: (process) => showProcessDetails(
                context,
                process: process,
                controller: widget.controller,
                actions: widget.processActions,
                onShowConnections: _showConnections,
              ),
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
              settings: _settings,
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
              settings: _settings,
              history: widget.history,
            ),
          ].indexed)
            TickerMode(enabled: i == _page, child: page),
        ],
      ),
    );

    // Actions shared by the wide header and the narrow app bar.
    final themeToggle = switch (widget.onToggleTheme) {
      final toggle? => Builder(
        builder: (context) {
          final dark = Theme.of(context).brightness == Brightness.dark;
          return IconButton(
            key: const Key('theme-toggle'),
            tooltip: dark ? l10n.themeToLight : l10n.themeToDark,
            // The sun turns into the moon and back.
            icon: AnimatedSwitcher(
              duration: Motion.of(context, Motion.slow),
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween(begin: 0.5, end: 1.0).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                key: ValueKey(dark),
              ),
            ),
            onPressed: () {
              final box = context.findRenderObject()! as RenderBox;
              toggle(box.localToGlobal(box.size.center(Offset.zero)));
            },
          );
        },
      ),
      null => null,
    };
    final interval = SampleIntervalMenu(
      current: widget.sampleInterval,
      onSelected: widget.onSampleIntervalChanged,
    );
    final miniView = switch (widget.windowMode) {
      final mode? => IconButton(
        key: const Key('mini-view-enter'),
        tooltip: l10n.miniViewEnter,
        icon: const Icon(Icons.picture_in_picture_alt_outlined),
        onPressed: () => _enterMini(mode),
      ),
      null => null,
    };
    final capabilities = IconButton(
      key: const Key('capabilities'),
      tooltip: l10n.capTitle,
      icon: const Icon(Icons.fact_check_outlined),
      onPressed: () =>
          showCapabilitiesPage(context, source: widget.capabilitySource),
    );
    final settings = switch (widget.history) {
      final history? => IconButton(
        key: const Key('settings'),
        tooltip: l10n.settingsTooltip,
        icon: const Icon(Icons.settings_outlined),
        onPressed: () => _openSettings(history),
      ),
      null => null,
    };
    Widget? updateNotice({bool compact = false}) =>
        switch (widget.updateChecker) {
          final checker? => UpdateNotice(
            checker: checker,
            actions: widget.processActions,
            compact: compact,
          ),
          null => null,
        };
    Widget about({required double size}) => Tooltip(
      message: l10n.aboutTooltip,
      child: InkWell(
        key: const Key('about'),
        borderRadius: Radii.medium,
        onTap: () => showAbout(
          context,
          actions: widget.processActions,
          controller: widget.controller,
          history: widget.history,
          packageInfo: widget.packageInfo,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.iconGap),
          child: Image.asset(
            'assets/icon/app_icon.png',
            key: const Key('app-icon'),
            width: size,
            height: size,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );

    final shell = ProcessIconScope(
      cache: _icons,
      child: Breadcrumbs(
        trail: _trail,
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
                    constraints.maxWidth >= livePanelMinWindowWidth &&
                    _page != 0;
                final panel = panelFits && _settings.livePanel;
                final panelToggle = panelFits
                    ? IconButton(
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
                      )
                    : null;
                final page = _PageFade(index: _page, child: body);
                if (!wide) {
                  return Scaffold(
                    appBar: AppBar(
                      titleSpacing: 8,
                      // On a phone the page's name, as the bottom bar shows
                      // only short labels.
                      title: Row(
                        children: [
                          about(size: 24),
                          const SizedBox(width: Space.iconGap),
                          Flexible(
                            child: Text(
                              destinations[_page].$3,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      actions: [
                        ?updateNotice(compact: true),
                        ?miniView,
                        ?themeToggle,
                        interval,
                        capabilities,
                        ?settings,
                        const SizedBox(width: Space.xs),
                      ],
                    ),
                    body: page,
                    bottomNavigationBar: NavigationBar(
                      // A phone shows the first pages and "More" for the
                      // rest, so the labels keep their room.
                      selectedIndex: _page < _barPages ? _page : _barPages,
                      onDestinationSelected: (i) =>
                          i < _barPages ? _go(i) : _showMore(destinations),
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
                }
                final tokens = AppTokens.of(context);
                return Scaffold(
                  body: Row(
                    children: [
                      _Rail(
                        about: about(size: 28),
                        destinations: [
                          for (final (icon, selected, label, short)
                              in destinations)
                            (icon, selected, label, short),
                        ],
                        selected: _page,
                        onSelected: _go,
                        bottom: [capabilities, ?settings],
                      ),
                      VerticalDivider(width: 1, color: tokens.border),
                      Expanded(
                        child: Column(
                          children: [
                            ValueListenableBuilder(
                              valueListenable: _trail,
                              builder: (context, trail, _) => _Header(
                                crumbs: [
                                  Crumb(
                                    destinations[_page].$3,
                                    onTap: () => _trail.value = const [],
                                  ),
                                  ...trail,
                                ],
                                // The process list and the connections
                                // have their own search field.
                                onSearch: _page == 1 || _page == 2
                                    ? null
                                    : _focusSearch,
                                actions: [
                                  ?updateNotice(),
                                  ?miniView,
                                  ?panelToggle,
                                  ?themeToggle,
                                  interval,
                                ],
                              ),
                            ),
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    // Pages size themselves by the window;
                                    // with the panel, they get the window
                                    // less the panel.
                                    // Always the same widgets around the
                                    // pages: when the panel comes or goes
                                    // they must keep their state (a running
                                    // analysis, a scrolled list).
                                    child: MediaQuery(
                                      data: panel
                                          ? MediaQuery.of(context).copyWith(
                                              size: Size(
                                                constraints.maxWidth -
                                                    _Rail.width -
                                                    livePanelWidth -
                                                    2,
                                                constraints.maxHeight,
                                              ),
                                            )
                                          : MediaQuery.of(context),
                                      child: page,
                                    ),
                                  ),
                                  if (panel) ...[
                                    VerticalDivider(
                                      width: 1,
                                      color: tokens.border,
                                    ),
                                    LivePanel(
                                      key: const Key('live-panel'),
                                      controller: widget.controller,
                                      compareHint: _page == 1,
                                      onOpen: (chart) {
                                        _go(0);
                                        _dashboard.currentState?.showChart(
                                          chart,
                                        );
                                      },
                                      onHide: () => setState(
                                        () => _settings.livePanel = false,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    final mini = MiniOverview(
      controller: widget.controller,
      onExit: _exitMini,
      onDrag: () => widget.windowMode?.startDrag(),
      onOpen: (chart) async {
        // The overview unfolds already showing the chart.
        _go(0);
        _dashboard.currentState?.showChart(chart, least: true);
        await _exitMini();
      },
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final move = _move;
        if (!_mini && move == null) _fullSize = size;
        final fullSize = _fullSize ?? size;
        // Where the full view and the mini view sit in the window, and how
        // much the mini view shows.
        var full = Offset.zero & (_mini || move != null ? fullSize : size);
        var miniAt = Offset.zero & size;
        var miniOpacity = 1.0;
        var showsFull = !_mini;
        var showsMini = _mini;
        if (move != null && move.from == null) {
          showsFull = !move.showsMini;
          showsMini = move.showsMini;
          full = Offset.zero & fullSize;
        } else if (move != null) {
          // The window grows or shrinks around content that stays still on
          // the screen: the full view where the full window is, the mini
          // view where the mini window is, fading in or out. How far the
          // window has come shows in its size.
          final ratio = MediaQuery.devicePixelRatioOf(context);
          final (from, to) = (move.from!, move.to!);
          final span = to.width - from.width;
          final e = span == 0
              ? 1.0
              : ((size.width * ratio - from.width) / span).clamp(0.0, 1.0);
          final now = Rect.lerp(from, to, e)!;
          final fullRect = move.entering ? from : to;
          final miniRect = move.entering ? to : from;
          full =
              (fullRect.topLeft - now.topLeft) / ratio &
              (fullRect.size / ratio);
          miniAt =
              (miniRect.topLeft - now.topLeft) / ratio &
              (miniRect.size / ratio);
          miniOpacity = move.entering
              ? ((e - 0.6) / 0.4).clamp(0.0, 1.0)
              : (1 - e / 0.4).clamp(0.0, 1.0);
          showsFull = true;
          showsMini = true;
        }
        final still = _mini || move != null;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // The full view stays built behind the mini view, at its own
            // size, so that its pages keep their state (a scrolled list, a
            // running analysis); it is neither drawn nor animated meanwhile.
            Positioned.fromRect(
              rect: full,
              child: Offstage(
                offstage: !showsFull,
                child: TickerMode(
                  enabled: !still,
                  child: ExcludeFocus(
                    excluding: still,
                    // Its tooltips go at once: they are drawn in the app's
                    // overlay, so one fading out (the mini view button's
                    // own) would stop half way with the tickers and stay
                    // over the mini view.
                    child: TooltipVisibility(
                      visible: !still,
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(size: full.size),
                        child: shell,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showsMini)
              Positioned.fromRect(
                rect: miniAt,
                child: IgnorePointer(
                  ignoring: move != null,
                  child: Opacity(opacity: miniOpacity, child: mini),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The window on its way between the full view and the mini view: where its
/// content area starts and ends (screen pixels), or, while the window gets
/// ready, which view holds still.
class _WindowMove {
  const _WindowMove(this.from, this.to, {required this.entering})
    : showsMini = false;

  const _WindowMove.hold({required this.showsMini})
    : from = null,
      to = null,
      entering = false;

  final Rect? from;
  final Rect? to;

  /// Whether it goes into the mini view.
  final bool entering;

  /// While holding: whether the mini view is the one shown.
  final bool showsMini;
}

/// The narrow navigation on the left of wide windows: the app icon, one
/// icon per page with its short name below (the full name in its tooltip
/// and for screen readers), and the app-wide buttons at the bottom.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.about,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.bottom,
  });

  static const width = 80.0;

  final Widget about;

  /// Icon, selected icon, full name and short name of each page.
  final List<(IconData, IconData, String, String)> destinations;
  final int selected;
  final ValueChanged<int> onSelected;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Column(
          children: [
            about,
            const SizedBox(height: Space.md),
            for (final (i, (icon, selectedIcon, label, short))
                in destinations.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                child: Semantics(
                  selected: i == selected,
                  button: true,
                  label: label,
                  excludeSemantics: true,
                  child: Tooltip(
                    message: label,
                    preferBelow: false,
                    child: _RailTile(
                      key: Key('nav-$i'),
                      icon: i == selected ? selectedIcon : icon,
                      label: short,
                      selected: i == selected,
                      onTap: () => onSelected(i),
                    ),
                  ),
                ),
              ),
            const Spacer(),
            ...bottom,
          ],
        ),
      ),
    );
  }
}

/// One page in [_Rail]: its icon with the short name below. The page you
/// are on gets an accent-tinted tile and an accent icon, so it stands out
/// without an extra mark at the tile's edge.
class _RailTile extends StatelessWidget {
  const _RailTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: selected ? tint(tokens.accent) : Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: Radii.medium),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 68,
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: selected ? tokens.accent : tokens.muted,
              ),
              const SizedBox(height: Space.xs),
              // The short name, so the icons don't have to be guessed. It
              // stays in the text colour on the tint: the accent there would
              // fall below 4.5:1 in the light theme.
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: text.labelSmall?.copyWith(
                  fontSize: 11,
                  color: selected ? tokens.text : tokens.muted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The header of wide windows: where you are, a search shortcut and the
/// view's controls.
class _Header extends StatelessWidget {
  const _Header({
    required this.crumbs,
    required this.onSearch,
    required this.actions,
  });

  final List<Crumb> crumbs;

  /// Jumps to the process search; null on pages with a search of their own.
  final VoidCallback? onSearch;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = AppTokens.of(context);
    final text = Theme.of(context).textTheme;
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: Space.xl, right: Space.sm),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.border)),
      ),
      child: Row(
        children: [
          Expanded(child: BreadcrumbBar(crumbs: crumbs)),
          if (onSearch != null)
            OutlinedButton.icon(
              key: const Key('search-shortcut'),
              onPressed: onSearch,
              icon: Icon(Icons.search, size: 16, color: tokens.muted),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.searchShortcut,
                    style: text.labelMedium?.copyWith(color: tokens.muted),
                  ),
                  const SizedBox(width: Space.md),
                  Text(
                    l10n.searchShortcutKey,
                    style: numberStyle(text.labelSmall)
                        ?.copyWith(color: tokens.muted),
                  ),
                ],
              ),
            ),
          const SizedBox(width: Space.sm),
          ...actions,
        ],
      ),
    );
  }
}

/// Fades the page in when another one is chosen (unless the system asks for
/// less motion); the pages themselves keep their state.
class _PageFade extends StatefulWidget {
  const _PageFade({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_PageFade> createState() => _PageFadeState();
}

class _PageFadeState extends State<_PageFade>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: Motion.fast,
    value: 1,
  );

  @override
  void didUpdateWidget(_PageFade old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _fade.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _fade, curve: Curves.easeOut);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.008),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

/// [child], or the controller's error instead once there is one. Rebuilds
/// only when the error changes, not on every sample: each rebuild here would
/// cost a whole frame.
class _ErrorOr extends StatefulWidget {
  const _ErrorOr({required this.controller, required this.child});

  final MonitorController controller;
  final Widget child;

  @override
  State<_ErrorOr> createState() => _ErrorOrState();
}

class _ErrorOrState extends State<_ErrorOr> {
  late Object? _error = widget.controller.error;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_check);
  }

  @override
  void didUpdateWidget(_ErrorOr old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_check);
      widget.controller.addListener(_check);
      _error = widget.controller.error;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final error = widget.controller.error;
    if (!identical(error, _error)) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return error != null ? ErrorView(error: error) : widget.child;
  }
}
