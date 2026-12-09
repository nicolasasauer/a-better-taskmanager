import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'chart_colors.dart';
import 'growth_chart.dart';
import 'recent_files_view.dart';
import 'motion.dart';
import 'storage_changes_view.dart';

/// What changed on a drive: the larger files that were added or changed,
/// with when; and between two stored analyses – chosen freely – which
/// folders grew, each with its size in every analysis.
class DriveHistoryView extends StatefulWidget {
  const DriveHistoryView({
    super.key,
    required this.source,
    required this.root,
    required this.onReveal,
    this.nowMs,
  });

  final StorageSource source;
  final String root;
  final ValueChanged<String> onReveal;

  /// The current time (tests); the clock's by default.
  final int? nowMs;

  @override
  State<DriveHistoryView> createState() => _DriveHistoryViewState();
}

/// The two ways to look at a drive's changes.
enum DriveHistoryTab { files, folders }

class _DriveHistoryViewState extends State<DriveHistoryView> {
  DriveHistoryTab _tab = DriveHistoryTab.files;
  List<RecentFileInfo>? _files;
  List<AnalysisInfo>? _analyses;
  GrowthInfo? _growth;

  /// The analysis the newest one is compared with.
  int? _before;
  StorageChangesInfo? _changes;
  bool _loading = true;

  /// The folder whose history is open, and that history.
  String? _open;
  List<FolderSizeAt>? _history;

  /// The open history, to scroll it into view.
  final _openKey = GlobalKey();

  /// Once the open history has grown to its size, scrolls so all of it
  /// shows.
  void _keepOpenInView() {
    Future.delayed(const Duration(milliseconds: 240), () {
      final target = _openKey.currentContext;
      if (!mounted || target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final files = await widget.source.recentFiles(widget.root);
    final analyses = await widget.source.analyses(widget.root);
    final growth = await widget.source.growth(widget.root);
    if (!mounted) return;
    setState(() {
      _files = files;
      _analyses = analyses;
      _growth = growth;
      // The previous analysis to start with.
      _before = analyses.length > 1 ? analyses[1].id : null;
    });
    await _compare();
  }

  Future<void> _compare() async {
    final before = _before;
    setState(() => _loading = true);
    final changes = before == null
        ? null
        : await widget.source.changesFrom(widget.root, before);
    if (!mounted) return;
    setState(() {
      _changes = changes;
      _loading = false;
      _open = null;
      _history = null;
    });
  }

  Future<void> _toggle(String path) async {
    if (_open == path) {
      setState(() {
        _open = null;
        _history = null;
      });
      return;
    }
    setState(() {
      _open = path;
      _history = null;
    });
    _keepOpenInView();
    final history = await widget.source.folderHistory(widget.root, path);
    if (mounted && _open == path) {
      setState(() => _history = history);
      _keepOpenInView();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SegmentedButton<DriveHistoryTab>(
            key: const Key('storage-history-tabs'),
            segments: [
              ButtonSegment(
                value: DriveHistoryTab.files,
                icon: const Icon(Icons.schedule),
                label: Text(
                  l10n.storageHistoryTabFiles,
                  key: const Key('storage-history-tab-files'),
                ),
              ),
              ButtonSegment(
                value: DriveHistoryTab.folders,
                icon: const Icon(Icons.folder_outlined),
                label: Text(
                  l10n.storageHistoryTabFolders,
                  key: const Key('storage-history-tab-folders'),
                ),
              ),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        const SizedBox(height: 16),
        // The other tab fades in, so the switch is seen.
        FadeIn(
          key: ValueKey(_tab),
          child: switch (_tab) {
            DriveHistoryTab.files => RecentFilesView(
              files: _files,
              onReveal: widget.onReveal,
              nowMs: widget.nowMs,
            ),
            DriveHistoryTab.folders => _folders(context),
          },
        ),
      ],
    );
  }

  Widget _folders(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String bytes(int b) => formatBytes(b, locale);
    String signed(int b) => b < 0 ? '−${bytes(-b)}' : '+${bytes(b)}';

    final analyses = _analyses;
    if (analyses == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (analyses.length < 2) {
      return Text(
        l10n.storageHistoryTooFew,
        key: const Key('storage-history-too-few'),
        style: theme.textTheme.bodyMedium,
      );
    }
    final newest = analyses.first;
    final changes = _changes;
    final list = changes?.changes ?? const <StorageChangeInfo>[];
    final largest = list.fold<int>(1, (m, c) => math.max(m, c.delta.abs()));

    final growth = _growth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (growth != null && growth.steps.isNotEmpty) ...[
          GrowthChart(growth: growth),
          const SizedBox(height: 24),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.storageHistoryCompare, style: theme.textTheme.titleSmall),
            DropdownButton<int>(
              key: const Key('storage-history-before'),
              value: _before,
              items: [
                for (final a in analyses.skip(1))
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(
                      '${formatDateTime(a.atMs, locale)} · ${bytes(a.totalBytes)}',
                    ),
                  ),
              ],
              onChanged: (id) {
                setState(() => _before = id);
                unawaited(_compare());
              },
            ),
            Text(
              l10n.storageHistoryWith(
                formatDateTime(newest.atMs, locale),
                bytes(newest.totalBytes),
              ),
              style: secondary,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Keeps its place while a comparison loads.
        SizedBox(
          height: 4,
          child: _loading ? const LinearProgressIndicator() : null,
        ),
        const SizedBox(height: 8),
        if (changes != null) ...[
          Text(
            l10n.storageHistoryChange(
              signed(changes.afterTotal - changes.beforeTotal),
              '${list.length}',
            ),
            key: const Key('storage-history-summary'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          if (list.isEmpty)
            Text(
              l10n.storageChangesNone(bytes(storageMinChangeBytes)),
              style: secondary,
            ),
          if (list.isNotEmpty)
            // Another comparison fades in.
            FadeIn(
              key: ValueKey(identityHashCode(changes)),
              child: RowGroup(
                indent: 0,
                children: [
                  for (final c in list)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StorageChangeRow(
                          key: Key('storage-history-row-${c.path}'),
                          change: c,
                          deltaText: signed(c.delta),
                          share: c.delta.abs() / largest,
                          onReveal: c.after == null
                              ? null
                              : () => widget.onReveal(c.path),
                          onTap: () => unawaited(_toggle(c.path)),
                          expanded: _open == c.path,
                        ),
                        // Opening and closing grow and shrink, so rows
                        // below glide instead of jumping; an opened history
                        // scrolls itself into view.
                        AnimatedSize(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: _open == c.path
                              ? FadeIn(
                                  key: _openKey,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      40,
                                      0,
                                      48,
                                      12,
                                    ),
                                    child: FolderTimeline(history: _history),
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// A folder's size in each analysis, as bars, and the moments it changed
/// most as text.
class FolderTimeline extends StatefulWidget {
  const FolderTimeline({super.key, required this.history});

  /// `null` while it is read.
  final List<FolderSizeAt>? history;

  @override
  State<FolderTimeline> createState() => _FolderTimelineState();
}

class _FolderTimelineState extends State<FolderTimeline> {
  int? _hovered;

  static const _height = 56.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = ChartColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final history = widget.history;
    if (history == null) {
      return const SizedBox(
        height: _height + 22,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    // The largest step up between two analyses: when it grew.
    (int, int)? jump;
    for (var i = 1; i < history.length; i++) {
      final step = (history[i].bytes ?? 0) - (history[i - 1].bytes ?? 0);
      if (step > 0 && (jump == null || step > jump.$2)) jump = (i, step);
    }
    final hovered = _hovered;
    final text = hovered != null
        ? l10n.storageFolderAt(
            formatDateTime(history[hovered].atMs, locale),
            history[hovered].bytes == null
                ? l10n.storageFolderSmall
                : formatBytes(history[hovered].bytes!, locale),
          )
        : jump != null
        ? l10n.storageFolderGrewMost(
            '+${formatBytes(jump.$2, locale)}',
            formatDateTime(history[jump.$1 - 1].atMs, locale),
            formatDateTime(history[jump.$1].atMs, locale),
          )
        : l10n.storageFolderSteady;

    return Column(
      key: const Key('storage-folder-timeline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _height,
          child: LayoutBuilder(
            builder: (context, box) {
              void hover(Offset at) {
                final i = (at.dx / box.maxWidth * history.length).floor().clamp(
                  0,
                  history.length - 1,
                );
                if (i != _hovered) setState(() => _hovered = i);
              }

              return MouseRegion(
                onHover: (e) => hover(e.localPosition),
                onExit: (_) => setState(() => _hovered = null),
                child: GestureDetector(
                  onTapDown: (e) => hover(e.localPosition),
                  child: CustomPaint(
                    size: Size(box.maxWidth, _height),
                    painter: _BarsPainter(
                      history: history,
                      bar: colors.disk,
                      grid: colors.grid,
                      hovered: hovered,
                      jump: jump?.$1,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        // Always two lines tall, so pointing at the bars moves nothing,
        // even when a long caption wraps on a narrow window.
        Stack(
          children: [
            Text('\n', style: caption, maxLines: 2),
            Text(
              text,
              key: const Key('storage-folder-caption'),
              style: caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.history,
    required this.bar,
    required this.grid,
    required this.hovered,
    required this.jump,
  });

  final List<FolderSizeAt> history;
  final Color bar;
  final Color grid;
  final int? hovered;

  /// The analysis after the largest step up.
  final int? jump;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 0.5),
      Offset(size.width, size.height - 0.5),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    if (history.isEmpty) return;
    final top = math.max(1, history.map((h) => h.bytes ?? 0).reduce(math.max));
    final slot = size.width / history.length;
    // Thin bars with a gap, rounded at the data end.
    final width = math.max(2.0, math.min(slot - 2, 14.0));
    for (final (i, h) in history.indexed) {
      final b = h.bytes;
      if (b == null) continue;
      final height = math.max(2.0, b / top * (size.height - 2));
      final x = i * slot + (slot - width) / 2;
      final color = i == hovered || i == jump
          ? bar
          : bar.withValues(alpha: 0.55);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, size.height - height, width, height),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      !identical(old.history, history) ||
      old.hovered != hovered ||
      old.bar != bar;
}
