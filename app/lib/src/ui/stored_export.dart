import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/export.dart';
import '../model/history.dart';
import '../model/table_export.dart';
import 'chart_export.dart';
import 'design.dart';

/// What an export of everything stored wrote: the folder and each file
/// with its rows.
class StoredExportResult {
  const StoredExportResult(this.folder, this.files);
  final String folder;
  final List<(String, int)> files;

  int get rows => files.fold(0, (n, f) => n + f.$2);
}

/// Writes everything the history holds into [folder], one file per table:
/// the system history, the process history, the devices (drives, network
/// adapters, GPU engines, sensors) and the events, each from the oldest
/// stored moment to [now].
Future<StoredExportResult> exportAllStored(
  String folder,
  ExportFormat format, {
  required HistoryService history,
  required Exporter exporter,
  required DateTime now,
}) async {
  final from = await exporter.oldest() ?? now;
  final fromMs = from.millisecondsSinceEpoch;
  final toMs = now.millisecondsSinceEpoch;
  final sep = folder.contains('\\') && !folder.contains('/') ? '\\' : '/';
  String pathOf(String name) =>
      folder.endsWith(sep) ? '$folder$name' : '$folder$sep$name';

  final files = <(String, int)>[];
  for (final content in [
    ExportContent.systemHistory,
    ExportContent.processHistory,
  ]) {
    final name = exportFileName(content, format, now: now, from: from);
    final rows = await exporter.history(
      pathOf(name),
      format,
      content,
      from: from,
      to: now,
    );
    files.add((name, rows));
  }
  // One span per stored sample, at most one a second (as the core's
  // system history export).
  final spans = ((toMs - fromMs) ~/ 1000).clamp(1, 86400);
  final tables = [
    ExportTable.ofDevices(
      await history.devices(fromMs, toMs, spans),
      fromMs: fromMs,
      toMs: toMs,
      exportedAtMs: toMs,
    ),
    ExportTable.ofEvents(
      await history.events(fromMs, toMs),
      fromMs: fromMs,
      toMs: toMs,
      exportedAtMs: toMs,
    ),
  ];
  for (final table in tables) {
    final name = exportRangeFileName(
      table.kind.replaceAll('_', '-'),
      format,
      from: from,
      to: now,
    );
    files.add((name, await table.write(pathOf(name), format)));
  }
  return StoredExportResult(folder, files);
}

/// Asks for the format and a folder, then exports everything stored (see
/// [exportAllStored]); a snack bar says where the files went.
Future<void> showStoredExportDialog(
  BuildContext context, {
  required HistoryService history,
  Exporter exporter = const RustExporter(),
  ExportFolderPicker pickFolder = pickExportFolderWithSystemDialog,
  DateTime Function() now = DateTime.now,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final result = await showDialog<StoredExportResult>(
    context: context,
    builder: (context) => StoredExportDialog(
      history: history,
      exporter: exporter,
      pickFolder: pickFolder,
      now: now,
    ),
  );
  if (result == null) return;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          l10n.storedExportDone(
            result.files.length,
            result.rows,
            result.folder,
          ),
        ),
      ),
    );
}

class StoredExportDialog extends StatefulWidget {
  const StoredExportDialog({
    super.key,
    required this.history,
    required this.exporter,
    required this.pickFolder,
    required this.now,
  });

  final HistoryService history;
  final Exporter exporter;
  final ExportFolderPicker pickFolder;
  final DateTime Function() now;

  @override
  State<StoredExportDialog> createState() => _StoredExportDialogState();
}

class _StoredExportDialogState extends State<StoredExportDialog> {
  ExportFormat _format = ExportFormat.csv;
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final folder = await widget.pickFolder();
      if (folder == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final result = await exportAllStored(
        folder,
        _format,
        history: widget.history,
        exporter: widget.exporter,
        now: widget.now(),
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.exportFailed('$e');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget file(String name, String hint) => Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.description_outlined,
              size: 16,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: theme.textTheme.bodyMedium),
                Text(
                  hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return ExportDialogFrame(
      title: l10n.storedExportTitle,
      intro: l10n.storedExportIntro,
      details: Column(
        key: const Key('stored-export-files'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          file(l10n.exportSystemHistory, l10n.exportSystemHistoryHint),
          file(l10n.exportProcessHistory, l10n.exportProcessHistoryHint),
          file(l10n.storedExportDevices, l10n.storedExportDevicesHint),
          file(l10n.storedExportEvents, l10n.storedExportEventsHint),
        ],
      ),
      format: _format,
      onFormat: (f) => setState(() => _format = f),
      busy: _busy,
      error: _error,
      saveKey: const Key('stored-export-save'),
      onSave: _save,
    );
  }
}
