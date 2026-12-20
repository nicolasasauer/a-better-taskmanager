import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/mcp.dart';
import 'design.dart';

/// Opens the settings of the MCP server. Changes are saved right away.
Future<void> showMcpDialog(BuildContext context, McpSource source) =>
    showDialog<void>(
      context: context,
      builder: (context) => McpDialog(source: source),
    );

/// One line for the settings: how far assistants may go, and how much.
String mcpSummary(AppLocalizations l10n, McpSettingsInfo info) {
  final allowed = info.tools.where((t) => !info.disabled.contains(t)).length;
  return switch (info.access) {
    McpAccessLevel.off => l10n.mcpSettingsOff,
    McpAccessLevel.read => l10n.mcpSettingsOn(allowed, info.tools.length),
    McpAccessLevel.readWrite => l10n.mcpSettingsWrite(
      allowed,
      info.tools.length,
    ),
  };
}

/// Name and explanation of a command, in the user's language.
(String, String) mcpToolLabel(AppLocalizations l10n, String tool) =>
    switch (tool) {
      'system_overview' => (
        l10n.mcpToolSystemOverview,
        l10n.mcpToolSystemOverviewHint,
      ),
      'list_processes' => (
        l10n.mcpToolListProcesses,
        l10n.mcpToolListProcessesHint,
      ),
      'process_details' => (
        l10n.mcpToolProcessDetails,
        l10n.mcpToolProcessDetailsHint,
      ),
      'network_connections' => (
        l10n.mcpToolNetworkConnections,
        l10n.mcpToolNetworkConnectionsHint,
      ),
      'history' => (l10n.mcpToolHistory, l10n.mcpToolHistoryHint),
      'processes_at' => (l10n.mcpToolProcessesAt, l10n.mcpToolProcessesAtHint),
      'events' => (l10n.mcpToolEvents, l10n.mcpToolEventsHint),
      'file_users' => (l10n.mcpToolFileUsers, l10n.mcpToolFileUsersHint),
      'startup_programs' => (
        l10n.mcpToolStartupPrograms,
        l10n.mcpToolStartupProgramsHint,
      ),
      'services' => (l10n.mcpToolServices, l10n.mcpToolServicesHint),
      'storage_overview' => (
        l10n.mcpToolStorageOverview,
        l10n.mcpToolStorageOverviewHint,
      ),
      'storage_folders' => (
        l10n.mcpToolStorageFolders,
        l10n.mcpToolStorageFoldersHint,
      ),
      'storage_changes' => (
        l10n.mcpToolStorageChanges,
        l10n.mcpToolStorageChangesHint,
      ),
      _ => (tool, ''),
    };

/// Whether AI assistants may read, which commands, and how to connect one.
class McpDialog extends StatefulWidget {
  const McpDialog({super.key, required this.source});

  final McpSource source;

  @override
  State<McpDialog> createState() => _McpDialogState();
}

class _McpDialogState extends State<McpDialog> {
  late McpSettingsInfo _info = widget.source.load();
  String? _error;

  /// Which snippet was just copied, to show it for a moment.
  String? _copied;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _change({McpAccessLevel? access, List<String>? disabled}) async {
    final next = McpSettingsInfo(
      access: access ?? _info.access,
      disabled: disabled ?? _info.disabled,
      tools: _info.tools,
      serverPath: _info.serverPath,
    );
    setState(() {
      _info = next;
      _error = null;
    });
    try {
      await widget.source.save(access: next.access, disabled: next.disabled);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _toggleTool(String tool, bool on) => _change(
    disabled: on
        ? [
            for (final t in _info.disabled)
              if (t != tool) t,
          ]
        : [..._info.disabled, tool],
  );

  Future<void> _copy(String id, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    _copiedTimer?.cancel();
    setState(() => _copied = id);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final allowed = _info.tools
        .where((t) => !_info.disabled.contains(t))
        .length;
    final on = _info.access != McpAccessLevel.off;

    Widget snippet(String id, String text) => DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: Radii.medium,
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.md,
                Space.sm,
                Space.xs,
                Space.sm,
              ),
              child: SelectableText(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Consolas', 'Menlo'],
                ),
              ),
            ),
          ),
          // The icon turns into a tick for a moment: copying is visible.
          IconButton(
            key: Key('mcp-copy-$id'),
            tooltip: _copied == id ? l10n.mcpCopied : l10n.mcpCopy,
            onPressed: () => _copy(id, text),
            icon: Icon(_copied == id ? Icons.check : Icons.copy_outlined),
          ),
        ],
      ),
    );

    final server = _info.serverPath;
    return AlertDialog(
      // Its content changes with the access level: anchored at the top, it
      // grows downwards, so the choice just made stays under the pointer
      // (checklist L1).
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(40, 48, 40, Space.xl),
      icon: const Icon(Icons.smart_toy_outlined),
      title: Text(l10n.mcpTitle),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.mcpIntro, style: theme.textTheme.bodyMedium),
            const SizedBox(height: Space.sm),
            const SizedBox(height: Space.xs),
            Text(l10n.mcpAccess, style: theme.textTheme.titleSmall),
            const SizedBox(height: Space.sm),
            // One level instead of two switches: writing without reading,
            // or a server that is on but allows nothing, can't be set.
            SegmentedButton<McpAccessLevel>(
              key: const Key('mcp-access'),
              showSelectedIcon: false,
              segments: [
                for (final (level, label) in [
                  (McpAccessLevel.off, l10n.mcpAccessOff),
                  (McpAccessLevel.read, l10n.mcpAccessRead),
                  (McpAccessLevel.readWrite, l10n.mcpAccessReadWrite),
                ])
                  ButtonSegment(
                    value: level,
                    // No command changes anything yet.
                    enabled: level != McpAccessLevel.readWrite,
                    label: Text(
                      label,
                      key: Key('mcp-access-${level.name}'),
                      // Two lines in a narrow window rather than cut off.
                      maxLines: 2,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
              selected: {_info.access},
              onSelectionChanged: (s) => _change(access: s.single),
            ),
            const SizedBox(height: Space.iconGap),
            Text(
              on ? l10n.mcpReadHint : l10n.mcpAccessOffHint,
              key: const Key('mcp-access-hint'),
              style: secondary,
            ),
            const SizedBox(height: Space.xxs),
            Text(l10n.mcpWriteLater, style: secondary),
            const SizedBox(height: Space.xs),
            // Collapsed: most people keep every command.
            ExpansionTile(
              key: const Key('mcp-commands'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: Text(l10n.mcpCommands),
              subtitle: Text(
                on
                    ? l10n.mcpCommandsCount(allowed, _info.tools.length)
                    : l10n.mcpSettingsOff,
              ),
              children: [
                for (final tool in _info.tools)
                  Builder(
                    builder: (context) {
                      final (name, hint) = mcpToolLabel(l10n, tool);
                      return SwitchListTile(
                        key: Key('mcp-tool-$tool'),
                        dense: true,
                        contentPadding: const EdgeInsetsDirectional.only(
                          start: Space.lg,
                        ),
                        title: Text(name),
                        subtitle: Text(hint),
                        value: !_info.disabled.contains(tool),
                        onChanged: on
                            ? (value) => _toggleTool(tool, value)
                            : null,
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: Space.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.privacy_tip_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.iconGap),
                Expanded(child: Text(l10n.mcpPrivacy, style: secondary)),
              ],
            ),
            if (_error case final error?) ...[
              const SizedBox(height: Space.sm),
              Text(
                l10n.mcpSaveFailed(error),
                key: const Key('mcp-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              ),
            ],
            const SizedBox(height: Space.xl),
            Text(l10n.mcpConnect, style: theme.textTheme.titleMedium),
            const SizedBox(height: Space.sm),
            // Turning access on grows the instructions open below; the
            // dialog doesn't scroll away from the control just used.
            AnimatedSize(
              duration: Motion.of(context, Motion.normal),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!on)
                    Text(
                      l10n.mcpConnectAfter,
                      key: const Key('mcp-connect-after'),
                      style: theme.textTheme.bodyMedium,
                    )
                  else if (server == null)
                    Text(
                      l10n.mcpNoServer,
                      key: const Key('mcp-no-server'),
                      style: theme.textTheme.bodyMedium,
                    )
                  else ...[
                    Text(
                      l10n.mcpConnectDesktop,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: Space.iconGap),
                    snippet(
                      'desktop',
                      const JsonEncoder.withIndent('  ').convert({
                        'mcpServers': {
                          'glasstask': {'command': server},
                        },
                      }),
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      l10n.mcpConnectCode,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: Space.iconGap),
                    snippet('code', 'claude mcp add glasstask -- "$server"'),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('mcp-close'),
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
