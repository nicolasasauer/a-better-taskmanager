import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/system_log.dart';
import 'design.dart';

/// The system log of the span the charts show, beside or below them.
///
/// Pointing at an entry reports its moment ([onPoint]), so the charts can
/// mark it; the moment pointed at in a chart ([pointedMs]) highlights the
/// entries near it and scrolls them into view – unless the mouse is in the
/// panel, so no row moves away under it.
class SystemLogPanel extends StatefulWidget {
  const SystemLogPanel({
    super.key,
    required this.feed,
    required this.fromMs,
    required this.toMs,
    required this.live,
    required this.time,
    required this.pointedMs,
    required this.toleranceMs,
    required this.onPoint,
    required this.onFilterChanged,
    this.fill = false,
  });

  final SystemLogFeed feed;
  final int fromMs;
  final int toMs;

  /// The span follows the newest sample.
  final bool live;

  /// Formats an entry's time.
  final String Function(int timestampMs) time;

  /// The moment pointed at in a chart, if any.
  final ValueListenable<int?> pointedMs;

  /// How far from [pointedMs] an entry still counts as "at that moment".
  final int toleranceMs;

  /// Called with an entry's moment while it is pointed at, `null` after.
  final ValueChanged<int?> onPoint;

  final ValueChanged<SystemLogFilter> onFilterChanged;

  /// Fill the height given (beside the charts) instead of a fixed number
  /// of rows (below them).
  final bool fill;

  /// Rows shown below the charts.
  static const rows = 8;
  static const rowHeight = 32.0;

  @override
  State<SystemLogPanel> createState() => _SystemLogPanelState();
}

class _SystemLogPanelState extends State<SystemLogPanel> {
  final _scroll = ScrollController();

  /// The entry whose whole message shows.
  SystemLogEntry? _open;
  final _openKey = GlobalKey();

  /// The mouse is over the panel: nothing scrolls by itself.
  bool _inside = false;

  /// The entry pointed at, reported to [SystemLogPanel.onPoint].
  int? _pointed;

  List<SystemLogEntry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _showSpan();
    widget.pointedMs.addListener(_followChart);
  }

  @override
  void didUpdateWidget(SystemLogPanel old) {
    super.didUpdateWidget(old);
    if (old.pointedMs != widget.pointedMs) {
      old.pointedMs.removeListener(_followChart);
      widget.pointedMs.addListener(_followChart);
    }
    if (old.fromMs != widget.fromMs ||
        old.toMs != widget.toMs ||
        old.live != widget.live) {
      _showSpan();
    }
  }

  void _showSpan() =>
      widget.feed.show(widget.fromMs, widget.toMs, live: widget.live);

  @override
  void dispose() {
    widget.pointedMs.removeListener(_followChart);
    _scroll.dispose();
    super.dispose();
  }

  bool _near(SystemLogEntry e, int ms) =>
      (e.timestampMs - ms).abs() <= widget.toleranceMs;

  /// Scrolls the entry nearest the moment pointed at in a chart into view.
  void _followChart() {
    final ms = widget.pointedMs.value;
    if (ms == null || _inside || !_scroll.hasClients) return;
    int? best;
    for (final (i, e) in _entries.indexed) {
      if (!_near(e, ms)) continue;
      if (best == null ||
          (e.timestampMs - ms).abs() <
              (_entries[best].timestampMs - ms).abs()) {
        best = i;
      }
    }
    if (best == null) return;
    var top = best * SystemLogPanel.rowHeight;
    final open = _open == null ? -1 : _entries.indexOf(_open!);
    if (open >= 0 && open < best) {
      final box = _openKey.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        top += box.size.height - SystemLogPanel.rowHeight;
      }
    }
    final position = _scroll.position;
    final visible =
        top >= position.pixels &&
        top + SystemLogPanel.rowHeight <=
            position.pixels + position.viewportDimension;
    if (visible) return;
    final target = (top - position.viewportDimension / 3).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if (MediaQuery.of(context).disableAnimations) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    }
  }

  void _point(int? ms) {
    if (ms == _pointed) return;
    _pointed = ms;
    widget.onPoint(ms);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: widget.feed,
      builder: (context, _) {
        final feed = widget.feed;
        final result = feed.result;
        _entries = feed.entriesIn(widget.fromMs, widget.toMs);
        final entries = _entries;
        final String? notice = switch (result?.access) {
          SystemLogAccess.userOnly => l10n.systemLogUserOnly,
          _ when result?.truncated ?? false => l10n.systemLogTruncated(
            entries.length,
          ),
          _ => null,
        };
        final list = switch (result) {
          null => _Message(l10n.systemLogLoading),
          SystemLogResult(access: SystemLogAccess.unavailable) => _Message(
            l10n.systemLogUnavailable,
          ),
          _ when entries.isEmpty => _Message(l10n.systemLogNone),
          _ => Scrollbar(
            controller: _scroll,
            thumbVisibility: entries.length > SystemLogPanel.rows,
            child: ValueListenableBuilder<int?>(
              valueListenable: widget.pointedMs,
              builder: (context, pointed, _) => ListView.builder(
                key: const Key('system-log-list'),
                controller: _scroll,
                itemCount: entries.length,
                itemBuilder: (context, i) {
                  final e = entries[i];
                  final open = _open == e;
                  return _EntryRow(
                    key: open ? _openKey : null,
                    entry: e,
                    index: i,
                    time: widget.time(e.timestampMs),
                    open: open,
                    highlighted: pointed != null && _near(e, pointed),
                    onTap: () => setState(() => _open = open ? null : e),
                    onHover: (inside) => _point(inside ? e.timestampMs : null),
                  );
                },
              ),
            ),
          ),
        };
        // While the mouse is over the list, nothing scrolls by itself.
        Widget tracked(Widget child) => MouseRegion(
          onEnter: (_) => _inside = true,
          onExit: (_) {
            _inside = false;
            _point(null);
          },
          child: child,
        );
        return Card(
          key: const Key('system-log'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.md,
              Space.md,
              Space.md,
              Space.sm,
            ),
            child: Column(
              mainAxisSize: widget.fill ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              l10n.systemLogTitle,
                              style: text.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: Space.iconGap),
                          Tooltip(
                            message: l10n.systemLogHint,
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: const Icon(Icons.info_outline, size: 18),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Text(
                      l10n.systemLogCount(entries.length),
                      key: const Key('system-log-count'),
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                Tooltip(
                  message: l10n.systemLogFilterHint,
                  waitDuration: const Duration(milliseconds: 600),
                  child: SegmentedToggle<SystemLogFilter>(
                    dense: true,
                    options: [
                      ToggleOption(
                        SystemLogFilter.errors,
                        l10n.systemLogFilterErrors,
                        key: const Key('system-log-errors'),
                      ),
                      ToggleOption(
                        SystemLogFilter.warnings,
                        l10n.systemLogFilterWarnings,
                        key: const Key('system-log-warnings'),
                      ),
                      ToggleOption(
                        SystemLogFilter.all,
                        l10n.systemLogFilterAll,
                        key: const Key('system-log-all'),
                      ),
                    ],
                    selected: feed.filter,
                    onChanged: widget.onFilterChanged,
                  ),
                ),
                const SizedBox(height: Space.xs),
                if (widget.fill)
                  Expanded(child: tracked(list))
                else
                  SizedBox(
                    height: SystemLogPanel.rows * SystemLogPanel.rowHeight,
                    child: tracked(list),
                  ),
                // One line for notes, always there, so nothing jumps.
                SizedBox(
                  height: 20,
                  child: notice == null
                      ? null
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            notice,
                            key: const Key('system-log-notice'),
                            style: text.bodySmall?.copyWith(color: muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The icon, colour and word of a level: never colour alone.
(IconData, Color, String) levelLook(
  BuildContext context,
  AppLocalizations l10n,
  SystemLogLevel level,
) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  return switch (level) {
    SystemLogLevel.critical => (
      Icons.dangerous_outlined,
      ToneColors.of(context, Tone.critical),
      l10n.systemLogLevelCritical,
    ),
    SystemLogLevel.error => (
      Icons.error_outline,
      ToneColors.of(context, Tone.critical),
      l10n.systemLogLevelError,
    ),
    SystemLogLevel.warning => (
      Icons.warning_amber_rounded,
      ToneColors.of(context, Tone.warning),
      l10n.systemLogLevelWarning,
    ),
    SystemLogLevel.info => (Icons.info_outline, muted, l10n.systemLogLevelInfo),
  };
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    super.key,
    required this.entry,
    required this.index,
    required this.time,
    required this.open,
    required this.highlighted,
    required this.onTap,
    required this.onHover,
  });

  final SystemLogEntry entry;
  final int index;
  final String time;
  final bool open;
  final bool highlighted;
  final VoidCallback onTap;
  final ValueChanged<bool> onHover;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = theme.colorScheme.onSurfaceVariant;
    final (icon, color, word) = levelLook(context, l10n, entry.level);
    final message = entry.message.isEmpty
        ? l10n.systemLogNoMessage
        : entry.message;
    final firstLine = message.split('\n').first;
    final row = SizedBox(
      height: SystemLogPanel.rowHeight,
      child: Row(
        children: [
          const SizedBox(width: Space.xs),
          Semantics(
            label: word,
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: Space.sm),
          SizedBox(
            width: 64,
            child: Text(
              time,
              style: text.bodySmall?.copyWith(color: muted),
              maxLines: 1,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              entry.source,
              style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              firstLine,
              style: text.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Room for the scrollbar.
          const SizedBox(width: Space.md),
        ],
      ),
    );
    return MouseRegion(
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: Container(
        decoration: BoxDecoration(
          color: highlighted
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : null,
          borderRadius: Radii.medium,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message:
                  '$word · ${entry.source}\n$firstLine\n'
                  '${l10n.systemLogEntryHint}',
              waitDuration: const Duration(milliseconds: 600),
              child: InkWell(
                key: Key('system-log-$index'),
                borderRadius: Radii.medium,
                onTap: onTap,
                child: row,
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.xl + Space.xs,
                  0,
                  Space.md,
                  Space.sm,
                ),
                child: Column(
                  key: const Key('system-log-details'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(message, style: text.bodySmall),
                    const SizedBox(height: Space.xs),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            [
                              word,
                              entry.channel,
                              if (entry.eventId case final id?)
                                l10n.systemLogEventId(id),
                            ].join(' · '),
                            style: text.bodySmall?.copyWith(color: muted),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.systemLogCopy,
                          iconSize: 18,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.copy_outlined),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: entry.message),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(content: Text(l10n.systemLogCopied)),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // No spinner: reading takes a moment only, and an endless animation
    // would keep redrawing the page.
    return Center(
      child: Text(
        text,
        key: const Key('system-log-message'),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
