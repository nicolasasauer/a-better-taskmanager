import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/storage.dart';
import '../util/format.dart';

/// How the new and changed files are ordered.
enum RecentFilesSort {
  /// Large and recent first: size, halved for every [relevanceHalfLife]
  /// of age.
  relevant,

  /// Newest first, grouped by day.
  newest,

  /// Largest first.
  largest,
}

/// After this long a file counts half as much in [RecentFilesSort.relevant].
const relevanceHalfLife = Duration(days: 3);

/// The order of [files] for [sort], at [nowMs].
List<RecentFileInfo> sortRecentFiles(
  List<RecentFileInfo> files,
  RecentFilesSort sort,
  int nowMs,
) {
  double score(RecentFileInfo f) {
    final age = math.max(0, nowMs - f.changedMs);
    return f.bytes *
        math.pow(0.5, age / relevanceHalfLife.inMilliseconds).toDouble();
  }

  final out = [...files];
  switch (sort) {
    case RecentFilesSort.relevant:
      out.sort((a, b) => score(b).compareTo(score(a)));
    case RecentFilesSort.newest:
      out.sort((a, b) => b.changedMs.compareTo(a.changedMs));
    case RecentFilesSort.largest:
      out.sort((a, b) => b.bytes.compareTo(a.bytes));
  }
  return out;
}

/// The larger files the analyses found added or changed, with when – the
/// newest, the largest, or a mix of both – and a way to their folder.
class RecentFilesView extends StatefulWidget {
  const RecentFilesView({
    super.key,
    required this.files,
    required this.onReveal,
    this.nowMs,
  });

  /// `null` while they are read.
  final List<RecentFileInfo>? files;

  /// Opens a folder in the file manager.
  final ValueChanged<String> onReveal;

  /// The current time (tests); the clock's by default.
  final int? nowMs;

  @override
  State<RecentFilesView> createState() => _RecentFilesViewState();
}

class _RecentFilesViewState extends State<RecentFilesView> {
  RecentFilesSort _sort = RecentFilesSort.relevant;

  /// How many rows are shown; more on request.
  int _shown = _page;
  static const _page = 50;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final files = widget.files;
    if (files == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (files.isEmpty) {
      return _EmptyState(text: l10n.storageFilesEmpty);
    }
    final now = widget.nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final sorted = sortRecentFiles(files, _sort, now);
    final shown = sorted.take(_shown).toList();
    final total = files.fold<int>(0, (sum, f) => sum + f.bytes);

    final hint = switch (_sort) {
      RecentFilesSort.relevant => l10n.storageFilesSortRelevantHint,
      RecentFilesSort.newest => l10n.storageFilesSortNewestHint,
      RecentFilesSort.largest => l10n.storageFilesSortLargestHint,
    };

    // Newest first reads best by day; the other orders as one list.
    final groups = <(String?, List<RecentFileInfo>)>[];
    if (_sort == RecentFilesSort.newest) {
      for (final f in shown) {
        final day = _dayLabel(l10n, locale, f.changedMs, now);
        if (groups.isEmpty || groups.last.$1 != day) groups.add((day, []));
        groups.last.$2.add(f);
      }
    } else {
      groups.add((null, shown));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<RecentFilesSort>(
              key: const Key('storage-files-sort'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: RecentFilesSort.relevant,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: Text(
                    l10n.storageFilesSortRelevant,
                    key: const Key('storage-files-sort-relevant'),
                  ),
                ),
                ButtonSegment(
                  value: RecentFilesSort.newest,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(
                    l10n.storageFilesSortNewest,
                    key: const Key('storage-files-sort-newest'),
                  ),
                ),
                ButtonSegment(
                  value: RecentFilesSort.largest,
                  icon: const Icon(Icons.straighten, size: 18),
                  label: Text(
                    l10n.storageFilesSortLargest,
                    key: const Key('storage-files-sort-largest'),
                  ),
                ),
              ],
              selected: {_sort},
              onSelectionChanged: (s) => setState(() {
                _sort = s.first;
                _shown = _page;
              }),
            ),
            Text(
              l10n.storageFilesSummary(
                files.length,
                formatBytes(total, locale),
              ),
              key: const Key('storage-files-summary'),
              style: secondary,
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Two lines tall in every order, so switching moves nothing.
        Stack(
          children: [
            Text('\n', style: secondary, maxLines: 2),
            Text(
              hint,
              key: const Key('storage-files-hint'),
              style: secondary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final (day, list) in groups) ...[
          if (day != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
              child: Text(
                day,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          RowGroup(
            children: [
              for (final f in list)
                RecentFileRow(
                  key: Key('storage-file-${f.path}'),
                  file: f,
                  when: _sort == RecentFilesSort.newest
                      ? formatTimeOfDay(f.changedMs, locale)
                      : _ago(l10n, locale, f.changedMs, now),
                  onReveal: () => widget.onReveal(parentOf(f.path)),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (sorted.length > shown.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('storage-files-more'),
              onPressed: () => setState(() => _shown += _page),
              icon: const Icon(Icons.expand_more),
              label: Text(
                l10n.storageFilesMore(
                  math.min(_page, sorted.length - shown.length),
                ),
              ),
            ),
          ),
      ],
    );
  }

  static String _dayLabel(
    AppLocalizations l10n,
    String locale,
    int ms,
    int nowMs,
  ) {
    final day = _midnight(ms);
    final today = _midnight(nowMs);
    if (day == today) return l10n.storageFilesToday;
    if (day == today.subtract(const Duration(days: 1))) {
      return l10n.storageFilesYesterday;
    }
    return formatWeekdayDate(ms, locale);
  }

  static DateTime _midnight(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return DateTime(t.year, t.month, t.day);
  }

  static String _ago(AppLocalizations l10n, String locale, int ms, int now) {
    final age = Duration(milliseconds: math.max(0, now - ms));
    if (age < const Duration(minutes: 1)) return l10n.storageFilesJustNow;
    if (age < const Duration(hours: 1)) {
      return l10n.storageFilesMinutesAgo(age.inMinutes);
    }
    if (age < const Duration(hours: 24)) {
      return l10n.storageFilesHoursAgo(age.inHours);
    }
    return formatDateTime(ms, locale);
  }
}

/// The folder a path is in.
String parentOf(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  if (i < 0) return path;
  if (i == 0) return path.substring(0, 1);
  // Keep the separator of a drive root (`C:\`).
  if (i == 2 && path[1] == ':') return path.substring(0, 3);
  return path.substring(0, i);
}

/// Rows on one rounded surface, divided by thin lines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children, this.indent = 60});

  final List<Widget> children;

  /// Where the dividers start: past a row's leading icon.
  final double indent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: indent,
                  color: scheme.outlineVariant.withValues(alpha: .5),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// One new or changed file: what kind, its name and folder, size and when.
class RecentFileRow extends StatelessWidget {
  const RecentFileRow({
    super.key,
    required this.file,
    required this.when,
    required this.onReveal,
  });

  final RecentFileInfo file;
  final String when;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final folder = parentOf(file.path);
    final name = file.path.substring(
      math.min(file.path.length, folder.length + 1),
    );
    final gone = !file.exists;

    Widget tag(String text) => Container(
      margin: const EdgeInsetsDirectional.only(end: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSecondaryContainer,
        ),
      ),
    );

    return InkWell(
      onTap: onReveal,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: gone
                    ? scheme.surfaceContainerHighest
                    : scheme.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                fileKindIcon(name),
                size: 20,
                color: gone
                    ? scheme.onSurfaceVariant
                    : scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      decoration: gone ? TextDecoration.lineThrough : null,
                      color: gone ? scheme.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (gone) tag(l10n.storageFilesGone),
                      if (file.isCache) tag(l10n.storageChangeCache),
                      Expanded(
                        child: Text(
                          folder,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: secondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(file.bytes, locale),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(when, style: secondary),
              ],
            ),
            IconButton(
              tooltip: l10n.storageOpenFolder,
              onPressed: onReveal,
              icon: const Icon(Icons.folder_open_outlined, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

/// An icon for what kind of file [name] is, by its extension.
IconData fileKindIcon(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'mp4' || 'mkv' || 'mov' || 'avi' || 'webm' || 'm4v' => Icons.movie_outlined,
    'mp3' || 'flac' || 'wav' || 'ogg' || 'm4a' || 'aac' => Icons.audiotrack,
    'jpg' ||
    'jpeg' ||
    'png' ||
    'gif' ||
    'webp' ||
    'heic' ||
    'raw' ||
    'tif' ||
    'tiff' => Icons.image_outlined,
    'zip' ||
    '7z' ||
    'rar' ||
    'gz' ||
    'xz' ||
    'zst' ||
    'tar' ||
    'bz2' => Icons.folder_zip_outlined,
    'iso' ||
    'img' ||
    'vhd' ||
    'vhdx' ||
    'vmdk' ||
    'qcow2' ||
    'dmg' => Icons.album_outlined,
    'exe' ||
    'msi' ||
    'msix' ||
    'appx' ||
    'deb' ||
    'rpm' ||
    'appimage' ||
    'pkg' => Icons.install_desktop,
    'pdf' ||
    'doc' ||
    'docx' ||
    'odt' ||
    'txt' ||
    'md' => Icons.description_outlined,
    'db' || 'sqlite' || 'sqlite3' || 'ldb' || 'log' => Icons.storage,
    _ => Icons.insert_drive_file_outlined,
  };
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('storage-files-empty'),
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      child: Column(
        children: [
          Icon(
            Icons.history_toggle_off,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
