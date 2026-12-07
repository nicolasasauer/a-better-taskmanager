import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/monitor_controller.dart';
import 'dashboard_page.dart';
import 'processes_page.dart';

/// App frame: app bar with the sampling-interval menu, and navigation
/// between the overview and the process list.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    required this.sampleInterval,
    required this.onSampleIntervalChanged,
  });

  final MonitorController controller;
  final Duration sampleInterval;
  final ValueChanged<Duration> onSampleIntervalChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _page = 0;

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
            DashboardPage(controller: widget.controller),
            ProcessesPage(controller: widget.controller),
          ].indexed)
            TickerMode(enabled: i == _page, child: page),
        ],
      ),
    );

    return LayoutBuilder(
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
                      onDestinationSelected: (i) => setState(() => _page = i),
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
    );
  }
}
