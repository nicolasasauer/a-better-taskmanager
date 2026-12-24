import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/network_traffic.dart';
import '../model/own_process.dart';
import '../util/format.dart';
import 'app_theme.dart';
import 'chart_colors.dart';
import 'design.dart';
import 'process_colors.dart';

/// Builds an app's row in a pinned tooltip (opens and highlights it) from
/// its [swatch] and whether it [ended]; see the overview's pinned rows.
typedef PinnedAppRow = Widget Function(
  String name,
  Widget Function(Widget swatch, bool ended),
);

/// The apps' download and upload at one moment, as the network chart's
/// tooltip lists them: the most first, "Other" last, apps idle at that
/// moment left out.
class NetworkAppsDetail extends StatelessWidget {
  const NetworkAppsDetail({
    super.key,
    required this.apps,
    required this.rate,
    this.highlighted,
    this.pinned,
    this.hint,
  });

  final List<AppTraffic> apps;

  /// Formats bytes per second.
  final String Function(double) rate;
  final String? highlighted;

  /// Set once the tooltip is pinned: its apps open and highlight.
  final PinnedAppRow? pinned;

  /// The line under the rows ("click for details"); none where `null`.
  final Widget? hint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = ChartColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colors.textPrimary);
    final muted = small?.copyWith(color: AppTokens.of(context).muted);
    final number = numberStyle(small);
    final zero = rate(0);
    final shown = [
      for (final a in apps)
        if (rate(a.received) != zero || rate(a.sent) != zero) a,
    ];
    Widget row(Widget swatch, String label, TextStyle? style, AppTraffic a) =>
        Row(
          children: [
            swatch,
            const SizedBox(width: Space.iconGap),
            Expanded(
              child: Text(
                label,
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: Space.sm),
            Text('↓ ${rate(a.received)}', style: number, softWrap: false),
            const SizedBox(width: Space.sm),
            // As wide as the widest rate, so the arrows line up.
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 92),
              child: Text(
                '↑ ${rate(a.sent)}',
                style: number,
                textAlign: TextAlign.end,
                softWrap: false,
              ),
            ),
          ],
        );
    return Column(
      key: const Key('chart-tooltip-network-apps'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.networkAppsTooltipTitle, style: muted),
        const SizedBox(height: Space.xxs),
        if (shown.isEmpty) Text(l10n.networkAppsIdle, style: muted),
        for (final a in shown)
          if (a.name == null)
            row(
              _OtherSwatch(color: colors.textSecondary),
              l10n.stackOther,
              muted,
              a,
            )
          else if (pinned case final pinned?)
            pinned(
              a.name!,
              (swatch, ended) => row(
                swatch,
                _label(l10n, a.name!),
                _style(
                  small,
                  a.name!,
                )?.copyWith(color: ended ? muted?.color : null),
                a,
              ),
            )
          else
            row(
              ProcessSwatch(name: a.name!),
              _label(l10n, a.name!),
              _style(small, a.name!),
              a,
            ),
        if (hint != null) ...[const SizedBox(height: Space.xs), hint!],
      ],
    );
  }

  TextStyle? _style(TextStyle? small, String name) =>
      highlighted != null && sameApp(name, highlighted!)
      ? small?.copyWith(fontWeight: FontWeight.w700)
      : small;
}

String _label(AppLocalizations l10n, String name) =>
    isOwnProcess(name) ? l10n.ownProcessName(name) : name;

class _OtherSwatch extends StatelessWidget {
  const _OtherSwatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

/// What the apps received and sent over the span shown, under the network
/// chart: the apps of the chart (the most first), the other apps together,
/// and what all physical adapters carried. Always [rows] app lines high, so the
/// card doesn't change height as apps come and go.
class NetworkTotals extends StatelessWidget {
  const NetworkTotals({
    super.key,
    required this.apps,
    required this.adapters,
    this.withoutVirtual = false,
    this.highlighted,
    this.onHover,
    this.unavailable,
  });

  /// Each app's traffic, the most first, "Other" (a `null` name) last;
  /// see [trafficOf].
  final List<AppTraffic> apps;

  /// What all physical adapters received and sent; `null` where unknown.
  final AppTraffic? adapters;

  /// There are virtual adapters, which [adapters] leaves out.
  final bool withoutVirtual;
  final String? highlighted;
  final ValueChanged<String?>? onHover;

  /// Shown instead of the apps where the traffic per app isn't known
  /// (why, and what would make it known).
  final String? unavailable;

  /// App lines kept, the chart's apps and "Other".
  static const rows = 6;
  static const rowHeight = 18.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final colors = ChartColors.of(context);
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: AppTokens.of(context).muted);
    final small = text.bodySmall?.copyWith(color: colors.textPrimary);
    final number = numberStyle(small);
    String bytes(double b) => formatBytes(b.round(), locale);

    Widget line(
      Widget? swatch,
      String label,
      TextStyle? style,
      AppTraffic a, {
      Key? key,
    }) => SizedBox(
      key: key,
      height: rowHeight,
      child: Row(
        children: [
          SizedBox(width: 12, child: swatch),
          const SizedBox(width: Space.xs),
          Expanded(
            child: Text(
              label,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.sm),
          SizedBox(
            width: 96,
            child: Text(
              bytes(a.received),
              style: number,
              textAlign: TextAlign.end,
            ),
          ),
          SizedBox(
            width: 96,
            child: Text(bytes(a.sent), style: number, textAlign: TextAlign.end),
          ),
        ],
      ),
    );

    final header = SizedBox(
      height: rowHeight,
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.networkTotalsTitle,
              style: muted,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: 96,
            child: Text(
              '↓ ${l10n.networkReceived}',
              style: muted,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: 96,
            child: Text(
              '↑ ${l10n.networkSent}',
              style: muted,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    final unavailable = this.unavailable;
    final adapters = this.adapters;
    return Column(
      key: const Key('network-totals'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (unavailable != null)
          SizedBox(
            height: rowHeight * 2,
            child: Text(
              unavailable,
              key: const Key('network-totals-unavailable'),
              style: muted,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          )
        else
          SizedBox(
            height: rowHeight * rows,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (apps.isEmpty)
                  SizedBox(
                    height: rowHeight,
                    child: Text(l10n.networkAppsIdle, style: muted),
                  ),
                for (final a in apps.take(rows))
                  if (a.name == null)
                    line(
                      _OtherSwatch(color: colors.textSecondary),
                      l10n.stackOther,
                      muted,
                      a,
                    )
                  else
                    MouseRegion(
                      onEnter: (_) => onHover?.call(a.name),
                      onExit: (_) => onHover?.call(null),
                      child: line(
                        ProcessSwatch(name: a.name!),
                        _label(l10n, a.name!),
                        highlighted != null && sameApp(a.name!, highlighted!)
                            ? small?.copyWith(fontWeight: FontWeight.w700)
                            : small,
                        a,
                      ),
                    ),
              ],
            ),
          ),
        Divider(height: 5, thickness: 1, color: colors.grid),
        if (adapters != null)
          Tooltip(
            message: withoutVirtual
                ? '${l10n.networkTotalsAdaptersHint}\n\n'
                      '${l10n.networkVirtualHint}'
                : l10n.networkTotalsAdaptersHint,
            constraints: const BoxConstraints(maxWidth: 320),
            child: line(
              null,
              withoutVirtual
                  ? l10n.networkPhysicalAdapters
                  : l10n.networkAllAdapters,
              small?.copyWith(fontWeight: FontWeight.w600),
              adapters,
              key: const Key('network-totals-adapters'),
            ),
          )
        else
          const SizedBox(height: rowHeight),
      ],
    );
  }
}
