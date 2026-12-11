import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'design.dart';

/// Cleanup suggestions for a finished storage scan: what each item is, why
/// it's safe to remove, and what happens afterwards (concept 2.2.1).
/// Nothing is removed without a confirmed click, and only to the recycle bin.
class CleanupView extends StatefulWidget {
  const CleanupView({
    super.key,
    required this.source,
    required this.generation,
    required this.onReveal,
  });

  final StorageSource source;
  final int generation;

  /// Opens a folder in the file manager.
  final ValueChanged<String> onReveal;

  @override
  State<CleanupView> createState() => _CleanupViewState();
}

class _CleanupViewState extends State<CleanupView> {
  List<CleanupItem>? _items;
  bool _outdated = false;
  final _pending = <int>{};
  final _outcomes = <int, CleanOutcome>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await widget.source.cleanup(widget.generation);
    if (!mounted) return;
    setState(() {
      _items = items ?? const [];
      _outdated = items == null;
    });
  }

  Future<void> _clean(CleanupItem item, String title) async {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final size = formatBytes(item.size, locale);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('cleanup-confirm'),
        title: Text(
          item.permanent ? l10n.cleanupConfirmEmpty : l10n.cleanupConfirmMove,
        ),
        content: Text(
          item.permanent
              ? l10n.cleanupConfirmEmptyBody(size)
              : l10n.cleanupConfirmMoveBody(title, size),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('cleanup-confirm-ok'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(item.permanent ? l10n.cleanupEmpty : l10n.cleanupMove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _pending.add(item.index));
    final outcome = await widget.source.clean(widget.generation, item.index);
    if (!mounted) return;
    setState(() {
      _pending.remove(item.index);
      _outcomes[item.index] = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final items = _items;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (items == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Space.sm),
        child: LinearProgressIndicator(),
      );
    }
    final total = items.fold<int>(0, (sum, i) => sum + i.size);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.cleanupIntro, style: secondary),
        const SizedBox(height: Space.sm),
        if (_outdated)
          Text(l10n.cleanupOutdated, key: const Key('cleanup-outdated'))
        else if (items.isEmpty)
          Text(l10n.cleanupNothing, key: const Key('cleanup-nothing'))
        else ...[
          Text(
            l10n.cleanupTotal(formatBytes(total, locale)),
            key: const Key('cleanup-total'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: Space.sm),
          for (final item in items)
            _CleanupCard(
              item: item,
              pending: _pending.contains(item.index),
              outcome: _outcomes[item.index],
              onClean: (title) => _clean(item, title),
              onReveal: () => widget.onReveal(item.path),
            ),
        ],
      ],
    );
  }
}

class _CleanupCard extends StatelessWidget {
  const _CleanupCard({
    required this.item,
    required this.pending,
    required this.outcome,
    required this.onClean,
    required this.onReveal,
  });

  final VoidCallback onReveal;

  final CleanupItem item;
  final bool pending;
  final CleanOutcome? outcome;
  final void Function(String title) onClean;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final (icon, title, what, after) = _texts(l10n, item);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final done =
        outcome != null &&
        (outcome!.status == CleanStatus.done ||
            outcome!.status == CleanStatus.gone);
    final result = outcome == null ? null : _outcomeText(l10n, item, outcome!);

    return Card(
      key: Key('cleanup-${item.index}'),
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                const SizedBox(width: Space.md),
                Text(
                  formatBytes(item.size, locale),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 36,
                top: Space.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: l10n.storageOpenFolder,
                    child: InkWell(
                      key: Key('cleanup-reveal-${item.index}'),
                      borderRadius: Radii.small,
                      onTap: onReveal,
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: Space.xs),
                          Icon(
                            Icons.folder_open_outlined,
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(what),
                  Text(after, style: secondary),
                  const SizedBox(height: Space.sm),
                  // The button keeps its place; the result replaces it.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: result != null
                        ? Row(
                            children: [
                              Icon(
                                done ? Icons.check_circle : Icons.info_outline,
                                size: 20,
                                color: done
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.error,
                              ),
                              const SizedBox(width: Space.sm),
                              Expanded(
                                child: Text(
                                  result,
                                  key: Key('cleanup-result-${item.index}'),
                                ),
                              ),
                            ],
                          )
                        : item.needsAdmin
                        ? Row(
                            children: [
                              Icon(
                                Icons.lock_outline,
                                size: 20,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: Space.sm),
                              Expanded(
                                child: Text(
                                  l10n.cleanupNeedsAdmin,
                                  style: secondary,
                                ),
                              ),
                            ],
                          )
                        : Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: OutlinedButton.icon(
                              key: Key('cleanup-clean-${item.index}'),
                              onPressed: pending ? null : () => onClean(title),
                              icon: pending
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      item.permanent
                                          ? Icons.delete_forever_outlined
                                          : Icons.delete_outline,
                                    ),
                              label: Text(
                                item.permanent
                                    ? l10n.cleanupEmpty
                                    : l10n.cleanupMove,
                              ),
                            ),
                          ),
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

(IconData, String, String, String) _texts(
  AppLocalizations l10n,
  CleanupItem item,
) => switch (item.kind) {
  CleanupKindInfo.browserCache => (
    Icons.public,
    l10n.cleanupBrowserCache(item.name),
    l10n.cleanupBrowserCacheWhat,
    l10n.cleanupBrowserCacheAfter,
  ),
  CleanupKindInfo.thumbnails => (
    Icons.photo_library_outlined,
    l10n.cleanupThumbnails,
    l10n.cleanupThumbnailsWhat,
    l10n.cleanupThumbnailsAfter,
  ),
  CleanupKindInfo.packageCache => (
    Icons.inventory_2_outlined,
    l10n.cleanupPackageCache(item.name),
    l10n.cleanupPackageCacheWhat,
    l10n.cleanupPackageCacheAfter,
  ),
  CleanupKindInfo.temp => (
    Icons.hourglass_empty,
    l10n.cleanupTemp,
    l10n.cleanupTempWhat,
    l10n.cleanupTempAfter,
  ),
  CleanupKindInfo.crashDumps => (
    Icons.bug_report_outlined,
    l10n.cleanupCrashDumps,
    l10n.cleanupCrashDumpsWhat,
    l10n.cleanupCrashDumpsAfter,
  ),
  CleanupKindInfo.windowsUpdate => (
    Icons.system_update_alt,
    l10n.cleanupWindowsUpdate,
    l10n.cleanupWindowsUpdateWhat,
    l10n.cleanupWindowsUpdateAfter,
  ),
  CleanupKindInfo.recycleBin => (
    Icons.delete_outline,
    l10n.cleanupRecycleBin,
    l10n.cleanupRecycleBinWhat,
    l10n.cleanupRecycleBinAfter,
  ),
  CleanupKindInfo.buildFolder => (
    Icons.construction,
    l10n.cleanupBuildFolder(item.name),
    l10n.cleanupBuildFolderWhat(_baseName(item.path), item.untouchedDays ?? 0),
    l10n.cleanupBuildFolderAfter,
  ),
};

String _outcomeText(AppLocalizations l10n, CleanupItem item, CleanOutcome o) =>
    switch (o.status) {
      CleanStatus.done =>
        item.permanent ? l10n.cleanupEmptied : l10n.cleanupDone,
      CleanStatus.partly => l10n.cleanupPartly(o.moved, o.failed),
      CleanStatus.gone => l10n.cleanupGone,
      CleanStatus.accessDenied => l10n.cleanupDenied,
      CleanStatus.outdated => l10n.cleanupOutdated,
      CleanStatus.failed => l10n.cleanupFailed,
    };

String _baseName(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? path : path.substring(i + 1);
}
