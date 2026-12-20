import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' as picker;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../model/app_settings.dart';
import '../model/process_actions.dart';
import '../model/history.dart';
import '../model/storage.dart';
import '../model/own_scans.dart';
import '../util/format.dart';
import 'cleanup_view.dart';
import 'drive_history_view.dart';
import 'file_locks_page.dart' show PathPicker;
import 'folder_treemap.dart';
import 'motion.dart';
import 'own_data_card.dart';
import 'space_chart.dart';
import 'space_dialog.dart';
import 'storage_changes_view.dart';
import 'design.dart';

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
    this.history,
  });

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  final StorageSource source;
  final ProcessActions actions;
  final PathPicker pickFolder;

  /// The current time in ms (tests fix it).
  final int Function() now;

  /// Where the daily analysis is switched on; kept in memory without.
  final AppSettings? settings;

  /// The history on disk: GlassTask's own data is shown first.
  final HistoryService? history;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

enum _Phase { choose, scanning, result, error, history }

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

  /// The page's scroll position: a new view (another folder, phase or
  /// analysis) starts at its top instead of mid-page.
  final _scroll = ScrollController();

  /// What the page shows, to notice when that changes.
  Object? _view;

  SpaceRange _range = SpaceRange.week;

  /// Whether the computer has a battery (`null`: can't tell); asked once.
  late final bool? _hasBattery = widget.source.hasBattery();

  /// The folder the shown result is of, and its stored analyses (newest
  /// first) to switch between; which of them is shown.
  String? _resultRoot;
  List<AnalysisInfo> _stored = const [];
  int? _shownId;

  /// The drive whose changes are shown ([_Phase.history]).
  String? _historyRoot;

  late final AppSettings _settings = widget.settings ?? AppSettings.inMemory();

  /// When each drive was last analysed, and which one the daily analysis
  /// reads now; read with the drives.
  Map<String, int?> _lastAnalysis = const {};
  String? _dailyRunning;

  @override
  void initState() {
    super.initState();
    // Off is the default in the core too.
    final every = _settings.autoScan.hours;
    if (every > 0) widget.source.setAutoScan(every);
  }

  /// The shown span and each drive's fill level in it (by mount point).
  (int, int) _span = (0, 0);
  Map<String, List<SpacePointInfo>> _space = const {};

  /// What grew on each drive since the start of the shown span.
  Map<String, StorageChangesInfo?> _changes = const {};

  /// Counts reads of the drives, so an older, slower read can't overwrite
  /// a newer one.
  int _volumeRead = 0;

  /// Reads the drives again, off the UI thread: a sleeping disk, a network
  /// drive or a busy history can take seconds to answer. The page keeps
  /// showing what it knew meanwhile.
  Future<void> _readVolumes() async {
    final read = ++_volumeRead;
    final volumes = await widget.source.volumes();
    final last = {
      for (final v in volumes)
        v.mountPoint: await widget.source.lastAnalysis(v.mountPoint),
    };
    if (!mounted || read != _volumeRead) return;
    setState(() {
      _volumes = volumes;
      _lastAnalysis = last;
      _dailyRunning = widget.source.dailyScanRunning();
    });
    await _loadSpace();
  }

  Future<void> _loadSpace() async {
    final volumes = _volumes ?? const <VolumeInfo>[];
    final to = widget.now();
    final from = _range.fromAt(to);
    final loaded = <String, List<SpacePointInfo>>{};
    final changes = <String, StorageChangesInfo?>{};
    for (final v in volumes) {
      loaded[v.mountPoint] = await widget.source.space(v.mountPoint, from, to);
      changes[v.mountPoint] = await widget.source.driveChanges(
        v.mountPoint,
        from,
      );
    }
    if (!mounted) return;
    setState(() {
      _span = (from, to);
      _space = loaded;
      _changes = changes;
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
      unawaited(_readVolumes());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _visible?.removeListener(_onVisibility);
    // Leaving the app mid-scan stops the walk.
    if (_phase == _Phase.scanning) {
      widget.source.cancel();
      ownScans.manualEnded();
    }
    unawaited(_scan?.cancel());
    super.dispose();
  }

  void _start(String path) {
    unawaited(_scan?.cancel());
    setState(() {
      _phase = _Phase.scanning;
      _progress = null;
      _tab = 0;
      _resultRoot = path;
      _stored = const [];
      _shownId = null;
    });
    ownScans.manualStarted(path);
    _scan = widget.source.scan(path).listen(onDone: ownScans.manualEnded, (u) {
      if (u.kind != ScanUpdateKind.progress) ownScans.manualEnded();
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
            // Just saved: the newest of the stored ones.
            if (!u.cancelled) unawaited(_loadStored(path, newest: true));
          default:
            _error = u;
            _phase = _Phase.error;
        }
      });
    });
  }

  Future<void> _loadStored(String root, {bool newest = false}) async {
    final stored = await widget.source.analyses(root);
    if (!mounted || _resultRoot != root) return;
    setState(() {
      _stored = stored;
      if (newest && stored.isNotEmpty) _shownId = stored.first.id;
    });
  }

  /// Shows stored analysis [id] of [root] again (the newest by default),
  /// without reading the drive.
  Future<void> _openStored(String root, [int? id]) async {
    final stored = await widget.source.analyses(root);
    if (!mounted || stored.isEmpty) return;
    final pick = id ?? stored.first.id;
    final u = await widget.source.openAnalysis(pick);
    if (!mounted || u == null) return;
    unawaited(_scan?.cancel());
    setState(() {
      _done = u;
      _folder = widget.source.folder(u.generation, 0);
      _phase = _folder == null ? _Phase.error : _Phase.result;
      _error = _folder == null ? u : null;
      _tab = 0;
      _resultRoot = root;
      _stored = stored;
      _shownId = pick;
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

    // Another folder, phase or analysis: back to the top, so its
    // breadcrumbs and summary are seen, and the new content fades in.
    final view = (_phase, _folder?.id, _shownId, _resultRoot);
    if (_view != null && _view != view) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients && _scroll.offset > 0) {
          _scroll.animateTo(
            0,
            duration: Motion.of(context, Motion.slow),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
    _view = view;
    final content = switch (_phase) {
      _Phase.choose => _chooser(context),
      _Phase.scanning => [_scanning(context)],
      _Phase.result => _result(context),
      _Phase.error => _failure(context),
      _Phase.history => _driveHistory(context),
    };
    final children = <Widget>[
      Text(l10n.storageTitle, style: theme.textTheme.headlineSmall),
      const SizedBox(height: Space.xs),
      Text(l10n.storageIntro, style: secondary),
      const SizedBox(height: Space.lg),
      for (final (i, c) in content.indexed)
        // Scanning updates often: no fade for its progress.
        _phase == _Phase.scanning
            ? c
            : FadeIn(key: ValueKey((view, i)), child: c),
    ];

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(Space.lg),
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
    final history = widget.history;
    return [
      // First what GlassTask itself keeps, with a way to delete it.
      if (history != null && history.directory != null) ...[
        OwnDataCard(
          history: history,
          onReveal: (path) => unawaited(_reveal(path)),
          onCleared: () => unawaited(_readVolumes()),
        ),
        const SizedBox(height: Space.md),
      ],
      if (_volumes != null && volumes.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: Text(l10n.storageNoVolumes),
        ),
      if (volumes.isNotEmpty) _rangeChooser(context),
      for (final v in volumes)
        _VolumeCard(
          volume: v,
          onAnalyze: () => _start(v.mountPoint),
          onShowAnalysis: () => unawaited(_openStored(v.mountPoint)),
          space: _space[v.mountPoint],
          changes: _changes[v.mountPoint],
          fromMs: _span.$1,
          toMs: _span.$2,
          lastAnalysis: _lastAnalysis[v.mountPoint],
          analysing: _dailyRunning == v.mountPoint,
          onHistory: () => setState(() {
            _historyRoot = v.mountPoint;
            _phase = _Phase.history;
          }),
          onReveal: (path) => unawaited(_reveal(path)),
          onOpenSpace: () => unawaited(
            showSpaceDialog(
              context,
              drive: v.name.isEmpty || v.name == v.mountPoint
                  ? v.mountPoint
                  : '${v.mountPoint}  ${v.name}',
              range: _range,
              now: widget.now,
              load: (from, to) => widget.source.space(v.mountPoint, from, to),
            ),
          ),
        ),
      if (volumes.isNotEmpty) _autoScanChooser(context),
      const SizedBox(height: Space.sm),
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

  List<Widget> _driveHistory(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final root = _historyRoot!;
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const Key('storage-history-back'),
          onPressed: () {
            setState(() => _phase = _Phase.choose);
            unawaited(_readVolumes());
          },
          icon: const Icon(Icons.arrow_back),
          label: Text(l10n.storageHistoryBack),
        ),
      ),
      const SizedBox(height: Space.sm),
      Text(l10n.storageHistoryTitle(root), style: theme.textTheme.titleMedium),
      const SizedBox(height: Space.md),
      DriveHistoryView(
        key: ValueKey(root),
        source: widget.source,
        root: root,
        onReveal: (path) => unawaited(_reveal(path)),
        nowMs: widget.now(),
      ),
    ];
  }

  Widget _autoScanChooser(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.md,
        Space.sm,
        Space.md,
        Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.storageAutoScan, style: theme.textTheme.titleSmall),
          const SizedBox(height: Space.iconGap),
          SegmentedToggle<AutoScan>(
            key: const Key('storage-auto-scan'),
            dense: true,
            options: [
              for (final a in AutoScan.values)
                ToggleOption(a, switch (a) {
                  AutoScan.off => l10n.storageAutoScanOff,
                  AutoScan.hourly => l10n.storageAutoScanHourly,
                  AutoScan.sixHours => l10n.storageAutoScanSixHours,
                  AutoScan.daily => l10n.storageAutoScanDaily,
                }, key: Key('storage-auto-scan-${a.name}')),
            ],
            selected: _settings.autoScan,
            onChanged: (v) {
              setState(() => _settings.autoScan = v);
              widget.source.setAutoScan(v.hours);
            },
          ),
          const SizedBox(height: Space.iconGap),
          Text(
            // A desktop is never on battery: no need to say so.
            _hasBattery == false
                ? l10n.storageAutoScanHintNoBattery
                : l10n.storageAutoScanHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Space.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.storageWatchFiles,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l10n.storageWatchFilesHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.md),
              Switch(
                key: const Key('storage-watch-files'),
                value: _settings.watchFiles,
                onChanged: (on) {
                  setState(() => _settings.watchFiles = on);
                  unawaited(widget.source.setFileWatch(on));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _rangeChooser(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: Wrap(
        spacing: Space.md,
        runSpacing: Space.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(l10n.storageSpaceTitle, style: theme.textTheme.titleSmall),
          SegmentedToggle<SpaceRange>(
            key: const Key('storage-space-range'),
            dense: true,
            options: [
              for (final r in SpaceRange.values)
                ToggleOption(r, switch (r) {
                  SpaceRange.day => l10n.storageSpaceDay,
                  SpaceRange.week => l10n.storageSpaceWeek,
                  SpaceRange.month => l10n.storageSpaceMonth,
                  SpaceRange.year => l10n.storageSpaceYear,
                  SpaceRange.all => l10n.storageSpaceAll,
                }, key: Key('storage-space-range-${r.name}')),
            ],
            selected: _range,
            onChanged: (v) {
              setState(() => _range = v);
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
        padding: const EdgeInsets.all(Space.lg),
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
            const SizedBox(height: Space.sm),
            const LinearProgressIndicator(),
            const SizedBox(height: Space.sm),
            // Always one line, so the card doesn't change its height.
            Text(
              p?.current ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: Space.sm),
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
      onPressed: () {
        setState(() => _phase = _Phase.choose);
        unawaited(_readVolumes());
      },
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
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text)),
        ],
      ),
      const SizedBox(height: Space.sm),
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
      const SizedBox(height: Space.xs),
      Text(
        done.storedAtMs == null
            ? l10n.storageSummary(
                formatBytes(trail.first.size, locale),
                NumberFormat.decimalPattern(locale).format(trail.first.files),
                l10n.durationSeconds(seconds),
              )
            : l10n.storageSummaryStored(
                formatBytes(trail.first.size, locale),
                NumberFormat.decimalPattern(locale).format(trail.first.files),
              ),
        key: const Key('storage-summary'),
        style: theme.textTheme.titleMedium,
      ),
      if (_stored.isNotEmpty && _resultRoot != null)
        Wrap(
          spacing: Space.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.storageAnalysisOf, style: secondary),
            DropdownButton<int>(
              key: const Key('storage-analysis-pick'),
              value: _stored.any((a) => a.id == _shownId) ? _shownId : null,
              hint: Text(l10n.storageAnalysisNow),
              items: [
                for (final (i, a) in _stored.indexed)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(
                      i == 0
                          ? l10n.storageAnalysisNewest(
                              formatDateTime(a.atMs, locale),
                              formatBytes(a.totalBytes, locale),
                            )
                          : '${formatDateTime(a.atMs, locale)} · '
                                '${formatBytes(a.totalBytes, locale)}',
                    ),
                  ),
              ],
              onChanged: (id) {
                if (id != null && id != _shownId) {
                  unawaited(_openStored(_resultRoot!, id));
                }
              },
            ),
          ],
        ),
      if (done.storedAtMs case final at?)
        _Note(
          icon: Icons.history,
          text: l10n.storageStoredNote(formatDateTime(at, locale)),
          key: const Key('storage-stored-note'),
        ),
      if (done.cancelled)
        _Note(
          icon: Icons.warning_amber,
          text: l10n.storageCancelled,
          key: const Key('storage-cancelled'),
        ),
      const SizedBox(height: Space.md),
      if (narrow)
        // On a phone four segments don't fit in a row: chips that wrap.
        Wrap(
          key: const Key('storage-tabs'),
          spacing: Space.sm,
          runSpacing: Space.xs,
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
        SegmentedToggle<int>(
          key: const Key('storage-tabs'),
          options: [
            for (final (i, label) in tabs.indexed)
              ToggleOption(i, label, icon: tabIcons[i]),
          ],
          selected: _tab,
          onChanged: (v) => setState(() => _tab = v),
        ),
      const SizedBox(height: Space.md),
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
          onReveal: (path) => unawaited(_reveal(path)),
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
    final stored = done.storedAtMs != null;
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
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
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
        folder.files == 0
            ? formatBytes(folder.size, locale)
            : '${formatBytes(folder.size, locale)} · ${l10n.storageFileCount(folder.files)}',
        style: secondary,
      ),
      if (folder.unreadable > 0)
        _Note(
          icon: Icons.lock_outline,
          text: l10n.storageUnreadable(folder.unreadable),
        ),
      const SizedBox(height: Space.sm),
      if (folder.children.isNotEmpty) ...[
        FolderTreemap(
          key: ValueKey(('treemap', done.generation)),
          folder: folder,
          lookup: (id) => widget.source.folder(done.generation, id),
          onOpen: _open,
          height: narrow ? 220 : 320,
        ),
        const SizedBox(height: Space.md),
      ],
      if (folder.children.isEmpty &&
          folder.ownFiles == 0 &&
          folder.ownSize == 0)
        Text(l10n.storageEmptyFolder),
      for (final child in folder.children)
        _SizeRow(
          key: Key('storage-folder-${child.name}'),
          icon: Icons.folder,
          name: child.name,
          // A stored analysis of an older version kept no file counts.
          detail: child.files == 0 ? '' : l10n.storageFileCount(child.files),
          size: child.size,
          share: child.size / total,
          onTap: () => _open(child.id),
          onReveal: () => _reveal(_join(folder.path, child.name)),
        ),
      if (folder.ownFiles > 0 || (stored && folder.ownSize > 0))
        _SizeRow(
          key: const Key('storage-files-here'),
          icon: Icons.description_outlined,
          // A stored analysis kept only the larger folders: the rest is here.
          name: stored ? l10n.storageSmallerHere : l10n.storageFilesHere,
          detail: folder.ownFiles == 0
              ? ''
              : l10n.storageFileCount(folder.ownFiles),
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
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: Space.iconGap),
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
    required this.onShowAnalysis,
    required this.space,
    required this.fromMs,
    required this.toMs,
    required this.lastAnalysis,
    required this.analysing,
    required this.changes,
    required this.onHistory,
    required this.onReveal,
    required this.onOpenSpace,
  });

  /// Opens the fill level in a large, zoomable view.
  final VoidCallback onOpenSpace;

  /// Opens a folder in the file manager.
  final ValueChanged<String> onReveal;

  /// What grew since the start of the shown span; `null` while read or
  /// without an analysis.
  final StorageChangesInfo? changes;

  /// Opens every change between the stored analyses.
  final VoidCallback onHistory;

  final VolumeInfo volume;

  /// When the drive was last analysed completely, if ever.
  final int? lastAnalysis;

  /// The daily analysis reads it right now.
  final bool analysing;
  final VoidCallback onAnalyze;

  /// Shows the last stored analysis again.
  final VoidCallback onShowAnalysis;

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
      margin: const EdgeInsets.only(bottom: Space.sm),
      child: Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  volume.removable ? Icons.usb : Icons.storage,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: Space.md),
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
                      const SizedBox(height: Space.iconGap),
                      ClipRRect(
                        borderRadius: Radii.small,
                        child: LinearProgressIndicator(
                          value: share,
                          minHeight: 6,
                          color: share > 0.9
                              ? theme.colorScheme.error
                              : theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(height: Space.xs),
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
                const SizedBox(width: Space.md),
                if (lastAnalysis == null)
                  FilledButton.tonal(
                    onPressed: onAnalyze,
                    child: Text(l10n.storageAnalyze),
                  )
                else
                  // The stored analysis first: it is there at once.
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FilledButton.tonalIcon(
                        key: Key('storage-show-${volume.mountPoint}'),
                        onPressed: onShowAnalysis,
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        label: Text(l10n.storageShowAnalysis),
                      ),
                      const SizedBox(height: Space.xs),
                      TextButton(
                        onPressed: onAnalyze,
                        child: Text(l10n.storageAnalyze),
                      ),
                    ],
                  ),
              ],
            ),
            Padding(
              // Under the name, across the card.
              padding: const EdgeInsetsDirectional.only(start: 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: Space.md),
                  // Same height whether read yet or not.
                  SizedBox(
                    height: 92,
                    child: space == null
                        ? null
                        : SpaceChart(
                            points: space!,
                            fromMs: fromMs,
                            toMs: toMs,
                            height: 64,
                            onOpen: space!.isEmpty ? null : onOpenSpace,
                          ),
                  ),
                  _Growth(
                    changes: changes,
                    analysed: lastAnalysis != null,
                    root: volume.mountPoint,
                    onHistory: onHistory,
                    onReveal: onReveal,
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
      borderRadius: Radii.medium,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: Space.iconGap,
          horizontal: Space.xs,
        ),
        child: Row(
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: Space.md),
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
                      const SizedBox(width: Space.sm),
                      Text(
                        formatBytes(size, locale),
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Tooltip(
                    message: l10n.storageShare(
                      formatPercent(share * 100, locale),
                    ),
                    child: ClipRRect(
                      borderRadius: Radii.small,
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1),
                        minHeight: 4,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.xxs),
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
                      icon: const Icon(Icons.folder_open_outlined),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The folders that grew most on a drive between two stored analyses,
/// without reading it again.
class _Growth extends StatelessWidget {
  const _Growth({
    required this.changes,
    required this.analysed,
    required this.root,
    required this.onHistory,
    required this.onReveal,
  });

  final VoidCallback onHistory;
  final ValueChanged<String> onReveal;

  final StorageChangesInfo? changes;
  final bool analysed;
  final String root;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toString();
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    String signed(int b) =>
        b < 0 ? '−${formatBytes(-b, locale)}' : '+${formatBytes(b, locale)}';
    final info = changes;
    final before = info?.beforeMs;
    final openHistory = Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: Key('storage-history-open-$root'),
        onPressed: onHistory,
        icon: const Icon(Icons.manage_search, size: 18),
        label: Text(l10n.storageHistoryAll),
      ),
    );
    if (info == null || before == null) {
      if (!analysed) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(
              l10n.storageGrowthLater,
              key: Key('storage-growth-later-$root'),
              style: secondary,
            ),
          ),
          openHistory,
        ],
      );
    }
    final grown = [
      for (final c in info.changes)
        if (c.delta > 0) c,
    ];
    return Column(
      key: Key('storage-growth-$root'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.sm),
        Text(
          l10n.storageGrowthSince(
            formatDateTime(before, locale),
            formatDateTime(info.afterMs, locale),
            signed(info.afterTotal - info.beforeTotal),
          ),
          style: theme.textTheme.labelLarge,
        ),
        if (grown.isEmpty)
          Text(
            l10n.storageChangesNone(formatBytes(32 << 20, locale)),
            style: secondary,
          ),
        for (final c in grown.take(3))
          Tooltip(
            message: '${c.path}\n${l10n.storageOpenFolder}',
            child: InkWell(
              key: Key('storage-growth-row-${c.path}'),
              borderRadius: Radii.small,
              onTap: c.after == null ? null : () => onReveal(c.path),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                child: Row(
                  children: [
                    Icon(Icons.trending_up, size: 16, color: scheme.primary),
                    const SizedBox(width: Space.iconGap),
                    Expanded(
                      child: Text(
                        _shortPath(c.path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    if (c.before == null) _tag(context, l10n.storageChangeNew),
                    if (c.isCache) _tag(context, l10n.storageChangeCache),
                    const SizedBox(width: Space.iconGap),
                    Text(
                      signed(c.delta),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: Space.xs),
                    Icon(
                      Icons.folder_open_outlined,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        openHistory,
      ],
    );
  }

  /// The last two parts of a path, which usually name it best.
  static String _shortPath(String path) {
    final parts = path.split(RegExp(r'[/\\]'))..removeWhere((p) => p.isEmpty);
    if (parts.length <= 2) return path;
    // Keep the separator the path itself uses, not the platform's.
    final sep = path.contains('\\') && !path.contains('/') ? '\\' : '/';
    return '…$sep${parts.sublist(parts.length - 2).join(sep)}';
  }

  static Widget _tag(BuildContext context, String text) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsetsDirectional.only(start: Space.iconGap),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.iconGap,
        vertical: 1,
      ),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: Radii.medium,
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}
