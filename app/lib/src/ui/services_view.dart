import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/process_actions.dart';
import '../model/services.dart';
import 'design.dart';

enum _Filter { running, all }

/// The background services: search, running or all, and starting,
/// stopping or restarting one where this user may.
///
/// The list keeps its order (by display name), so rows don't jump when a
/// service changes its state.
class ServicesView extends StatefulWidget {
  const ServicesView({
    super.key,
    this.source = const RustServiceSource(),
    this.settleDelay = const Duration(seconds: 1),
  });

  final ServiceSource source;

  /// How long to wait before reading a service again that is still
  /// starting or stopping.
  final Duration settleDelay;

  @override
  State<ServicesView> createState() => _ServicesViewState();
}

class _ServicesViewState extends State<ServicesView> {
  final _search = TextEditingController();
  ServiceList? _list;
  _Filter _filter = _Filter.all;
  final _pending = <String>{};
  ValueListenable<TickerModeData>? _visible;
  Timer? _settle;
  int _settleRounds = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read again whenever the page is shown.
    final visible = TickerMode.getValuesNotifier(context);
    if (visible != _visible) {
      _visible?.removeListener(_onVisibility);
      _visible = visible..addListener(_onVisibility);
      _onVisibility();
    }
  }

  @override
  void dispose() {
    _visible?.removeListener(_onVisibility);
    _settle?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onVisibility() {
    if (_visible?.value.enabled ?? false) _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final list = await widget.source.list();
      if (!mounted) return;
      setState(() => _list = list);
      _scheduleSettle(list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Services that are starting or stopping are read again shortly, so
  /// their state doesn't stay stale.
  void _scheduleSettle(ServiceList list) {
    _settle?.cancel();
    final busy = list.services.any(
      (s) =>
          s.state == ServiceRunState.starting ||
          s.state == ServiceRunState.stopping,
    );
    if (!busy || _settleRounds >= 10) {
      _settleRounds = 0;
      return;
    }
    _settleRounds++;
    _settle = Timer(widget.settleDelay, () {
      if (mounted && (_visible?.value.enabled ?? false)) _load();
    });
  }

  Future<void> _run(ServiceEntry service, ServiceCommand command) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = service.displayName;
    if (command != ServiceCommand.start) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const Key('service-confirm'),
          icon: const Icon(Icons.warning_amber),
          title: Text(
            command == ServiceCommand.stop
                ? l10n.serviceConfirmStopTitle(name)
                : l10n.serviceConfirmRestartTitle(name),
          ),
          content: Text(l10n.serviceConfirmBody),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('service-confirm-button'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                command == ServiceCommand.stop
                    ? l10n.serviceStop
                    : l10n.serviceRestart,
              ),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _pending.add(service.name));
    final outcome = await widget.source.control(service, command);
    if (!mounted) return;
    setState(() => _pending.remove(service.name));
    final text = switch (outcome.status) {
      ActionStatus.done => switch (command) {
        ServiceCommand.start => l10n.serviceResultStarted(name),
        ServiceCommand.stop => l10n.serviceResultStopped(name),
        ServiceCommand.restart => l10n.serviceResultRestarted(name),
      },
      ActionStatus.gone => l10n.serviceResultGone(name),
      ActionStatus.accessDenied => l10n.serviceResultDenied(name),
      ActionStatus.unsupported => l10n.resultUnsupported,
      _ => l10n.serviceResultFailed(name, outcome.message ?? ''),
    };
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    _settleRounds = 0;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final list = _list;
    final all = list?.services ?? const <ServiceEntry>[];
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final s in all)
        if ((_filter == _Filter.all || s.state == ServiceRunState.running) &&
            (query.isEmpty ||
                s.displayName.toLowerCase().contains(query) ||
                s.name.toLowerCase().contains(query) ||
                (s.description?.toLowerCase().contains(query) ?? false)))
          s,
    ];
    final anyControllable = all.any((s) => s.canControl);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.servicesTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: Space.xs),
        Text(l10n.servicesIntro, style: secondary),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.md,
          runSpacing: Space.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: TextField(
                key: const Key('service-search'),
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.servicesSearch,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            SegmentedToggle<_Filter>(
              key: const Key('service-filter'),
              options: [
                ToggleOption(_Filter.running, l10n.servicesFilterRunning),
                ToggleOption(_Filter.all, l10n.servicesFilterAll),
              ],
              selected: _filter,
              onChanged: (v) => setState(() => _filter = v),
            ),
            IconButton(
              key: const Key('service-refresh'),
              tooltip: l10n.startupRefresh,
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        // Reserved, so the list doesn't move while it is read again.
        SizedBox(
          height: 4,
          child: _loading && list != null
              ? const LinearProgressIndicator()
              : null,
        ),
        const SizedBox(height: Space.sm),
        if (list == null)
          Text(l10n.servicesLoading, key: const Key('services-loading'))
        else if (list.unavailable case final reason?)
          Row(
            key: const Key('services-unavailable'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: theme.colorScheme.error),
              const SizedBox(width: Space.sm),
              Expanded(child: Text(l10n.servicesUnavailable(reason))),
            ],
          )
        else ...[
          Text(
            l10n.servicesCount(shown.length, all.length),
            key: const Key('services-count'),
            style: theme.textTheme.titleMedium,
          ),
          if (!anyControllable && all.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Row(
                key: const Key('services-need-admin'),
                children: [
                  Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: Space.iconGap),
                  Expanded(
                    child: Text(
                      l10n.servicesNeedAdmin,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (shown.isEmpty && all.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: Text(l10n.servicesNoMatch),
            ),
        ],
        const SizedBox(height: Space.sm),
      ],
    );

    Widget centered(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: child,
      ),
    );

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
      itemCount: shown.length + 1,
      itemBuilder: (context, i) => centered(
        i == 0
            ? header
            : _ServiceRow(
                key: Key('service-${shown[i - 1].name}'),
                service: shown[i - 1],
                pending: _pending.contains(shown[i - 1].name),
                showLock: anyControllable && !shown[i - 1].canControl,
                onCommand: (c) => _run(shown[i - 1], c),
              ),
      ),
    );
  }
}

String serviceStateLabel(AppLocalizations l10n, ServiceRunState s) =>
    switch (s) {
      ServiceRunState.running => l10n.serviceRunning,
      ServiceRunState.stopped => l10n.serviceStopped,
      ServiceRunState.starting => l10n.serviceStarting,
      ServiceRunState.stopping => l10n.serviceStopping,
      ServiceRunState.paused => l10n.servicePaused,
      ServiceRunState.failed => l10n.serviceFailed,
      ServiceRunState.other => l10n.serviceOther,
    };

String? serviceStartLabel(AppLocalizations l10n, ServiceStartKind s) =>
    switch (s) {
      ServiceStartKind.automatic => l10n.serviceStartAutomatic,
      ServiceStartKind.automaticDelayed => l10n.serviceStartDelayed,
      ServiceStartKind.manual => l10n.serviceStartManual,
      ServiceStartKind.disabled => l10n.serviceStartDisabled,
      ServiceStartKind.other => null,
    };

enum _RowAction { start, stop, restart, copyName }

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    super.key,
    required this.service,
    required this.pending,
    required this.showLock,
    required this.onCommand,
  });

  final ServiceEntry service;
  final bool pending;
  final bool showLock;
  final ValueChanged<ServiceCommand> onCommand;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final s = service;
    final (icon, color) = switch (s.state) {
      ServiceRunState.running => (Icons.play_circle, scheme.primary),
      ServiceRunState.failed => (Icons.error, scheme.error),
      ServiceRunState.starting ||
      ServiceRunState.stopping => (Icons.hourglass_top, scheme.tertiary),
      ServiceRunState.paused => (Icons.pause_circle, scheme.onSurfaceVariant),
      _ => (Icons.stop_circle_outlined, scheme.onSurfaceVariant),
    };
    final details = [
      if (s.name != s.displayName) s.name,
      if (s.pid case final pid?) l10n.fileLocksPid(pid),
      ?serviceStartLabel(l10n, s.startMode),
      if (s.userService) l10n.serviceUserService,
    ].join(' · ');
    final running =
        s.state == ServiceRunState.running || s.state == ServiceRunState.paused;
    final control = s.canControl && !pending;

    PopupMenuItem<_RowAction> item(
      _RowAction value,
      IconData icon,
      String label, {
      bool enabled = true,
    }) => PopupMenuItem(
      value: value,
      enabled: enabled,
      child: ListTile(
        enabled: enabled,
        leading: Icon(icon),
        title: Text(label),
      ),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: Space.iconGap),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Space.md,
          Space.sm,
          Space.xs,
          Space.sm,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Narrow: the state starts the details instead of taking a
            // column of its own, so the details keep their room.
            final narrow = constraints.maxWidth < 520;
            final stateText = serviceStateLabel(l10n, s.state);
            final shownDetails = narrow
                ? [stateText, if (details.isNotEmpty) details].join(' · ')
                : details;
            return Row(
              children: [
                Tooltip(
                  message: serviceStateLabel(l10n, s.state),
                  child: Icon(icon, color: color),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.displayName,
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (shownDetails.isNotEmpty)
                        Text(
                          shownDetails,
                          style: secondary,
                          maxLines: narrow ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (s.description case final description?)
                        Tooltip(
                          message: description,
                          child: Text(
                            description,
                            style: secondary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (showLock)
                        Row(
                          children: [
                            Icon(
                              Icons.lock_outline,
                              size: 14,
                              color: secondary?.color,
                            ),
                            const SizedBox(width: Space.xs),
                            Flexible(
                              child: Text(
                                l10n.startupNeedsAdmin,
                                style: secondary,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.sm),
                // The state as text, so it never depends on colour alone.
                SizedBox(
                  width: 24,
                  height: 24,
                  child: pending
                      ? const Padding(
                          padding: EdgeInsets.all(Space.xs),
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
                if (!narrow)
                  Text(
                    stateText,
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                PopupMenuButton<_RowAction>(
                  key: Key('service-menu-${s.name}'),
                  tooltip: l10n.moreActions,
                  onSelected: (a) async {
                    switch (a) {
                      case _RowAction.start:
                        onCommand(ServiceCommand.start);
                      case _RowAction.stop:
                        onCommand(ServiceCommand.stop);
                      case _RowAction.restart:
                        onCommand(ServiceCommand.restart);
                      case _RowAction.copyName:
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(ClipboardData(text: s.name));
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(content: Text(l10n.serviceNameCopied)),
                          );
                    }
                  },
                  itemBuilder: (context) => [
                    item(
                      _RowAction.start,
                      Icons.play_arrow,
                      l10n.serviceStart,
                      enabled: control && !running,
                    ),
                    item(
                      _RowAction.stop,
                      Icons.stop,
                      l10n.serviceStop,
                      enabled: control && running,
                    ),
                    item(
                      _RowAction.restart,
                      Icons.restart_alt,
                      l10n.serviceRestart,
                      enabled: control && running,
                    ),
                    item(_RowAction.copyName, Icons.copy, l10n.serviceCopyName),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
