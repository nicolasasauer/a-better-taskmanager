import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' as picker;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/process_actions.dart';
import '../model/storage.dart';
import '../util/format.dart';
import 'cleanup_view.dart';
import 'file_locks_page.dart' show PathPicker;
import 'space_chart.dart';
import 'storage_changes_view.dart';

Future<String?> _pickFolder() => picker.getDirectoryPath();

/// "What takes up space?": analyses a drive or folder on demand and shows
/// which folders (and files) are the largest, one level at a time.
class StoragePage extends StatefulWidget {
  const StoragePage({
    super.key,
    this.source = const RustStorageSource(),
    this.actions = const RustProcessActions(),
    this.pickFolder = _pickFolder,
    this.now = _now,
    this.settings,
  });

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  final StorageSource source;
  final ProcessActions actions;
  final PathPicker pickFolder;

  /// The current time in ms (tests fix it).
  final int Function() now;

  /// Where the daily analysis is switched on; kept in memory without.
  final AppSettings? settings;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

enum _Phase { choose, scanning, result, error }

/// How far back the drives' fill level is shown.
enum SpaceRange {
  day(Duration(days: 1)),
  week(Duration(days: 7)),
  month(Duration(days: 30)),
  year(Duration(days: 365));

  const SpaceRange(this.length);
  final Duration length;
}

class _StoragePageState extends State<StoragePage> {
  _Phase _phase = _Phase.choose;

  /// Read when the page is shown; `null` before that.
  List<VolumeInfo>? _volumes;
  ValueListenable<TickerModeData>? _visible;
  StreamSubscription<ScanUpdate>? _scan;
  ScanUpdate? _progress;
  ScanUpdate? _done;
  ScanUpdate? _error;
  FolderInfo? _folder;

  /// 0: folders, 1: largest files, 2: cleanup suggestions.
  int _tab = 0;

  SpaceRange _range = SpaceRange.week;

  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();

  /// When each drive was last analysed, and which one the daily analysis
  /// reads now; read with the drives.
  Map<String, int?> _lastAnalysis = const {};
  String? _dailyRunning;

  @override
  void initState() {
    super.initState();
    // Off is the default in the core too.
    if (_settings.dailyScan) widget.source.setDailyScan(true);
  }

  /// The shown span and each drive's fill level in it (by mount point).
  (int, int) _span = (0, 0);
  Map<String, List<SpacePointInfo>> _space = const {};

  void _readVolumes() {
    final volumes = _volumes = widget.source.volumes();
    _lastAnalysis = {
      for (final v in volumes)
        v.mountPoint: widget.source.lastAnalysis(v.mountPoint),
    };
    _dailyRunning = widget.source.dailyScanRunning();
    unawaited(_loadSpace());
  }

  Future<void> _loadSpace() async {
    final volumes = _volumes ?? const <VolumeInfo>[];
    final to = widget.now();
    final from = to - _range.length.inMilliseconds;
    final loaded = <String, List<SpacePointInfo>>{};
    for (final v in volumes) {
      loaded[v.mountPoint] = await widget.source.space(v.mountPoint, from, to);
    }
    if (!mounted) return;
    setState(() {
      _span = (from, to);
      _space = loaded;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.getValuesNotifier(context);
    if (visible != _visible) {
      _visible?.removeListener(_onVisibility);
      _visible = visible..addListener(_onVisibility);
      _onVisibility();
    }
  }

  /// Free space changes: read the drives again whenever the page is shown.
  void _onVisibility() {
    if ((_visible?.value.enabled ?? false) && _phase == _Phase.choose) {
      setState(_readVolumes);
    }
  }

  @override
  void dispose() {
    _visible?.removeListener(_onVisibility);
    // Leaving the app mid-scan stops the walk.
    if (_phase == _Phase.scanning) widget.source.cancel();
    unawaited(_scan?.cancel());
    super.dispose();
  }

  void _start(String path) {
    unawaited(_scan?.cancel());
    setState(() {
      _phase = _Phase.scanning;
      _progress = null;
      _tab = 0;
    });
    _scan = widget.source.scan(path).listen((u) {
      if (!mounted) return;
      setState(() {
        switch (u.kind) {
          case ScanUpdateKind.progress:
            _progress = u;
          case ScanUpdateKind.done:
            _done = u;
            _folder = widget.source.folder(u.generation, 0);
            _phase = _folder == null ? _Phase.error : _Phase.result;
            _error = _folder == null ? u : null;
          default:
            _error = u;
            _phase = _Phase.error;
        }
      });
    });
  }

  Future<void> _chooseFolder() async {
    final path = await widget.pickFolder();
    if (path != null) _start(path);
  }

  void _open(int id) {
    final folder = widget.source.folder(_done!.generation, id);
    setState(() {
      _folder = folder;
      if (folder == null) {
        _phase = _Phase.error;
        _error = null;
      }
    });
  }

  Future<void> _reveal(String path) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final outcome = await widget.actions.reveal(path);
    if (outcome.status != ActionStatus.done) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.resultUnsupported)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final children = <Widget>[
      Text(l10n.storageTitle, style: theme.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text(l10n.storageIntro, style: secondary),
      const SizedBox(height: 16),
      ...switch (_phase) {
        _Phase.choose => _chooser(context),
        _Phase.scanning => [_scanning(context)],
        _Phase.result => _result(context),
        _Phase.error => _failure(context),
      },
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final child in children)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              // One left edge for everything in the column.
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: child,
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _chooser(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final volumes = _volumes ?? const <VolumeInfo>[];
    return [
      if (_volumes != null && volumes.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(l10n.storageNoVolumes),
        ),
      if (volumes.isNotEmpty) _rangeChooser(context),
      for (final v in volumes)
        _VolumeCard(
          volume: v,
          onAnalyze: () => _start(v.mountPoint),
          space: _space[v.mountPoint],
          fromMs: _span.$1,
          toMs: _span.$2,
          lastAnalysis: _lastAnalysis[v.mountPoint],
          analysing: _dailyRunning == v.mountPoint,
        ),
      if (volumes.isNotEmpty) _dailyScanSwitch(context),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: const Key('storage-choose-folder'),
          onPressed: _chooseFolder,
          icon: const Icon(Icons.folder_outlined),
          label: Text(l10n.storageChooseFolder),
        ),
      ),
    ];
  }

  Widget _dailyScanSwitch(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SwitchListTile(
      key: const Key('storage-daily-scan'),
      contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      title: Text(l10n.storageDailyScan),
      subtitle: Text(l10n.storageDailyScanHint),
      value: _settings.dailyScan,
      onChanged: (on) {
        setState(() => _settings.dailyScan = on);
        widget.source.setDailyScan(on);
      },
    );
  }

  Widget _rangeChooser(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l10n.storageSpaceTitle, style: theme.textTheme.titleSmall),
          SegmentedButton<SpaceRange>(
            key: const Key('storage-space-range'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final r in SpaceRange.values)
                ButtonSegment(
                  value: r,
                  label: Text(switch (r) {
                    SpaceRange.day => l10n.storageSpaceDay,
                    SpaceRange.week => l10n.storageSpaceWeek,
                    SpaceRange.month => l10n.storageSpaceMonth,
                    SpaceRange.year => l10n.storageSpaceYear,
                  }, key: Key('storage-space-range-${r.name}')),
                ),
            ],
            selected: {_range},
            onSelectionChanged: (s) {
              setState(() => _range = s.first);
              unawaited(_loadSpace());
            },
          ),
        ],
      ),
    );
  }

  Widget _scanning(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final p = _progress;
    return Card(
      key: const Key('storage-scanning'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.storageScanning(
                NumberFormat.decimalPattern(locale).format(p?.files ?? 0),
                formatBytes(p?.bytes ?? 0, locale),
              ),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            // Always one line, so the card doesn't change its height.
            Text(
              p?.current ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                key: const Key('storage-cancel'),
                onPressed: widget.source.cancel,
                icon: const Icon(Icons.stop),
                label: Text(l10n.storageCancel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _newScanButton(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: const Key('storage-new'),
      onPressed: () => setState(() {
        _phase = _Phase.choose;
        _readVolumes();
      }),
      icon: const Icon(Icons.arrow_back),
      label: Text(AppLocalizations.of(context).storageNewScan),
    ),
  );

  List<Widget> _failure(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = switch (_error?.kind) {
      ScanUpdateKind.notFound => l10n.storageNotFound,
      ScanUpdateKind.notAFolder => l10n.storageNotAFolder,
      ScanUpdateKind.failed => l10n.storageFailed(_error?.error ?? ''),
      _ => l10n.storageStale,
    };
    return [
      Row(
        key: const Key('storage-error'),
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
      const SizedBox(height: 8),
      _newScanButton(context),
    ];
  }

  List<Widget> _result(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final done = _done!;
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final folder = _folder!;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final seconds = (done.durationMs / 1000).ceil();

    // The way from the scanned folder down to this one.
    final trail = <FolderInfo>[folder];
    for (
      var parent = trail.first.parent;
      parent != null;
      parent = trail.first.parent
    ) {
      final f = widget.source.folder(done.generation, parent);
      if (f == null) break;
      trail.insert(0, f);
    }

    final tabs = [
      l10n.storageTabFolders,
      l10n.storageTabLargest,
      l10n.storageTabCleanup,
      l10n.storageTabChanges,
    ];
    const tabIcons = [
      Icons.folder_outlined,
      Icons.description_outlined,
      Icons.cleaning_services_outlined,
      Icons.history,
    ];
    final summary = [
      _newScanButton(context),
      const SizedBox(height: 4),
      Text(
        l10n.storageSummary(
          formatBytes(trail.first.size, locale),
          NumberFormat.decimalPattern(locale).format(trail.first.files),
          l10n.durationSeconds(seconds),
        ),
        key: const Key('storage-summary'),
        style: theme.textTheme.titleMedium,
      ),
      if (done.cancelled)
        _Note(
          icon: Icons.warning_amber,
          text: l10n.storageCancelled,
          key: const Key('storage-cancelled'),
        ),
      const SizedBox(height: 12),
      if (narrow)
        // On a phone four segments don't fit in a row: chips that wrap.
        Wrap(
          key: const Key('storage-tabs'),
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (i, label) in tabs.indexed)
              ChoiceChip(
                label: Text(label),
                selected: _tab == i,
                showCheckmark: false,
                onSelected: (_) => setState(() => _tab = i),
              ),
          ],
        )
      else
        SegmentedButton<int>(
          key: const Key('storage-tabs'),
          showSelectedIcon: false,
          segments: [
            for (final (i, label) in tabs.indexed)
              ButtonSegment(
                value: i,
                icon: Icon(tabIcons[i]),
                label: Text(label),
              ),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
      const SizedBox(height: 12),
    ];

    if (_tab == 3) {
      return [
        ...summary,
        StorageChangesView(
          key: ValueKey(done.generation),
          source: widget.source,
          generation: done.generation,
          onReveal: _reveal,
        ),
      ];
    }

    if (_tab == 2) {
      return [
        ...summary,
        CleanupView(
          key: ValueKey(done.generation),
          source: widget.source,
          generation: done.generation,
        ),
      ];
    }

    if (_tab == 1) {
      final files = widget.source.largestFiles(done.generation);
      final max = files.isEmpty ? 1 : files.first.size;
      return [
        ...summary,
        for (final f in files)
          _SizeRow(
            icon: Icons.description_outlined,
            name: _baseName(f.path),
            detail: f.path,
            size: f.size,
            share: f.size / (max == 0 ? 1 : max),
            onReveal: () => _reveal(f.path),
          ),
      ];
    }

    final total = folder.size == 0 ? 1 : folder.size;
    return [
      ...summary,
      // Breadcrumbs: each step leads back up.
      Wrap(
        key: const Key('storage-trail'),
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            key: const Key('storage-up'),
            tooltip: l10n.storageUp,
            onPressed: folder.parent == null
                ? null
                : () => _open(folder.parent!),
            icon: const Icon(Icons.arrow_upward),
          ),
          for (final (i, step) in trail.indexed) ...[
            if (i > 0)
              Icon(Icons.chevron_right, size: 18, color: secondary?.color),
            if (step.id == folder.id)
              // Where you are: plain text, not a greyed-out button.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  i == 0 ? step.path : step.name,
                  style: theme.textTheme.titleSmall,
                ),
              )
            else
              TextButton(
                onPressed: () => _open(step.id),
                child: Text(i == 0 ? step.path : step.name),
              ),
          ],
        ],
      ),
      Text(
        '${formatBytes(folder.size, locale)} · ${l10n.storageFileCount(folder.files)}',
        style: secondary,
      ),
      if (folder.unreadable > 0)
        _Note(
          icon: Icons.lock_outline,
          text: l10n.storageUnreadable(folder.unreadable),
        ),
      const SizedBox(height: 8),
      if (folder.children.isEmpty && folder.ownFiles == 0)
        Text(l10n.storageEmptyFolder),
      for (final child in folder.children)
        _SizeRow(
          key: Key('storage-folder-${child.name}'),
          icon: Icons.folder,
          name: child.name,
          detail: l10n.storageFileCount(child.files),
          size: child.size,
          share: child.size / total,
          onTap: () => _open(child.id),
          onReveal: () => _reveal(_join(folder.path, child.name)),
        ),
      if (folder.ownFiles > 0)
        _SizeRow(
          key: const Key('storage-files-here'),
          icon: Icons.description_outlined,
          name: l10n.storageFilesHere,
          detail: l10n.storageFileCount(folder.ownFiles),
          size: folder.ownSize,
          share: folder.ownSize / total,
        ),
    ];
  }
}

String _join(String folder, String name) =>
    folder.endsWith(Platform.pathSeparator) || folder.endsWith('/')
    ? '$folder$name'
    : '$folder${Platform.pathSeparator}$name';

String _baseName(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? path : path.substring(i + 1);
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _VolumeCard extends StatelessWidget {
  const _VolumeCard({
    required this.volume,
    required this.onAnalyze,
    required this.space,
    required this.fromMs,
    required this.toMs,
    required this.lastAnalysis,
    required this.analysing,
  });

  final VolumeInfo volume;

  /// When the drive was last analysed completely, if ever.
  final int? lastAnalysis;

  /// The daily analysis reads it right now.
  final bool analysing;
  final VoidCallback onAnalyze;

  /// The fill level over time; `null` while it is read.
  final List<SpacePointInfo>? space;
  final int fromMs;
  final int toMs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final used = volume.totalBytes - volume.availableBytes;
    final share = volume.totalBytes == 0 ? 0.0 : used / volume.totalBytes;
    final title = volume.name.isEmpty || volume.name == volume.mountPoint
        ? volume.mountPoint
        : '${volume.mountPoint}  ${volume.name}';
    return Card(
      key: Key('storage-volume-${volume.mountPoint}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  volume.removable ? Icons.usb : Icons.storage,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 6,
                          color: share > 0.9
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.storageVolumeFree(
                          formatBytes(volume.availableBytes, locale),
                          formatBytes(volume.totalBytes, locale),
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (analysing || lastAnalysis != null)
                        Text(
                          analysing
                              ? l10n.storageAnalysingNow
                              : l10n.storageAnalysedAt(
                                  formatDateTime(lastAnalysis!, locale),
                                ),
                          key: Key(
                            'storage-volume-status-${volume.mountPoint}',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonal(
                  onPressed: onAnalyze,
                  child: Text(l10n.storageAnalyze),
                ),
              ],
            ),
            Padding(
              // Under the name, across the card.
              padding: const EdgeInsetsDirectional.only(start: 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  // Same height whether read yet or not.
                  SizedBox(
                    height: 70,
                    child: space == null
                        ? null
                        : SpaceChart(
                            points: space!,
                            fromMs: fromMs,
                            toMs: toMs,
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A folder or file with its size and its share as a bar.
class _SizeRow extends StatelessWidget {
  const _SizeRow({
    super.key,
    required this.icon,
    required this.name,
    required this.detail,
    required this.size,
    required this.share,
    this.onTap,
    this.onReveal,
  });

  final IconData icon;
  final String name;
  final String detail;
  final int size;

  /// 0–1, relative to the folder (or the largest file).
  final double share;
  final VoidCallback? onTap;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatBytes(size, locale),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Tooltip(
                    message: l10n.storageShare(
                      formatPercent(share * 100, locale),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1),
                        minHeight: 4,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: secondary,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 48,
              child: onReveal == null
                  ? null
                  : IconButton(
                      tooltip: l10n.storageOpenFolder,
                      onPressed: onReveal,
                      icon: const Icon(Icons.open_in_new),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
