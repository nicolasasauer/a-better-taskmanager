import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/monitor_controller.dart';
import 'dashboard_page.dart';
import 'processes_page.dart';

/// App frame: app bar with the sampling-interval menu, and navigation
/// between the overview and the process list.
///
/// Keyboard: Ctrl+F jumps to the process search, Escape leaves it, and
/// Space pauses or resumes the charts on the overview (unless a control has
/// the focus, where Space keeps its usual meaning).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    required this.sampleInterval,
    required this.onSampleIntervalChanged,
    this.settings,
  });

  final MonitorController controller;
  final AppSettings? settings;
  final Duration sampleInterval;
  final ValueChanged<Duration> onSampleIntervalChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _page = 0;
  final _searchFocus = FocusNode(debugLabel: 'process-search');
  final _rootFocus = FocusNode(debugLabel: 'home');
  final _dashboard = GlobalKey<DashboardPageState>();
  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();

  @override
  void dispose() {
    _searchFocus.dispose();
    _rootFocus.dispose();
    super.dispose();
  }

  void _focusSearch() {
    setState(() => _page = 1);
    // The page becomes visible in this frame; focus right after it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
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
        focused == _searchFocus) {
      _rootFocus.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final destinations = [
      (Icons.dashboard_outlined, Icons.dashboard, l10n.navOverview),
      (Icons.list_alt_outlined, Icons.list_alt, l10n.navProcesses),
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
            ),
            ProcessesPage(
              controller: widget.controller,
              settings: _settings,
              searchFocus: _searchFocus,
            ),
          ].indexed)
            TickerMode(enabled: i == _page, child: page),
        ],
      ),
    );

    return CallbackShortcuts(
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
            return Scaffold(
              appBar: AppBar(
                title: Text(l10n.appTitle),
                actions: [
                  SampleIntervalMenu(
                    current: widget.sampleInterval,
                    onSelected: widget.onSampleIntervalChanged,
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
                            for (final (icon, selected, label) in destinations)
                              NavigationRailDestination(
                                icon: Icon(icon),
                                selectedIcon: Icon(selected),
                                label: Text(label),
                              ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: body),
                      ],
                    )
                  : body,
              bottomNavigationBar: wide
                  ? null
                  : NavigationBar(
                      selectedIndex: _page,
                      onDestinationSelected: (i) => setState(() => _page = i),
                      destinations: [
                        for (final (icon, selected, label) in destinations)
                          NavigationDestination(
                            icon: Icon(icon),
                            selectedIcon: Icon(selected),
                            label: label,
                          ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
