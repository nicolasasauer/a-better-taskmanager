import 'dart:math' as math;

import 'package:file_selector/file_selector.dart' as picker;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/export.dart';
import '../rust/api/monitor.dart';
import 'design.dart';

/// Asks where to save an export; `null` if cancelled.
typedef ExportPathPicker = Future<String?> Function(
  String suggestedName,
  ExportFormat format,
);

Future<String?> pickExportPathWithSystemDialog(
  String suggestedName,
  ExportFormat format,
) async {
  final location = await picker.getSaveLocation(
    suggestedName: suggestedName,
    acceptedTypeGroups: [
      picker.XTypeGroup(
        label: format.name.toUpperCase(),
        extensions: [format.extension],
      ),
    ],
  );
  return location?.path;
}

/// What was exported where.
class ExportResult {
  const ExportResult(this.path, this.rows);
  final String path;
  final int rows;
}

/// Opens the export: the process list or the history, as CSV or JSON. On
/// success, a snack bar says where the file went.
///
/// [processes] gives the process list in display order; [matching] the
/// processes the current search shows (offered when it is a subset).
Future<void> showExportDialog(
  BuildContext context, {
  ExportContent initial = ExportContent.processes,
  List<ProcessSample> Function()? processes,
  List<ProcessSample> Function()? matching,
  Exporter exporter = const RustExporter(),
  ExportPathPicker pickPath = pickExportPathWithSystemDialog,
  DateTime Function() now = DateTime.now,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final result = await showDialog<ExportResult>(
    context: context,
    builder: (context) => ExportDialog(
      initial: initial,
      processes: processes,
      matching: matching,
      exporter: exporter,
      pickPath: pickPath,
      now: now,
    ),
  );
  if (result == null) return;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(l10n.exportDone(result.rows, _fileName(result.path))),
      ),
    );
}

String _fileName(String path) => path.split(RegExp(r'[/\\]')).last;

class ExportDialog extends StatefulWidget {
  const ExportDialog({
    super.key,
    required this.initial,
    required this.exporter,
    required this.pickPath,
    required this.now,
    this.processes,
    this.matching,
  });

  final ExportContent initial;
  final List<ProcessSample> Function()? processes;
  final List<ProcessSample> Function()? matching;
  final Exporter exporter;
  final ExportPathPicker pickPath;
  final DateTime Function() now;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  late ExportContent _content =
      widget.processes == null && widget.initial == ExportContent.processes
      ? ExportContent.systemHistory
      : widget.initial;
  ExportRange _range = ExportRange.hour1;
  ExportFormat _format = ExportFormat.csv;
  bool _onlyMatching = false;
  bool _busy = false;
  String? _error;

  List<ProcessSample> get _all => widget.processes?.call() ?? const [];
  List<ProcessSample>? get _matching {
    final m = widget.matching?.call();
    return m == null || m.length == _all.length ? null : m;
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final now = widget.now();
      DateTime? from;
      if (_content.isHistory) {
        final d = _range.duration;
        from = d != null
            ? now.subtract(d)
            : await widget.exporter.oldest() ?? now;
      }
      final name = exportFileName(_content, _format, now: now, from: from);
      var path = await widget.pickPath(name, _format);
      if (path == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (!path.toLowerCase().endsWith('.${_format.extension}')) {
        path = '$path.${_format.extension}';
      }
      final rows = _content.isHistory
          ? await widget.exporter.history(
              path,
              _format,
              _content,
              from: from!,
              to: now,
            )
          : await widget.exporter.processes(
              path,
              _format,
              _onlyMatching ? (_matching ?? _all) : _all,
            );
      if (mounted) Navigator.of(context).pop(ExportResult(path, rows));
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
    final matching = _matching;

    String rangeLabel(ExportRange r) => switch (r) {
      ExportRange.minutes15 => l10n.exportRangeMinutes(15),
      ExportRange.hour1 => l10n.exportRangeHours(1),
      ExportRange.hours6 => l10n.exportRangeHours(6),
      ExportRange.hours24 => l10n.exportRangeHours(24),
      ExportRange.days7 => l10n.exportRangeDays(7),
      ExportRange.all => l10n.exportRangeAll,
    };

    Widget option(ExportContent c, String title, String subtitle) =>
        RadioListTile<ExportContent>(
          key: Key('export-${c.name}'),
          value: c,
          title: Text(title),
          subtitle: Text(subtitle),
          contentPadding: EdgeInsets.zero,
          dense: true,
        );

    return AlertDialog(
      title: Text(l10n.exportTitle),
      scrollable: true,
      content: SizedBox(
        // The dialog's own margins (2 × 40) and padding (2 × 24) aside.
        width: math.min(460, MediaQuery.sizeOf(context).width - 128),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.exportIntro, style: theme.textTheme.bodyMedium),
            const SizedBox(height: Space.md),
            RadioGroup<ExportContent>(
              groupValue: _content,
              onChanged: (c) {
                if (!_busy && c != null) setState(() => _content = c);
              },
              child: Column(
                children: [
                  if (widget.processes != null)
                    option(
                      ExportContent.processes,
                      l10n.exportProcesses,
                      l10n.exportProcessesHint(_all.length),
                    ),
                  option(
                    ExportContent.systemHistory,
                    l10n.exportSystemHistory,
                    l10n.exportSystemHistoryHint,
                  ),
                  option(
                    ExportContent.processHistory,
                    l10n.exportProcessHistory,
                    l10n.exportProcessHistoryHint,
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            // Both rows keep their place, so nothing below them jumps when
            // the choice above changes; the one that doesn't apply is off.
            Row(
              children: [
                Expanded(child: Text(l10n.exportRange)),
                const SizedBox(width: Space.lg),
                Expanded(
                  flex: 2,
                  child: DropdownButton<ExportRange>(
                    key: const Key('export-range'),
                    isExpanded: true,
                    value: _range,
                    onChanged: _content.isHistory && !_busy
                        ? (r) => setState(() => _range = r ?? _range)
                        : null,
                    items: [
                      for (final r in ExportRange.values)
                        DropdownMenuItem(
                          value: r,
                          child: Text(
                            rangeLabel(r),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (matching != null)
              CheckboxListTile(
                key: const Key('export-only-matching'),
                value: _onlyMatching && _content == ExportContent.processes,
                onChanged: _content == ExportContent.processes && !_busy
                    ? (v) => setState(() => _onlyMatching = v ?? false)
                    : null,
                title: Text(l10n.exportOnlyMatching(matching.length)),
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Expanded(child: Text(l10n.exportFormat)),
                SegmentedButton<ExportFormat>(
                  key: const Key('export-format'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ExportFormat.csv, label: Text('CSV')),
                    ButtonSegment(
                      value: ExportFormat.json,
                      label: Text('JSON'),
                    ),
                  ],
                  selected: {_format},
                  onSelectionChanged: _busy
                      ? null
                      : (s) => setState(() => _format = s.single),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    _format == ExportFormat.csv
                        ? l10n.exportCsvHint
                        : l10n.exportJsonHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      _error!,
                      key: const Key('export-error'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton.icon(
          key: const Key('export-save'),
          onPressed: _busy ? null : _save,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_alt),
          label: Text(l10n.exportSave),
        ),
      ],
    );
  }
}
