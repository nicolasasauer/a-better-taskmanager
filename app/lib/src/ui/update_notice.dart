import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/process_actions.dart';
import '../model/update_check.dart';
import 'design.dart';

/// A small button in the header (wide windows) or an icon with a dot in the
/// app bar (narrow ones) while a newer release exists; nothing at all
/// otherwise. It opens [showUpdateDialog].
class UpdateNotice extends StatelessWidget {
  const UpdateNotice({
    super.key,
    required this.checker,
    required this.actions,
    this.compact = false,
  });

  final UpdateChecker checker;
  final ProcessActions actions;

  /// Only the icon, for the narrow app bar.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: checker,
      builder: (context, _) {
        final release = checker.available;
        if (release == null) return const SizedBox.shrink();
        final l10n = AppLocalizations.of(context);
        final scheme = Theme.of(context).colorScheme;
        void open() => showUpdateDialog(
          context,
          checker: checker,
          release: release,
          actions: actions,
        );
        if (compact) {
          return IconButton(
            key: const Key('update-notice'),
            tooltip: l10n.updateAvailableTooltip,
            icon: Badge(
              backgroundColor: scheme.primary,
              smallSize: 8,
              child: const Icon(Icons.system_update_alt),
            ),
            onPressed: open,
          );
        }
        return Padding(
          padding: const EdgeInsets.only(right: Space.xs),
          child: Tooltip(
            message: l10n.updateAvailableTooltip,
            child: FilledButton.tonalIcon(
              key: const Key('update-notice'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
              ),
              icon: const Icon(Icons.system_update_alt, size: 18),
              label: Text(l10n.updateAvailableChip(release.version)),
              onPressed: open,
            ),
          ),
        );
      },
    );
  }
}

/// What the new release brings, with the way to it: "Open download page"
/// (the release on GitHub, in the browser), "Later" (the notice stays) and
/// "Skip this version" (the notice goes until a newer one comes out).
Future<void> showUpdateDialog(
  BuildContext context, {
  required UpdateChecker checker,
  required Release release,
  required ProcessActions actions,
}) => showDialog<void>(
  context: context,
  builder: (context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final notes = plainReleaseNotes(release.notes);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AlertDialog(
      key: const Key('update-dialog'),
      icon: const Icon(Icons.system_update_alt),
      title: Text(l10n.updateDialogTitle(release.version)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (checker.current case final current?)
              Text(l10n.updateDialogCurrent(current), style: secondary),
            const SizedBox(height: Space.lg),
            Text(l10n.updateDialogNotes, style: theme.textTheme.titleSmall),
            const SizedBox(height: Space.xs),
            // Long notes scroll inside the dialog; the buttons stay put.
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: Radii.medium,
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(Space.md),
                      child: SelectableText(
                        notes.isEmpty ? l10n.updateDialogNoNotes : notes,
                        key: const Key('update-notes'),
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actionsOverflowButtonSpacing: Space.xs,
      actions: [
        TextButton(
          key: const Key('update-skip'),
          onPressed: () {
            checker.skip(release);
            Navigator.pop(context);
          },
          child: Text(l10n.updateSkip),
        ),
        TextButton(
          key: const Key('update-later'),
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.updateLater),
        ),
        FilledButton.icon(
          key: const Key('update-open'),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: Text(l10n.updateOpen),
          onPressed: () {
            if (isReleaseUrl(release.url)) actions.openUrl(release.url);
            Navigator.pop(context);
          },
        ),
      ],
    );
  },
);
