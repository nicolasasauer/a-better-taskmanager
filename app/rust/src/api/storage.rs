//! Storage analysis for the Flutter UI: which folders take how much space.
//!
//! The last scan stays in memory here; the UI asks for one folder at a time,
//! so a scan of a whole disk never has to cross to Dart at once.

use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

use crate::frb_generated::StreamSink;
use tm_core::cleanup::{CleanError, CleanupKind, CleanupMode, CleanupSuggestion};
use tm_core::storage::{ScanError, StorageScan};
use tm_core::storage_history::StorageHistory;

static SCAN: Mutex<Option<StorageScan>> = Mutex::new(None);
static CANCEL: Mutex<Option<Arc<AtomicBool>>> = Mutex::new(None);
/// Identifies the scan [SCAN] holds, so a folder id of an older scan is
/// never read from a newer one.
static GENERATION: AtomicU32 = AtomicU32::new(0);

/// Summaries of earlier scans, next to the metrics history (opened with it).
static HISTORY: Mutex<Option<StorageHistory>> = Mutex::new(None);

/// Opens the storage history in `dir`; called when the metrics history
/// opens. Without it scans are simply not remembered.
pub(crate) fn open_storage_history(dir: &Path) {
    if let Ok(h) = StorageHistory::open(dir) {
        *HISTORY.lock().unwrap() = Some(h);
    }
}

/// Closes the storage history (with the metrics history), so its file can
/// be moved or deleted.
pub(crate) fn close_storage_history() {
    *HISTORY.lock().unwrap() = None;
}

/// Deletes the remembered scans (with the rest of the history).
pub(crate) fn clear_storage_history() {
    if let Some(h) = HISTORY.lock().unwrap().as_mut() {
        let _ = h.clear();
    }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

/// Dart has no unsigned 64-bit integers.
fn i(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

/// A drive or mounted file system to analyse.
pub struct VolumeInfo {
    pub mount_point: String,
    pub name: String,
    pub total_bytes: i64,
    pub available_bytes: i64,
    pub removable: bool,
}

/// The drives (Windows) or mounted file systems (Linux) worth analysing.
/// Not sync: a sleeping disk or a network drive can take seconds to answer,
/// which must not stall the UI thread.
pub fn list_volumes() -> Vec<VolumeInfo> {
    tm_core::storage::volumes()
        .into_iter()
        .map(|v| VolumeInfo {
            mount_point: v.mount_point,
            name: v.name,
            total_bytes: i(v.total_bytes),
            available_bytes: i(v.available_bytes),
            removable: v.removable,
        })
        .collect()
}

/// When the drives' fill level was last noted (ms), see [record_volume_space].
static SPACE_CHECKED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
static SPACE_BUSY: AtomicBool = AtomicBool::new(false);

/// Whether 5 seconds have passed since `last_ms`. A clock set back counts as
/// due too, or nothing would be noted until it caught up again.
fn space_check_due(now_ms: u64, last_ms: u64) -> bool {
    now_ms.abs_diff(last_ms) >= 5_000
}

/// Notes how full each drive is, at most every 5 seconds, off the caller's
/// thread (a network drive can take a while to answer). Called with every
/// sample while the history is open.
pub(crate) fn record_volume_space() {
    let now = now_ms();
    let last = SPACE_CHECKED.load(Ordering::Relaxed);
    if !space_check_due(now, last) || HISTORY.lock().unwrap().is_none() {
        return;
    }
    if SPACE_BUSY.swap(true, Ordering::AcqRel) {
        return;
    }
    SPACE_CHECKED.store(now, Ordering::Relaxed);
    let spawned = std::thread::Builder::new()
        .name("volume-space".into())
        .spawn(|| {
            // Started from the sampling thread: don't inherit its priority.
            tm_core::storage::lower_priority();
            let volumes: Vec<(String, u64, u64)> = tm_core::storage::volumes()
                .into_iter()
                .map(|v| (v.mount_point, v.total_bytes, v.available_bytes))
                .collect();
            if let Some(h) = HISTORY.lock().unwrap().as_mut() {
                let _ = h.record_space(now_ms(), &volumes);
            }
            SPACE_BUSY.store(false, Ordering::Release);
        });
    if spawned.is_err() {
        SPACE_BUSY.store(false, Ordering::Release);
    }
}

/// Average system CPU usage of the last minute or so (f32 bits), kept up
/// by [note_load] with every sample.
static CPU_AVG: AtomicU32 = AtomicU32::new(0);
/// How often each fixed drive is analysed, in hours; 0: never.
static DAILY_EVERY: AtomicU32 = AtomicU32::new(0);
static DAILY_STARTED: AtomicBool = AtomicBool::new(false);
/// The drive the daily analysis is reading now.
static DAILY_RUNNING: Mutex<Option<String>> = Mutex::new(None);

fn cpu_avg() -> f32 {
    f32::from_bits(CPU_AVG.load(Ordering::Relaxed))
}

/// Notes the system's CPU usage of a sample, for the daily analysis to
/// tell an idle computer.
pub(crate) fn note_load(cpu_percent: f32) {
    let avg = cpu_avg() * 0.97 + cpu_percent * 0.03;
    CPU_AVG.store(avg.to_bits(), Ordering::Relaxed);
}

/// How often the fixed drives are analysed in the background, in hours
/// (0: never). A drive not analysed for that long is read – only when the
/// computer is idle and not on battery, at background priority, stopping
/// as soon as other work needs the computer or an analysis is started.
#[flutter_rust_bridge::frb(sync)]
pub fn set_auto_scan(every_hours: u32) {
    DAILY_EVERY.store(every_hours, Ordering::Relaxed);
    if every_hours > 0 && !DAILY_STARTED.swap(true, Ordering::AcqRel) {
        let started = std::thread::Builder::new()
            .name("tm-daily-scan".into())
            .spawn(daily_scans);
        if started.is_err() {
            DAILY_STARTED.store(false, Ordering::Release);
        }
    }
}

/// Whether the computer has a battery of its own (`None`: can't tell).
/// Without one the background analysis needn't say "not on battery".
#[flutter_rust_bridge::frb(sync)]
pub fn has_battery() -> Option<bool> {
    tm_core::daily_scan::has_battery()
}

/// The drive the daily analysis is reading right now, if any.
#[flutter_rust_bridge::frb(sync)]
pub fn daily_scan_running() -> Option<String> {
    DAILY_RUNNING.lock().unwrap().clone()
}

/// When `root` was last analysed completely (by hand or daily), if it was.
/// Not sync: it waits for the history, which a just-finished analysis or a
/// comparison may hold for seconds.
pub fn last_analysis_ms(root: String) -> Option<i64> {
    let guard = HISTORY.lock().unwrap();
    let scans = guard.as_ref()?.scans(&root).ok()?;
    scans.iter().map(|s| s.at_ms).max().map(i)
}

fn daily_scans() {
    use tm_core::daily_scan::{drive_asleep, next_root, on_battery, BUSY_CPU, IDLE_CPU};
    // Give the app time to settle (and the load average to fill) first.
    let mut wait = std::time::Duration::from_secs(5 * 60);
    loop {
        std::thread::sleep(wait);
        wait = std::time::Duration::from_secs(60);
        let user_scan = CANCEL.lock().unwrap().is_some();
        let every = DAILY_EVERY.load(Ordering::Relaxed);
        if every == 0 || user_scan || cpu_avg() >= IDLE_CPU || on_battery() == Some(true) {
            continue;
        }
        let root = {
            let guard = HISTORY.lock().unwrap();
            let Some(h) = guard.as_ref() else { continue };
            // A sleeping hard disk isn't woken; it is read once it runs.
            let awake: Vec<_> = tm_core::storage::volumes()
                .into_iter()
                .filter(|v| drive_asleep(&v.mount_point) != Some(true))
                .collect();
            next_root(
                &awake,
                |r| h.scans(r).ok()?.iter().map(|s| s.at_ms).max(),
                now_ms(),
                std::time::Duration::from_secs(u64::from(every) * 3600),
            )
        };
        let Some(root) = root else {
            wait = std::time::Duration::from_secs(30 * 60);
            continue;
        };
        *DAILY_RUNNING.lock().unwrap() = Some(root.clone());
        let cancel = AtomicBool::new(false);
        let mut checked = std::time::Instant::now();
        let result = tm_core::storage::scan(Path::new(&root), &cancel, |_| {
            let busy = DAILY_EVERY.load(Ordering::Relaxed) == 0
                || CANCEL.lock().unwrap().is_some()
                || cpu_avg() > BUSY_CPU;
            // Asking for the battery may start a process (macOS): rarely.
            let battery = checked.elapsed() > std::time::Duration::from_secs(30) && {
                checked = std::time::Instant::now();
                on_battery() == Some(true)
            };
            if busy || battery {
                cancel.store(true, Ordering::Relaxed);
            }
        });
        if let Ok(scan) = &result {
            if let Some(h) = HISTORY.lock().unwrap().as_mut() {
                // Not kept when it was stopped (see save).
                let _ = h.save(scan, now_ms());
            }
        }
        *DAILY_RUNNING.lock().unwrap() = None;
        if !matches!(&result, Ok(scan) if !scan.cancelled) {
            // Stopped or failed: try again later, not at once.
            wait = std::time::Duration::from_secs(30 * 60);
        }
    }
}

/// How full a drive was at a moment.
pub struct SpacePointInfo {
    pub at_ms: i64,
    pub total_bytes: i64,
    pub free_bytes: i64,
}

/// How full the drive at `mount_point` was between `from_ms` and `to_ms`,
/// oldest first (with the value just before `from_ms`). Empty without a
/// history.
pub fn volume_space(
    mount_point: String,
    from_ms: i64,
    to_ms: i64,
    max_points: u32,
) -> Vec<SpacePointInfo> {
    let u = |v: i64| u64::try_from(v).unwrap_or(0);
    let (from, to) = (u(from_ms), u(to_ms));
    let mut points = HISTORY
        .lock()
        .unwrap()
        .as_ref()
        .and_then(|h| h.space_series(&mount_point, from, to, max_points).ok())
        .unwrap_or_default();
    // While the app was closed, the background service may have noted it.
    let service = tm_core::agent::history_dir(&tm_core::agent::data_dir());
    if let Ok(h) = StorageHistory::open_read_only(&service) {
        points.extend(
            h.space_series(&mount_point, from, to, max_points)
                .unwrap_or_default(),
        );
        points.sort_by_key(|p| p.at_ms);
        // Each source starts with its value before the span: keep only the
        // latest of those.
        let inside = points
            .iter()
            .position(|p| p.at_ms >= from)
            .unwrap_or(points.len());
        if inside > 1 {
            points.drain(..inside - 1);
        }
    }
    points
        .into_iter()
        .map(|p| SpacePointInfo {
            at_ms: i(p.at_ms),
            total_bytes: i(p.total_bytes),
            free_bytes: i(p.free_bytes),
        })
        .collect()
}

pub enum ScanUpdateKind {
    /// Still running; see the counters.
    Progress,
    /// Finished (or cancelled): read the result with [storage_folder].
    Done,
    /// The path doesn't exist.
    NotFound,
    /// The path is a file.
    NotAFolder,
    Failed,
}

pub struct ScanUpdate {
    pub kind: ScanUpdateKind,
    pub files: i64,
    pub folders: i64,
    pub bytes: i64,
    /// The folder being read.
    pub current: String,
    /// For [ScanUpdateKind::Done]: identifies the result.
    pub generation: u32,
    pub cancelled: bool,
    pub duration_ms: i64,
    pub error: Option<String>,
    /// For a stored analysis opened again: when it was made.
    pub stored_at_ms: Option<i64>,
}

impl ScanUpdate {
    fn of(kind: ScanUpdateKind) -> Self {
        ScanUpdate {
            kind,
            files: 0,
            folders: 0,
            bytes: 0,
            current: String::new(),
            generation: 0,
            cancelled: false,
            duration_ms: 0,
            error: None,
            stored_at_ms: None,
        }
    }
}

/// Analyses `path` in a background thread at low priority and streams its
/// progress, ending with [ScanUpdateKind::Done] or an error. A scan that is
/// still running is cancelled first.
pub fn start_storage_scan(path: String, sink: StreamSink<ScanUpdate>) -> anyhow::Result<()> {
    let cancel = Arc::new(AtomicBool::new(false));
    if let Some(previous) = CANCEL.lock().unwrap().replace(cancel.clone()) {
        previous.store(true, Ordering::Relaxed);
    }
    std::thread::Builder::new()
        .name("tm-storage-scan".into())
        .spawn(move || {
            let result = tm_core::storage::scan(Path::new(&path), &cancel, |p| {
                let _ = sink.add(ScanUpdate {
                    files: i(p.files),
                    folders: i(p.folders),
                    bytes: i(p.bytes),
                    current: p.current.clone(),
                    ..ScanUpdate::of(ScanUpdateKind::Progress)
                });
            });
            let update = match result {
                Ok(scan) => {
                    let root = &scan.nodes[0];
                    let mut update = ScanUpdate {
                        files: i(root.files),
                        folders: scan.nodes.len() as i64,
                        bytes: i(root.size),
                        cancelled: scan.cancelled,
                        duration_ms: scan.duration.as_millis() as i64,
                        ..ScanUpdate::of(ScanUpdateKind::Done)
                    };
                    // A newer scan replaced this one: don't overwrite it.
                    let mut slot = CANCEL.lock().unwrap();
                    if slot.as_ref().is_some_and(|c| Arc::ptr_eq(c, &cancel)) {
                        *slot = None;
                        update.generation = GENERATION.fetch_add(1, Ordering::Relaxed) + 1;
                        if let Some(h) = HISTORY.lock().unwrap().as_mut() {
                            let _ = h.save(&scan, now_ms());
                        }
                        *SCAN.lock().unwrap() = Some(scan);
                    } else {
                        update.cancelled = true;
                    }
                    update
                }
                Err(ScanError::NotFound) => ScanUpdate::of(ScanUpdateKind::NotFound),
                Err(ScanError::NotAFolder) => ScanUpdate::of(ScanUpdateKind::NotAFolder),
                Err(ScanError::Os(e)) => ScanUpdate {
                    error: Some(e),
                    ..ScanUpdate::of(ScanUpdateKind::Failed)
                },
            };
            let _ = sink.add(update);
        })?;
    Ok(())
}

/// Opens stored analysis `id` again, as if it had just finished: its
/// folders (the larger ones) and largest files. `None` when it is gone.
pub fn open_stored_analysis(id: i64) -> Option<ScanUpdate> {
    let (summary, scan) = {
        let guard = HISTORY.lock().unwrap();
        guard.as_ref()?.stored_scan(id).ok()??
    };
    let update = ScanUpdate {
        files: i(summary.files),
        folders: scan.nodes.len() as i64,
        bytes: i(summary.total_bytes),
        generation: GENERATION.fetch_add(1, Ordering::Relaxed) + 1,
        stored_at_ms: Some(i(summary.at_ms)),
        ..ScanUpdate::of(ScanUpdateKind::Done)
    };
    *SCAN.lock().unwrap() = Some(scan);
    Some(update)
}

/// Stops a running scan; it ends with a [ScanUpdateKind::Done] that is
/// marked as cancelled.
pub fn cancel_storage_scan() {
    if let Some(cancel) = CANCEL.lock().unwrap().as_ref() {
        cancel.store(true, Ordering::Relaxed);
    }
}

/// A sub-folder, as listed in its parent.
pub struct FolderChild {
    pub id: u32,
    pub name: String,
    pub size: i64,
    pub files: i64,
    pub has_children: bool,
}

/// A folder of the last scan with its sub-folders, largest first.
pub struct FolderInfo {
    pub id: u32,
    pub name: String,
    pub path: String,
    pub parent: Option<u32>,
    pub size: i64,
    pub files: i64,
    /// The files directly in this folder.
    pub own_size: i64,
    pub own_files: i64,
    /// Sub-folders that couldn't be read (no permission).
    pub unreadable: u32,
    pub children: Vec<FolderChild>,
}

/// Folder `id` (0 is the scanned folder) of scan `generation`, or `None`
/// when that scan has been replaced.
#[flutter_rust_bridge::frb(sync)]
pub fn storage_folder(generation: u32, id: u32) -> Option<FolderInfo> {
    if generation != GENERATION.load(Ordering::Relaxed) {
        return None;
    }
    let guard = SCAN.lock().unwrap();
    let scan = guard.as_ref()?;
    let node = scan.nodes.get(id as usize)?;
    Some(FolderInfo {
        id,
        name: node.name.clone(),
        path: scan.path_of(id as usize).to_string_lossy().into_owned(),
        parent: node.parent.map(|p| p as u32),
        size: i(node.size),
        files: i(node.files),
        own_size: i(node.own_size),
        own_files: i(node.own_files),
        unreadable: node.unreadable,
        children: scan
            .children(id as usize)
            .into_iter()
            .map(|c| {
                let child = &scan.nodes[c];
                FolderChild {
                    id: c as u32,
                    name: child.name.clone(),
                    size: i(child.size),
                    files: i(child.files),
                    has_children: !child.children.is_empty(),
                }
            })
            .collect(),
    })
}

pub struct LargeFileInfo {
    pub path: String,
    pub size: i64,
}

/// The largest files of scan `generation`, largest first.
#[flutter_rust_bridge::frb(sync)]
pub fn storage_largest_files(generation: u32) -> Vec<LargeFileInfo> {
    if generation != GENERATION.load(Ordering::Relaxed) {
        return Vec::new();
    }
    SCAN.lock()
        .unwrap()
        .as_ref()
        .map(|s| {
            s.largest_files
                .iter()
                .map(|f| LargeFileInfo {
                    path: f.path.clone(),
                    size: i(f.size),
                })
                .collect()
        })
        .unwrap_or_default()
}

/// The cleanup suggestions of the last scan, kept so the UI can only
/// ever clean what was suggested – never an arbitrary path.
static CLEANUP: Mutex<(u32, Vec<CleanupSuggestion>)> = Mutex::new((0, Vec::new()));

pub enum CleanupKindInfo {
    BrowserCache,
    Thumbnails,
    PackageCache,
    Temp,
    CrashDumps,
    WindowsUpdate,
    RecycleBin,
    BuildFolder,
}

/// Space that can be freed; see [storage_clean].
pub struct CleanupItem {
    /// Pass to [storage_clean].
    pub index: u32,
    pub kind: CleanupKindInfo,
    /// The program or project it belongs to; may be empty.
    pub name: String,
    pub path: String,
    pub size: i64,
    pub files: i64,
    /// For build folders: days since the project was last changed.
    pub untouched_days: Option<u32>,
    pub needs_admin: bool,
    /// Cleaning empties the recycle bin, which can't be undone.
    pub permanent: bool,
}

/// Cleanup suggestions within scan `generation`, largest first, or `None`
/// when that scan has been replaced.
pub fn storage_cleanup(generation: u32) -> Option<Vec<CleanupItem>> {
    if generation != GENERATION.load(Ordering::Relaxed) {
        return None;
    }
    let found = {
        let guard = SCAN.lock().unwrap();
        tm_core::cleanup::suggestions(guard.as_ref()?)
    };
    let items = found
        .iter()
        .enumerate()
        .map(|(index, s)| CleanupItem {
            index: index as u32,
            kind: match s.kind {
                CleanupKind::BrowserCache => CleanupKindInfo::BrowserCache,
                CleanupKind::Thumbnails => CleanupKindInfo::Thumbnails,
                CleanupKind::PackageCache => CleanupKindInfo::PackageCache,
                CleanupKind::Temp => CleanupKindInfo::Temp,
                CleanupKind::CrashDumps => CleanupKindInfo::CrashDumps,
                CleanupKind::WindowsUpdate => CleanupKindInfo::WindowsUpdate,
                CleanupKind::RecycleBin => CleanupKindInfo::RecycleBin,
                CleanupKind::BuildFolder => CleanupKindInfo::BuildFolder,
            },
            name: s.name.clone(),
            path: s.path.to_string_lossy().into_owned(),
            size: i(s.size),
            files: i(s.files),
            untouched_days: s.untouched_days,
            needs_admin: s.needs_admin,
            permanent: s.mode == CleanupMode::EmptyRecycleBin,
        })
        .collect();
    *CLEANUP.lock().unwrap() = (generation, found);
    Some(items)
}

pub enum CleanStatus {
    /// Everything moved to the recycle bin (or the bin emptied).
    Done,
    /// Some items were in use and stayed.
    Partly,
    /// The folder is no longer there.
    Gone,
    AccessDenied,
    /// The suggestion no longer belongs to the current scan.
    Outdated,
    Failed,
}

pub struct CleanOutcome {
    pub status: CleanStatus,
    pub moved: i64,
    pub failed: i64,
    pub message: Option<String>,
}

/// Cleans suggestion `index` of [storage_cleanup] for scan `generation`.
pub fn storage_clean(generation: u32, index: u32) -> CleanOutcome {
    let outcome = |status, moved: u64, failed: u64, message| CleanOutcome {
        status,
        moved: i(moved),
        failed: i(failed),
        message,
    };
    let suggestion = {
        let guard = CLEANUP.lock().unwrap();
        if guard.0 != generation || generation != GENERATION.load(Ordering::Relaxed) {
            None
        } else {
            guard.1.get(index as usize).cloned()
        }
    };
    let Some(suggestion) = suggestion else {
        return outcome(CleanStatus::Outdated, 0, 0, None);
    };
    match tm_core::cleanup::clean(&suggestion) {
        Ok(r) if r.failed > 0 => outcome(CleanStatus::Partly, r.moved, r.failed, None),
        Ok(r) => outcome(CleanStatus::Done, r.moved, 0, None),
        Err(CleanError::NotFound) => outcome(CleanStatus::Gone, 0, 0, None),
        Err(CleanError::AccessDenied) => outcome(CleanStatus::AccessDenied, 0, 0, None),
        Err(CleanError::Refused) => outcome(CleanStatus::Failed, 0, 0, None),
        Err(CleanError::Failed(e)) => outcome(CleanStatus::Failed, 0, 0, Some(e)),
    }
}

/// A folder that grew or shrank since an earlier analysis.
pub struct StorageChangeInfo {
    pub path: String,
    /// `None`: new, or too small to be remembered then.
    pub before: Option<i64>,
    /// `None`: gone, or too small to be remembered now.
    pub after: Option<i64>,
    pub delta: i64,
    /// A cache or temporary folder.
    pub is_cache: bool,
}

/// What changed in the scanned folder since its previous analysis.
pub struct StorageChangesInfo {
    /// Analyses of this folder that are remembered, this one included.
    pub scans: u32,
    /// The analysis compared with; `None` for the first one.
    pub before_ms: Option<i64>,
    /// The newer analysis (0 without one).
    pub after_ms: i64,
    pub before_total: i64,
    pub after_total: i64,
    pub changes: Vec<StorageChangeInfo>,
}

/// Changes smaller than this are not listed.
const MIN_CHANGE: u64 = 32 << 20;

/// Compares scan `generation` with the previous analysis of the same
/// folder; `None` when that scan has been replaced or no history is open.
pub fn storage_changes(generation: u32) -> Option<StorageChangesInfo> {
    if generation != GENERATION.load(Ordering::Relaxed) {
        return None;
    }
    let (root, total) = {
        let guard = SCAN.lock().unwrap();
        let scan = guard.as_ref()?;
        (
            scan.root_path.clone(),
            scan.nodes.first().map_or(0, |n| n.size),
        )
    };
    let guard = HISTORY.lock().unwrap();
    changes_info(guard.as_ref()?, &root, None, total, 50)
}

/// What changed on the drive (or folder) `root` between the analysis
/// before `since_ms` (or the oldest kept) and its newest one – without
/// reading it again. `None` without at least one analysis.
pub fn drive_changes(root: String, since_ms: i64, limit: u32) -> Option<StorageChangesInfo> {
    let guard = HISTORY.lock().unwrap();
    let history = guard.as_ref()?;
    let scans = history.scans(&root).ok()?;
    let newest = scans.first()?;
    let since = u64::try_from(since_ms).unwrap_or(0);
    let before = scans
        .iter()
        .skip(1)
        .find(|s| s.at_ms <= since)
        .or_else(|| scans.last().filter(|s| s.id != newest.id))
        .map(|s| s.id);
    if before.is_none() {
        return changes_info(history, &root, None, newest.total_bytes, limit as usize);
    }
    changes_info(history, &root, before, newest.total_bytes, limit as usize)
}

/// A stored analysis of a drive or folder.
pub struct AnalysisInfo {
    pub id: i64,
    pub at_ms: i64,
    pub total_bytes: i64,
}

/// The stored analyses of `root`, the newest first.
pub fn drive_analyses(root: String) -> Vec<AnalysisInfo> {
    let guard = HISTORY.lock().unwrap();
    let Some(history) = guard.as_ref() else {
        return Vec::new();
    };
    history
        .scans(&root)
        .unwrap_or_default()
        .into_iter()
        .map(|s| AnalysisInfo {
            id: s.id,
            at_ms: i(s.at_ms),
            total_bytes: i(s.total_bytes),
        })
        .collect()
}

/// What changed on `root` between analysis `before_id` and its newest one.
pub fn drive_changes_from(root: String, before_id: i64, limit: u32) -> Option<StorageChangesInfo> {
    let guard = HISTORY.lock().unwrap();
    let history = guard.as_ref()?;
    let total = history.scans(&root).ok()?.first()?.total_bytes;
    changes_info(history, &root, Some(before_id), total, limit as usize)
}

/// How a drive changed from one stored analysis to the next.
pub struct GrowthStepInfo {
    /// The earlier analysis, to compare with in detail.
    pub before_id: i64,
    pub before_ms: i64,
    pub after_ms: i64,
    pub before_total: i64,
    pub after_total: i64,
    /// The change in each of [`GrowthInfo::groups`], then the rest.
    pub by_group: Vec<i64>,
}

/// When a drive grew, by how much and where.
pub struct GrowthInfo {
    /// The folders that changed the most, the largest change first.
    pub groups: Vec<String>,
    /// Oldest first.
    pub steps: Vec<GrowthStepInfo>,
}

/// How `root` changed over its stored analyses: the newest `max_steps`
/// steps, each split by the `top` folders that changed the most.
pub fn drive_growth(root: String, top: u32, max_steps: u32) -> GrowthInfo {
    let guard = HISTORY.lock().unwrap();
    let growth = guard
        .as_ref()
        .and_then(|h| {
            h.growth(&root, 3, top as usize, max_steps as usize, MIN_CHANGE)
                .ok()
        })
        .unwrap_or_default();
    GrowthInfo {
        groups: growth.groups,
        steps: growth
            .steps
            .into_iter()
            .map(|s| GrowthStepInfo {
                before_id: s.before.id,
                before_ms: i(s.before.at_ms),
                after_ms: i(s.after.at_ms),
                before_total: i(s.before.total_bytes),
                after_total: i(s.after.total_bytes),
                by_group: s.by_group,
            })
            .collect(),
    }
}

/// A folder's size in one analysis; `None` when it was too small to be
/// kept then (or didn't exist).
pub struct FolderSizeAt {
    pub at_ms: i64,
    pub bytes: Option<i64>,
}

/// The size of `path` in every stored analysis of `root`, oldest first.
pub fn folder_history(root: String, path: String) -> Vec<FolderSizeAt> {
    let guard = HISTORY.lock().unwrap();
    let Some(history) = guard.as_ref() else {
        return Vec::new();
    };
    let sizes: std::collections::HashMap<u64, u64> = history
        .folder_series(&root, &path)
        .unwrap_or_default()
        .into_iter()
        .collect();
    let mut scans = history.scans(&root).unwrap_or_default();
    scans.reverse();
    scans
        .into_iter()
        .map(|s| FolderSizeAt {
            at_ms: i(s.at_ms),
            bytes: sizes.get(&s.at_ms).copied().map(i),
        })
        .collect()
}

/// A larger file that an analysis found added or changed.
pub struct RecentFileInfo {
    pub path: String,
    pub bytes: i64,
    /// When it was created or last written, whichever is later.
    pub changed_ms: i64,
    /// It is still there (not deleted since).
    pub exists: bool,
    /// It lies in a cache or temporary folder.
    pub is_cache: bool,
}

/// The most recently added or changed larger files the analyses of `root`
/// found, the newest first, at most `limit`.
pub fn recent_files(root: String, limit: u32) -> Vec<RecentFileInfo> {
    let mut files = HISTORY
        .lock()
        .unwrap()
        .as_ref()
        .and_then(|h| h.recent_files(&root, limit as usize).ok())
        .unwrap_or_default();
    // The background service sees whole drives, also while the app is closed.
    let service = tm_core::agent::history_dir(&tm_core::agent::data_dir());
    if let Ok(h) = StorageHistory::open_read_only(&service) {
        files.extend(h.recent_files(&root, limit as usize).unwrap_or_default());
        // Newest first; each file once, as last changed.
        files.sort_by(|a, b| b.changed_ms.cmp(&a.changed_ms).then(a.path.cmp(&b.path)));
        let mut seen = std::collections::HashSet::new();
        files.retain(|f| seen.insert(f.path.clone()));
        files.truncate(limit as usize);
    }
    files
        .into_iter()
        .map(|f| RecentFileInfo {
            exists: std::path::Path::new(&f.path).exists(),
            is_cache: tm_core::storage_history::is_cache_path(&f.path),
            bytes: i(f.size),
            changed_ms: i(f.changed_ms),
            path: f.path,
        })
        .collect()
}

fn changes_info(
    history: &StorageHistory,
    root: &str,
    before: Option<i64>,
    total: u64,
    limit: usize,
) -> Option<StorageChangesInfo> {
    let scans = history.scans(root).ok()?;
    let count = scans.len() as u32;
    let after_ms = scans.first().map_or(0, |s| i(s.at_ms));
    let changes = history.changes(root, before, MIN_CHANGE, limit).ok()?;
    Some(match changes {
        None => StorageChangesInfo {
            scans: count,
            before_ms: None,
            after_ms,
            before_total: 0,
            after_total: i(total),
            changes: Vec::new(),
        },
        Some(c) => StorageChangesInfo {
            scans: count,
            before_ms: Some(i(c.before.at_ms)),
            after_ms: i(c.after.at_ms),
            before_total: i(c.before.total_bytes),
            after_total: i(c.after.total_bytes),
            changes: c
                .changes
                .iter()
                .map(|f| StorageChangeInfo {
                    path: f.path.clone(),
                    before: f.before.map(i),
                    after: f.after.map(i),
                    delta: f.delta(),
                    is_cache: f.is_cache(),
                })
                .collect(),
        },
    })
}

/// The live file watch, while it runs.
static WATCH: Mutex<Option<tm_core::file_watch::FileWatch>> = Mutex::new(None);

/// What the live file watch noticed since the UI last asked.
static ACTIVITY: Mutex<Vec<tm_core::file_watch::Activity>> = Mutex::new(Vec::new());

/// Something notable the live file watch saw happen.
pub struct FileActivityInfo {
    /// `bigFile` or `cacheGrew`.
    pub kind: String,
    pub at_ms: i64,
    /// The file, or the cache folder.
    pub path: String,
    /// The file's size, or how much the cache grew.
    pub bytes: i64,
}

/// The drive a path is on, of `mounts` (the longest that contains it).
/// Starts or stops watching for big new files and growing caches as they
/// happen. Returns the folders watched (empty when off or not possible).
pub fn set_file_watch(enabled: bool) -> Vec<String> {
    let mut slot = WATCH.lock().unwrap();
    *slot = None;
    if !enabled {
        return Vec::new();
    }
    let mounts: Vec<String> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| v.mount_point)
        .collect();
    let started = tm_core::file_watch::FileWatch::start(
        tm_core::file_watch::default_roots(),
        move |activity, recent| {
            if !activity.is_empty() {
                let mut queue = ACTIVITY.lock().unwrap();
                queue.extend(activity);
                let over = queue.len().saturating_sub(1000);
                queue.drain(..over);
            }
            if recent.is_empty() {
                return;
            }
            let mut by_drive: std::collections::HashMap<&String, Vec<_>> = Default::default();
            for f in recent {
                if let Some(m) = tm_core::storage::mount_of(&mounts, &f.path) {
                    by_drive.entry(m).or_default().push(f);
                }
            }
            if let Some(h) = HISTORY.lock().unwrap().as_mut() {
                for (root, files) in by_drive {
                    let _ = h.note_files(root, &files);
                }
            }
        },
    );
    let Some((watch, roots)) = started else {
        return Vec::new();
    };
    *slot = Some(watch);
    roots
        .into_iter()
        .map(|r| r.to_string_lossy().into_owned())
        .collect()
}

/// What was handed to the UI lately (by the app's watch and from the
/// background service), so nothing is shown twice.
static SHOWN: Mutex<Vec<tm_core::file_watch::Activity>> = Mutex::new(Vec::new());

/// How far back the background service's events are looked for: they are
/// written a little after they happen.
const SERVICE_LOOKBACK_MS: u64 = 5 * 60_000;

/// What was noticed since the last call, oldest first: by the app's own
/// watch, and by the background service (which sees whole drives).
pub fn take_file_activity() -> Vec<FileActivityInfo> {
    let mut new = std::mem::take(&mut *ACTIVITY.lock().unwrap());
    let now = now_ms();
    let mut shown = SHOWN.lock().unwrap();
    shown.retain(|a| now.saturating_sub(a.at_ms) <= 2 * SERVICE_LOOKBACK_MS);
    shown.extend(new.iter().cloned());
    let service = super::history::agent_file_events(now.saturating_sub(SERVICE_LOOKBACK_MS), now);
    for a in service {
        if !shown.iter().any(|s| s.same_as(&a)) {
            shown.push(a.clone());
            new.push(a);
        }
    }
    drop(shown);
    new.sort_by_key(|a| a.at_ms);
    new.into_iter()
        .map(|a| FileActivityInfo {
            kind: a.kind.name().into(),
            at_ms: i(a.at_ms),
            path: a.path,
            bytes: i(a.bytes),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn space_checks_resume_after_the_clock_went_back() {
        assert!(!space_check_due(10_000, 8_000));
        assert!(space_check_due(13_000, 8_000));
        assert!(space_check_due(1_000, 3_600_000), "clock set back an hour");
    }
}
