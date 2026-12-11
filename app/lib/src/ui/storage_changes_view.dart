import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'design.dart';

/// Changes below this are not listed (the Rust side filters the same).
const storageMinChangeBytes = 32 << 20;

/// What grew (or shrank) in the analysed folder since its previous
/// analysis: the folders that explain the change, caches marked.
class StorageChangesView extends StatefulWidget {
  const StorageChangesView({
    super.key,
    required this.source,
    required this.generation,
    required this.onReveal,
  });

  final StorageSource source;
  final int generation;
  final ValueChanged<String> onReveal;

  @override
  State<StorageChangesView> createState() => _StorageChangesViewState();
}

class _StorageChangesViewState extends State<StorageChangesView> {
  late final Future<StorageChangesInfo?> _changes = widget.source.changes(
    widget.generation,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String bytes(int b) => formatBytes(b, locale);
    String signed(int b) => b < 0 ? '−${bytes(-b)}' : '+${bytes(b)}';

    return FutureBuilder<StorageChangesInfo?>(
      future: _changes,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(Space.xl),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final info = snapshot.data;
        Widget note(IconData icon, String text, Key key) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: Space.sm),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );
        final privacy = Padding(
          padding: const EdgeInsets.only(top: Space.md),
          child: Text(l10n.storageChangesPrivacy, style: secondary),
        );
        if (info == null) {
          return note(
            Icons.history_toggle_off,
            l10n.storageChangesUnavailable,
            const Key('storage-changes-unavailable'),
          );
        }
        final beforeMs = info.beforeMs;
        if (beforeMs == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              note(
                Icons.history,
                l10n.storageChangesFirst,
                const Key('storage-changes-first'),
              ),
              privacy,
            ],
          );
        }
        final date = DateFormat.yMMMd(locale)
            .add_Hm()
            .format(DateTime.fromMillisecondsSinceEpoch(beforeMs));
        final changes = info.changes;
        final largest = changes.fold<int>(
          1,
          (m, c) => c.delta.abs() > m ? c.delta.abs() : m,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageChangesSince(
                date,
                signed(info.afterTotal - info.beforeTotal),
              ),
              key: const Key('storage-changes-summary'),
              style: theme.textTheme.titleSmall,
            ),
            Text(
              l10n.storageChangesTotals(
                bytes(info.beforeTotal),
                bytes(info.afterTotal),
              ),
              style: secondary,
            ),
            const SizedBox(height: Space.sm),
            if (changes.isEmpty)
              note(
                Icons.check_circle_outline,
                l10n.storageChangesNone(bytes(storageMinChangeBytes)),
                const Key('storage-changes-none'),
              ),
            for (final c in changes)
              StorageChangeRow(
                key: Key('storage-change-${c.path}'),
                change: c,
                deltaText: signed(c.delta),
                share: c.delta.abs() / largest,
                onReveal: c.after == null
                    ? null
                    : () => widget.onReveal(c.path),
              ),
            privacy,
          ],
        );
      },
    );
  }
}

/// A folder that grew or shrank: name, change as a bar, path and tags.
class StorageChangeRow extends StatelessWidget {
  const StorageChangeRow({
    super.key,
    required this.change,
    required this.deltaText,
    required this.share,
    this.onReveal,
    this.onTap,
    this.expanded = false,
  });

  final StorageChangeInfo change;
  final String deltaText;

  /// 0–1, relative to the largest change.
  final double share;
  final VoidCallback? onReveal;

  /// Shows or hides the folder's history; the row shows which.
  final VoidCallback? onTap;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final grew = change.delta >= 0;
    final parts = change.path.split(RegExp(r'[/\\]'))
      ..removeWhere((p) => p.isEmpty);
    final name = parts.isEmpty ? change.path : parts.last;

    Widget tag(String text, {String? tooltip}) {
      final chip = Container(
        margin: const EdgeInsetsDirectional.only(end: Space.iconGap),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.iconGap,
          vertical: 1,
        ),
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: Radii.medium,
        ),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSecondaryContainer,
          ),
        ),
      );
      return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
    }

    final row = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: Space.iconGap,
        horizontal: Space.xs,
      ),
      child: Row(
        children: [
          // Direction as an icon too, not by colour alone.
          Icon(
            grew ? Icons.trending_up : Icons.trending_down,
            color: grew ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Text(
                      deltaText,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.xs),
                ClipRRect(
                  borderRadius: Radii.small,
                  child: LinearProgressIndicator(
                    value: share.clamp(0, 1),
                    minHeight: 4,
                    color: grew ? scheme.primary : scheme.outline,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: Space.xxs),
                Row(
                  children: [
                    if (change.before == null) tag(l10n.storageChangeNew),
                    if (change.after == null) tag(l10n.storageChangeGone),
                    if (change.isCache)
                      tag(
                        l10n.storageChangeCache,
                        tooltip: l10n.storageChangeCacheHint,
                      ),
                    Expanded(
                      child: Text(
                        change.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            width: 48,
            child: onReveal == null
                ? null
                : IconButton(
                    tooltip: l10n.storageOpenFolder,
                    onPressed: onReveal,
                    icon: const Icon(Icons.folder_open_outlined),
                  ),
          ),
        ],
      ),
    );
    final tap = onTap;
    if (tap == null) return row;
    return InkWell(
      onTap: tap,
      borderRadius: Radii.medium,
      child: Row(
        children: [
          Expanded(child: row),
          Icon(
            expanded ? Icons.expand_less : Icons.expand_more,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
