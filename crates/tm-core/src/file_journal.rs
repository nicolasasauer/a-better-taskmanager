//! Live file changes for the background service: notices big new files and
//! fast-growing caches on whole drives, also while the app is closed.
//!
//! The service has the rights the app lacks, so it reads what the system
//! records for a whole file system instead of watching chosen folders
//! ([`crate::file_watch`]):
//!
//! - **Windows:** the NTFS change journal (USN journal). Windows writes
//!   every change to it anyway; the service only reads the new entries. It
//!   keeps the position it read up to, so after a restart (e.g. a reboot) it
//!   catches up on what changed meanwhile – as far back as the journal goes.
//! - **Linux:** fanotify on every fixed file system (needs root).
//!
//! What is read goes through the same [`Tracker`] as the app's own watch:
//! a file is looked at once it has been quiet for a few seconds, and big
//! files, growing caches and new files of [`RECENT_MIN_BYTES`] or more are
//! reported.
//!
//! [`RECENT_MIN_BYTES`]: crate::storage::RECENT_MIN_BYTES

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::time::Duration;

use crate::file_watch::{Activity, Tracker};
use crate::storage::RecentFile;

/// At most this many folders' paths are kept, so a change needs no lookup
/// of its folder (about 200 bytes each, 4 MB); beyond, they are forgotten
/// and looked up again as changes come.
#[cfg(any(target_os = "linux", windows))]
const FOLDER_PATHS: usize = 20_000;

/// What happened to a file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Change {
    /// Created, or moved or renamed into place.
    Created,
    /// Written to.
    Modified,
    /// Deleted, or moved away.
    Removed,
}

/// Whether `path` is one of our own files (the app's and the service's
/// databases), which change all the time and are not news.
pub fn is_own_file(path: &Path) -> bool {
    path.components().any(|c| {
        let name = c.as_os_str().to_string_lossy().to_lowercase();
        name.contains("a-better-taskmanager")
            || name.contains("a_better_taskmanager")
            || name.contains("abettertaskmanager")
    })
}

/// Feeds a change into the tracker, leaving out our own files.
fn note(tracker: &mut Tracker, change: Change, path: PathBuf, at_ms: u64) {
    if is_own_file(&path) {
        return;
    }
    match change {
        Change::Created => tracker.created(path, at_ms),
        Change::Modified => tracker.modified(path, at_ms),
        Change::Removed => tracker.removed(&path),
    }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

fn file_size(path: &Path) -> Option<u64> {
    let meta = std::fs::symlink_metadata(path).ok()?;
    meta.is_file().then_some(meta.len())
}

/// Reads the drives' changes on its own thread until dropped.
pub struct FileJournal {
    stop: Arc<AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl FileJournal {
    /// Starts reading the changes on the fixed drives `mounts`. `state` is a
    /// folder only the service may write to; the read position is kept
    /// there. `report` gets what was noticed. Returns the drives covered, or
    /// `None` when none could be read (no rights, or not supported here).
    pub fn start(
        mounts: Vec<String>,
        state: PathBuf,
        mut report: impl FnMut(Vec<Activity>, Vec<RecentFile>) + Send + 'static,
    ) -> Option<(Self, Vec<String>)> {
        let stop = Arc::new(AtomicBool::new(false));
        let flag = stop.clone();
        let (ready_tx, ready_rx) = mpsc::channel();
        // The source is opened on the reading thread: its handles stay there.
        let thread = std::thread::Builder::new()
            .name("tm-file-journal".into())
            .spawn(move || {
                crate::storage::lower_priority();
                let Some((mut source, covered)) = imp::Source::open(&mounts, &state) else {
                    let _ = ready_tx.send(None);
                    return;
                };
                let _ = ready_tx.send(Some(covered));
                let mut tracker = Tracker::new();
                let mut last_settle = 0;
                while !flag.load(Ordering::Relaxed) {
                    let read = source.read(&mut |change, path, at| {
                        note(&mut tracker, change, path, at);
                    });
                    let now = now_ms();
                    if now.saturating_sub(last_settle) >= 1000 {
                        last_settle = now;
                        let (activity, recent) = tracker.settle(now, file_size);
                        if !activity.is_empty() || !recent.is_empty() {
                            report(activity, recent);
                        }
                    }
                    if !read {
                        std::thread::sleep(Duration::from_millis(500));
                    }
                }
                source.save();
            })
            .ok()?;
        let covered = ready_rx.recv().ok().flatten();
        let Some(covered) = covered else {
            let _ = thread.join();
            return None;
        };
        Some((
            Self {
                stop,
                thread: Some(thread),
            },
            covered,
        ))
    }
}

impl Drop for FileJournal {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

/// A record of the NTFS change journal (`USN_RECORD_V2`), as far as it is
/// needed here.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsnRecord {
    /// The parent folder's file reference number.
    pub parent: u64,
    /// When the change happened, in ms since 1970.
    pub at_ms: u64,
    /// `USN_REASON_*` flags.
    pub reason: u32,
    pub is_dir: bool,
    pub name: String,
}

/// `USN_REASON_*` flags used here.
pub mod usn_reason {
    pub const DATA_OVERWRITE: u32 = 0x1;
    pub const DATA_EXTEND: u32 = 0x2;
    pub const DATA_TRUNCATION: u32 = 0x4;
    pub const FILE_CREATE: u32 = 0x100;
    pub const FILE_DELETE: u32 = 0x200;
    pub const RENAME_OLD_NAME: u32 = 0x1000;
    pub const RENAME_NEW_NAME: u32 = 0x2000;
}

/// Reads the `USN_RECORD_V2` records in the output of
/// `FSCTL_READ_USN_JOURNAL`, after its leading next-USN value. Records of
/// other versions, and a truncated tail, are skipped.
pub fn usn_records(records: &[u8]) -> Vec<UsnRecord> {
    let u16_at = |b: &[u8], i: usize| u16::from_le_bytes([b[i], b[i + 1]]);
    let u32_at = |b: &[u8], i: usize| u32::from_le_bytes(b[i..i + 4].try_into().unwrap());
    let u64_at = |b: &[u8], i: usize| u64::from_le_bytes(b[i..i + 8].try_into().unwrap());
    let mut out = Vec::new();
    let mut at = 0;
    while at + 60 <= records.len() {
        let len = u32_at(records, at) as usize;
        if len < 60 || at + len > records.len() {
            break;
        }
        let r = &records[at..at + len];
        at += len;
        if u16_at(r, 4) != 2 {
            continue;
        }
        let (name_len, name_at) = (u16_at(r, 56) as usize, u16_at(r, 58) as usize);
        if name_at + name_len > r.len() {
            continue;
        }
        let name: Vec<u16> = r[name_at..name_at + name_len]
            .as_chunks::<2>()
            .0
            .iter()
            .map(|c| u16::from_le_bytes(*c))
            .collect();
        // FILETIME: 100 ns since 1601.
        let at_ms = (u64_at(r, 32) / 10_000).saturating_sub(11_644_473_600_000);
        out.push(UsnRecord {
            parent: u64_at(r, 16),
            at_ms,
            reason: u32_at(r, 40),
            is_dir: u32_at(r, 52) & 0x10 != 0,
            name: String::from_utf16_lossy(&name),
        });
    }
    out
}

/// What a closed file's journal record means (its reasons are all that
/// happened to it while it was open).
pub fn usn_change(reason: u32) -> Option<Change> {
    use usn_reason::*;
    if reason & (FILE_DELETE | RENAME_OLD_NAME) != 0 {
        // Deleted, or renamed away (the new name gets its own record).
        return (reason & FILE_DELETE != 0 || reason & RENAME_NEW_NAME == 0)
            .then_some(Change::Removed);
    }
    if reason & (FILE_CREATE | RENAME_NEW_NAME) != 0 {
        Some(Change::Created)
    } else if reason & (DATA_EXTEND | DATA_OVERWRITE | DATA_TRUNCATION) != 0 {
        Some(Change::Modified)
    } else {
        None
    }
}

/// Where reading a drive's journal stopped: `<journal id> <next usn>`.
pub fn parse_position(text: &str) -> Option<(u64, i64)> {
    let mut parts = text.split_whitespace();
    Some((parts.next()?.parse().ok()?, parts.next()?.parse().ok()?))
}

/// Where to start reading a journal: where we stopped, if the journal is
/// the same and still holds that entry; its oldest entry if we have read it
/// before but it is new or wrapped while we were away; and its end on the
/// very first start, so that weeks of old changes are not reported as new.
pub fn usn_start(saved: Option<(u64, i64)>, journal: u64, first: i64, end: i64) -> i64 {
    match saved {
        Some((id, next)) if id == journal && next >= first => next,
        Some(_) => first,
        None => end,
    }
}

#[cfg(target_os = "linux")]
mod imp {
    //! fanotify, marking whole file systems; events name the folder (as a
    //! file handle) and the file's name.
    use super::*;
    use std::collections::HashMap;
    use std::ffi::{CString, OsStr};
    use std::os::unix::ffi::OsStrExt;

    const MASK: u64 = libc::FAN_CREATE
        | libc::FAN_MOVED_TO
        | libc::FAN_CLOSE_WRITE
        | libc::FAN_DELETE
        | libc::FAN_MOVED_FROM;

    pub(super) struct Source {
        fd: libc::c_int,
        /// Per file system (by its id): a folder on it, to open handles.
        mounts: Vec<([u8; 8], libc::c_int)>,
        /// Folders by their handle; cleared every minute (renames).
        folders: HashMap<Vec<u8>, Option<PathBuf>>,
        cleared: u64,
        buf: Vec<u64>,
    }

    fn fsid(path: &CString) -> Option<[u8; 8]> {
        let mut st: libc::statfs = unsafe { std::mem::zeroed() };
        if unsafe { libc::statfs(path.as_ptr(), &mut st) } != 0 {
            return None;
        }
        // `fsid_t` is two ints with private fields: read its bytes.
        let bytes: [u8; 8] = unsafe { std::mem::transmute_copy(&st.f_fsid) };
        Some(bytes)
    }

    impl Source {
        pub(super) fn open(mounts: &[String], _state: &Path) -> Option<(Self, Vec<String>)> {
            let fd = unsafe {
                libc::fanotify_init(
                    libc::FAN_CLASS_NOTIF
                        | libc::FAN_REPORT_DFID_NAME
                        | libc::FAN_CLOEXEC
                        | libc::FAN_NONBLOCK,
                    (libc::O_RDONLY | libc::O_LARGEFILE) as libc::c_uint,
                )
            };
            if fd < 0 {
                return None;
            }
            let mut source = Self {
                fd,
                mounts: Vec::new(),
                folders: HashMap::new(),
                cleared: now_ms(),
                buf: vec![0; 8192],
            };
            let mut covered = Vec::new();
            for m in mounts {
                let Ok(path) = CString::new(m.as_bytes()) else {
                    continue;
                };
                let Some(id) = fsid(&path) else {
                    continue;
                };
                if source.mounts.iter().any(|(other, _)| *other == id) {
                    continue;
                }
                let marked = unsafe {
                    libc::fanotify_mark(
                        fd,
                        libc::FAN_MARK_ADD | libc::FAN_MARK_FILESYSTEM,
                        MASK,
                        libc::AT_FDCWD,
                        path.as_ptr(),
                    )
                } == 0;
                if !marked {
                    continue;
                }
                let dir = unsafe {
                    libc::open(
                        path.as_ptr(),
                        // Not O_PATH: open_by_handle_at refuses those.
                        libc::O_RDONLY | libc::O_DIRECTORY | libc::O_CLOEXEC,
                    )
                };
                if dir < 0 {
                    continue;
                }
                source.mounts.push((id, dir));
                covered.push(m.clone());
            }
            if covered.is_empty() {
                return None; // Drop closes the fd.
            }
            Some((source, covered))
        }

        /// Reads what is queued; false when there was nothing.
        pub(super) fn read(&mut self, f: &mut dyn FnMut(Change, PathBuf, u64)) -> bool {
            let mut any = false;
            // A bounded number of reads per call, so settling isn't held up.
            for _ in 0..64 {
                let n = unsafe {
                    libc::read(
                        self.fd,
                        self.buf.as_mut_ptr().cast(),
                        self.buf.len() * std::mem::size_of::<u64>(),
                    )
                };
                if n <= 0 {
                    break;
                }
                any = true;
                let at = now_ms();
                if at.saturating_sub(self.cleared) > 60_000 {
                    self.folders.clear();
                    self.cleared = at;
                }
                let bytes = unsafe {
                    std::slice::from_raw_parts(self.buf.as_ptr().cast::<u8>(), n as usize)
                }
                .to_vec();
                for (mask, id, handle, name) in events(&bytes) {
                    let change = if mask & (libc::FAN_CREATE | libc::FAN_MOVED_TO) != 0 {
                        Change::Created
                    } else if mask & (libc::FAN_DELETE | libc::FAN_MOVED_FROM) != 0 {
                        Change::Removed
                    } else if mask & libc::FAN_CLOSE_WRITE != 0 {
                        Change::Modified
                    } else {
                        continue;
                    };
                    if mask & libc::FAN_ONDIR != 0 || name.is_empty() || name == b"." {
                        continue;
                    }
                    let Some(dir) = self.folder(id, handle) else {
                        continue;
                    };
                    f(change, dir.join(OsStr::from_bytes(name)), at);
                }
            }
            any
        }

        /// The folder a file handle stands for.
        fn folder(&mut self, id: [u8; 8], handle: &[u8]) -> Option<PathBuf> {
            if let Some(known) = self.folders.get(handle) {
                return known.clone();
            }
            let mount = self.mounts.iter().find(|(m, _)| *m == id)?.1;
            // `file_handle` must be aligned: copy it into u32s.
            let mut aligned = vec![0u32; handle.len().div_ceil(4)];
            unsafe {
                std::ptr::copy_nonoverlapping(
                    handle.as_ptr(),
                    aligned.as_mut_ptr().cast::<u8>(),
                    handle.len(),
                );
            }
            let fd = unsafe {
                libc::open_by_handle_at(
                    mount,
                    aligned.as_mut_ptr().cast(),
                    libc::O_PATH | libc::O_CLOEXEC,
                )
            };
            let path = (fd >= 0)
                .then(|| {
                    let p = std::fs::read_link(format!("/proc/self/fd/{fd}")).ok();
                    unsafe { libc::close(fd) };
                    p
                })
                .flatten()
                .filter(|p| !p.to_string_lossy().ends_with(" (deleted)"));
            if self.folders.len() > FOLDER_PATHS {
                self.folders.clear();
            }
            self.folders.insert(handle.to_vec(), path.clone());
            path
        }

        pub(super) fn save(&self) {}
    }

    impl Drop for Source {
        fn drop(&mut self) {
            unsafe {
                for (_, dir) in &self.mounts {
                    libc::close(*dir);
                }
                libc::close(self.fd);
            }
        }
    }

    /// The events in a read buffer: mask, file system id, the folder's
    /// `file_handle` (as bytes) and the file's name.
    type Event<'a> = (u64, [u8; 8], &'a [u8], &'a [u8]);

    fn events(buf: &[u8]) -> Vec<Event<'_>> {
        let u16_at = |i: usize| u16::from_ne_bytes([buf[i], buf[i + 1]]) as usize;
        let u32_at = |i: usize| u32::from_ne_bytes(buf[i..i + 4].try_into().unwrap()) as usize;
        let mut out = Vec::new();
        let mut at = 0;
        // fanotify_event_metadata: event_len u32, vers u8, reserved u8,
        // metadata_len u16, mask u64, fd i32, pid i32.
        while at + 24 <= buf.len() {
            let len = u32_at(at);
            if len < 24 || at + len > buf.len() {
                break;
            }
            let mask = u64::from_ne_bytes(buf[at + 8..at + 16].try_into().unwrap());
            let mut info = at + u16_at(at + 6);
            let end = at + len;
            at = end;
            // Info records: type u8, pad u8, len u16, then the record.
            while info + 4 <= end {
                let (kind, info_len) = (buf[info], u16_at(info + 2));
                if info_len < 4 || info + info_len > end {
                    break;
                }
                let record = &buf[info..info + info_len];
                info += info_len;
                if kind != libc::FAN_EVENT_INFO_TYPE_DFID_NAME || record.len() < 20 {
                    continue;
                }
                let id: [u8; 8] = record[4..12].try_into().unwrap();
                let handle_bytes = u32::from_ne_bytes(record[12..16].try_into().unwrap()) as usize;
                let handle_end = 20 + handle_bytes;
                if handle_end > record.len() {
                    continue;
                }
                let name = &record[handle_end..];
                let name = &name[..name.iter().position(|&b| b == 0).unwrap_or(name.len())];
                out.push((mask, id, &record[12..handle_end], name));
            }
        }
        out
    }
}

#[cfg(windows)]
mod imp {
    //! The NTFS change journal (USN journal) of each fixed drive.
    use super::*;
    use std::collections::HashMap;
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::{CloseHandle, GENERIC_READ, HANDLE, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::Storage::FileSystem::{
        CreateFileW, FileIdType, GetFinalPathNameByHandleW, OpenFileById,
        FILE_FLAG_BACKUP_SEMANTICS, FILE_ID_DESCRIPTOR, FILE_ID_DESCRIPTOR_0, FILE_SHARE_DELETE,
        FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
    };
    use windows_sys::Win32::System::Ioctl::{
        FSCTL_QUERY_USN_JOURNAL, FSCTL_READ_USN_JOURNAL, READ_USN_JOURNAL_DATA_V0,
        USN_JOURNAL_DATA_V0,
    };
    use windows_sys::Win32::System::IO::DeviceIoControl;

    struct Volume {
        /// E.g. `C:\`.
        root: String,
        handle: HANDLE,
        journal: u64,
        next: i64,
        saved: i64,
    }

    pub(super) struct Source {
        volumes: Vec<Volume>,
        state: PathBuf,
        /// Folders by volume and file reference number; cleared every
        /// minute (renames).
        folders: HashMap<(usize, u64), Option<PathBuf>>,
        cleared: u64,
        last_save: u64,
        buf: Vec<u64>,
    }

    fn wide(s: &str) -> Vec<u16> {
        OsStr::new(s).encode_wide().chain(Some(0)).collect()
    }

    fn query(handle: HANDLE) -> Option<USN_JOURNAL_DATA_V0> {
        let mut data: USN_JOURNAL_DATA_V0 = unsafe { std::mem::zeroed() };
        let mut got = 0u32;
        let ok = unsafe {
            DeviceIoControl(
                handle,
                FSCTL_QUERY_USN_JOURNAL,
                std::ptr::null(),
                0,
                (&mut data as *mut USN_JOURNAL_DATA_V0).cast(),
                std::mem::size_of::<USN_JOURNAL_DATA_V0>() as u32,
                &mut got,
                std::ptr::null_mut(),
            )
        };
        (ok != 0).then_some(data)
    }

    fn position_file(state: &Path, root: &str) -> PathBuf {
        let letter: String = root.chars().filter(|c| c.is_ascii_alphanumeric()).collect();
        state.join(format!("usn-{letter}.txt"))
    }

    impl Source {
        pub(super) fn open(mounts: &[String], state: &Path) -> Option<(Self, Vec<String>)> {
            let mut volumes = Vec::new();
            for root in mounts {
                // `C:\` → `\\.\C:`
                let Some(letter) = root.strip_suffix('\\').filter(|r| r.len() == 2) else {
                    continue;
                };
                let device = wide(&format!(r"\\.\{letter}"));
                let handle = unsafe {
                    CreateFileW(
                        device.as_ptr(),
                        GENERIC_READ,
                        FILE_SHARE_READ | FILE_SHARE_WRITE,
                        std::ptr::null(),
                        OPEN_EXISTING,
                        0,
                        std::ptr::null_mut(),
                    )
                };
                if handle == INVALID_HANDLE_VALUE {
                    continue;
                }
                let Some(data) = query(handle) else {
                    unsafe { CloseHandle(handle) };
                    continue;
                };
                let saved = std::fs::read_to_string(position_file(state, root))
                    .ok()
                    .and_then(|t| parse_position(&t));
                let next = usn_start(saved, data.UsnJournalID, data.FirstUsn, data.NextUsn);
                volumes.push(Volume {
                    root: root.clone(),
                    handle,
                    journal: data.UsnJournalID,
                    next,
                    saved: next,
                });
            }
            if volumes.is_empty() {
                return None;
            }
            let covered = volumes.iter().map(|v| v.root.clone()).collect();
            Some((
                Self {
                    volumes,
                    state: state.to_path_buf(),
                    folders: HashMap::new(),
                    cleared: now_ms(),
                    last_save: now_ms(),
                    buf: vec![0; 8192],
                },
                covered,
            ))
        }

        /// Reads what is new in the journals; false when there was nothing.
        pub(super) fn read(&mut self, f: &mut dyn FnMut(Change, PathBuf, u64)) -> bool {
            let now = now_ms();
            if now.saturating_sub(self.cleared) > 60_000 {
                self.folders.clear();
                self.cleared = now;
            }
            let mut any = false;
            for v in 0..self.volumes.len() {
                // A bounded number of reads per call, so settling (and a
                // stop) isn't held up while catching up.
                for _ in 0..32 {
                    let Some(records) = self.read_volume(v) else {
                        break;
                    };
                    any = true;
                    for r in records {
                        if r.is_dir {
                            continue;
                        }
                        let Some(change) = usn_change(r.reason) else {
                            continue;
                        };
                        let Some(dir) = self.folder(v, r.parent) else {
                            continue;
                        };
                        f(change, dir.join(&r.name), r.at_ms);
                    }
                }
            }
            if now.saturating_sub(self.last_save) >= 10_000 {
                self.save_positions();
                self.last_save = now;
            }
            any
        }

        /// One buffer of new records of volume `v`, or `None` when there are
        /// none.
        fn read_volume(&mut self, v: usize) -> Option<Vec<UsnRecord>> {
            let volume = &mut self.volumes[v];
            let input = READ_USN_JOURNAL_DATA_V0 {
                StartUsn: volume.next,
                ReasonMask: u32::MAX,
                // Only when a file is closed, with all that happened to it.
                ReturnOnlyOnClose: 1,
                Timeout: 0,
                BytesToWaitFor: 0,
                UsnJournalID: volume.journal,
            };
            let mut got = 0u32;
            let ok = unsafe {
                DeviceIoControl(
                    volume.handle,
                    FSCTL_READ_USN_JOURNAL,
                    (&input as *const READ_USN_JOURNAL_DATA_V0).cast(),
                    std::mem::size_of::<READ_USN_JOURNAL_DATA_V0>() as u32,
                    self.buf.as_mut_ptr().cast(),
                    (self.buf.len() * 8) as u32,
                    &mut got,
                    std::ptr::null_mut(),
                )
            };
            if ok == 0 {
                // The journal was deleted, recreated or has wrapped: start
                // again from what it holds.
                let data = query(volume.handle)?;
                volume.next = usn_start(
                    Some((volume.journal, volume.next)),
                    data.UsnJournalID,
                    data.FirstUsn,
                    data.NextUsn,
                );
                volume.journal = data.UsnJournalID;
                return None;
            }
            let bytes =
                unsafe { std::slice::from_raw_parts(self.buf.as_ptr().cast::<u8>(), got as usize) };
            if bytes.len() < 8 {
                return None;
            }
            let next = i64::from_le_bytes(bytes[..8].try_into().unwrap());
            let records = usn_records(&bytes[8..]);
            let moved = next != volume.next;
            volume.next = next;
            (moved && !records.is_empty()).then_some(records)
        }

        /// The path of a folder, by its file reference number.
        fn folder(&mut self, v: usize, id: u64) -> Option<PathBuf> {
            if let Some(known) = self.folders.get(&(v, id)) {
                return known.clone();
            }
            let descriptor = FILE_ID_DESCRIPTOR {
                dwSize: std::mem::size_of::<FILE_ID_DESCRIPTOR>() as u32,
                Type: FileIdType,
                Anonymous: FILE_ID_DESCRIPTOR_0 { FileId: id as i64 },
            };
            let handle = unsafe {
                OpenFileById(
                    self.volumes[v].handle,
                    &descriptor,
                    0,
                    FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                    std::ptr::null(),
                    FILE_FLAG_BACKUP_SEMANTICS,
                )
            };
            let path = (handle != INVALID_HANDLE_VALUE)
                .then(|| {
                    let mut buf = vec![0u16; 1024];
                    let n = unsafe {
                        GetFinalPathNameByHandleW(handle, buf.as_mut_ptr(), buf.len() as u32, 0)
                    } as usize;
                    unsafe { CloseHandle(handle) };
                    (n > 0 && n < buf.len()).then(|| {
                        let text = String::from_utf16_lossy(&buf[..n]);
                        PathBuf::from(text.strip_prefix(r"\\?\").unwrap_or(&text))
                    })
                })
                .flatten();
            if self.folders.len() > FOLDER_PATHS {
                self.folders.clear();
            }
            self.folders.insert((v, id), path.clone());
            path
        }

        fn save_positions(&mut self) {
            for v in &mut self.volumes {
                if v.next != v.saved {
                    let file = position_file(&self.state, &v.root);
                    let tmp = file.with_extension("tmp");
                    let text = format!("{} {}\n", v.journal, v.next);
                    if std::fs::write(&tmp, text).is_ok() && std::fs::rename(&tmp, &file).is_ok() {
                        v.saved = v.next;
                    }
                }
            }
        }

        pub(super) fn save(&mut self) {
            self.save_positions();
        }
    }

    impl Drop for Source {
        fn drop(&mut self) {
            for v in &self.volumes {
                unsafe { CloseHandle(v.handle) };
            }
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::*;

    pub(super) struct Source;

    impl Source {
        pub(super) fn open(_: &[String], _: &Path) -> Option<(Self, Vec<String>)> {
            None
        }
        pub(super) fn read(&mut self, _: &mut dyn FnMut(Change, PathBuf, u64)) -> bool {
            false
        }
        pub(super) fn save(&mut self) {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use usn_reason::*;

    /// A `USN_RECORD_V2` as Windows writes it.
    fn record(parent: u64, filetime: u64, reason: u32, attrs: u32, name: &str) -> Vec<u8> {
        let name: Vec<u8> = name.encode_utf16().flat_map(u16::to_le_bytes).collect();
        let len = (60 + name.len()).div_ceil(8) * 8;
        let mut r = vec![0u8; len];
        r[0..4].copy_from_slice(&(len as u32).to_le_bytes());
        r[4..6].copy_from_slice(&2u16.to_le_bytes());
        r[8..16].copy_from_slice(&7u64.to_le_bytes());
        r[16..24].copy_from_slice(&parent.to_le_bytes());
        r[32..40].copy_from_slice(&filetime.to_le_bytes());
        r[40..44].copy_from_slice(&reason.to_le_bytes());
        r[52..56].copy_from_slice(&attrs.to_le_bytes());
        r[56..58].copy_from_slice(&(name.len() as u16).to_le_bytes());
        r[58..60].copy_from_slice(&60u16.to_le_bytes());
        r[60..60 + name.len()].copy_from_slice(&name);
        r
    }

    #[test]
    fn journal_records_are_read() {
        // 2026-12-08 12:00:00 UTC as FILETIME.
        let ms = 1_796_731_200_000u64;
        let filetime = (ms + 11_644_473_600_000) * 10_000;
        let mut buf = record(5, filetime, FILE_CREATE | 0x8000_0000, 0x20, "ubuntu.iso");
        buf.extend(record(6, filetime, FILE_CREATE, 0x10, "Neuer Ordner"));
        buf.extend([0, 0, 0]); // A cut-off tail is left alone.
        let records = usn_records(&buf);
        assert_eq!(records.len(), 2);
        assert_eq!(
            records[0],
            UsnRecord {
                parent: 5,
                at_ms: ms,
                reason: FILE_CREATE | 0x8000_0000,
                is_dir: false,
                name: "ubuntu.iso".into(),
            }
        );
        assert!(records[1].is_dir);
        assert_eq!(records[1].name, "Neuer Ordner");
    }

    #[test]
    fn a_closed_files_reasons_tell_what_happened() {
        assert_eq!(usn_change(FILE_CREATE | DATA_EXTEND), Some(Change::Created));
        assert_eq!(usn_change(DATA_EXTEND), Some(Change::Modified));
        assert_eq!(usn_change(DATA_OVERWRITE), Some(Change::Modified));
        assert_eq!(usn_change(RENAME_NEW_NAME), Some(Change::Created));
        assert_eq!(usn_change(RENAME_OLD_NAME), Some(Change::Removed));
        assert_eq!(usn_change(FILE_CREATE | FILE_DELETE), Some(Change::Removed));
        // Attributes or security only: nothing to look at.
        assert_eq!(usn_change(0x800), None);
    }

    #[test]
    fn reading_goes_on_where_it_stopped_if_it_can() {
        assert_eq!(usn_start(Some((1, 500)), 1, 100, 900), 500);
        // The journal wrapped while the service was stopped.
        assert_eq!(usn_start(Some((1, 50)), 1, 100, 900), 100);
        // A new journal: all of it is new.
        assert_eq!(usn_start(Some((1, 500)), 2, 100, 900), 100);
        // The first start: only what happens from now on.
        assert_eq!(usn_start(None, 1, 100, 900), 900);
        assert_eq!(parse_position("12 3456\n"), Some((12, 3456)));
        assert_eq!(parse_position("x"), None);
    }

    #[test]
    fn our_own_files_are_left_out() {
        assert!(is_own_file(Path::new(
            "/var/lib/a-better-taskmanager/history/history.db"
        )));
        assert!(is_own_file(Path::new(
            "/home/me/.local/share/io.github.abettertaskmanager.a_better_taskmanager/h.db"
        )));
        assert!(!is_own_file(Path::new("/home/me/Downloads/big.iso")));
    }

    /// Needs root (fanotify); skipped otherwise.
    #[cfg(target_os = "linux")]
    #[test]
    fn notices_a_big_new_file_on_the_whole_drive() {
        let dir = tempfile::tempdir().unwrap();
        let mount = crate::storage::volumes()
            .into_iter()
            .map(|v| v.mount_point)
            .filter(|m| dir.path().starts_with(m))
            .max_by_key(|m| m.len());
        let Some(mount) = mount else {
            return;
        };
        let (tx, rx) = mpsc::channel();
        let Some((journal, covered)) = FileJournal::start(
            vec![mount.clone()],
            dir.path().to_path_buf(),
            move |a, r| {
                let _ = tx.send((a, r));
            },
        ) else {
            eprintln!("fanotify not available (needs root): skipped");
            return;
        };
        assert_eq!(covered, vec![mount]);
        let file = dir.path().join("big.bin");
        std::fs::write(&file, vec![0u8; (crate::file_watch::BIG_FILE + 1) as usize]).unwrap();
        let deadline = std::time::Instant::now() + Duration::from_secs(20);
        let mut seen = false;
        while !seen && std::time::Instant::now() < deadline {
            if let Ok((activity, recent)) = rx.recv_timeout(Duration::from_secs(1)) {
                let path = file.to_string_lossy();
                seen = activity.iter().any(|a| a.path == path)
                    && recent.iter().any(|r| r.path == path);
            }
        }
        drop(journal);
        assert!(seen, "the big file was reported");
    }
}
