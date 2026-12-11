import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart' as picker;
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/file_locks.dart';
import '../model/monitor_controller.dart';
import '../model/process_actions.dart';
import 'motion.dart';
import 'process_menu.dart';
import 'design.dart';

/// Asks for a path; `null` when the dialog was cancelled.
typedef PathPicker = Future<String?> Function();

Future<String?> _pickFile() async => (await picker.openFile())?.path;
Future<String?> _pickFolder() => picker.getDirectoryPath();

/// "Who is using this file?": finds the programs that keep a file or folder
/// open, so it can't be deleted, moved or renamed, and ends one of them.
class FileLocksPage extends StatefulWidget {
  const FileLocksPage({
    super.key,
    required this.controller,
    this.source = const RustFileLockSource(),
    this.actions = const RustProcessActions(),
    this.pickFile = _pickFile,
    this.pickFolder = _pickFolder,
  });

  /// Provides the process list, to end a process safely (by start time).
  final MonitorController controller;
  final FileLockSource source;
  final ProcessActions actions;
  final PathPicker pickFile;
  final PathPicker pickFolder;

  @override
  State<FileLocksPage> createState() => _FileLocksPageState();
}

class _FileLocksPageState extends State<FileLocksPage> {
  final _path = TextEditingController();

  /// The path of the shown result; it stays visible while checking again.
  String? _checkedPath;
  FileLockResult? _result;
  Object? _error;
  bool _checking = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _path.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _check([String? path]) async {
    final target = (path ?? _path.text).trim();
    if (target.isEmpty || _checking) return;
    if (_path.text != target) _path.text = target;
    setState(() => _checking = true);
    FileLockResult? result;
    Object? error;
    try {
      result = await widget.source.find(target);
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkedPath = target;
      _result = result;
      _error = error;
    });
    // In a short window the answer may start below the fold.
    revealWhenBuilt(_resultKey);
  }

  /// The answer, to bring it into view.
  final _resultKey = GlobalKey();

  Future<void> _pick(PathPicker pick) async {
    final path = await pick();
    if (path != null) await _check(path);
  }

  Future<void> _reveal(String path) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await widget.actions.reveal(path);
    if (outcome.status != ActionStatus.done) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.resultUnsupported)));
    }
  }

  Future<void> _end(FileUserInfo user) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void report(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    // The process list knows the start time, which guards against ending a
    // new process that reuses the PID.
    final process = widget.controller.processes.value
        ?.where((p) => p.pid == user.pid)
        .firstOrNull;
    if (process == null) {
      report(l10n.resultGone(user.name));
      await _check(_checkedPath);
      return;
    }
    final confirmed = await confirmEnd(
      context,
      members: [process],
      isGroup: false,
      descendants: 0,
    );
    if (!confirmed || !mounted) return;
    final outcome = await widget.actions.end(process);
    report(
      outcome.status == ActionStatus.done
          ? l10n.resultEnded(process.name)
          : outcomeMessage(l10n, outcome, process.name),
    );
    await _check(_checkedPath);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final visible = TickerMode.valuesOf(context).enabled;
    final empty = _path.text.trim().isEmpty;

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.fileLocksTitle, style: theme.textTheme.headlineSmall),
        const SizedBox(height: Space.xs),
        Text(
          l10n.fileLocksIntro,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Space.lg),
        TextField(
          key: const Key('file-lock-path'),
          controller: _path,
          decoration: InputDecoration(
            labelText: l10n.fileLocksPathLabel,
            hintText: l10n.fileLocksPathHint,
            prefixIcon: const Icon(Icons.insert_drive_file_outlined),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => _check(),
        ),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            FilledButton.icon(
              key: const Key('file-lock-check'),
              onPressed: empty || _checking ? null : _check,
              icon: const Icon(Icons.search),
              label: Text(l10n.fileLocksCheck),
            ),
            OutlinedButton.icon(
              key: const Key('file-lock-choose-file'),
              onPressed: _checking ? null : () => _pick(widget.pickFile),
              icon: const Icon(Icons.description_outlined),
              label: Text(l10n.fileLocksChooseFile),
            ),
            OutlinedButton.icon(
              key: const Key('file-lock-choose-folder'),
              onPressed: _checking ? null : () => _pick(widget.pickFolder),
              icon: const Icon(Icons.folder_outlined),
              label: Text(l10n.fileLocksChooseFolder),
            ),
          ],
        ),
        const SizedBox(height: Space.lg),
        // Reserved, so the result doesn't move when checking starts.
        SizedBox(
          height: 4,
          child: _checking
              ? LinearProgressIndicator(
                  key: const Key('file-lock-checking'),
                  semanticsLabel: l10n.fileLocksChecking,
                )
              : null,
        ),
        const SizedBox(height: Space.md),
        AnimatedOpacity(
          key: _resultKey,
          opacity: _checking ? 0.5 : 1,
          duration: Motion.of(context, Motion.fast),
          child: _ResultView(
            path: _checkedPath,
            result: _result,
            error: _error,
            folder: _result?.isFolder ?? false,
            checking: _checking,
            onEnd: _end,
            onReveal: (path) => unawaited(_reveal(path)),
            onCheckAgain: () => _check(_checkedPath),
          ),
        ),
      ],
    );

    return DropTarget(
      // Hidden pages of the navigation must not take drops.
      enable: visible,
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) {
        setState(() => _dragging = false);
        if (details.files.isNotEmpty) _check(details.files.first.path);
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: ListView(
              padding: const EdgeInsets.all(Space.lg),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: form,
                  ),
                ),
              ],
            ),
          ),
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  key: const Key('file-lock-drop'),
                  margin: const EdgeInsets.all(Space.sm),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.9,
                    ),
                    border: Border.all(
                      color: theme.colorScheme.primary,
                      width: 2,
                    ),
                    borderRadius: Radii.medium,
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.file_download_outlined,
                        size: 48,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(height: Space.sm),
                      Text(
                        l10n.fileLocksDropHere,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.path,
    required this.result,
    required this.error,
    required this.folder,
    required this.checking,
    required this.onEnd,
    required this.onReveal,
    required this.onCheckAgain,
  });

  final String? path;
  final FileLockResult? result;
  final Object? error;
  final bool folder;
  final bool checking;
  final ValueChanged<FileUserInfo> onEnd;
  final ValueChanged<String> onReveal;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final result = this.result;

    Widget status(IconData icon, String text, {Color? color, Key? key}) => Row(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color ?? theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: Space.md),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: Text(text, style: theme.textTheme.titleMedium),
          ),
        ),
      ],
    );

    final checkAgain = Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const Key('file-lock-check-again'),
        onPressed: checking ? null : onCheckAgain,
        icon: const Icon(Icons.refresh),
        label: Text(l10n.fileLocksCheckAgain),
      ),
    );

    if (path == null) {
      return status(Icons.file_open_outlined, l10n.fileLocksIdle);
    }
    if (error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          status(
            Icons.error_outline,
            l10n.fileLocksError('$error'),
            color: theme.colorScheme.error,
            key: const Key('file-lock-error'),
          ),
          checkAgain,
        ],
      );
    }
    if (result == null) return const SizedBox.shrink();
    if (result.notFound) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          status(
            Icons.help_outline,
            l10n.fileLocksNotFound,
            key: const Key('file-lock-not-found'),
          ),
          checkAgain,
        ],
      );
    }

    final notes = [
      if (result.uncheckedProcesses > 0 || !result.uncheckedCountKnown)
        if (result.uncheckedCountKnown)
          l10n.fileLocksUnchecked(result.uncheckedProcesses)
        else
          l10n.fileLocksUncheckedSome,
      if (result.truncated) l10n.fileLocksTruncated(result.maxFiles),
      if (folder && Platform.isWindows) l10n.fileLocksFolderNote,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (result.users.isEmpty) ...[
          status(
            Icons.check_circle_outline,
            l10n.fileLocksFree,
            color: theme.colorScheme.primary,
            key: const Key('file-lock-free'),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 36, top: Space.xs),
            child: Text(
              l10n.fileLocksFreeHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ] else ...[
          status(
            Icons.lock_outline,
            l10n.fileLocksUsers(result.users.length),
            color: theme.colorScheme.tertiary,
            key: const Key('file-lock-users'),
          ),
          const SizedBox(height: Space.sm),
          for (final user in result.users)
            _UserCard(
              user: user,
              showPath: result.isFolder,
              onEnd: checking ? null : () => onEnd(user),
              onReveal: () => onReveal(user.path),
            ),
        ],
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: Space.xs),
        checkAgain,
      ],
    );
  }
}

String fileUseLabel(AppLocalizations l10n, FileUseKind use) => switch (use) {
  FileUseKind.open => l10n.fileUseOpen,
  FileUseKind.workingDirectory => l10n.fileUseWorkingDirectory,
  FileUseKind.executable => l10n.fileUseExecutable,
  FileUseKind.mapped => l10n.fileUseMapped,
};

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.showPath,
    required this.onEnd,
    required this.onReveal,
  });

  final FileUserInfo user;

  /// Whether to show the held file (for a folder: which file inside).
  final bool showPath;
  final VoidCallback? onEnd;

  /// Shows the held file in the file manager.
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final details = [
      l10n.fileLocksPid(user.pid),
      user.uses.map((u) => fileUseLabel(l10n, u)).join(', '),
      if (user.service case final service?) l10n.fileLocksService(service),
    ].join(' · ');

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: user.name, style: theme.textTheme.titleSmall),
              if (user.description case final description?)
                TextSpan(text: '  $description', style: secondary),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: Space.xxs),
        Text(details, style: secondary),
        if (showPath && user.path.isNotEmpty)
          Tooltip(
            message: l10n.storageOpenFolder,
            child: InkWell(
              key: Key('file-lock-reveal-${user.pid}'),
              borderRadius: Radii.small,
              onTap: onReveal,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      user.path,
                      style: secondary?.copyWith(fontFamily: 'monospace'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
        if (user.critical)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber,
                  size: 16,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: Space.xs),
                Flexible(
                  child: Text(
                    l10n.fileLocksCritical,
                    style: secondary?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    final end = OutlinedButton.icon(
      key: Key('file-lock-end-${user.pid}'),
      onPressed: onEnd,
      icon: const Icon(Icons.close),
      label: Text(l10n.actionEndProcess),
    );

    return Card(
      key: Key('file-lock-user-${user.pid}'),
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= 520
              ? Row(
                  children: [
                    Expanded(child: info),
                    const SizedBox(width: Space.md),
                    end,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info,
                    const SizedBox(height: Space.sm),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: end,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
