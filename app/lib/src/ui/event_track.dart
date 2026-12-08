import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/event_track.dart';
import '../model/events.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';

/// Short name of a kind's row.
String eventKindName(AppLocalizations l10n, EventKind kind) => switch (kind) {
  EventKind.cpuSpike => l10n.eventKindCpuSpike,
  EventKind.diskBusy => l10n.eventKindDiskBusy,
  EventKind.swapping => l10n.eventKindSwapping,
  EventKind.swapGrew => l10n.eventKindSwapGrew,
  EventKind.antivirusScan => l10n.eventKindAntivirusScan,
  EventKind.systemUpdate => l10n.eventKindSystemUpdate,
  EventKind.searchIndexing => l10n.eventKindSearchIndexing,
  EventKind.maintenance => l10n.eventKindMaintenance,
  EventKind.crashReport => l10n.eventKindCrashReport,
  EventKind.bigFile => l10n.eventKindBigFile,
  EventKind.cacheGrew => l10n.eventKindCacheGrew,
  EventKind.processStarted || EventKind.processEnded => '',
};

/// What happened in the time span of the charts, one row per program or
/// kind of event: bars for when a program ran, marks for single events.
/// Pointing at a row points out its events in the charts ([onHover]);
/// clicking its name opens it ([onOpen]), clicking a mark goes to that
/// moment ([onShow]).
///
/// Always the same height while shown, so the charts don't move when
/// events come and go; [shown] (all, important, off) is chosen in its
/// header.
class EventTrack extends StatefulWidget {
  const EventTrack({
    super.key,
    required this.events,
    required this.fromMs,
    required this.toMs,
    required this.shown,
    required this.onShownChanged,
    required this.icon,
    required this.onHover,
    required this.onOpen,
    required this.onShow,
    this.canOpen,
  });

  final List<MonitorEvent> events;
  final int fromMs;
  final int toMs;
  final EventsShown shown;
  final ValueChanged<EventsShown> onShownChanged;

  /// The symbol of a kind.
  final IconData Function(EventKind kind) icon;

  /// The row under the pointer, or null when it leaves.
  final ValueChanged<EventRow?> onHover;

  /// A click on a row's name.
  final ValueChanged<EventRow> onOpen;

  /// Whether a row's name opens something (a program that still runs);
  /// else it goes to the row's newest event. Defaults to yes.
  final bool Function(EventRow row)? canOpen;

  /// A click on a mark or bar: the event nearest to it.
  final ValueChanged<MonitorEvent> onShow;

  static const rowHeight = 24.0;
  static const visibleRows = 5;
  static const labelWidth = 168.0;

  @override
  State<EventTrack> createState() => _EventTrackState();
}

class _EventTrackState extends State<EventTrack> {
  final _scroll = ScrollController();
  String? _hovered;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _hover(EventRow? row) {
    if (_hovered == row?.key) return;
    setState(() => _hovered = row?.key);
    widget.onHover(row);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: tokens.muted);
    final rows = widget.shown == EventsShown.off
        ? const <EventRow>[]
        : eventRows(
            widget.events,
            fromMs: widget.fromMs,
            toMs: widget.toMs,
            importantOnly: widget.shown == EventsShown.important,
          );

    final title = Row(
      children: [
        Flexible(
          child: Text(
            l10n.eventTrackTitle,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Tooltip(
          message: l10n.eventTrackHint,
          constraints: const BoxConstraints(maxWidth: 340),
          child: Icon(Icons.info_outline, size: 16, color: tokens.muted),
        ),
      ],
    );
    final segments = SegmentedButton<EventsShown>(
      key: const Key('events-shown'),
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      segments: [
        for (final (value, label) in [
          (EventsShown.all, l10n.eventsShownAll),
          (EventsShown.important, l10n.eventsShownImportant),
          (EventsShown.off, l10n.eventsShownOff),
        ])
          ButtonSegment(
            value: value,
            label: Text(
              label,
              key: Key('events-shown-${value.name}'),
              maxLines: 1,
              softWrap: false,
            ),
          ),
      ],
      selected: {widget.shown},
      onSelectionChanged: (s) {
        _hover(null);
        widget.onShownChanged(s.single);
      },
    );
    // Narrow: the choice goes below the title, so neither is cut off.
    final header = LayoutBuilder(
      builder: (context, box) => box.maxWidth < 460
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [title, const SizedBox(height: 6), segments],
            )
          : Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 8),
                segments,
              ],
            ),
    );

    final Widget body;
    if (widget.shown == EventsShown.off) {
      body = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(l10n.eventTrackOff, style: small),
      );
    } else {
      body = SizedBox(
        key: const Key('event-track-rows'),
        height: EventTrack.rowHeight * EventTrack.visibleRows,
        child: rows.isEmpty
            ? Center(child: Text(l10n.eventTrackNone, style: small))
            : MouseRegion(
                onExit: (_) => _hover(null),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scrolls = rows.length > EventTrack.visibleRows;
                    // Narrow: names get less room, the timeline keeps most.
                    final label = math.min(
                      EventTrack.labelWidth,
                      box.maxWidth * 0.4,
                    );
                    return Scrollbar(
                      controller: _scroll,
                      thumbVisibility: scrolls,
                      child: ListView.builder(
                        controller: _scroll,
                        // Room for the scrollbar, so it covers no marks.
                        padding: EdgeInsets.only(right: scrolls ? 12 : 0),
                        itemCount: rows.length,
                        itemExtent: EventTrack.rowHeight,
                        itemBuilder: (context, i) =>
                            _row(context, rows[i], label),
                      ),
                    );
                  },
                ),
              ),
      );
    }

    return Material(
      key: const Key('event-track'),
      color: tokens.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(color: tokens.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, const SizedBox(height: 6), body],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, EventRow row, double labelWidth) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final colors = ChartColors.of(context);
    final hovered = _hovered == row.key;
    final crash = row.kind == EventKind.crashReport;
    final name = row.process ?? eventKindName(l10n, row.kind);
    final opens = widget.canOpen?.call(row) ?? true;
    return MouseRegion(
      onEnter: (_) => _hover(row),
      child: Container(
        key: Key('event-row-${row.key}'),
        decoration: BoxDecoration(
          color: hovered ? tokens.subtle : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            SizedBox(
              width: labelWidth,
              child: Tooltip(
                message: opens
                    ? l10n.eventRowOpenHint(name)
                    : l10n.eventRowShowHint(name),
                waitDuration: const Duration(milliseconds: 500),
                child: InkWell(
                  key: Key('event-row-open-${row.key}'),
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => widget.onOpen(row),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Icon(
                          row.isProcess
                              ? Icons.apps_outlined
                              : widget.icon(row.kind),
                          size: 15,
                          color: crash ? StatusColors.critical : tokens.muted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.text,
                              fontWeight: hovered ? FontWeight.w600 : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l10n.eventRowCount(row.count),
                          key: Key('event-row-count-${row.key}'),
                          style: numberStyle(theme.textTheme.bodySmall)
                              ?.copyWith(color: tokens.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final span = math.max(1, widget.toMs - widget.fromMs);
                  double xOf(int ms) =>
                      ((ms - widget.fromMs) / span).clamp(0.0, 1.0) *
                      box.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) {
                      MonitorEvent? best;
                      var bestDx = double.infinity;
                      for (final e in row.events) {
                        final dx = (xOf(e.timestampMs) - d.localPosition.dx)
                            .abs();
                        if (dx < bestDx) {
                          best = e;
                          bestDx = dx;
                        }
                      }
                      if (best != null) widget.onShow(best);
                    },
                    child: CustomPaint(
                      size: Size(box.maxWidth, EventTrack.rowHeight),
                      painter: _RowPainter(
                        runs: [for (final (a, b) in row.runs) (xOf(a), xOf(b))],
                        marks: row.isProcess
                            ? const []
                            : [for (final e in row.events) xOf(e.timestampMs)],
                        color: crash ? StatusColors.critical : colors.cpu,
                        guide: colors.grid,
                        strong: hovered,
                      ),
                      child: Semantics(
                        label: l10n.eventRowSemantics(
                          name,
                          row.count,
                          row.events.isEmpty
                              ? ''
                              : formatClockTime(row.latest.timestampMs, locale),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row's timeline: a faint guide, bars for runs, ticks for events.
class _RowPainter extends CustomPainter {
  _RowPainter({
    required this.runs,
    required this.marks,
    required this.color,
    required this.guide,
    required this.strong,
  });

  final List<(double, double)> runs;
  final List<double> marks;
  final Color color;
  final Color guide;
  final bool strong;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(
      Offset(0, mid),
      Offset(size.width, mid),
      Paint()
        ..color = guide
        ..strokeWidth = 1,
    );
    final fill = Paint()..color = color.withValues(alpha: strong ? 0.9 : 0.6);
    for (final (a, b) in runs) {
      // Short runs stay visible.
      final w = math.max(3.0, b - a);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(a, mid - 4, w, 8),
          const Radius.circular(3),
        ),
        fill,
      );
    }
    for (final x in marks) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, mid), width: 3, height: 14),
          const Radius.circular(1.5),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_RowPainter old) =>
      old.strong != strong ||
      old.color != color ||
      old.guide != guide ||
      !_same(old.runs, runs) ||
      !_same(old.marks, marks);

  static bool _same<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
