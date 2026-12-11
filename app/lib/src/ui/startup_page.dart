import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/services.dart';
import '../model/startup.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'process_menu.dart';
import 'services_view.dart';
import 'design.dart';

/// Programs that start with the computer, each with a switch to turn it
/// off (or on again), and whether it is running right now.
///
/// The list is read when the page is shown; rows keep their order (by
/// name) when a switch is flipped, so nothing jumps.
class StartupPage extends StatefulWidget {
  const StartupPage({
    super.key,
    required this.controller,
    this.source = const RustStartupSource(),
    this.actions = const RustProcessActions(),
    this.serviceSource = const RustServiceSource(),
  });

  /// Provides the process list, to show which entries are running.
  final MonitorController controller;
  final StartupSource source;
  final ProcessActions actions;
  final ServiceSource serviceSource;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  List<StartupEntry>? _entries;

  /// Switch states set here and not yet confirmed by a reload.
  final _enabled = <String, bool>{};
  final _pending = <String>{};
  ValueListenable<TickerModeData>? _visible;
  bool _loading = false;
  bool _services = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read the list again whenever the page is shown.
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
    super.dispose();
  }

  void _onVisibility() {
    if (_visible?.value.enabled ?? false) _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final entries = await widget.source.list();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _enabled.removeWhere((id, _) => !_pending.contains(id));
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isEnabled(StartupEntry e) => _enabled[e.id] ?? e.enabled;

  Future<void> _toggle(StartupEntry entry, bool enabled) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _enabled[entry.id] = enabled;
      _pending.add(entry.id);
    });
    final outcome = await widget.source.setEnabled(entry, enabled);
    if (!mounted) return;
    final done = outcome.status == ActionStatus.done;
    setState(() {
      _pending.remove(entry.id);
      if (!done) _enabled.remove(entry.id);
    });
    final text = switch (outcome.status) {
      ActionStatus.done =>
        enabled
            ? l10n.startupResultOn(entry.name)
            : l10n.startupResultOff(entry.name),
      ActionStatus.gone => l10n.startupResultGone(entry.name),
      ActionStatus.accessDenied => l10n.startupResultDenied(entry.name),
      ActionStatus.unsupported => l10n.resultUnsupported,
      _ => l10n.startupResultFailed(entry.name, outcome.message ?? ''),
    };
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final entries = _entries;
    final on = entries?.where(_isEnabled).length ?? 0;

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                l10n.startupTitle,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            IconButton(
              key: const Key('startup-refresh'),
              tooltip: l10n.startupRefresh,
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(
          l10n.startupIntro,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Space.md),
        // Reserved, so the list doesn't move while it is read again.
        SizedBox(
          height: 4,
          child: _loading && entries != null
              ? const LinearProgressIndicator()
              : null,
        ),
        const SizedBox(height: Space.sm),
        if (entries == null)
          Text(l10n.startupLoading, key: const Key('startup-loading'))
        else if (entries.isEmpty)
          Text(l10n.startupEmpty, key: const Key('startup-empty'))
        else
          Text(
            l10n.startupSummary(on, entries.length),
            key: const Key('startup-summary'),
            style: theme.textTheme.titleMedium,
          ),
        const SizedBox(height: Space.sm),
      ],
    );

    final programs = ValueListenableBuilder(
      valueListenable: widget.controller.processes,
      builder: (context, processes, _) {
        final running = _runningByExecutable(processes);
        return ListView(
          padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
          children: [
            for (final child in [
              header,
              for (final entry in entries ?? const <StartupEntry>[])
                _EntryCard(
                  key: Key('startup-${entry.id}'),
                  entry: entry,
                  enabled: _isEnabled(entry),
                  pending: _pending.contains(entry.id),
                  runningMemory: entry.executable == null
                      ? null
                      : running[_pathKey(entry.executable!)],
                  onChanged: (v) => _toggle(entry, v),
                  actions: widget.actions,
                ),
            ])
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: child,
                ),
              ),
          ],
        );
      },
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.lg,
            Space.lg,
            Space.md,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SegmentedToggle<bool>(
                  key: const Key('startup-tabs'),
                  options: [
                    ToggleOption(
                      false,
                      l10n.startupTabPrograms,
                      icon: Icons.rocket_launch_outlined,
                    ),
                    ToggleOption(
                      true,
                      l10n.startupTabServices,
                      icon: Icons.settings_applications_outlined,
                    ),
                  ],
                  selected: _services,
                  onChanged: (v) => setState(() => _services = v),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          // Both stay alive, so switching back keeps search and scrolling.
          child: IndexedStack(
            index: _services ? 1 : 0,
            children: [
              TickerMode(enabled: !_services, child: programs),
              TickerMode(
                enabled: _services,
                child: ServicesView(source: widget.serviceSource),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Paths compare without case on Windows.
String _pathKey(String path) => Platform.isWindows ? path.toLowerCase() : path;

/// Memory of the running processes per program file.
Map<String, int> _runningByExecutable(List<ProcessSample>? processes) {
  final out = <String, int>{};
  for (final p in processes ?? const <ProcessSample>[]) {
    final exe = p.exePath;
    if (exe == null) continue;
    final key = _pathKey(exe);
    out[key] = (out[key] ?? 0) + p.memoryBytes;
  }
  return out;
}

enum _EntryAction { reveal, copyCommand }

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    super.key,
    required this.entry,
    required this.enabled,
    required this.pending,
    required this.runningMemory,
    required this.onChanged,
    required this.actions,
  });

  final StartupEntry entry;
  final bool enabled;
  final bool pending;

  /// Memory of the running program, or `null` when it isn't running.
  final int? runningMemory;
  final ValueChanged<bool> onChanged;
  final ProcessActions actions;

  /// What "Open file location" shows: the program, or the entry's file.
  String? get _revealPath => switch (entry.source) {
    StartupSourceKind.registry => entry.executable,
    _ => entry.location,
  };

  Future<void> _menu(BuildContext context, _EntryAction action) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (action) {
      case _EntryAction.reveal:
        final outcome = await actions.reveal(_revealPath!);
        if (outcome.status != ActionStatus.done) {
          messenger.showSnackBar(
            SnackBar(content: Text(outcomeMessage(l10n, outcome, entry.name))),
          );
        }
      case _EntryAction.copyCommand:
        await Clipboard.setData(ClipboardData(text: entry.command));
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.startupCommandCopied)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final memory = runningMemory;

    Widget tag(IconData icon, String text, {Color? color}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color ?? secondary?.color),
        const SizedBox(width: Space.xs),
        Flexible(
          child: Text(text, style: secondary?.copyWith(color: color)),
        ),
      ],
    );

    return Card(
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          Space.lg,
          Space.sm,
          Space.xs,
          Space.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: enabled
                          ? null
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (entry.command.isNotEmpty)
                    Tooltip(
                      message: entry.command,
                      child: Text(
                        entry.command,
                        style: secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const SizedBox(height: Space.xs),
                  Wrap(
                    spacing: Space.md,
                    runSpacing: Space.xxs,
                    children: [
                      tag(
                        entry.scope == StartupScopeKind.user
                            ? Icons.person_outline
                            : Icons.group_outlined,
                        entry.scope == StartupScopeKind.user
                            ? l10n.startupScopeUser
                            : l10n.startupScopeAll,
                      ),
                      if (memory != null)
                        tag(
                          Icons.play_circle_outline,
                          l10n.startupRunning(
                            formatBytes(memory, locale, decimals: 0),
                          ),
                          color: theme.colorScheme.primary,
                        ),
                      if (!entry.canChange)
                        tag(Icons.lock_outline, l10n.startupNeedsAdmin),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            Semantics(
              label: l10n.startupSwitchLabel(entry.name),
              child: Switch(
                key: Key('startup-switch-${entry.id}'),
                value: enabled,
                onChanged: entry.canChange && !pending ? onChanged : null,
              ),
            ),
            PopupMenuButton<_EntryAction>(
              tooltip: l10n.moreActions,
              onSelected: (a) => _menu(context, a),
              itemBuilder: (context) => [
                if (_revealPath != null)
                  PopupMenuItem(
                    value: _EntryAction.reveal,
                    child: ListTile(
                      leading: const Icon(Icons.folder_open),
                      title: Text(l10n.actionReveal),
                    ),
                  ),
                if (entry.command.isNotEmpty)
                  PopupMenuItem(
                    value: _EntryAction.copyCommand,
                    child: ListTile(
                      leading: const Icon(Icons.copy),
                      title: Text(l10n.startupCopyCommand),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
