//! Storage analysis: which folders take how much space.
//!
//! Without administrator rights this walks the folders once, on demand
//! only, in a background thread at the lowest CPU and I/O priority, so the
//! computer stays responsive while it runs. The result is a tree of folders
//! (files are only summed up, so even a full disk fits in memory) plus the
//! largest files found.
//!
//! The walk doesn't follow links or junctions and stays on the file system
//! it started on (no `/proc`, no network mounts below `/`). Files with more
//! than one hard link are counted once.

use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

/// A folder in a [`StorageScan`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DirNode {
    pub name: String,
    /// The folder it is in; `None` for the scanned folder itself.
    pub parent: Option<usize>,
    /// Bytes of everything inside, sub-folders included.
    pub size: u64,
    /// Bytes of the files directly in this folder.
    pub own_size: u64,
    /// Files inside, sub-folders included.
    pub files: u64,
    /// Files directly in this folder.
    pub own_files: u64,
    pub children: Vec<usize>,
    /// Folders inside that couldn't be read (no permission).
    pub unreadable: u32,
}

/// A large file found by a scan.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct LargeFile {
    pub size: u64,
    pub path: String,
}

/// A file that was added or changed recently, found by a scan.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct RecentFile {
    /// When it was created or last written, whichever is later, in
    /// milliseconds since the Unix epoch.
    pub changed_ms: u64,
    pub size: u64,
    pub path: String,
}

/// The result of [`scan`]: folders in an arena, the root at index 0.
#[derive(Debug, Clone, Default)]
pub struct StorageScan {
    pub root_path: String,
    pub nodes: Vec<DirNode>,
    /// The largest files, largest first.
    pub largest_files: Vec<LargeFile>,
    /// The most recently added or changed files of at least
    /// [`RECENT_MIN_BYTES`], newest first.
    pub recent_files: Vec<RecentFile>,
    /// The scan was stopped before it finished; sizes are too small.
    pub cancelled: bool,
    pub duration: Duration,
}

impl StorageScan {
    /// The folder's children, largest first.
    pub fn children(&self, node: usize) -> Vec<usize> {
        let mut out = self
            .nodes
            .get(node)
            .map(|n| n.children.clone())
            .unwrap_or_default();
        out.sort_by_key(|&c| Reverse(self.nodes[c].size));
        out
    }

    /// The full path of a folder.
    pub fn path_of(&self, node: usize) -> PathBuf {
        let mut names = Vec::new();
        let mut cur = Some(node);
        while let Some(i) = cur {
            let n = &self.nodes[i];
            if n.parent.is_some() {
                names.push(n.name.as_str());
            }
            cur = n.parent;
        }
        let mut path = PathBuf::from(&self.root_path);
        for name in names.into_iter().rev() {
            path.push(name);
        }
        path
    }
}

/// How far a running scan has got.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ScanProgress {
    pub files: u64,
    pub folders: u64,
    pub bytes: u64,
    /// The folder being read.
    pub current: String,
}

#[derive(Debug)]
pub enum ScanError {
    NotFound,
    NotAFolder,
    Os(String),
}

impl std::fmt::Display for ScanError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            ScanError::NotFound => f.write_str("folder not found"),
            ScanError::NotAFolder => f.write_str("not a folder"),
            ScanError::Os(e) => f.write_str(e),
        }
    }
}

impl std::error::Error for ScanError {}

/// How many of the largest files a scan keeps.
pub const LARGEST_FILES: usize = 100;

/// How many of the most recently changed files a scan keeps.
pub const RECENT_FILES: usize = 1000;

/// Smaller files are not kept as recently changed: they only add up in
/// their folder's size.
pub const RECENT_MIN_BYTES: u64 = 1 << 20;

/// How often [`scan`] reports progress.
const PROGRESS_EVERY: Duration = Duration::from_millis(200);

/// Walks `root` and sums up the sizes of its folders. Call it on a thread
/// of its own: it lowers that thread's priority. Stops early (with
/// [`StorageScan::cancelled`]) once `cancel` is set.
pub fn scan(
    root: &Path,
    cancel: &AtomicBool,
    mut progress: impl FnMut(&ScanProgress),
) -> Result<StorageScan, ScanError> {
    let meta = std::fs::metadata(root).map_err(|e| match e.kind() {
        std::io::ErrorKind::NotFound => ScanError::NotFound,
        _ => ScanError::Os(e.to_string()),
    })?;
    if !meta.is_dir() {
        return Err(ScanError::NotAFolder);
    }
    lower_priority();
    let started = Instant::now();
    let device = imp::device(&meta);
    let mut state = Walk {
        nodes: vec![DirNode {
            name: root.to_string_lossy().into_owned(),
            parent: None,
            size: 0,
            own_size: 0,
            files: 0,
            own_files: 0,
            children: Vec::new(),
            unreadable: 0,
        }],
        largest: BinaryHeap::new(),
        recent: BinaryHeap::new(),
        seen_links: HashSet::new(),
        progress: ScanProgress::default(),
        last_report: Instant::now(),
    };
    // Depth-first with an explicit stack: deep trees can't overflow it.
    let mut stack = vec![(0usize, root.to_path_buf())];
    let mut cancelled = false;
    while let Some((node, path)) = stack.pop() {
        if cancel.load(Ordering::Relaxed) {
            cancelled = true;
            break;
        }
        state.progress.folders += 1;
        if state.last_report.elapsed() >= PROGRESS_EVERY {
            state.progress.current = path.to_string_lossy().into_owned();
            progress(&state.progress);
            state.last_report = Instant::now();
        }
        let Ok(entries) = std::fs::read_dir(&path) else {
            if let Some(parent) = state.nodes[node].parent {
                state.nodes[parent].unreadable += 1;
            }
            continue;
        };
        for entry in entries.flatten() {
            let Ok(meta) = entry.metadata() else { continue };
            let kind = meta.file_type();
            if kind.is_symlink() || imp::is_reparse_point(&meta) {
                continue;
            }
            if kind.is_dir() {
                if device.is_some() && imp::device(&meta) != device {
                    continue; // another file system mounted here
                }
                let child = state.nodes.len();
                state.nodes.push(DirNode {
                    name: entry.file_name().to_string_lossy().into_owned(),
                    parent: Some(node),
                    size: 0,
                    own_size: 0,
                    files: 0,
                    own_files: 0,
                    children: Vec::new(),
                    unreadable: 0,
                });
                state.nodes[node].children.push(child);
                stack.push((child, entry.path()));
            } else if kind.is_file() {
                if let Some(key) = imp::hard_link_key(&meta) {
                    if !state.seen_links.insert(key) {
                        continue;
                    }
                }
                let size = meta.len();
                let n = &mut state.nodes[node];
                n.own_size += size;
                n.own_files += 1;
                state.progress.files += 1;
                state.progress.bytes += size;
                state.consider_large(size, || entry.path());
                if size >= RECENT_MIN_BYTES {
                    state.consider_recent(changed_ms(&meta), size, || entry.path());
                }
            }
        }
    }
    // Sum up from the leaves: children always come after their parent.
    for i in 0..state.nodes.len() {
        let n = &mut state.nodes[i];
        n.size = n.own_size;
        n.files = n.own_files;
    }
    for i in (1..state.nodes.len()).rev() {
        let (size, files) = (state.nodes[i].size, state.nodes[i].files);
        let parent = state.nodes[i].parent.expect("only the root has no parent");
        state.nodes[parent].size += size;
        state.nodes[parent].files += files;
    }
    let mut largest: Vec<LargeFile> = state.largest.into_iter().map(|Reverse(f)| f).collect();
    largest.sort_by(|a, b| b.cmp(a));
    let mut recent: Vec<RecentFile> = state.recent.into_iter().map(|Reverse(f)| f).collect();
    recent.sort_by(|a, b| b.cmp(a));
    Ok(StorageScan {
        root_path: root.to_string_lossy().into_owned(),
        nodes: state.nodes,
        largest_files: largest,
        recent_files: recent,
        cancelled,
        duration: started.elapsed(),
    })
}

struct Walk {
    nodes: Vec<DirNode>,
    /// The largest files so far, smallest on top.
    largest: BinaryHeap<Reverse<LargeFile>>,
    /// The most recently changed files so far, oldest on top.
    recent: BinaryHeap<Reverse<RecentFile>>,
    seen_links: HashSet<(u64, u64)>,
    progress: ScanProgress,
    last_report: Instant,
}

impl Walk {
    fn consider_large(&mut self, size: u64, path: impl FnOnce() -> PathBuf) {
        if self.largest.len() >= LARGEST_FILES {
            match self.largest.peek() {
                Some(Reverse(smallest)) if smallest.size >= size => return,
                _ => {
                    self.largest.pop();
                }
            }
        }
        self.largest.push(Reverse(LargeFile {
            size,
            path: path().to_string_lossy().into_owned(),
        }));
    }
}

impl Walk {
    fn consider_recent(&mut self, changed_ms: u64, size: u64, path: impl FnOnce() -> PathBuf) {
        if self.recent.len() >= RECENT_FILES {
            match self.recent.peek() {
                Some(Reverse(oldest)) if oldest.changed_ms >= changed_ms => return,
                _ => {
                    self.recent.pop();
                }
            }
        }
        self.recent.push(Reverse(RecentFile {
            changed_ms,
            size,
            path: path().to_string_lossy().into_owned(),
        }));
    }
}

/// When a file was created or last written, whichever is later: a copied
/// or downloaded file can keep an old modification time, but it is new.
fn changed_ms(meta: &std::fs::Metadata) -> u64 {
    let ms = |t: std::io::Result<std::time::SystemTime>| {
        t.ok()
            .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
            .map_or(0, |d| d.as_millis() as u64)
    };
    ms(meta.modified()).max(ms(meta.created()))
}

/// The mount point `path` lies on: the longest of `mounts` it starts with
/// (case-insensitive on Windows).
pub fn mount_of<'a>(mounts: &'a [String], path: &str) -> Option<&'a String> {
    let fold = |s: &str| {
        if cfg!(windows) {
            s.to_lowercase()
        } else {
            s.to_owned()
        }
    };
    let path = fold(path);
    let is_sep = |c: char| c == '/' || (cfg!(windows) && c == '\\');
    mounts
        .iter()
        .filter(|m| {
            // Whole folder names only: `/home` is not the mount of `/home2`.
            let m = fold(m);
            path.strip_prefix(m.as_str()).is_some_and(|rest| {
                rest.is_empty() || m.ends_with(is_sep) || rest.starts_with(is_sep)
            })
        })
        .max_by_key(|m| m.len())
}

/// Lowers the calling thread's CPU and I/O priority, so a scan doesn't slow
/// down anything else (CONCEPT 2.5: usable under full load).
pub fn lower_priority() {
    imp::lower_priority();
}

#[cfg(unix)]
mod imp {
    use std::os::unix::fs::MetadataExt;

    pub(super) fn device(meta: &std::fs::Metadata) -> Option<u64> {
        Some(meta.dev())
    }

    pub(super) fn is_reparse_point(_: &std::fs::Metadata) -> bool {
        false
    }

    pub(super) fn hard_link_key(meta: &std::fs::Metadata) -> Option<(u64, u64)> {
        (meta.nlink() > 1).then(|| (meta.dev(), meta.ino()))
    }

    pub(super) fn lower_priority() {
        #[cfg(target_os = "linux")]
        // SAFETY: plain syscalls on the calling thread; failures are ignored
        // (the scan still works, only at normal priority).
        unsafe {
            let tid = libc::syscall(libc::SYS_gettid) as libc::id_t;
            libc::setpriority(libc::PRIO_PROCESS, tid, 19);
            // ioprio_set(IOPRIO_WHO_PROCESS, tid, IOPRIO_CLASS_IDLE)
            const IOPRIO_CLASS_IDLE: libc::c_long = 3;
            const IOPRIO_WHO_PROCESS: libc::c_long = 1;
            libc::syscall(
                libc::SYS_ioprio_set,
                IOPRIO_WHO_PROCESS,
                tid as libc::c_long,
                IOPRIO_CLASS_IDLE << 13,
            );
        }
    }
}

#[cfg(windows)]
mod imp {
    use std::os::windows::fs::MetadataExt;
    use windows_sys::Win32::Storage::FileSystem::FILE_ATTRIBUTE_REPARSE_POINT;
    use windows_sys::Win32::System::Threading::{
        GetCurrentThread, SetThreadPriority, THREAD_MODE_BACKGROUND_BEGIN,
    };

    pub(super) fn device(_: &std::fs::Metadata) -> Option<u64> {
        // Mounted folders are reparse points, which are skipped anyway.
        None
    }

    pub(super) fn is_reparse_point(meta: &std::fs::Metadata) -> bool {
        meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0
    }

    pub(super) fn hard_link_key(_: &std::fs::Metadata) -> Option<(u64, u64)> {
        // Reading link counts needs a handle per file: too slow for a walk.
        None
    }

    pub(super) fn lower_priority() {
        // SAFETY: affects only the calling thread; lowers CPU, I/O and
        // memory priority until the thread ends.
        unsafe { SetThreadPriority(GetCurrentThread(), THREAD_MODE_BACKGROUND_BEGIN) };
    }
}

#[cfg(not(any(unix, windows)))]
mod imp {
    pub(super) fn device(_: &std::fs::Metadata) -> Option<u64> {
        None
    }
    pub(super) fn is_reparse_point(_: &std::fs::Metadata) -> bool {
        false
    }
    pub(super) fn hard_link_key(_: &std::fs::Metadata) -> Option<(u64, u64)> {
        None
    }
    pub(super) fn lower_priority() {}
}

/// A drive or mounted file system to analyse.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Volume {
    pub mount_point: String,
    pub name: String,
    pub total_bytes: u64,
    pub available_bytes: u64,
    pub removable: bool,
}

/// The drives (Windows) or mounted file systems (Linux) worth analysing:
/// no pseudo or tiny system file systems, each mount once.
pub fn volumes() -> Vec<Volume> {
    let Ok(disks) = sysinfo::Disks::new_with_refreshed_list() else {
        return Vec::new();
    };
    let mut seen = HashSet::new();
    let mut out: Vec<Volume> = disks
        .iter()
        .filter(|d| d.total_space() > 0)
        .filter(|d| {
            let fs = d.file_system().to_string_lossy().to_lowercase();
            !matches!(
                fs.as_str(),
                "tmpfs" | "devtmpfs" | "squashfs" | "overlay" | "proc" | "sysfs" | "efivarfs"
            )
        })
        .filter(|d| {
            let mount = d.mount_point().to_string_lossy();
            !(mount.starts_with("/boot") || mount.starts_with("/snap/"))
        })
        .filter(|d| seen.insert(d.mount_point().to_path_buf()))
        .map(|d| Volume {
            mount_point: d.mount_point().to_string_lossy().into_owned(),
            name: d.name().to_string_lossy().into_owned(),
            total_bytes: d.total_space(),
            available_bytes: d.available_space(),
            removable: d.is_removable(),
        })
        .collect();
    out.sort_by(|a, b| a.mount_point.cmp(&b.mount_point));
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mount_of_matches_whole_folder_names_only() {
        let m = vec![
            "/".to_string(),
            "/home".to_string(),
            "/media/usb".to_string(),
        ];
        assert_eq!(mount_of(&m, "/home2/a.iso"), Some(&m[0]));
        assert_eq!(mount_of(&m, "/media/usb2/b"), Some(&m[0]));
        assert_eq!(mount_of(&m, "/home/me/c"), Some(&m[1]));
        assert_eq!(mount_of(&m, "/home"), Some(&m[1]));
        assert_eq!(mount_of(&m, "/media/usb/d"), Some(&m[2]));
    }
    use std::fs;

    struct TempDir(PathBuf);

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn temp(tag: &str) -> TempDir {
        let dir = std::env::temp_dir().join(format!("tm-storage-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        TempDir(dir)
    }

    fn write(path: &Path, bytes: usize) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, vec![0u8; bytes]).unwrap();
    }

    #[test]
    fn sums_up_folders() {
        let d = temp("sum");
        write(&d.0.join("a.bin"), 100);
        write(&d.0.join("big/one.bin"), 5000);
        write(&d.0.join("big/inner/two.bin"), 3000);
        write(&d.0.join("small/x.txt"), 10);
        fs::create_dir_all(d.0.join("empty")).unwrap();

        let scan = scan(&d.0, &AtomicBool::new(false), |_| {}).unwrap();
        let root = &scan.nodes[0];
        assert_eq!(root.size, 8110);
        assert_eq!(root.files, 4);
        assert_eq!(root.own_size, 100);
        assert_eq!(root.own_files, 1);
        assert!(!scan.cancelled);

        let names: Vec<&str> = scan
            .children(0)
            .iter()
            .map(|&c| scan.nodes[c].name.as_str())
            .collect();
        assert_eq!(names, ["big", "small", "empty"], "largest first");
        let big = scan.children(0)[0];
        assert_eq!(scan.nodes[big].size, 8000);
        assert_eq!(scan.path_of(big), d.0.join("big"));
        let inner = scan.children(big)[0];
        assert_eq!(scan.path_of(inner), d.0.join("big").join("inner"));

        let largest: Vec<u64> = scan.largest_files.iter().map(|f| f.size).collect();
        assert_eq!(largest, [5000, 3000, 100, 10]);
        assert_eq!(
            PathBuf::from(&scan.largest_files[0].path),
            d.0.join("big").join("one.bin")
        );
    }

    #[test]
    fn keeps_recently_changed_files_newest_first() {
        let d = temp("recent");
        let mb = RECENT_MIN_BYTES as usize;
        write(&d.0.join("small.txt"), 100);
        let soon = std::time::SystemTime::now() + Duration::from_secs(3600);
        for (name, hours) in [("old.iso", 1u64), ("new.iso", 3), ("mid.iso", 2)] {
            let path = d.0.join("dl").join(name);
            write(&path, mb);
            fs::File::options()
                .write(true)
                .open(&path)
                .unwrap()
                .set_modified(soon + Duration::from_secs(hours * 3600))
                .unwrap();
        }
        let scan = scan(&d.0, &AtomicBool::new(false), |_| {}).unwrap();
        let names: Vec<&str> = scan
            .recent_files
            .iter()
            .map(|f| f.path.rsplit(['/', '\\']).next().unwrap())
            .collect();
        assert_eq!(names, ["new.iso", "mid.iso", "old.iso"]);
        assert!(scan.recent_files.iter().all(|f| f.size == mb as u64));
    }

    #[test]
    fn keeps_only_the_largest_files() {
        let d = temp("largest");
        for i in 0..(LARGEST_FILES + 20) {
            write(&d.0.join(format!("f{i}")), i + 1);
        }
        let scan = scan(&d.0, &AtomicBool::new(false), |_| {}).unwrap();
        assert_eq!(scan.largest_files.len(), LARGEST_FILES);
        assert_eq!(scan.largest_files[0].size, (LARGEST_FILES + 20) as u64);
        assert_eq!(scan.largest_files.last().unwrap().size, 21);
    }

    #[test]
    fn stops_when_cancelled() {
        let d = temp("cancel");
        write(&d.0.join("a/b.bin"), 10);
        let scan = scan(&d.0, &AtomicBool::new(true), |_| {}).unwrap();
        assert!(scan.cancelled);
        assert_eq!(scan.nodes[0].size, 0);
    }

    #[test]
    fn refuses_files_and_missing_paths() {
        let d = temp("refuse");
        write(&d.0.join("f"), 1);
        let no = AtomicBool::new(false);
        assert!(matches!(
            scan(&d.0.join("f"), &no, |_| {}),
            Err(ScanError::NotAFolder)
        ));
        assert!(matches!(
            scan(&d.0.join("missing"), &no, |_| {}),
            Err(ScanError::NotFound)
        ));
    }

    #[cfg(unix)]
    #[test]
    fn skips_links_and_counts_hard_links_once() {
        let d = temp("links");
        write(&d.0.join("data/file.bin"), 1000);
        fs::hard_link(d.0.join("data/file.bin"), d.0.join("data/again.bin")).unwrap();
        std::os::unix::fs::symlink(d.0.join("data"), d.0.join("loop")).unwrap();
        let scan = scan(&d.0, &AtomicBool::new(false), |_| {}).unwrap();
        assert_eq!(scan.nodes[0].size, 1000);
        assert_eq!(scan.nodes.len(), 2, "the link isn't followed");
    }

    #[cfg(unix)]
    #[test]
    fn counts_unreadable_folders() {
        use std::os::unix::fs::PermissionsExt;
        // Root can read everything; then there's nothing to check.
        if unsafe { libc::geteuid() } == 0 {
            return;
        }
        let d = temp("unreadable");
        write(&d.0.join("locked/x"), 1);
        fs::set_permissions(d.0.join("locked"), fs::Permissions::from_mode(0o000)).unwrap();
        let scan = scan(&d.0, &AtomicBool::new(false), |_| {}).unwrap();
        fs::set_permissions(d.0.join("locked"), fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(scan.nodes[0].unreadable, 1);
    }

    #[test]
    fn lists_volumes() {
        // Every test machine has at least one real file system.
        let v = volumes();
        assert!(!v.is_empty());
        assert!(v.iter().all(|v| v.total_bytes > 0));
    }
}
