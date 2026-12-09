//! Live file changes: notices big new files and fast-growing caches the
//! moment they appear, without administrator rights and without scanning.
//!
//! The operating system reports changes in the watched folders
//! (ReadDirectoryChangesW on Windows, FSEvents on macOS, inotify on Linux).
//! A changed file is looked at once it has been quiet for [`SETTLE`] – a
//! download still being written is reported once it is complete – and
//! turns into an [`Activity`] when it is big ([`BIG_FILE`]) or when a cache
//! folder grew by [`CACHE_GROWTH`] within [`CACHE_WINDOW`]. Files of
//! [`RECENT_MIN_BYTES`] or more are passed on as [`RecentFile`]s, so the
//! list of new files is up to date between analyses.
//!
//! On Windows and macOS one watch covers a whole tree at almost no cost. On
//! Linux inotify needs one watch per folder, so only the usual places for
//! downloads, media and caches are watched, to a limited depth
//! ([`LINUX_DEPTH`], [`LINUX_FOLDERS`]).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::storage::{RecentFile, RECENT_MIN_BYTES};
use crate::storage_history::is_cache_path;

/// A changed file is looked at once nothing changed it for this long.
pub const SETTLE: Duration = Duration::from_secs(5);

/// Files from this size on are reported as soon as they appear.
pub const BIG_FILE: u64 = 100 << 20;

/// A cache folder that grows by this much…
pub const CACHE_GROWTH: u64 = 256 << 20;

/// …within this long is reported.
pub const CACHE_WINDOW: Duration = Duration::from_secs(15 * 60);

/// How deep folders are watched on Linux, below each watched place.
pub const LINUX_DEPTH: usize = 4;

/// At most this many folders are watched on Linux.
pub const LINUX_FOLDERS: usize = 8000;

/// At most this many files' sizes are remembered (to tell growth). Each
/// costs a path and its entry, roughly 200 bytes: 30 000 are about 6 MB.
/// A build or a package manager can touch far more; then they are all
/// forgotten, and a file seen again counts from its size then (its growth
/// before is not counted).
const KNOWN_FILES: usize = 30_000;

/// At most this many changed files wait to be looked at: those of the
/// last few seconds, until they have been quiet for [`SETTLE`].
const PENDING_FILES: usize = 20_000;

/// What a change was.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActivityKind {
    /// A big file appeared or grew past [`BIG_FILE`]; `bytes` is its size.
    BigFile,
    /// A cache folder grew by `bytes` within [`CACHE_WINDOW`].
    CacheGrew,
}

/// Something notable that happened to the files.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Activity {
    pub kind: ActivityKind,
    pub at_ms: u64,
    /// The file, or the cache folder.
    pub path: String,
    pub bytes: u64,
}

impl ActivityKind {
    /// The stable name events of this kind are stored under.
    pub fn name(self) -> &'static str {
        match self {
            Self::BigFile => "bigFile",
            Self::CacheGrew => "cacheGrew",
        }
    }

    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "bigFile" => Some(Self::BigFile),
            "cacheGrew" => Some(Self::CacheGrew),
            _ => None,
        }
    }
}

impl Activity {
    /// As an event of the history; its detail is `<bytes> <path>`.
    pub fn to_event(&self) -> crate::history_store::StoredEvent {
        crate::history_store::StoredEvent {
            timestamp_ms: self.at_ms,
            kind: self.kind.name().into(),
            process: None,
            pid: None,
            percent: None,
            detail: Some(format!("{} {}", self.bytes, self.path)),
        }
    }

    /// Back from a stored event, if it is one of ours.
    pub fn from_event(e: &crate::history_store::StoredEvent) -> Option<Self> {
        let kind = ActivityKind::from_name(&e.kind)?;
        let (bytes, path) = e.detail.as_deref()?.split_once(' ')?;
        Some(Self {
            kind,
            at_ms: e.timestamp_ms,
            path: path.into(),
            bytes: bytes.parse().ok()?,
        })
    }

    /// Whether `other` reports the same thing (seen by the app and by the
    /// background service alike, a little apart).
    pub fn same_as(&self, other: &Activity) -> bool {
        self.kind == other.kind
            && self.path == other.path
            && self.at_ms.abs_diff(other.at_ms) <= 60_000
    }
}

#[derive(Debug)]
struct Pending {
    last_ms: u64,
    /// It was created (or renamed into place) rather than written to.
    created: bool,
}

#[derive(Debug)]
struct Bucket {
    start_ms: u64,
    bytes: u64,
}

/// Turns reported changes into [`Activity`]: the logic of the watcher,
/// without the operating system (so it can be tested).
#[derive(Debug, Default)]
pub struct Tracker {
    pending: HashMap<PathBuf, Pending>,
    known: HashMap<PathBuf, u64>,
    caches: HashMap<PathBuf, Bucket>,
}

impl Tracker {
    pub fn new() -> Self {
        Self::default()
    }

    /// `path` was created (or moved here) at `at_ms`.
    pub fn created(&mut self, path: PathBuf, at_ms: u64) {
        self.note(path, at_ms, true);
    }

    /// `path` was written to at `at_ms`.
    pub fn modified(&mut self, path: PathBuf, at_ms: u64) {
        self.note(path, at_ms, false);
    }

    /// `path` is gone (deleted or moved away).
    pub fn removed(&mut self, path: &Path) {
        self.pending.remove(path);
        self.known.remove(path);
    }

    fn note(&mut self, path: PathBuf, at_ms: u64, created: bool) {
        if self.pending.len() >= PENDING_FILES && !self.pending.contains_key(&path) {
            return;
        }
        let p = self.pending.entry(path).or_insert(Pending {
            last_ms: at_ms,
            created,
        });
        p.last_ms = p.last_ms.max(at_ms);
        p.created |= created;
    }

    /// Looks at the files that have been quiet for [`SETTLE`] at `now_ms`;
    /// `size` gives a path's size if it is a file. Returns what is notable
    /// and the files of [`RECENT_MIN_BYTES`] or more that came or grew.
    pub fn settle(
        &mut self,
        now_ms: u64,
        size: impl Fn(&Path) -> Option<u64>,
    ) -> (Vec<Activity>, Vec<RecentFile>) {
        let quiet = now_ms.saturating_sub(SETTLE.as_millis() as u64);
        let ready: Vec<PathBuf> = self
            .pending
            .iter()
            .filter(|(_, p)| p.last_ms <= quiet)
            .map(|(path, _)| path.clone())
            .collect();
        let mut activity = Vec::new();
        let mut recent = Vec::new();
        for path in ready {
            let Some(p) = self.pending.remove(&path) else {
                continue;
            };
            let Some(now) = size(&path) else {
                self.known.remove(&path);
                continue;
            };
            if self.known.len() >= KNOWN_FILES && !self.known.contains_key(&path) {
                self.known.clear();
            }
            // A file written to that we didn't know yet existed before: its
            // size so far is not growth.
            let before = match self.known.insert(path.clone(), now) {
                Some(b) => b,
                None if p.created => 0,
                None => now,
            };
            let grew = now.saturating_sub(before);
            let text = path.to_string_lossy().into_owned();
            if now >= BIG_FILE && before < BIG_FILE {
                activity.push(Activity {
                    kind: ActivityKind::BigFile,
                    at_ms: p.last_ms,
                    path: text.clone(),
                    bytes: now,
                });
            }
            if now >= RECENT_MIN_BYTES && grew > 0 {
                recent.push(RecentFile {
                    changed_ms: p.last_ms,
                    size: now,
                    path: text.clone(),
                });
            }
            if grew > 0 {
                if let Some(cache) = cache_folder(&path) {
                    let bucket = self.caches.entry(cache.clone()).or_insert(Bucket {
                        start_ms: p.last_ms,
                        bytes: 0,
                    });
                    if p.last_ms.saturating_sub(bucket.start_ms) > CACHE_WINDOW.as_millis() as u64 {
                        *bucket = Bucket {
                            start_ms: p.last_ms,
                            bytes: 0,
                        };
                    }
                    bucket.bytes += grew;
                    if bucket.bytes >= CACHE_GROWTH {
                        activity.push(Activity {
                            kind: ActivityKind::CacheGrew,
                            at_ms: p.last_ms,
                            path: cache.to_string_lossy().into_owned(),
                            bytes: bucket.bytes,
                        });
                        self.caches.remove(&cache);
                    }
                }
            }
        }
        self.caches
            .retain(|_, b| now_ms.saturating_sub(b.start_ms) <= CACHE_WINDOW.as_millis() as u64);
        activity.sort_by_key(|a| a.at_ms);
        (activity, recent)
    }
}

/// The cache or temporary folder a path is in: the path up to and including
/// its first part that names one (`…/.cache`, `…\Temp`), plus the next
/// part, which usually names the program (`…/.cache/google-chrome`).
pub fn cache_folder(path: &Path) -> Option<PathBuf> {
    let parts: Vec<_> = path.components().collect();
    let at = parts.iter().position(|c| {
        let name = c.as_os_str().to_string_lossy();
        is_cache_path(&name)
    })?;
    // The program's folder, if the file isn't directly in the cache.
    let end = if at + 2 < parts.len() { at + 2 } else { at + 1 };
    Some(parts[..end].iter().collect())
}

#[cfg_attr(target_os = "android", allow(dead_code))]
fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

/// Where to watch: whole fixed drives on Windows, the home folder on macOS,
/// the usual folders for downloads, media and caches on Linux.
pub fn default_roots() -> Vec<PathBuf> {
    imp::default_roots()
}

/// A running watcher; stops when dropped.
pub struct FileWatch {
    stop: std::sync::Arc<std::sync::atomic::AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl FileWatch {
    /// Starts watching `roots` on a thread of its own and hands what is
    /// notable to `report`, together with the larger files that came or
    /// grew. Returns the roots that could be watched along with the
    /// watcher, or `None` when none could.
    pub fn start(
        roots: Vec<PathBuf>,
        report: impl FnMut(Vec<Activity>, Vec<RecentFile>) + Send + 'static,
    ) -> Option<(Self, Vec<PathBuf>)> {
        imp::start(roots, report)
    }
}

impl Drop for FileWatch {
    fn drop(&mut self) {
        self.stop.store(true, std::sync::atomic::Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

#[cfg(not(target_os = "android"))]
mod imp {
    use super::*;
    use notify::event::{EventKind, ModifyKind, RenameMode};
    use notify::{RecursiveMode, Watcher};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{mpsc, Arc};

    pub(super) fn start(
        roots: Vec<PathBuf>,
        mut report: impl FnMut(Vec<Activity>, Vec<RecentFile>) + Send + 'static,
    ) -> Option<(FileWatch, Vec<PathBuf>)> {
        let (tx, rx) = mpsc::channel::<notify::Result<notify::Event>>();
        let mut watcher = notify::recommended_watcher(tx).ok()?;
        let mut watched = Vec::new();
        let mut folders = 0usize;
        for root in &roots {
            if watch(&mut watcher, root, &mut folders) {
                watched.push(root.clone());
            }
        }
        if watched.is_empty() {
            return None;
        }
        let stop = Arc::new(AtomicBool::new(false));
        let flag = stop.clone();
        let tree = watched.clone();
        let thread = std::thread::Builder::new()
            .name("tm-file-watch".into())
            .spawn(move || {
                crate::storage::lower_priority();
                let mut tracker = Tracker::new();
                let mut last_settle = 0;
                while !flag.load(Ordering::Relaxed) {
                    match rx.recv_timeout(Duration::from_millis(500)) {
                        Ok(Ok(event)) => {
                            let at = now_ms();
                            on_event(&mut tracker, &mut watcher, &tree, &mut folders, event, at);
                        }
                        Ok(Err(_)) => {}
                        Err(mpsc::RecvTimeoutError::Timeout) => {}
                        Err(mpsc::RecvTimeoutError::Disconnected) => break,
                    }
                    let now = now_ms();
                    if now.saturating_sub(last_settle) >= 1000 {
                        last_settle = now;
                        let (activity, recent) = tracker.settle(now, file_size);
                        if !activity.is_empty() || !recent.is_empty() {
                            report(activity, recent);
                        }
                    }
                }
                drop(watcher);
            })
            .ok()?;
        Some((
            FileWatch {
                stop,
                thread: Some(thread),
            },
            watched,
        ))
    }

    fn file_size(path: &Path) -> Option<u64> {
        let meta = std::fs::symlink_metadata(path).ok()?;
        meta.is_file().then_some(meta.len())
    }

    fn on_event(
        tracker: &mut Tracker,
        watcher: &mut notify::RecommendedWatcher,
        roots: &[PathBuf],
        folders: &mut usize,
        event: notify::Event,
        at: u64,
    ) {
        match event.kind {
            EventKind::Create(_) | EventKind::Modify(ModifyKind::Name(RenameMode::To)) => {
                for p in event.paths {
                    if cfg!(target_os = "linux") && p.is_dir() {
                        watch_below(watcher, roots, &p, folders);
                    }
                    tracker.created(p, at);
                }
            }
            EventKind::Modify(ModifyKind::Name(RenameMode::Both)) => {
                let mut paths = event.paths.into_iter();
                if let Some(from) = paths.next() {
                    tracker.removed(&from);
                }
                for p in paths {
                    tracker.created(p, at);
                }
            }
            EventKind::Modify(ModifyKind::Name(RenameMode::From)) | EventKind::Remove(_) => {
                for p in &event.paths {
                    tracker.removed(p);
                }
            }
            EventKind::Modify(ModifyKind::Metadata(_)) | EventKind::Access(_) => {}
            EventKind::Modify(_) | EventKind::Any | EventKind::Other => {
                for p in event.paths {
                    tracker.modified(p, at);
                }
            }
        }
    }

    #[cfg(not(target_os = "linux"))]
    fn watch(watcher: &mut notify::RecommendedWatcher, root: &Path, _: &mut usize) -> bool {
        watcher.watch(root, RecursiveMode::Recursive).is_ok()
    }

    #[cfg(not(target_os = "linux"))]
    fn watch_below(_: &mut notify::RecommendedWatcher, _: &[PathBuf], _: &Path, _: &mut usize) {}

    /// inotify needs a watch per folder: walks `root` to [`LINUX_DEPTH`],
    /// up to [`LINUX_FOLDERS`] in all, skipping hidden folders below the
    /// top (except caches).
    #[cfg(target_os = "linux")]
    fn watch(watcher: &mut notify::RecommendedWatcher, root: &Path, folders: &mut usize) -> bool {
        if watcher.watch(root, RecursiveMode::NonRecursive).is_err() {
            return false;
        }
        *folders += 1;
        let mut queue = std::collections::VecDeque::from([(root.to_path_buf(), 0usize)]);
        while let Some((dir, depth)) = queue.pop_front() {
            if depth >= LINUX_DEPTH {
                continue;
            }
            let Ok(entries) = std::fs::read_dir(&dir) else {
                continue;
            };
            for entry in entries.flatten() {
                if *folders >= LINUX_FOLDERS {
                    return true;
                }
                let Ok(kind) = entry.file_type() else {
                    continue;
                };
                if !kind.is_dir() {
                    continue;
                }
                let path = entry.path();
                if watcher.watch(&path, RecursiveMode::NonRecursive).is_ok() {
                    *folders += 1;
                    queue.push_back((path, depth + 1));
                }
            }
        }
        true
    }

    /// A folder created below a watched place is watched too, within the
    /// depth and the number of folders.
    #[cfg(target_os = "linux")]
    fn watch_below(
        watcher: &mut notify::RecommendedWatcher,
        roots: &[PathBuf],
        dir: &Path,
        folders: &mut usize,
    ) {
        let Some(root) = roots.iter().find(|r| dir.starts_with(r)) else {
            return;
        };
        let depth = dir.components().count() - root.components().count();
        if depth <= LINUX_DEPTH
            && *folders < LINUX_FOLDERS
            && watcher.watch(dir, RecursiveMode::NonRecursive).is_ok()
        {
            *folders += 1;
        }
    }

    #[cfg(windows)]
    pub(super) fn default_roots() -> Vec<PathBuf> {
        crate::storage::volumes()
            .into_iter()
            .filter(|v| !v.removable)
            .map(|v| PathBuf::from(v.mount_point))
            .collect()
    }

    #[cfg(target_os = "macos")]
    pub(super) fn default_roots() -> Vec<PathBuf> {
        std::env::var_os("HOME")
            .map(PathBuf::from)
            .into_iter()
            .collect()
    }

    #[cfg(target_os = "linux")]
    pub(super) fn default_roots() -> Vec<PathBuf> {
        let Some(home) = std::env::var_os("HOME").map(PathBuf::from) else {
            return Vec::new();
        };
        let mut roots: Vec<PathBuf> = Vec::new();
        // The folders the desktop named (they are translated), then the
        // usual English names.
        let dirs = std::fs::read_to_string(home.join(".config/user-dirs.dirs")).unwrap_or_default();
        for key in [
            "DOWNLOAD",
            "DESKTOP",
            "VIDEOS",
            "PICTURES",
            "MUSIC",
            "DOCUMENTS",
        ] {
            let named = dirs.lines().find_map(|l| {
                let value = l.strip_prefix(&format!("XDG_{key}_DIR="))?;
                let value = value.trim().trim_matches('"');
                Some(PathBuf::from(
                    value.replace("$HOME", &home.to_string_lossy()),
                ))
            });
            if let Some(p) = named {
                roots.push(p);
            }
        }
        for name in [
            "Downloads",
            "Desktop",
            "Videos",
            "Pictures",
            "Music",
            "Documents",
        ] {
            roots.push(home.join(name));
        }
        roots.push(home.join(".cache"));
        roots.push(std::env::temp_dir());
        roots.retain(|p| p.is_dir() && p != &home);
        let mut unique: Vec<PathBuf> = Vec::new();
        for r in roots {
            if !unique.iter().any(|u| r.starts_with(u)) {
                unique.retain(|u| !u.starts_with(&r));
                unique.push(r);
            }
        }
        unique
    }

    #[cfg(not(any(windows, target_os = "macos", target_os = "linux")))]
    pub(super) fn default_roots() -> Vec<PathBuf> {
        Vec::new()
    }
}

#[cfg(target_os = "android")]
mod imp {
    use super::*;

    pub(super) fn start(
        _: Vec<PathBuf>,
        _: impl FnMut(Vec<Activity>, Vec<RecentFile>) + Send + 'static,
    ) -> Option<(FileWatch, Vec<PathBuf>)> {
        None
    }

    pub(super) fn default_roots() -> Vec<PathBuf> {
        Vec::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MB: u64 = 1 << 20;
    const S: u64 = 1000;

    fn sizes<'a>(table: &'a [(&'a str, u64)]) -> impl Fn(&Path) -> Option<u64> + 'a {
        move |p: &Path| {
            table
                .iter()
                .find(|(name, _)| Path::new(name) == p)
                .map(|&(_, size)| size)
        }
    }

    #[test]
    fn a_big_download_is_reported_once_it_is_complete() {
        let mut t = Tracker::new();
        let file = PathBuf::from("/home/me/Downloads/game.iso");
        t.created(file.clone(), 0);
        for s in 1..20 {
            t.modified(file.clone(), s * S);
        }
        // Still being written: nothing yet.
        let (a, _) = t.settle(21 * S, sizes(&[("/home/me/Downloads/game.iso", 50 * MB)]));
        assert!(a.is_empty());
        let (a, recent) = t.settle(25 * S, sizes(&[("/home/me/Downloads/game.iso", 4000 * MB)]));
        assert_eq!(
            a,
            vec![Activity {
                kind: ActivityKind::BigFile,
                at_ms: 19 * S,
                path: "/home/me/Downloads/game.iso".into(),
                bytes: 4000 * MB,
            }]
        );
        assert_eq!(recent.len(), 1);
        assert_eq!(recent[0].changed_ms, 19 * S);
        // Written to again later: not new, not reported again.
        t.modified(file, 100 * S);
        let (a, _) = t.settle(
            200 * S,
            sizes(&[("/home/me/Downloads/game.iso", 4001 * MB)]),
        );
        assert!(a.is_empty());
    }

    #[test]
    fn a_known_big_file_written_to_is_not_new() {
        let mut t = Tracker::new();
        t.modified("/data/db.sqlite".into(), 0);
        let (a, recent) = t.settle(10 * S, sizes(&[("/data/db.sqlite", 900 * MB)]));
        assert!(a.is_empty());
        assert!(recent.is_empty(), "no growth seen yet");
    }

    #[test]
    fn a_cache_that_grows_fast_is_reported() {
        let mut t = Tracker::new();
        let mut table = Vec::new();
        let names: Vec<String> = (0..30)
            .map(|i| format!("/home/me/.cache/chrome/Default/Cache/f{i}"))
            .collect();
        for (i, n) in names.iter().enumerate() {
            t.created(n.into(), i as u64 * 10 * S);
            table.push((n.as_str(), 10 * MB));
        }
        let (a, _) = t.settle(400 * S, sizes(&table));
        assert_eq!(a.len(), 1);
        assert_eq!(a[0].kind, ActivityKind::CacheGrew);
        assert_eq!(Path::new(&a[0].path), Path::new("/home/me/.cache/chrome"));
        assert!(a[0].bytes >= CACHE_GROWTH);
    }

    #[test]
    fn slow_cache_growth_is_not_reported() {
        let mut t = Tracker::new();
        let mut table = Vec::new();
        let names: Vec<String> = (0..30).map(|i| format!("/tmp/x/f{i}")).collect();
        for (i, n) in names.iter().enumerate() {
            // One file every 2 minutes: 300 MB in an hour.
            t.created(n.into(), i as u64 * 120 * S);
            table.push((n.as_str(), 10 * MB));
            let _ = t.settle(i as u64 * 120 * S + 10 * S, sizes(&table));
        }
        let (a, _) = t.settle(4000 * S, sizes(&table));
        assert!(a.is_empty());
    }

    #[test]
    fn removed_files_are_forgotten() {
        let mut t = Tracker::new();
        t.created("/a/big.bin".into(), 0);
        t.removed(Path::new("/a/big.bin"));
        let (a, _) = t.settle(10 * S, sizes(&[("/a/big.bin", 500 * MB)]));
        assert!(a.is_empty());
    }

    #[test]
    fn names_the_cache_folder_of_a_program() {
        assert_eq!(
            cache_folder(Path::new("/home/me/.cache/chrome/Default/x")),
            Some(PathBuf::from("/home/me/.cache/chrome"))
        );
        assert_eq!(
            cache_folder(Path::new("/home/me/.cache/x")),
            Some(PathBuf::from("/home/me/.cache"))
        );
        assert_eq!(cache_folder(Path::new("/home/me/Videos/a.mp4")), None);
    }

    #[test]
    fn watches_a_folder_and_reports_a_big_file() {
        let dir = std::env::temp_dir().join(format!("tm-watch-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        let Some((watch, roots)) = FileWatch::start(vec![dir.clone()], move |a, r| {
            let _ = tx.send((a, r));
        }) else {
            return; // no watcher on this system
        };
        assert_eq!(roots, vec![dir.clone()]);
        let file = dir.join("big.bin");
        let f = std::fs::File::create(&file).unwrap();
        f.set_len(BIG_FILE + MB).unwrap();
        drop(f);
        let (activity, _) = rx
            .recv_timeout(SETTLE + Duration::from_secs(10))
            .expect("reported");
        assert_eq!(activity[0].kind, ActivityKind::BigFile);
        assert!(activity[0].path.ends_with("big.bin"));
        drop(watch);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn activities_are_stored_as_events_and_read_back() {
        let a = Activity {
            kind: ActivityKind::BigFile,
            at_ms: 1000,
            path: "/home/me/Downloads/a b.iso".into(),
            bytes: 5 << 30,
        };
        let e = a.to_event();
        assert_eq!(e.kind, "bigFile");
        assert_eq!(
            e.detail.as_deref(),
            Some("5368709120 /home/me/Downloads/a b.iso")
        );
        assert_eq!(Activity::from_event(&e), Some(a.clone()));
        let later = Activity {
            at_ms: 30_000,
            ..a.clone()
        };
        assert!(a.same_as(&later));
        let much_later = Activity {
            at_ms: 120_000,
            ..a.clone()
        };
        assert!(!a.same_as(&much_later));
    }
}
