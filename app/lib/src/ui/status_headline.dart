import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../rust/api/status.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'design.dart';

/// At most this many causes are named in the line; the tooltip has all.
const statusCausesShown = 2;

/// Below this width the second line shows only the way to the program.
const narrowStatusWidth = 480.0;

/// The status line's words for [summary]: the [line] shown and the [full]
/// text with every cause (for the tooltip and screen readers).
///
/// [past] words it in the past tense (a moment or span scrolled back to);
/// [clock] formats the time of events, [driveName] a drive's name.
({String line, String full}) statusText(
  AppLocalizations l10n,
  String locale,
  StatusSummary summary, {
  required bool past,
  required String Function(int ms) clock,
  required String Function(String drive) driveName,
}) {
  final tense = past ? 'past' : 'now';
  String percent(double v) => formatPercent(v, locale);
  String bytes(double v) => formatBytes(v.round(), locale);
  String rate(double v) => l10n.perSecond(bytes(v));
  String drive(String? name) =>
      name == null || name.isEmpty ? l10n.statusDiskGeneric : driveName(name);
  String app(StatusCulprit w) => switch (w.background) {
    final kind? => l10n.statusAppDoing(w.name, l10n.statusWorkShort(kind.name)),
    null => w.name,
  };
  String withApp(String text, StatusCause c) => switch (c.culprit) {
    final w? => l10n.statusCauseWithApp(text, app(w)),
    null => text,
  };
  String time(StatusCause c) => c.atMs == null ? '' : clock(c.atMs!.toInt());

  String phrase(StatusCause c) {
    final w = c.culprit;
    return switch (c.kind) {
      StatusCauseKind.cpu =>
        w == null
            ? l10n.statusCauseCpuNoApp(tense, percent(c.value))
            : l10n.statusCauseCpu(tense, app(w), percent(w.value)),
      StatusCauseKind.disk =>
        w == null
            ? l10n.statusCauseDiskNoApp(tense, drive(c.drive), percent(c.value))
            : l10n.statusCauseDisk(
                tense,
                drive(c.drive),
                percent(c.value),
                app(w),
              ),
      StatusCauseKind.memorySwapping =>
        w == null
            ? l10n.statusCauseMemorySwappingNoApp(tense)
            : l10n.statusCauseMemorySwapping(tense, app(w), bytes(w.value)),
      StatusCauseKind.memoryTight =>
        w == null
            ? l10n.statusCauseMemoryTightNoApp(tense)
            : l10n.statusCauseMemoryTight(tense, app(w), bytes(w.value)),
      StatusCauseKind.gpu =>
        w == null
            ? l10n.statusCauseGpuNoApp(tense, percent(c.value))
            : l10n.statusCauseGpu(tense, app(w), percent(c.value)),
      StatusCauseKind.network => l10n.statusCauseNetwork(tense, rate(c.value)),
      StatusCauseKind.cpuSpikes => withApp(
        l10n.statusCauseCpuSpikes(c.count, time(c)),
        c,
      ),
      StatusCauseKind.diskBusySpells => l10n.statusCauseDiskSpells(
        c.count,
        drive(c.drive),
        time(c),
      ),
      StatusCauseKind.swapping => l10n.statusCauseSwapping(c.count, time(c)),
      StatusCauseKind.swapGrowth => withApp(
        l10n.statusCauseSwapGrowth(c.count, time(c)),
        c,
      ),
      StatusCauseKind.background => l10n.statusCauseBackground(
        tense,
        l10n.statusWork(c.background?.name ?? ''),
        time(c),
      ),
      StatusCauseKind.crash => l10n.statusCauseCrash(c.count, time(c)),
    };
  }

  final level = l10n.statusLevel(summary.level.name);
  String join(Iterable<StatusCause> causes) {
    final phrases = causes.map(phrase).toList();
    if (phrases.isEmpty) return level;
    final text = phrases.join(', ');
    return summary.level == StatusLevel.calm
        ? l10n.statusCalmWithNotes(level, text)
        : l10n.statusWithCauses(level, text);
  }

  return (
    line: join(summary.causes.take(statusCausesShown)),
    full: join(summary.causes),
  );
}

/// The colour of a traffic light level.
Color statusColor(BuildContext context, StatusLevel level) =>
    ToneColors.of(context, switch (level) {
      StatusLevel.calm => Tone.good,
      StatusLevel.busy => Tone.warning,
      StatusLevel.strained => Tone.critical,
    });

/// A small traffic light: red on top, yellow, green at the bottom, the
/// [level]'s lamp lit. The position tells the level without the colour.
class TrafficLight extends StatelessWidget {
  const TrafficLight({super.key, required this.level});

  final StatusLevel level;

  static const _lamp = 10.0;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final duration = Motion.of(context, Motion.slow);
    Widget lamp(StatusLevel l) {
      final color = statusColor(context, l);
      final on = l == level;
      return AnimatedContainer(
        key: Key('traffic-light-${l.name}${on ? '-on' : ''}'),
        duration: duration,
        width: _lamp,
        height: _lamp,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? color : color.withValues(alpha: 0.18),
          boxShadow: on
              ? [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)]
              : null,
        ),
      );
    }

    return Container(
      key: const Key('traffic-light'),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.xs,
        vertical: Space.xs,
      ),
      decoration: BoxDecoration(
        color: tokens.subtle,
        border: Border.all(color: tokens.border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          lamp(StatusLevel.strained),
          const SizedBox(height: Space.xs),
          lamp(StatusLevel.busy),
          const SizedBox(height: Space.xs),
          lamp(StatusLevel.calm),
        ],
      ),
    );
  }
}

/// The overview's first line: a traffic light, what is going on in one
/// sentence, and below it what that means or which moment it is about.
/// Always the same height, so a change of state moves nothing below.
class StatusHeadline extends StatelessWidget {
  const StatusHeadline({
    super.key,
    required this.level,
    required this.line,
    required this.full,
    required this.detail,
    this.openLabel,
    this.onOpen,
  });

  final StatusLevel level;

  /// What is going on, with the first causes.
  final String line;

  /// [line] with every cause, for the tooltip and screen readers.
  final String full;

  /// What the level means now, or which moment or span is described.
  final String detail;

  /// Opens the details of the program named first, if it still runs.
  final String? openLabel;
  final VoidCallback? onOpen;

  /// The line's height, the same in every state.
  static const height = 52.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final tokens = AppTokens.of(context);
    final muted = text.bodyMedium?.copyWith(color: tokens.muted);
    return Semantics(
      liveRegion: true,
      container: true,
      child: SizedBox(
        key: const Key('status-headline'),
        height: height,
        child: Row(
          children: [
            const SizedBox(width: Space.xs),
            Semantics(
              container: true,
              label: l10n.statusTrafficLight(l10n.statusLevel(level.name)),
              child: ExcludeSemantics(child: TrafficLight(level: level)),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The whole sentence, also where the line is cut short.
                  Tooltip(
                    message: full,
                    excludeFromSemantics: true,
                    child: Text(
                      line,
                      key: const Key('status-line'),
                      semanticsLabel: full,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final link = onOpen == null
                          ? null
                          : InkWell(
                              key: const Key('status-open-process'),
                              onTap: onOpen,
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                openLabel ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodyMedium?.copyWith(
                                  color: tokens.accent,
                                ),
                              ),
                            );
                      final detailText = Text(
                        detail,
                        key: const Key('status-detail'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted,
                      );
                      // Narrow windows: the way to the program only, so
                      // neither is cut short; the meaning is in the tooltip.
                      if (link != null &&
                          constraints.maxWidth < narrowStatusWidth) {
                        return Tooltip(
                          message: detail,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: link,
                          ),
                        );
                      }
                      return Row(
                        children: [
                          Flexible(child: detailText),
                          if (link != null) ...[
                            Text(' · ', style: muted),
                            Flexible(child: link),
                          ],
                        ],
                      );
                    },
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
