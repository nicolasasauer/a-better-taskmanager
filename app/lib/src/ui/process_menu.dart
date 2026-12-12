import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/process_actions.dart';
import '../model/process_arrangement.dart';
import '../rust/api/monitor.dart';
import 'process_colors.dart';
import 'design.dart';

enum _MenuAction {
  details,
  focus,
  compare,
  end,
  endTree,
  connections,
  reveal,
  copyPath,
  lookUp,
}

/// Shows the actions for [row] (a process or an application group) at
/// [position] (global coordinates) and carries out the chosen one.
///
/// Ending processes always asks for confirmation; every outcome, including
/// failures, is reported in a snack bar.
Future<void> showProcessMenu(
  BuildContext context, {
  required Offset position,
  required ProcessRow row,
  required List<ProcessSample> all,
  required ProcessActions actions,
  ValueChanged<int>? onShowConnections,
  ValueChanged<ProcessSample>? onShowDetails,
  String? focusedApp,
  ValueChanged<String>? onFocus,
  bool compared = false,
  ValueChanged<String>? onCompare,
}) async {
  final l10n = AppLocalizations.of(context);
  final members = processesOf(row, all);
  if (members.isEmpty) return;
  final single = row.isGroup ? null : members.single;
  final descendants = single == null ? 0 : countDescendants(all, single.pid);
  final path = members.first.exePath;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  // Ask for the current priority first, to tick it in the menu.
  final current = single == null ? null : await actions.priority(single);
  if (!context.mounted) return;

  final choice = await showMenu<Object>(
    context: context,
    position: RelativeRect.fromRect(
      position & const Size(1, 1),
      Offset.zero & overlay.size,
    ),
    items: [
      if (single != null && onShowDetails != null) ...[
        PopupMenuItem(
          key: const Key('action-details'),
          value: _MenuAction.details,
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.actionDetails),
          ),
        ),
        if (onFocus == null) const PopupMenuDivider(),
      ],
      if (onFocus != null) ...[
        PopupMenuItem(
          key: const Key('action-focus'),
          value: _MenuAction.focus,
          child: ListTile(
            leading: const Icon(Icons.filter_center_focus),
            title: Text(
              focusedApp != null && sameApp(focusedApp, members.first.name)
                  ? l10n.focusClear
                  : l10n.focusInCharts,
            ),
          ),
        ),
        if (onCompare == null) const PopupMenuDivider(),
      ],
      if (onCompare != null) ...[
        PopupMenuItem(
          key: const Key('action-compare'),
          value: _MenuAction.compare,
          child: ListTile(
            leading: Icon(
              compared ? Icons.remove_circle_outline : Icons.stacked_line_chart,
            ),
            title: Text(
              compared ? l10n.actionCompareRemove : l10n.actionCompare,
            ),
          ),
        ),
        const PopupMenuDivider(),
      ],
      PopupMenuItem(
        key: const Key('action-end'),
        value: _MenuAction.end,
        child: ListTile(
          leading: const Icon(Icons.close),
          title: Text(
            row.isGroup
                ? l10n.actionEndGroup(members.length)
                : l10n.actionEndProcess,
          ),
        ),
      ),
      if (descendants > 0)
        PopupMenuItem(
          key: const Key('action-end-tree'),
          value: _MenuAction.endTree,
          child: ListTile(
            leading: const Icon(Icons.account_tree_outlined),
            title: Text(l10n.actionEndTree),
          ),
        ),
      if (single != null) ...[
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: false,
          height: 32,
          child: Text(l10n.actionPriority),
        ),
        for (final priority in ProcessPriority.values.reversed)
          CheckedPopupMenuItem(
            key: Key('priority-${priority.name}'),
            value: priority,
            checked: priority == current,
            child: Text(priorityLabel(l10n, priority)),
          ),
      ],
      if (single != null && onShowConnections != null) ...[
        const PopupMenuDivider(),
        PopupMenuItem(
          key: const Key('action-connections'),
          value: _MenuAction.connections,
          child: ListTile(
            leading: const Icon(Icons.lan_outlined),
            title: Text(l10n.actionShowConnections),
          ),
        ),
      ],
      if (path != null) ...[
        const PopupMenuDivider(),
        PopupMenuItem(
          key: const Key('action-reveal'),
          value: _MenuAction.reveal,
          child: ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(l10n.actionReveal),
          ),
        ),
        PopupMenuItem(
          key: const Key('action-copy-path'),
          value: _MenuAction.copyPath,
          child: ListTile(
            leading: const Icon(Icons.copy),
            title: Text(l10n.actionCopyPath),
          ),
        ),
      ],
      const PopupMenuDivider(),
      PopupMenuItem(
        key: const Key('action-look-up'),
        value: _MenuAction.lookUp,
        child: ListTile(
          leading: const Icon(Icons.travel_explore),
          title: Text(l10n.actionLookUp),
        ),
      ),
    ],
  );
  if (choice == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  void report(String text) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  final name = members.first.name;
  switch (choice) {
    case _MenuAction.details:
      onShowDetails?.call(single!);
    case _MenuAction.focus:
      onFocus?.call(name);
    case _MenuAction.compare:
      onCompare?.call(name);
    case _MenuAction.lookUp:
      final outcome = await actions.openUrl(lookUpUrl(name));
      if (outcome.status != ActionStatus.done) {
        report(outcomeMessage(l10n, outcome, name));
      }
    case _MenuAction.end || _MenuAction.endTree:
      final tree = choice == _MenuAction.endTree;
      final confirmed = await confirmEnd(
        context,
        members: members,
        isGroup: row.isGroup,
        descendants: tree ? descendants : 0,
      );
      if (!confirmed) return;
      final outcomes = [
        for (final p in members) await actions.end(p, tree: tree),
      ];
      final done = outcomes.where((o) => o.status == ActionStatus.done).length;
      if (done == outcomes.length) {
        report(
          row.isGroup
              ? l10n.resultEndedCount(done)
              : tree
              ? l10n.resultEndedTree(name)
              : l10n.resultEnded(name),
        );
      } else {
        final failed = outcomes.firstWhere(
          (o) => o.status != ActionStatus.done,
        );
        report(outcomeMessage(l10n, failed, name));
      }
    case ProcessPriority priority:
      final outcome = await actions.setPriority(single!, priority);
      report(
        outcome.status == ActionStatus.done
            ? l10n.resultPrioritySet(name, priorityLabel(l10n, priority))
            : outcomeMessage(l10n, outcome, name),
      );
    case _MenuAction.connections:
      onShowConnections?.call(single!.pid);
    case _MenuAction.reveal:
      final outcome = await actions.reveal(path!);
      if (outcome.status != ActionStatus.done) {
        report(outcomeMessage(l10n, outcome, name));
      }
    case _MenuAction.copyPath:
      await Clipboard.setData(ClipboardData(text: path!));
      report(l10n.resultPathCopied);
  }
}

/// Asks whether to end [members]. Cancel is the default button, and the
/// dialog warns about system processes and this app itself.
Future<bool> confirmEnd(
  BuildContext context, {
  required List<ProcessSample> members,
  required bool isGroup,
  required int descendants,
}) async {
  final l10n = AppLocalizations.of(context);
  final name = members.first.name;
  final critical = members.any(isCriticalProcess);
  final own = members.any(isOwnProcess);
  final theme = Theme.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('confirm-end'),
      icon: Icon(
        critical ? Icons.warning_amber : Icons.help_outline,
        color: critical ? theme.colorScheme.error : null,
      ),
      title: Text(
        isGroup
            ? l10n.confirmEndGroupTitle(members.length, name)
            : l10n.confirmEndTitle(name, members.first.pid),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.confirmEndBody),
          if (descendants > 0) ...[
            const SizedBox(height: Space.sm),
            Text(l10n.confirmEndTreeBody(descendants)),
          ],
          if (critical) ...[
            const SizedBox(height: Space.sm),
            Text(
              l10n.criticalProcessWarning,
              style: TextStyle(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (own) ...[
            const SizedBox(height: Space.sm),
            Text(l10n.ownProcessWarning),
          ],
        ],
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('confirm-end-button'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            isGroup
                ? l10n.actionEndGroup(members.length)
                : l10n.actionEndProcess,
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}

String priorityLabel(AppLocalizations l10n, ProcessPriority p) => switch (p) {
  ProcessPriority.low => l10n.priorityLow,
  ProcessPriority.belowNormal => l10n.priorityBelowNormal,
  ProcessPriority.normal => l10n.priorityNormal,
  ProcessPriority.aboveNormal => l10n.priorityAboveNormal,
  ProcessPriority.high => l10n.priorityHigh,
};

/// User-facing text for an action that did not succeed.
String outcomeMessage(
  AppLocalizations l10n,
  ActionOutcome outcome,
  String name,
) => switch (outcome.status) {
  ActionStatus.done => l10n.resultEnded(name),
  ActionStatus.gone => l10n.resultGone(name),
  ActionStatus.changed => l10n.resultChanged(name),
  ActionStatus.accessDenied => l10n.resultAccessDenied(name),
  ActionStatus.unsupported => l10n.resultUnsupported,
  ActionStatus.failed => l10n.resultFailed(name, outcome.message ?? ''),
};
