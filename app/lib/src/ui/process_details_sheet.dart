import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import '../model/process_history.dart';
import '../rust/api/monitor.dart';
import '../util/format.dart';
import 'chart_colors.dart';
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
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (context, _, _) {
      final width = MediaQuery.sizeOf(context).width;
      return Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: width < 600 ? width : math.min(520, width),
          child: Material(
            elevation: 8,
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
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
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

class _ProcessDetailsSheetState extends State<ProcessDetailsSheet> {
  ProcessInfoResult? _result;
  bool _busy = false;

  ProcessSample get _process => widget.process;

  @override
  void initState() {
    super.initState();
    _load();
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
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        // Always the same height, so nothing below moves.
                        SizedBox(
                          height: 24,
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
                        const SizedBox(height: 16),
                        _actionButtons(context, ended),
                        const SizedBox(height: 16),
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
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          ProcessIcon(name: _process.name, exePath: _process.exePath, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _process.name,
                  style: theme.textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          l10n.detailsHistory('$minutes'),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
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
            const SizedBox(width: 12),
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
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _ValueTile(
                label: l10n.columnDisk,
                value: dash('${formatBytes(disk, locale)}/s'),
              ),
            ),
            const SizedBox(width: 12),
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

  Widget _actionButtons(BuildContext context, bool ended) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = _process;
    // Suspending this app or a system process would freeze the computer
    // (or this window) with no way to resume from here.
    final mayPause =
        !ended && _info != null && !isOwnProcess(p) && !isCriticalProcess(p);
    final suspended = _info?.state == ProcessRunState.suspended;
    final enabled = !ended && !_busy;
    final path = _info?.exePath ?? p.exePath;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        Tooltip(
          message: l10n.suspendHint,
          child: OutlinedButton.icon(
            key: const Key('details-suspend'),
            onPressed: mayPause && !_busy ? _toggleSuspend : null,
            icon: Icon(suspended ? Icons.play_arrow : Icons.pause),
            label: Text(suspended ? l10n.actionResume : l10n.actionSuspend),
          ),
        ),
        OutlinedButton.icon(
          key: const Key('details-affinity'),
          onPressed: enabled ? _chooseCores : null,
          icon: const Icon(Icons.memory),
          label: Text(l10n.actionAffinity),
        ),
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
        OutlinedButton.icon(
          key: const Key('details-end'),
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.error,
          ),
          onPressed: enabled ? _end : null,
          icon: const Icon(Icons.close),
          label: Text(l10n.actionEndProcess),
        ),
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

/// A label and a value. The value reads "Reading …" until loaded and "Not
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
  });

  final String id;
  final String label;
  final String? value;
  final bool loading;
  final bool copyable;
  final int maxLines;
  final String? hint;
  final bool warning;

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
    if (value != null) {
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
          const SizedBox(width: 4),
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
          padding: const EdgeInsets.symmetric(vertical: 4),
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
                  constraints: const BoxConstraints(minHeight: 32),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: SizedBox(width: 140, child: labelWidget),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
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

class _ValueTile extends StatelessWidget {
  const _ValueTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleMedium),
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
    final theme = Theme.of(context);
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
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        Text(value, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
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
              const SizedBox(height: 8),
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
                spacing: 6,
                runSpacing: 6,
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
