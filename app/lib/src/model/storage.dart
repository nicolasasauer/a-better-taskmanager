import '../rust/api/storage.dart' as rust;
import '../rust/api/storage.dart'
    show
        CleanOutcome,
        CleanupItem,
        FolderInfo,
        LargeFileInfo,
        AnalysisInfo,
        GrowthInfo,
        FolderSizeAt,
        RecentFileInfo,
        ScanUpdate,
        SpacePointInfo,
        StorageChangesInfo,
        VolumeInfo;

export '../rust/api/storage.dart'
    show
        AnalysisInfo,
        GrowthInfo,
        GrowthStepInfo,
        CleanOutcome,
        CleanStatus,
        FolderSizeAt,
        CleanupItem,
        CleanupKindInfo,
        FolderChild,
        FolderInfo,
        LargeFileInfo,
        RecentFileInfo,
        ScanUpdate,
        ScanUpdateKind,
        SpacePointInfo,
        StorageChangeInfo,
        StorageChangesInfo,
        VolumeInfo;

/// Storage analysis. An interface so the UI can be tested without walking
/// real folders.
abstract interface class StorageSource {
  /// The drives worth analysing. A future: a sleeping disk or a network
  /// drive can take seconds to answer.
  Future<List<VolumeInfo>> volumes();

  /// Analyses [path]; ends with a done or error update.
  Stream<ScanUpdate> scan(String path);
  void cancel();

  /// Folder [id] of scan [generation]; `null` once that scan is replaced.
  FolderInfo? folder(int generation, int id);
  List<LargeFileInfo> largestFiles(int generation);

  /// Cleanup suggestions within scan [generation]; `null` once replaced.
  Future<List<CleanupItem>?> cleanup(int generation);

  /// Cleans suggestion [index] of [cleanup] – to the recycle bin.
  Future<CleanOutcome> clean(int generation, int index);

  /// What changed since the previous analysis of the same folder; `null`
  /// once the scan is replaced or without a history.
  Future<StorageChangesInfo?> changes(int generation);

  /// How full the drive at [mountPoint] was between [fromMs] and [toMs],
  /// oldest first; empty without a history.
  Future<List<SpacePointInfo>> space(
    String mountPoint,
    int fromMs,
    int toMs, {
    int maxPoints = 600,
  });

  /// How often the fixed drives are analysed in the background, in hours
  /// (0: never).
  void setAutoScan(int everyHours);

  /// Starts or stops the live file watch; returns the folders watched.
  Future<List<String>> setFileWatch(bool enabled);

  /// Opens stored analysis [id] again, as a finished scan; `null` if gone.
  Future<ScanUpdate?> openAnalysis(int id);

  /// What changed on [root] between the analysis before [sinceMs] (or the
  /// oldest kept) and its newest one; `null` without an analysis.
  Future<StorageChangesInfo?> driveChanges(String root, int sinceMs);

  /// The stored analyses of [root], the newest first.
  Future<List<AnalysisInfo>> analyses(String root);

  /// What changed on [root] between analysis [beforeId] and its newest.
  Future<StorageChangesInfo?> changesFrom(String root, int beforeId);

  /// The size of [path] in each analysis of [root], oldest first.
  Future<List<FolderSizeAt>> folderHistory(String root, String path);

  /// When [root] grew, by how much and where: one step per pair of
  /// consecutive analyses.
  Future<GrowthInfo> growth(String root);

  /// The most recently added or changed larger files the analyses of
  /// [root] found, the newest first.
  Future<List<RecentFileInfo>> recentFiles(String root);

  /// The drive the daily analysis reads right now, if any.
  String? dailyScanRunning();

  /// When [root] was last analysed completely, by hand or daily. A future:
  /// it waits while an analysis or comparison holds the stored history.
  Future<int?> lastAnalysis(String root);

  /// Whether the computer has a battery of its own; `null`: can't tell.
  bool? hasBattery();
}

/// The real implementation, backed by the Rust core.
class RustStorageSource implements StorageSource {
  const RustStorageSource();

  @override
  Future<List<VolumeInfo>> volumes() => rust.listVolumes();

  @override
  Stream<ScanUpdate> scan(String path) => rust.startStorageScan(path: path);

  @override
  void cancel() => rust.cancelStorageScan();

  @override
  FolderInfo? folder(int generation, int id) =>
      rust.storageFolder(generation: generation, id: id);

  @override
  List<LargeFileInfo> largestFiles(int generation) =>
      rust.storageLargestFiles(generation: generation);

  @override
  Future<List<CleanupItem>?> cleanup(int generation) =>
      rust.storageCleanup(generation: generation);

  @override
  Future<CleanOutcome> clean(int generation, int index) =>
      rust.storageClean(generation: generation, index: index);

  @override
  Future<StorageChangesInfo?> changes(int generation) =>
      rust.storageChanges(generation: generation);

  @override
  Future<List<SpacePointInfo>> space(
    String mountPoint,
    int fromMs,
    int toMs, {
    int maxPoints = 600,
  }) => rust.volumeSpace(
    mountPoint: mountPoint,
    fromMs: fromMs,
    toMs: toMs,
    maxPoints: maxPoints,
  );

  @override
  void setAutoScan(int everyHours) => rust.setAutoScan(everyHours: everyHours);

  @override
  Future<ScanUpdate?> openAnalysis(int id) => rust.openStoredAnalysis(id: id);

  @override
  Future<List<String>> setFileWatch(bool enabled) =>
      rust.setFileWatch(enabled: enabled);

  @override
  Future<StorageChangesInfo?> driveChanges(String root, int sinceMs) =>
      rust.driveChanges(root: root, sinceMs: sinceMs, limit: 3);

  @override
  Future<List<AnalysisInfo>> analyses(String root) =>
      rust.driveAnalyses(root: root);

  @override
  Future<StorageChangesInfo?> changesFrom(String root, int beforeId) =>
      rust.driveChangesFrom(root: root, beforeId: beforeId, limit: 50);

  @override
  Future<List<FolderSizeAt>> folderHistory(String root, String path) =>
      rust.folderHistory(root: root, path: path);

  @override
  Future<GrowthInfo> growth(String root) =>
      rust.driveGrowth(root: root, top: 5, maxSteps: 30);

  @override
  Future<List<RecentFileInfo>> recentFiles(String root) =>
      rust.recentFiles(root: root, limit: 500);

  @override
  String? dailyScanRunning() => rust.dailyScanRunning();

  @override
  Future<int?> lastAnalysis(String root) => rust.lastAnalysisMs(root: root);

  @override
  bool? hasBattery() => rust.hasBattery();
}
