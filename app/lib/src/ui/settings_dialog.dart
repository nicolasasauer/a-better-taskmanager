import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/autostart.dart';
import '../model/export.dart';
import '../model/history.dart';
import '../model/mcp.dart';
import '../util/format.dart';
import 'chart_export.dart'
    show ExportFolderPicker, pickExportFolderWithSystemDialog;
import 'live_area_chart.dart';
import 'mcp_dialog.dart';
import 'design.dart';
import 'stored_export.dart';

/// Opens the settings; returns the chosen history retention, or `null` if
/// nothing was changed.
Future<HistoryRetention?> showSettingsDialog(
  BuildContext context, {
  required HistoryRetention current,
  required HistoryService history,
  ThemeMode? themeMode,
  ValueChanged<ThemeMode>? onThemeMode,
  ChartLineStyle? lineStyle,
  ValueChanged<ChartLineStyle>? onLineStyle,
  McpSource? mcp,
  bool? updateCheck,
  ValueChanged<bool>? onUpdateCheck,
  AutostartSource? autostart,
}) => showDialog<HistoryRetention>(
  context: context,
  builder: (context) => SettingsDialog(
    current: current,
    history: history,
    themeMode: themeMode,
    onThemeMode: onThemeMode,
    lineStyle: lineStyle,
    onLineStyle: onLineStyle,
    mcp: mcp,
    updateCheck: updateCheck,
    onUpdateCheck: onUpdateCheck,
    autostart: autostart,
  ),
);

/// A duration as it is offered in the settings, e.g. "1 hour", "7 days".
String retentionLabel(AppLocalizations l10n, Duration d) {
  if (d.inDays >= 1 && d.inHours % 24 == 0) return l10n.durationDays(d.inDays);
  if (d.inHours >= 1 && d.inMinutes % 60 == 0) {
    return l10n.durationHours(d.inHours);
  }
  return l10n.durationMinutes(d.inMinutes);
}

/// Settings: how long the local history is kept, with the disk space each
/// choice needs, so the cost of a longer history is visible before saving.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.current,
    required this.history,
    this.exporter = const RustExporter(),
    this.pickExportFolder = pickExportFolderWithSystemDialog,
    this.themeMode,
    this.onThemeMode,
    this.lineStyle,
    this.onLineStyle,
    this.mcp,
    this.updateCheck,
    this.onUpdateCheck,
    this.autostart,
  });

  final HistoryRetention current;
  final HistoryService history;

  /// Writes the exports of everything stored, into the folder picked.
  final Exporter exporter;
  final ExportFolderPicker pickExportFolder;

  /// The appearance; shown (and applied right away) when [onThemeMode] is
  /// given.
  final ThemeMode? themeMode;
  final ValueChanged<ThemeMode>? onThemeMode;

  /// How chart lines join their points; shown (and applied right away)
  /// when [onLineStyle] is given.
  final ChartLineStyle? lineStyle;
  final ValueChanged<ChartLineStyle>? onLineStyle;

  /// The MCP server's settings; the section is shown when given (desktop).
  final McpSource? mcp;

  /// Whether the app looks for new versions; the switch is shown (and
  /// applied right away) when both this and [onUpdateCheck] are given.
  final bool? updateCheck;
  final ValueChanged<bool>? onUpdateCheck;

  /// Whether the app starts at sign-in; the switch is shown when given and
  /// the system supports it (Windows, Linux).
  final AutostartSource? autostart;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late HistoryRetention _draft = widget.current;
  late ThemeMode _theme = widget.themeMode ?? ThemeMode.system;
  late ChartLineStyle _line = widget.lineStyle ?? ChartLineStyle.smooth;
  late McpSettingsInfo? _mcp = widget.mcp?.load();
  late bool? _updateCheck = widget.updateCheck;

  /// `null` while it is being read.
  AutostartStatus? _autostart;
  bool _autostartBusy = false;
  String? _autostartError;

  /// Reads the state again when the app is back in front: the user may
  /// have switched it in the system's settings meanwhile.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: _loadAutostart,
  );

  /// Space used now; `null` while it is being measured.
  int? _size;
  bool _measuring = true;

  @override
  void initState() {
    super.initState();
    _measure();
    if (widget.autostart != null) {
      _lifecycle;
      _loadAutostart();
    }
  }

  @override
  void dispose() {
    if (widget.autostart != null) _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _loadAutostart() async {
    final source = widget.autostart;
    if (source == null || _autostartBusy) return;
    try {
      final status = await source.status();
      if (mounted) setState(() => _autostart = status);
    } catch (e) {
      debugPrint('Autostart: $e');
      if (mounted) setState(() => _autostart = AutostartStatus.unsupported);
    }
  }

  Future<void> _setAutostart(bool enabled) async {
    final source = widget.autostart!;
    setState(() {
      _autostartBusy = true;
      _autostartError = null;
      // The switch moves at once; it moves back if that fails.
      _autostart = enabled ? AutostartStatus.enabled : AutostartStatus.disabled;
    });
    AutostartStatus? status;
    String? error;
    try {
      status = await source.setEnabled(enabled);
    } catch (e) {
      error = e.toString();
      status = await source.status().catchError((_) => _autostart!);
    }
    if (!mounted) return;
    setState(() {
      _autostartBusy = false;
      _autostart = status;
      _autostartError = error;
    });
  }

  Future<void> _measure() async {
    setState(() => _measuring = true);
    final size = await widget.history.sizeBytes();
    if (mounted) {
      setState(() {
        _size = size;
        _measuring = false;
      });
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: Text(l10n.historyDeleteTitle),
        content: Text(l10n.historyDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('history-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.historyDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.history.clear();
    if (mounted) await _measure();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String size(int bytes) => formatBytes(bytes, locale, decimals: 0);
    final estimate = widget.history.estimateBytes(_draft);
    final now = widget.history.estimateBytes(widget.current);
    final delta = estimate - now;
    // Below 1 MB a difference is noise next to the estimate's accuracy.
    final change = delta.abs() < (1 << 20)
        ? l10n.historyEstimateSame
        : delta > 0
        ? l10n.historyEstimateMore(size(delta))
        : l10n.historyEstimateLess(size(-delta));
    final unavailable = widget.history.error;

    Widget choice({
      required Key key,
      required String label,
      required String help,
      required List<Duration> options,
      required Duration value,
      required Duration recommended,
      required HistoryRetention Function(Duration) apply,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<Duration>(
          key: key,
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            helperText: help,
            helperMaxLines: 2,
          ),
          // The closed field shows the duration only; the open list adds
          // the total size each choice would need.
          selectedItemBuilder: (context) => [
            for (final option in options)
              Text(
                option == recommended
                    ? l10n.historyOptionRecommended(
                        retentionLabel(l10n, option),
                      )
                    : retentionLabel(l10n, option),
                overflow: TextOverflow.ellipsis,
              ),
          ],
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        option == recommended
                            ? l10n.historyOptionRecommended(
                                retentionLabel(l10n, option),
                              )
                            : retentionLabel(l10n, option),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: Space.lg),
                    Text(
                      l10n.historyOptionSize(
                        size(widget.history.estimateBytes(apply(option))),
                      ),
                      style: secondary,
                    ),
                  ],
                ),
              ),
          ],
          onChanged: (d) {
            if (d != null) setState(() => _draft = apply(d));
          },
        ),
      ],
    );

    return AlertDialog(
      title: Text(l10n.settingsTitle),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onThemeMode case final setTheme?) ...[
              Text(l10n.appearanceTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: Space.sm),
              // Icons only where the labels still fit beside them (the
              // dialog measures its content, so no LayoutBuilder here).
              Builder(
                builder: (context) {
                  final icons = MediaQuery.sizeOf(context).width >= 420;
                  return SegmentedToggle<ThemeMode>(
                    key: const Key('theme-mode'),
                    options: [
                      for (final (mode, icon, label) in [
                        (
                          ThemeMode.system,
                          Icons.brightness_auto_outlined,
                          l10n.themeSystem,
                        ),
                        (
                          ThemeMode.light,
                          Icons.light_mode_outlined,
                          l10n.themeLight,
                        ),
                        (
                          ThemeMode.dark,
                          Icons.dark_mode_outlined,
                          l10n.themeDark,
                        ),
                      ])
                        ToggleOption(mode, label, icon: icons ? icon : null),
                    ],
                    selected: _theme,
                    onChanged: (v) {
                      setState(() => _theme = v);
                      setTheme(v);
                    },
                  );
                },
              ),
              const SizedBox(height: Space.xs),
              Text(l10n.appearanceHint, style: secondary),
              const SizedBox(height: Space.xl),
            ],
            if (widget.onLineStyle case final setLine?) ...[
              Text(l10n.chartLinesTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: Space.sm),
              SegmentedToggle<ChartLineStyle>(
                key: const Key('line-style'),
                options: [
                  for (final (style, label) in [
                    (ChartLineStyle.smooth, l10n.chartLineSmooth),
                    (ChartLineStyle.straight, l10n.chartLineStraight),
                    (ChartLineStyle.step, l10n.chartLineStep),
                  ])
                    ToggleOption(
                      style,
                      label,
                      // The symbols only where the words still fit beside
                      // them (design review H2).
                      leading: MediaQuery.sizeOf(context).width < 480
                          ? null
                          : CustomPaint(
                              size: const Size(22, 14),
                              painter: _LineStyleIcon(
                                style,
                                theme.colorScheme.onSurface,
                              ),
                            ),
                    ),
                ],
                selected: _line,
                onChanged: (v) {
                  setState(() => _line = v);
                  setLine(v);
                },
              ),
              const SizedBox(height: Space.xs),
              Text(l10n.chartLinesHint, style: secondary),
              const SizedBox(height: Space.xl),
            ],
            Text(l10n.historyTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: Space.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.iconGap),
                Expanded(child: Text(l10n.historyLocalHint, style: secondary)),
              ],
            ),
            const SizedBox(height: Space.lg),
            choice(
              key: const Key('history-full'),
              label: l10n.historyFullLabel,
              help: l10n.historyFullHelp,
              options: HistoryRetention.fullOptions,
              value: _draft.full,
              recommended: HistoryRetention.recommended.full,
              apply: (d) => HistoryRetention(d, _draft.downsampled),
            ),
            const SizedBox(height: Space.md),
            choice(
              key: const Key('history-downsampled'),
              label: l10n.historyDownsampledLabel,
              help: l10n.historyDownsampledHelp,
              options: HistoryRetention.downsampledOptions,
              value: _draft.downsampled,
              recommended: HistoryRetention.recommended.downsampled,
              apply: (d) => HistoryRetention(_draft.full, d),
            ),
            const SizedBox(height: Space.lg),
            // The estimate, and what the change costs or saves.
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: Radii.medium,
              ),
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Row(
                  children: [
                    Icon(
                      Icons.storage,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.historyEstimate(size(estimate)),
                            key: const Key('history-estimate'),
                            style: theme.textTheme.bodyLarge,
                          ),
                          Text(
                            change,
                            key: const Key('history-estimate-change'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: delta.abs() < (1 << 20)
                                  ? null
                                  : FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.iconGap),
            Text(l10n.historyEstimateHint, style: secondary),
            const SizedBox(height: Space.lg),
            // Below each other, so long translations never squeeze the button.
            if (unavailable != null)
              Text(
                l10n.historyUnavailable(unavailable),
                key: const Key('history-size'),
                style: secondary,
              )
            else
              Text(
                _measuring
                    ? l10n.historyCurrentSizeLoading
                    : l10n.historyCurrentSize(formatBytes(_size ?? 0, locale)),
                key: const Key('history-size'),
                style: secondary,
              ),
            // Side by side where they fit, else below each other, so a long
            // translation never squeezes a button.
            Wrap(
              children: [
                TextButton.icon(
                  key: const Key('history-export'),
                  onPressed: unavailable == null
                      ? () => showStoredExportDialog(
                          context,
                          history: widget.history,
                          exporter: widget.exporter,
                          pickFolder: widget.pickExportFolder,
                        )
                      : null,
                  icon: const Icon(Icons.file_download_outlined),
                  label: Text(l10n.storedExportButton),
                ),
                TextButton.icon(
                  key: const Key('history-delete'),
                  onPressed: unavailable == null ? _delete : null,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(l10n.historyDelete),
                ),
              ],
            ),
            if ((widget.autostart, _autostart)
                case (final source?, final status)
                when status != AutostartStatus.unsupported) ...[
              const SizedBox(height: Space.lg),
              Text(l10n.autostartTitle, style: theme.textTheme.titleMedium),
              SwitchListTile(
                key: const Key('settings-autostart'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  l10n.autostartLabel(
                    defaultTargetPlatform == TargetPlatform.windows
                        ? 'windows'
                        : 'other',
                  ),
                ),
                subtitle: Text(
                  switch ((status, _autostartError)) {
                    (_, final error?) => l10n.autostartFailed(error),
                    (AutostartStatus.disabledInSystemSettings, _) =>
                      l10n.autostartBlockedHint,
                    (
                      AutostartStatus.enabledByPolicy ||
                          AutostartStatus.disabledByPolicy,
                      _,
                    ) =>
                      l10n.autostartPolicyHint,
                    _ => l10n.autostartHint,
                  },
                  key: const Key('settings-autostart-hint'),
                  style: _autostartError == null
                      ? secondary
                      : secondary?.copyWith(color: theme.colorScheme.error),
                ),
                value:
                    status == AutostartStatus.enabled ||
                    status == AutostartStatus.enabledByPolicy,
                // Off while it is read or changed, and where only the
                // system's settings or a policy can change it.
                onChanged:
                    _autostartBusy ||
                        switch (status) {
                          AutostartStatus.enabled ||
                          AutostartStatus.disabled => false,
                          _ => true,
                        }
                    ? null
                    : _setAutostart,
              ),
              if (status == AutostartStatus.disabledInSystemSettings)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('settings-autostart-open'),
                    onPressed: source.openSystemSettings,
                    icon: const Icon(Icons.open_in_new),
                    label: Text(l10n.autostartOpenSettings),
                  ),
                ),
            ],
            if ((_updateCheck, widget.onUpdateCheck) case (
              final on?,
              final setCheck?,
            )) ...[
              const SizedBox(height: Space.lg),
              Text(l10n.updateCheckTitle, style: theme.textTheme.titleMedium),
              SwitchListTile(
                key: const Key('settings-update-check'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.updateCheckLabel),
                subtitle: Text(l10n.updateCheckHint, style: secondary),
                value: on,
                onChanged: (v) {
                  setState(() => _updateCheck = v);
                  setCheck(v);
                },
              ),
            ],
            if (widget.mcp case final mcp?) ...[
              const SizedBox(height: Space.lg),
              Text(l10n.mcpTitle, style: theme.textTheme.titleMedium),
              ListTile(
                key: const Key('settings-mcp'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.smart_toy_outlined),
                title: Text(mcpSummary(l10n, _mcp!)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await showMcpDialog(context, mcp);
                  if (mounted) setState(() => _mcp = mcp.load());
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('settings-save'),
          onPressed: _draft == widget.current
              ? null
              : () => Navigator.pop(context, _draft),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// A small sample of a line in [style], for its choice in the settings.
class _LineStyleIcon extends CustomPainter {
  _LineStyleIcon(this.style, this.color);

  final ChartLineStyle style;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final points = [
      for (final (x, y) in const [
        (0.0, 0.8),
        (0.33, 0.25),
        (0.66, 0.6),
        (1.0, 0.1),
      ])
        Offset(x * size.width, y * size.height),
    ];
    canvas.drawPath(
      chartLine(points, style),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LineStyleIcon old) =>
      old.style != style || old.color != color;
}
