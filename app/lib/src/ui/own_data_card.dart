import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/history.dart';
import '../model/own_data.dart';
import '../util/format.dart';
import 'design.dart';

/// What Glasstask itself keeps on this computer, by kind, with a way to
/// open the folder and to delete the history.
class OwnDataCard extends StatefulWidget {
  const OwnDataCard({
    super.key,
    required this.history,
    required this.onReveal,
    this.onCleared,
    this.sizesOf = ownDataSizes,
  });

  final HistoryService history;

  /// Shows a folder in the file manager.
  final ValueChanged<String> onReveal;

  /// After the history was deleted (the storage history went with it).
  final VoidCallback? onCleared;

  /// Adds up a folder (tests replace it).
  final Future<OwnDataSizes> Function(String directory) sizesOf;

  @override
  State<OwnDataCard> createState() => _OwnDataCardState();
}

class _OwnDataCardState extends State<OwnDataCard> {
  OwnDataSizes? _sizes;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    final dir = widget.history.directory;
    if (dir == null) return;
    final sizes = await widget.sizesOf(dir);
    if (mounted) setState(() => _sizes = sizes);
  }

  Future<void> _clear() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.ownDataClearTitle),
        content: Text(l10n.ownDataClearBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('own-data-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.ownDataClearConfirm),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _clearing = true);
    await widget.history.clear();
    await _measure();
    if (!mounted) return;
    setState(() => _clearing = false);
    widget.onCleared?.call();
    messenger.showSnackBar(SnackBar(content: Text(l10n.ownDataCleared)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final muted = text.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sizes = _sizes;
    final dir = widget.history.directory;
    String size(int bytes) => formatBytes(bytes, locale);

    Widget row(String label, int? bytes, Key key) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: Space.xxs),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          // Reserved width, so the numbers don't jump while measuring.
          SizedBox(
            width: 96,
            child: Text(
              bytes == null ? '…' : size(bytes),
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );

    return Card(
      key: const Key('own-data'),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l10n.ownDataTitle, style: text.titleSmall),
                ),
                Text(
                  sizes == null ? '…' : size(sizes.total),
                  key: const Key('own-data-total'),
                  style: text.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            row(
              l10n.ownDataHistory,
              sizes?.history,
              const Key('own-data-history'),
            ),
            row(
              l10n.ownDataStorageHistory,
              sizes?.storageHistory,
              const Key('own-data-storage'),
            ),
            row(l10n.ownDataOther, sizes?.other, const Key('own-data-other')),
            const SizedBox(height: Space.sm),
            Text(l10n.ownDataNote, style: muted),
            const SizedBox(height: Space.sm),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                if (dir != null)
                  OutlinedButton.icon(
                    key: const Key('own-data-open'),
                    onPressed: () => widget.onReveal(dir),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: Text(l10n.ownDataOpen),
                  ),
                OutlinedButton.icon(
                  key: const Key('own-data-clear'),
                  onPressed: _clearing || widget.history.error != null
                      ? null
                      : _clear,
                  icon: _clearing
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.delete_outline),
                  label: Text(l10n.ownDataClear),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
