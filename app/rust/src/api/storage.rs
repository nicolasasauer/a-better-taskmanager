//! Storage analysis for the Flutter UI: which folders take how much space.
//!
//! The last scan stays in memory here; the UI asks for one folder at a time,
//! so a scan of a whole disk never has to cross to Dart at once.

use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

use crate::frb_generated::StreamSink;
use tm_core::storage::{ScanError, StorageScan};

static SCAN: Mutex<Option<StorageScan>> = Mutex::new(None);
static CANCEL: Mutex<Option<Arc<AtomicBool>>> = Mutex::new(None);
/// Identifies the scan [SCAN] holds, so a folder id of an older scan is
/// never read from a newer one.
static GENERATION: AtomicU32 = AtomicU32::new(0);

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
#[flutter_rust_bridge::frb(sync)]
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
