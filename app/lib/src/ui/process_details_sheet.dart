import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/core_activity.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/process_history.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';
import 'design.dart';
import 'process_colors.dart';
import 'process_icon.dart';
import 'process_menu.dart';

/// Opens the details of [process] in a sheet that slides in from the right
/// (full width on narrow windows).
Future<void> showProcessDetails(
  BuildContext context, {
  required ProcessSample process,
  required MonitorController controller,
  required ProcessActions actions,
  ValueChanged<int>? onShowConnections,
}) {
  final l10n = AppLocalizations.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: l10n.close,
    barrierColor: Colors.black26,
    transitionDuration: Motion.of(context, Motion.normal),
    pageBuilder: (context, _, _) {
      final width = MediaQuery.sizeOf(context).width;
      final tokens = AppTokens.of(context);
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: width < 600 ? width : math.min(520, width),
          // Floats above the page: the one shadow of floating things and a
          // line on its open edge (V6).
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: tokens.border)),
            boxShadow: Elevation.floating(Theme.of(context).brightness),
          ),
          child: Material(
            color: tokens.panel,
            child: ProcessDetailsSheet(
              process: process,
              controller: controller,
              actions: actions,
              onShowConnections: onShowConnections,
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Motion.enter)),
      child: child,
    ),
  );
}

/// Everything about one process: live values with their recent history,
/// actions (suspend, CPU cores, folder, web search, end), and what the
/// system tells about it (command line, owner, signature …).
class ProcessDetailsSheet extends StatefulWidget {
  const ProcessDetailsSheet({
    super.key,
    required this.process,
    required this.controller,
    required this.actions,
    this.onShowConnections,
  });

  final ProcessSample process;
  final MonitorController controller;
  final ProcessActions actions;
  final ValueChanged<int>? onShowConnections;

  @override
  State<ProcessDetailsSheet> createState() => _ProcessDetailsSheetState();
}

/// How often the sheet looks where the threads run.
const _coreInterval = Duration(seconds: 1);

class _ProcessDetailsSheetState extends State<ProcessDetailsSheet> {
  ProcessInfoResult? _result;
  bool _busy = false;

  /// Cores the process may run on; `null` until read or if unreadable.
  List<int>? _allowed;

  /// Use of each core by the process in the last second (Linux).
  List<double>? _coreUse;

  /// Whether the system tells where the threads run (`null`: not known yet).
  bool? _threadsKnown;
  final _activity = CoreActivity();
  Timer? _coreTimer;

  ProcessSample get _process => widget.process;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAllowed();
    _readCores();
    _coreTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _coreTick++;
      _readCores();
    });
  }

  /// Timer ticks so far, and the tick of the last reading: a reading that
  /// took longer than a tick (full load) is not asked for again meanwhile
  /// (usability principle 9), and the next one covers the ticks between.
  int _coreTick = 0;
  int? _coreReadAt;
  bool _coreReading = false;

  @override
  void dispose() {
    _coreTimer?.cancel();
    super.dispose();
  }

  int get _coreCount => widget.controller.latest?.cpuPerCore.length ?? 0;

  Future<void> _loadAllowed() async {
    final allowed = await widget.actions.affinity(_process);
    if (mounted) setState(() => _allowed = allowed);
  }

  Future<void> _readCores() async {
    if (_coreReading) return;
    _coreReading = true;
    final tick = _coreTick;
    final List<ThreadCpuSample>? threads;
    try {
      threads = await widget.actions.threadCpus(_process);
    } finally {
      _coreReading = false;
    }
    final ticks = tick - (_coreReadAt ?? tick - 1);
    _coreReadAt = tick;
    if (!mounted) return;
    if (threads == null) {
      // Not available here, or the process is gone: stop asking.
      _coreTimer?.cancel();
      setState(() {
        _threadsKnown ??= false;
        _coreUse = null;
      });
      return;
    }
    // The timer's period, not a measured one: ticks are coarse (10 ms)
    // anyway, and it keeps the result independent of the wall clock.
    final use = _activity.update(
      threads,
      _coreCount,
      intervalMs: _coreInterval.inMilliseconds * ticks,
    );
    setState(() {
      _threadsKnown = true;
      if (use != null) _coreUse = use;
    });
  }

  Future<void> _load() async {
    final result = await widget.actions.details(_process);
    if (mounted) setState(() => _result = result);
  }

  ProcessInfo? get _info => _result?.info;

  /// The process as in the newest list, or `null` once it has ended.
  ProcessSample? _current(List<ProcessSample>? all) {
    if (all == null) return _process;
    for (final p in all) {
      if (p.pid == _process.pid && p.startTimeS == _process.startTimeS) {
        return p;
      }
    }
    return null;
  }

  bool get _endedByResult =>
      _result?.status == ActionStatus.gone ||
      _result?.status == ActionStatus.changed;

  void _report(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSuspend() => _run(() async {
    final l10n = AppLocalizations.of(context);
    final suspend = _info?.state != ProcessRunState.suspended;
    final outcome = await widget.actions.suspend(_process, suspend: suspend);
    if (!mounted) return;
    final name = _process.name;
    _report(
      outcome.status != ActionStatus.done
          ? outcomeMessage(l10n, outcome, name)
          : suspend
          ? l10n.resultSuspended(name)
          : l10n.resultResumed(name),
    );
    await _load();
  });

  Future<void> _chooseCores() => _run(() async {
    final l10n = AppLocalizations.of(context);
    final name = _process.name;
    final current = await widget.actions.affinity(_process);
    if (!mounted) return;
    if (current == null) {
      _report(l10n.affinityUnreadable(name));
      return;
    }
    final total = math.max(
      widget.controller.latest?.cpuPerCore.length ?? 0,
      current.fold(0, (m, c) => math.max(m, c + 1)),
    );
    final chosen = await showDialog<List<int>>(
      context: context,
      builder: (context) =>
          AffinityDialog(name: name, total: total, initial: current.toSet()),
    );
    if (chosen == null || !mounted) return;
    final outcome = await widget.actions.setAffinity(_process, chosen);
    if (!mounted) return;
    await _loadAllowed();
    if (!mounted) return;
    _report(
      outcome.status == ActionStatus.done
          ? l10n.resultAffinitySet(name, '${chosen.length}', '$total')
          : outcomeMessage(l10n, outcome, name),
    );
  });

  Future<void> _reveal(String path) => _run(() async {
    final outcome = await widget.actions.reveal(path);
    if (mounted && outcome.status != ActionStatus.done) {
      _report(outcomeMessage(AppLocalizations.of(context), outcome, path));
    }
  });

  Future<void> _lookUp() => _run(() async {
    final outcome = await widget.actions.openUrl(lookUpUrl(_process.name));
    if (mounted && outcome.status != ActionStatus.done) {
      _report(
        outcomeMessage(AppLocalizations.of(context), outcome, _process.name),
      );
    }
  });

  Future<void> _end() async {
    final confirmed = await confirmEnd(
      context,
      members: [_process],
      isGroup: false,
      descendants: 0,
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      final l10n = AppLocalizations.of(context);
      final outcome = await widget.actions.end(_process);
      if (!mounted) return;
      _report(
        outcome.status == ActionStatus.done
            ? l10n.resultEnded(_process.name)
            : outcomeMessage(l10n, outcome, _process.name),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Its own messenger, so results show inside the sheet, not under it.
    return ScaffoldMessenger(
      child: Scaffold(
        body: SafeArea(
          child: ValueListenableBuilder<List<ProcessSample>?>(
            valueListenable: widget.controller.processes,
            builder: (context, all, _) {
              final current = _current(all);
              final ended = current == null || _endedByResult;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, ended),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      key: const Key('details-body'),
                      padding: const EdgeInsets.fromLTRB(
                        Space.lg,
                        Space.sm,
                        Space.lg,
                        Space.xl,
                      ),
                      children: [
                        // Always the same height, so nothing below moves.
                        SizedBox(
                          height: Space.xl,
                          child: ended
                              ? Text(
                                  l10n.detailsEnded,
                                  key: const Key('details-ended'),
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              : null,
                        ),
                        _liveValues(context, current ?? _process, ended),
                        const SizedBox(height: Space.xl),
                        _cores(context, current ?? _process, ended),
                        const SizedBox(height: Space.xl),
                        _actionButtons(context, ended),
                        const SizedBox(height: Space.lg),
                        const Divider(),
                        const SizedBox(height: Space.sm),
                        ..._infoRows(context, all ?? const []),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, bool ended) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = ended ? null : _info?.state;
    final stateText = switch (state) {
      ProcessRunState.running || ProcessRunState.sleeping => l10n.stateRunning,
      ProcessRunState.suspended => l10n.stateSuspended,
      ProcessRunState.zombie => l10n.stateZombie,
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.md,
        Space.sm,
        Space.md,
      ),
      child: Row(
        children: [
          ProcessIcon(name: _process.name, exePath: _process.exePath, size: 32),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ProcessSwatch(name: _process.name, size: 10),
                    const SizedBox(width: Space.sm),
                    Flexible(
                      child: Text(
                        _process.name,
                        style: theme.textTheme.titleLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                Text(
                  [l10n.detailsPid('${_process.pid}'), ?stateText].join(' · '),
                  key: const Key('details-state'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: state == ProcessRunState.suspended
                        ? theme.colorScheme.tertiary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<String?>(
            valueListenable: widget.controller.focusedApp,
            builder: (context, focused, _) {
              final on = focused != null && sameApp(focused, _process.name);
              return IconButton(
                key: const Key('details-focus'),
                tooltip: on ? l10n.focusClear : l10n.focusInCharts,
                isSelected: on,
                icon: const Icon(Icons.filter_center_focus),
                selectedIcon: Icon(
                  Icons.filter_center_focus,
                  color: ProcessColors.of(context, _process.name),
                ),
                onPressed: () => widget.controller.toggleFocus(_process.name),
              );
            },
          ),
          IconButton(
            key: const Key('details-close'),
            tooltip: l10n.close,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _liveValues(BuildContext context, ProcessSample p, bool ended) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final history = widget.controller.processHistory;
    final minutes = math.max(1, widget.controller.retention.inMinutes);
    final windows = defaultTargetPlatform == TargetPlatform.windows;
    final disk = p.diskReadBytesPerSec + p.diskWriteBytesPerSec;
    String dash(String v) => ended ? '–' : v;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.detailsHistory('$minutes').toUpperCase(),
          style: AppText.tileHeading(context),
        ),
        const SizedBox(height: Space.sm),
        Row(
          children: [
            Expanded(
              child: _SparkTile(
                key: const Key('details-cpu'),
                label: l10n.cpu,
                value: dash(formatPercentPrecise(p.cpuPercent, locale)),
                points: history.seriesOf(p.pid, ProcessMetric.cpu),
                color: colors.cpu,
                grid: colors.grid,
                spanMs: widget.controller.retention.inMilliseconds,
              ),
            ),
            const SizedBox(width: Space.lg),
            Expanded(
              child: _SparkTile(
                key: const Key('details-memory'),
                label: l10n.memory,
                value: dash(formatBytes(p.memoryBytes, locale)),
                points: history.seriesOf(p.pid, ProcessMetric.memory),
                color: colors.memory,
                grid: colors.grid,
                spanMs: widget.controller.retention.inMilliseconds,
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        Row(
          children: [
            Expanded(
              child: _ValueTile(
                label: l10n.columnDisk,
                value: dash(l10n.perSecond(formatBytes(disk, locale))),
              ),
            ),
            const SizedBox(width: Space.lg),
            Expanded(
              child: _ValueTile(
                label: windows ? l10n.columnNotInRam : l10n.columnSwap,
                value: dash(
                  p.swapBytes == null ? '–' : formatBytes(p.swapBytes!, locale),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _cores(BuildContext context, ProcessSample p, bool ended) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final total = _coreCount;
    if (total == 0) return const SizedBox.shrink();
    final busy = NumberFormat.decimalPatternDigits(
      locale: locale,
      decimalDigits: 1,
    ).format(busyCores(p.cpuPercent, total));
    final use = ended ? null : _coreUse;
    final allowed = _allowed?.toSet();
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      key: const Key('details-cores'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              l10n.detailsCores.toUpperCase(),
              style: AppText.tileHeading(context),
            ),
            const SizedBox(width: Space.xs),
            Tooltip(
              message: l10n.coresActivityHint,
              child: Icon(
                Icons.info_outline,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              ended ? '–' : l10n.coresBusy(busy, '$total'),
              key: const Key('details-cores-busy'),
              style: AppText.caption(context),
            ),
          ],
        ),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          children: [
            for (var i = 0; i < total; i++)
              _CoreCell(
                key: Key('core-$i'),
                use: use != null && i < use.length ? use[i] : 0,
                allowed: allowed == null || allowed.contains(i),
                color: colors.cpu,
                track: colors.grid,
                tooltip: allowed != null && !allowed.contains(i)
                    ? l10n.coreNotAllowed('$i')
                    : use != null && i < use.length
                    ? l10n.coreUse('$i', formatPercent(use[i] * 100, locale))
                    : l10n.coreAllowed('$i'),
              ),
          ],
        ),
        // Shown from the start where it is known not to work (Windows), so
        // nothing below moves when the first reading comes back.
        if (_threadsKnown == false ||
            (_threadsKnown == null &&
                defaultTargetPlatform == TargetPlatform.windows)) ...[
          const SizedBox(height: Space.sm),
          Text(
            l10n.coresUnknownHint(platformOs),
            key: const Key('details-cores-note'),
            style: muted,
          ),
        ],
      ],
    );
  }

  Widget _actionButtons(BuildContext context, bool ended) {
    final l10n = AppLocalizations.of(context);
    final p = _process;
    // Suspending this app or a system process would freeze the computer
    // (or this window) with no way to resume from here.
    final mayPause =
        !ended && _info != null && !isOwnProcess(p) && !isCriticalProcess(p);
    final suspended = _info?.state == ProcessRunState.suspended;
    final enabled = !ended && !_busy;
    final path = _info?.exePath ?? p.exePath;
    // Two groups (H4): looking things up first, then what changes the
    // process – with "End process" last and apart from the rest.
    final look = [
      if (path != null)
        OutlinedButton.icon(
          key: const Key('details-reveal'),
          onPressed: _busy ? null : () => _reveal(path),
          icon: const Icon(Icons.folder_open_outlined),
          label: Text(l10n.actionReveal),
        ),
      OutlinedButton.icon(
        key: const Key('details-look-up'),
        onPressed: _busy ? null : _lookUp,
        icon: const Icon(Icons.travel_explore),
        label: Text(l10n.actionLookUp),
      ),
      if (widget.onShowConnections != null)
        OutlinedButton.icon(
          key: const Key('details-connections'),
          onPressed: enabled
              ? () {
                  Navigator.of(context).maybePop();
                  widget.onShowConnections!(p.pid);
                }
              : null,
          icon: const Icon(Icons.lan_outlined),
          label: Text(l10n.actionShowConnections),
        ),
    ];
    final change = [
      Tooltip(
        message: l10n.suspendHint,
        child: OutlinedButton.icon(
          key: const Key('details-suspend'),
          onPressed: mayPause && !_busy ? _toggleSuspend : null,
          icon: Icon(suspended ? Icons.play_arrow : Icons.pause),
          // As wide as the longer label, so "Suspend" ↔ "Resume" moves
          // nothing (L1).
          label: Stack(
            children: [
              for (final (shown, text) in [
                (!suspended, l10n.actionSuspend),
                (suspended, l10n.actionResume),
              ])
                Visibility(
                  visible: shown,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: Text(text),
                ),
            ],
          ),
        ),
      ),
      OutlinedButton.icon(
        key: const Key('details-affinity'),
        onPressed: enabled ? _chooseCores : null,
        icon: const Icon(Icons.memory),
        label: Text(l10n.actionAffinity),
      ),
    ];
    final end = FilledButton.tonalIcon(
      key: const Key('details-end'),
      // Marked, not shouting: the critical tone on a light tint of it.
      style: FilledButton.styleFrom(
        backgroundColor: ToneColors.of(
          context,
          Tone.critical,
        ).withValues(alpha: 0.14),
        foregroundColor: ToneColors.of(context, Tone.critical),
      ),
      onPressed: enabled ? _end : null,
      icon: const Icon(Icons.close),
      label: Text(l10n.actionEndProcess),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: look),
        const SizedBox(height: Space.sm),
        Wrap(spacing: Space.sm, runSpacing: Space.sm, children: change),
        // Apart from the harmless ones, on a row of its own.
        const SizedBox(height: Space.lg),
        end,
      ],
    );
  }

  List<Widget> _infoRows(BuildContext context, List<ProcessSample> all) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final info = _info;
    final loading = _result == null;
    final windows = defaultTargetPlatform == TargetPlatform.windows;

    String? parent() {
      final ppid = info?.parentPid ?? _process.parentPid;
      if (ppid == null) return loading ? null : '–';
      final name = all.where((p) => p.pid == ppid).firstOrNull?.name;
      return name == null
          ? l10n.detailsPid('$ppid')
          : l10n.detailsParentValue(name, '$ppid');
    }

    String? signature() => switch (info?.signature) {
      null => null,
      FileSignature.valid =>
        info!.signer == null
            ? l10n.signatureValidNoName
            : l10n.signatureValid(info.signer!),
      FileSignature.unsigned => l10n.signatureUnsigned,
      FileSignature.invalid => l10n.signatureInvalid,
      FileSignature.unknown => null,
    };

    final started = DateTime.fromMillisecondsSinceEpoch(
      _process.startTimeS * 1000,
    );
    final commandLine = info?.commandLine
        .map((a) => a.contains(' ') ? '"$a"' : a)
        .join(' ');

    return [
      _InfoRow(
        id: 'path',
        label: l10n.detailsPath,
        value: info?.exePath ?? _process.exePath,
        loading: loading,
        copyable: true,
        openTooltip: l10n.actionReveal,
        onOpen: _busy ? null : _reveal,
      ),
      _InfoRow(
        id: 'command-line',
        label: l10n.detailsCommandLine,
        value: commandLine == null || commandLine.isEmpty ? null : commandLine,
        loading: loading,
        copyable: true,
        maxLines: 4,
      ),
      _InfoRow(
        id: 'working-dir',
        label: l10n.detailsWorkingDir,
        value: info?.workingDir,
        loading: loading,
        copyable: true,
        openTooltip: l10n.detailsOpenFolder,
        onOpen: _busy ? null : _reveal,
      ),
      _InfoRow(
        id: 'user',
        label: l10n.detailsUser,
        value: info?.user,
        loading: loading,
      ),
      _InfoRow(
        id: 'started',
        label: l10n.detailsStarted,
        value: DateFormat.yMMMd(locale).add_Hms().format(started),
        loading: false,
      ),
      _InfoRow(
        id: 'parent',
        label: l10n.detailsParent,
        value: parent(),
        loading: loading,
      ),
      _InfoRow(
        id: 'threads',
        label: l10n.detailsThreads,
        value: info?.threads?.toString(),
        loading: loading,
      ),
      _InfoRow(
        id: 'handles',
        label: windows ? l10n.detailsHandles : l10n.detailsOpenFiles,
        value: info?.handles?.toString(),
        loading: loading,
      ),
      if (windows) ...[
        _InfoRow(
          id: 'description',
          label: l10n.detailsDescription,
          value: info?.description,
          loading: loading,
        ),
        _InfoRow(
          id: 'company',
          label: l10n.detailsCompany,
          value: info?.company,
          loading: loading,
        ),
        _InfoRow(
          id: 'version',
          label: l10n.detailsVersion,
          value: info?.version,
          loading: loading,
        ),
        _InfoRow(
          id: 'signature',
          label: l10n.detailsSignature,
          value: signature(),
          loading: loading,
          hint: l10n.signatureHint,
          warning: info?.signature == FileSignature.invalid,
        ),
      ],
    ];
  }
}

/// A label and a value. The value reads "Reading…" until loaded and "Not
/// readable" when the system keeps it back; always at least one line high.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.id,
    required this.label,
    required this.value,
    required this.loading,
    this.copyable = false,
    this.maxLines = 2,
    this.hint,
    this.warning = false,
    this.onOpen,
    this.openTooltip,
  });

  final String id;
  final String label;
  final String? value;
  final bool loading;
  final bool copyable;
  final int maxLines;
  final String? hint;
  final bool warning;

  /// Opens the value (a path) in the file manager; the value then reads
  /// as a link. Null while that isn't possible.
  final void Function(String value)? onOpen;
  final String? openTooltip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontStyle: FontStyle.italic,
    );
    final value = this.value;
    Widget text;
    if (value != null && onOpen != null) {
      text = _PathLink(
        key: Key('details-$id'),
        path: value,
        maxLines: maxLines,
        tooltip: openTooltip,
        onOpen: () => onOpen!(value),
      );
    } else if (value != null) {
      text = SelectableText(
        value,
        key: Key('details-$id'),
        maxLines: maxLines,
        minLines: 1,
        style: warning
            ? theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              )
            : theme.textTheme.bodyMedium,
      );
    } else if (loading) {
      text = Text(l10n.detailsLoading, key: Key('details-$id'), style: muted);
    } else {
      text = Tooltip(
        message: l10n.detailsNotReadableHint,
        child: Text(
          l10n.detailsNotReadable,
          key: Key('details-$id'),
          style: muted,
        ),
      );
    }
    final labelWidget = Row(
      children: [
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(width: Space.xs),
          Tooltip(
            message: hint!,
            child: Icon(
              Icons.info_outline,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    // Same size with or without a button, so all rows are alike.
    final copy = SizedBox(
      width: 36,
      height: 28,
      child: copyable && value != null
          ? IconButton(
              key: Key('details-copy-$id'),
              tooltip: l10n.copy,
              iconSize: 16,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 28),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: value));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(l10n.detailsCopied)));
              },
            )
          : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Narrow sheets put the label above the value.
        final stacked = constraints.maxWidth < 400;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xxs),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    labelWidget,
                    Row(
                      children: [
                        Expanded(child: text),
                        copy,
                      ],
                    ),
                  ],
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 28),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: Space.xs),
                        child: SizedBox(width: 128, child: labelWidget),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: text,
                        ),
                      ),
                      copy,
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// A path that opens in the file manager on click: link colour, underlined
/// while hovered.
class _PathLink extends StatefulWidget {
  const _PathLink({
    super.key,
    required this.path,
    required this.maxLines,
    required this.tooltip,
    required this.onOpen,
  });

  final String path;
  final int maxLines;
  final String? tooltip;
  final VoidCallback onOpen;

  @override
  State<_PathLink> createState() => _PathLinkState();
}

class _PathLinkState extends State<_PathLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    final link = Semantics(
      link: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onOpen,
          child: Text(
            widget.path,
            maxLines: widget.maxLines,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              decoration: _hovered
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: color,
            ),
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    return tooltip == null ? link : Tooltip(message: tooltip, child: link);
  }
}

/// One logical core: filled from the bottom by how much of it the process
/// used; faded when the process may not run on it.
class _CoreCell extends StatelessWidget {
  const _CoreCell({
    super.key,
    required this.use,
    required this.allowed,
    required this.color,
    required this.track,
    required this.tooltip,
  });

  final double use;
  final bool allowed;
  final Color color;
  final Color track;
  final String tooltip;

  static const size = 18.0;

  @override
  Widget build(BuildContext context) {
    // A filled track with the use rising in it; no outline, no motion on
    // each new value (M2).
    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: allowed ? 1 : 0.35,
        child: Container(
          width: size,
          height: size,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Space.xxs),
            color: track,
          ),
          alignment: Alignment.bottomCenter,
          child: Container(height: size * use, color: color),
        ),
      ),
    );
  }
}

/// The live values of the details: the number font, a size below the
/// overview's tiles.
TextStyle? _valueStyle(BuildContext context) =>
    numberStyle(Theme.of(context).textTheme.titleMedium)
        ?.copyWith(fontSize: 16, fontWeight: FontWeight.w500);

class _ValueTile extends StatelessWidget {
  const _ValueTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption(context)),
        const SizedBox(height: Space.xxs),
        ValueText(value, style: _valueStyle(context)),
      ],
    );
  }
}

/// Current value and the recent history of one metric of the process.
class _SparkTile extends StatelessWidget {
  const _SparkTile({
    super.key,
    required this.label,
    required this.value,
    required this.points,
    required this.color,
    required this.grid,
    required this.spanMs,
  });

  final String label;
  final String value;
  final List<(int, double)> points;
  final Color color;
  final Color grid;
  final int spanMs;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: Space.iconGap),
            Expanded(child: Text(label, style: AppText.caption(context))),
          ],
        ),
        const SizedBox(height: Space.xxs),
        ValueText(value, style: _valueStyle(context)),
        const SizedBox(height: Space.xs),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: CustomPaint(
            painter: _SeriesPainter(
              points: points,
              color: color,
              grid: grid,
              spanMs: spanMs,
            ),
          ),
        ),
      ],
    );
  }
}

/// An area chart scaled to its own maximum, newest value at the right edge.
class _SeriesPainter extends CustomPainter {
  _SeriesPainter({
    required this.points,
    required this.color,
    required this.grid,
    required this.spanMs,
  });

  final List<(int, double)> points;
  final Color color;
  final Color grid;
  final int spanMs;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()..color = grid,
    );
    if (points.length < 2) return;
    final newest = points.last.$1;
    final maxValue = points.fold(0.0, (m, p) => math.max(m, p.$2));
    if (maxValue <= 0) return;
    double x(int ms) => size.width - (newest - ms) / spanMs * size.width;
    double y(double v) => size.height - v / maxValue * (size.height - 2);
    final line = Path()..moveTo(x(points.first.$1), y(points.first.$2));
    for (final p in points.skip(1)) {
      line.lineTo(x(p.$1), y(p.$2));
    }
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawPath(
        Path.from(line)
          ..lineTo(x(newest), size.height)
          ..lineTo(x(points.first.$1), size.height)
          ..close(),
        Paint()..color = color.withValues(alpha: 0.18),
      )
      ..drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SeriesPainter old) =>
      old.points != points || old.color != color || old.grid != grid;
}

/// Lets the user choose the logical CPUs a process may run on.
class AffinityDialog extends StatefulWidget {
  const AffinityDialog({
    super.key,
    required this.name,
    required this.total,
    required this.initial,
  });

  final String name;
  final int total;
  final Set<int> initial;

  @override
  State<AffinityDialog> createState() => _AffinityDialogState();
}

class _AffinityDialogState extends State<AffinityDialog> {
  late final Set<int> _chosen = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final all = _chosen.length == widget.total;
    return AlertDialog(
      key: const Key('affinity-dialog'),
      title: Text(l10n.affinityTitle(widget.name)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.affinityHint),
              const SizedBox(height: Space.sm),
              CheckboxListTile(
                key: const Key('affinity-all'),
                contentPadding: EdgeInsets.zero,
                tristate: true,
                value: all ? true : (_chosen.isEmpty ? false : null),
                title: Text(l10n.affinityAll),
                onChanged: (_) => setState(() {
                  if (all) {
                    _chosen.clear();
                  } else {
                    _chosen.addAll(List.generate(widget.total, (i) => i));
                  }
                }),
              ),
              Wrap(
                spacing: Space.iconGap,
                runSpacing: Space.iconGap,
                children: [
                  for (var i = 0; i < widget.total; i++)
                    FilterChip(
                      key: Key('affinity-core-$i'),
                      label: Text(l10n.affinityCore('$i')),
                      selected: _chosen.contains(i),
                      onSelected: (on) => setState(
                        () => on ? _chosen.add(i) : _chosen.remove(i),
                      ),
                    ),
                ],
              ),
              // Always reserved, so the buttons don't move.
              SizedBox(
                height: 28,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: _chosen.isEmpty
                      ? Text(
                          l10n.affinityNone,
                          style: TextStyle(color: theme.colorScheme.error),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('affinity-apply'),
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, _chosen.toList()..sort()),
          child: Text(l10n.apply),
        ),
      ],
    );
  }
}
