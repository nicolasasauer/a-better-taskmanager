//! "Who is locking this file?": the processes that hold a file or folder
//! open, so it can't be deleted or moved.
//!
//! - Windows asks the Restart Manager, which needs no administrator rights
//!   for the user's own processes. It reports open files only; a program
//!   whose working directory is inside a folder is not found this way.
//! - Linux looks through `/proc/<pid>`: open files, working directory,
//!   program file and mapped files. Other users' processes can only be
//!   checked with root rights; how many were skipped is reported.

use std::path::{Path, PathBuf};

/// How a process uses the file.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum FileUse {
    /// The file (or one inside the folder) is open.
    Open,
    /// The folder is the process's working directory (or contains it).
    WorkingDirectory,
    /// The file is the program the process runs.
    Executable,
    /// The file is mapped into memory, e.g. a library.
    Mapped,
}

/// A process that uses one of the files asked about.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FileUser {
    pub pid: u32,
    pub name: String,
    /// The ways the process uses the files, without duplicates.
    pub uses: Vec<FileUse>,
    /// The file it holds (one of them, for a folder).
    pub path: String,
    /// A name for the program that Windows shows to users, if different.
    pub description: Option<String>,
    /// The Windows service, if the process is one.
    pub service: Option<String>,
    /// Windows considers the process critical: ending it would stop the
    /// system.
    pub critical: bool,
}

/// The answer to "who uses these files?".
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct FileLockReport {
    pub users: Vec<FileUser>,
    /// Processes that could not be checked (other users' processes without
    /// the rights to look into them).
    pub unchecked_processes: u32,
    /// Windows only says *that* some could not be checked: then
    /// [`FileLockReport::unchecked_processes`] is 1 and this is `false`.
    pub unchecked_count_known: bool,
    /// A folder held more files than are checked; the result may miss some.
    pub truncated: bool,
}

#[derive(Debug)]
pub enum FileLockError {
    /// The path does not exist.
    NotFound(String),
    /// The operating system refused the lookup.
    Os(String),
}

impl std::fmt::Display for FileLockError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotFound(p) => write!(f, "not found: {p}"),
            Self::Os(e) => write!(f, "{e}"),
        }
    }
}

impl std::error::Error for FileLockError {}

/// Files of a folder that are checked at most (Windows checks file by file).
pub const MAX_FILES: usize = 5000;

/// The processes using `path` – a file, or a folder and everything in it.
///
/// May take a moment for large folders: call it off the UI thread.
pub fn file_users(path: &Path) -> Result<FileLockReport, FileLockError> {
    let path = std::fs::canonicalize(path)
        .map_err(|_| FileLockError::NotFound(path.display().to_string()))?;
    let path = without_verbatim_prefix(path);
    let mut report = imp::file_users(&path)?;
    report.users.sort_by(|a, b| {
        a.name
            .to_lowercase()
            .cmp(&b.name.to_lowercase())
            .then(a.pid.cmp(&b.pid))
    });
    Ok(report)
}

/// `C:\x` instead of `\\?\C:\x`: Windows' canonical form is not accepted
/// everywhere and reads badly.
fn without_verbatim_prefix(path: PathBuf) -> PathBuf {
    let text = path.to_string_lossy();
    match text.strip_prefix(r"\\?\") {
        Some(rest) if rest.as_bytes().get(1) == Some(&b':') => PathBuf::from(rest),
        _ => path,
    }
}

/// Whether `candidate` is `target` or lies inside it.
#[allow(dead_code)] // unused on platforms without an implementation
fn is_within(candidate: &Path, target: &Path) -> bool {
    candidate.starts_with(target)
}

/// The files in `dir` (recursively), at most `limit`; `true` if there were
/// more.
#[allow(dead_code)]
fn files_in(dir: &Path, limit: usize) -> (Vec<PathBuf>, bool) {
    let mut files = Vec::new();
    let mut pending = vec![dir.to_path_buf()];
    while let Some(d) = pending.pop() {
        let Ok(entries) = std::fs::read_dir(&d) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            if kind.is_dir() {
                pending.push(entry.path());
            } else if kind.is_file() {
                if files.len() == limit {
                    return (files, true);
                }
                files.push(entry.path());
            }
        }
    }
    (files, false)
}

#[cfg(target_os = "linux")]
mod imp {
    use std::collections::BTreeSet;
    use std::path::{Path, PathBuf};

    use super::{is_within, FileLockError, FileLockReport, FileUse, FileUser};

    pub fn file_users(target: &Path) -> Result<FileLockReport, FileLockError> {
        let proc_dir = std::fs::read_dir("/proc").map_err(|e| FileLockError::Os(e.to_string()))?;
        let mut report = FileLockReport {
            unchecked_count_known: true,
            ..Default::default()
        };
        for entry in proc_dir.flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|s| s.parse::<u32>().ok())
            else {
                continue;
            };
            let dir = entry.path();
            match check(&dir, target) {
                Some((uses, path)) if !uses.is_empty() => {
                    let name = std::fs::read_to_string(dir.join("comm"))
                        .map(|s| s.trim_end().to_owned())
                        .unwrap_or_else(|_| pid.to_string());
                    report.users.push(FileUser {
                        pid,
                        name,
                        uses: uses.into_iter().collect(),
                        path: path.display().to_string(),
                        description: None,
                        service: None,
                        critical: false,
                    });
                }
                Some(_) => {}
                None => report.unchecked_processes += 1,
            }
        }
        Ok(report)
    }

    /// How the process in `dir` uses `target`, and the matching path;
    /// `None` if it may not be inspected. Processes that end meanwhile
    /// count as not using it.
    fn check(dir: &Path, target: &Path) -> Option<(BTreeSet<FileUse>, PathBuf)> {
        let mut uses = BTreeSet::new();
        let mut found: Option<PathBuf> = None;
        let mut hit = |kind: FileUse, path: PathBuf, uses: &mut BTreeSet<FileUse>| {
            uses.insert(kind);
            found.get_or_insert(path);
        };
        let fds = match std::fs::read_dir(dir.join("fd")) {
            Ok(fds) => fds,
            Err(e) if e.kind() == std::io::ErrorKind::PermissionDenied => return None,
            Err(_) => return Some((uses, PathBuf::new())),
        };
        for fd in fds.flatten() {
            if let Ok(path) = std::fs::read_link(fd.path()) {
                if is_within(&path, target) {
                    hit(FileUse::Open, path, &mut uses);
                }
            }
        }
        if let Ok(cwd) = std::fs::read_link(dir.join("cwd")) {
            // A working directory inside the folder blocks removing it.
            if is_within(&cwd, target) {
                hit(FileUse::WorkingDirectory, cwd, &mut uses);
            }
        }
        if let Ok(exe) = std::fs::read_link(dir.join("exe")) {
            if is_within(&exe, target) {
                hit(FileUse::Executable, exe, &mut uses);
            }
        }
        if let Ok(maps) = std::fs::read_to_string(dir.join("maps")) {
            for line in maps.lines() {
                // address perms offset dev inode path
                let Some(path) = line.splitn(6, ' ').nth(5).map(str::trim_start) else {
                    continue;
                };
                if path.starts_with('/') && is_within(Path::new(path), target) {
                    hit(FileUse::Mapped, PathBuf::from(path), &mut uses);
                    break;
                }
            }
        }
        // The program file also shows up as a mapping; once is enough.
        if uses.contains(&FileUse::Executable) {
            uses.remove(&FileUse::Mapped);
        }
        Some((uses, found.unwrap_or_default()))
    }
}

#[cfg(windows)]
mod imp {
    use std::collections::HashMap;
    use std::os::windows::ffi::OsStrExt;
    use std::path::{Path, PathBuf};

    use windows_sys::Win32::Foundation::{ERROR_MORE_DATA, ERROR_SUCCESS};
    use windows_sys::Win32::System::RestartManager::{
        RmCritical, RmEndSession, RmGetList, RmRebootReasonPermissionDenied, RmRegisterResources,
        RmService, RmStartSession, CCH_RM_SESSION_KEY, RM_PROCESS_INFO,
    };

    use super::{files_in, FileLockError, FileLockReport, FileUse, FileUser, MAX_FILES};

    /// Files registered with one call; the API takes them in batches.
    const BATCH: usize = 500;

    struct Session(u32);

    impl Drop for Session {
        fn drop(&mut self) {
            // SAFETY: the handle came from RmStartSession and is ended once.
            unsafe { RmEndSession(self.0) };
        }
    }

    fn wide(path: &Path) -> Vec<u16> {
        path.as_os_str().encode_wide().chain([0]).collect()
    }

    fn text(chars: &[u16]) -> String {
        let end = chars.iter().position(|&c| c == 0).unwrap_or(chars.len());
        String::from_utf16_lossy(&chars[..end])
    }

    fn os_error(what: &str, code: u32) -> FileLockError {
        FileLockError::Os(format!(
            "{what}: {}",
            std::io::Error::from_raw_os_error(code as i32)
        ))
    }

    pub fn file_users(target: &Path) -> Result<FileLockReport, FileLockError> {
        let (files, truncated) = if target.is_dir() {
            files_in(target, MAX_FILES)
        } else {
            (vec![target.to_path_buf()], false)
        };
        let mut report = FileLockReport {
            truncated,
            ..Default::default()
        };
        let mut by_pid: HashMap<u32, FileUser> = HashMap::new();
        // One session per batch, so each process can be matched to a file
        // of its batch (the first one; good enough to show where to look).
        for batch in files.chunks(BATCH) {
            let (infos, denied) = list(batch)?;
            if denied {
                report.unchecked_processes = report.unchecked_processes.max(1);
            }
            for info in infos {
                let pid = info.Process.dwProcessId;
                let path = if batch.len() == 1 {
                    batch[0].clone()
                } else {
                    PathBuf::from(target)
                };
                by_pid.entry(pid).or_insert_with(|| {
                    let description = text(&info.strAppName);
                    let service = text(&info.strServiceShortName);
                    FileUser {
                        pid,
                        name: process_name(pid).unwrap_or_else(|| description.clone()),
                        uses: vec![FileUse::Open],
                        path: path.display().to_string(),
                        description: (!description.is_empty()).then_some(description),
                        service: (info.ApplicationType == RmService && !service.is_empty())
                            .then_some(service),
                        critical: info.ApplicationType == RmCritical,
                    }
                });
            }
        }
        report.users = by_pid.into_values().collect();
        // Drop the description where it only repeats the name.
        for u in &mut report.users {
            if u.description
                .as_deref()
                .is_some_and(|d| d.eq_ignore_ascii_case(u.name.trim_end_matches(".exe")))
            {
                u.description = None;
            }
        }
        Ok(report)
    }

    /// The processes using `files`, and whether some could not be checked.
    fn list(files: &[PathBuf]) -> Result<(Vec<RM_PROCESS_INFO>, bool), FileLockError> {
        let mut handle = 0u32;
        let mut key = [0u16; CCH_RM_SESSION_KEY as usize + 1];
        // SAFETY: valid out pointers; the key buffer has the documented size.
        let rc = unsafe { RmStartSession(&mut handle, 0, key.as_mut_ptr()) };
        if rc != ERROR_SUCCESS {
            return Err(os_error("RmStartSession", rc));
        }
        let session = Session(handle);
        let names: Vec<Vec<u16>> = files.iter().map(|f| wide(f)).collect();
        let pointers: Vec<*const u16> = names.iter().map(|n| n.as_ptr()).collect();
        // SAFETY: `pointers` holds NUL-terminated strings that outlive the call.
        let rc = unsafe {
            RmRegisterResources(
                session.0,
                pointers.len() as u32,
                pointers.as_ptr(),
                0,
                std::ptr::null(),
                0,
                std::ptr::null(),
            )
        };
        if rc != ERROR_SUCCESS {
            return Err(os_error("RmRegisterResources", rc));
        }
        let mut infos: Vec<RM_PROCESS_INFO> = Vec::new();
        loop {
            let mut needed = 0u32;
            let mut count = infos.capacity() as u32;
            let mut reasons = 0u32;
            // SAFETY: `infos` has room for `count` entries.
            let rc = unsafe {
                RmGetList(
                    session.0,
                    &mut needed,
                    &mut count,
                    infos.as_mut_ptr(),
                    &mut reasons,
                )
            };
            match rc {
                ERROR_SUCCESS => {
                    // SAFETY: the API filled `count` entries.
                    unsafe { infos.set_len(count as usize) };
                    let denied = reasons & RmRebootReasonPermissionDenied as u32 != 0;
                    return Ok((infos, denied));
                }
                // The list grew between the calls: make room and ask again.
                ERROR_MORE_DATA => infos.reserve(needed as usize + 4),
                _ => return Err(os_error("RmGetList", rc)),
            }
        }
    }

    /// The executable name of `pid`, as the process list shows it.
    fn process_name(pid: u32) -> Option<String> {
        use windows_sys::Win32::System::Threading::{
            OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION,
        };
        // SAFETY: plain query on a handle that is closed below.
        unsafe {
            let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if handle.is_null() {
                return None;
            }
            let mut buf = [0u16; 1024];
            let mut len = buf.len() as u32;
            let ok = QueryFullProcessImageNameW(handle, 0, buf.as_mut_ptr(), &mut len);
            windows_sys::Win32::Foundation::CloseHandle(handle);
            if ok == 0 {
                return None;
            }
            let path = String::from_utf16_lossy(&buf[..len as usize]);
            Path::new(&path)
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use std::path::Path;

    use super::{FileLockError, FileLockReport};

    pub fn file_users(_target: &Path) -> Result<FileLockReport, FileLockError> {
        Err(FileLockError::Os("not supported on this platform".into()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("tm-locks-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn finds_this_process_holding_a_file_open() {
        let dir = temp_dir("file");
        let path = dir.join("held.txt");
        let mut file = std::fs::File::create(&path).unwrap();
        file.write_all(b"x").unwrap();

        if !cfg!(any(target_os = "linux", windows)) {
            assert!(
                file_users(&path).is_err(),
                "no implementation on this platform yet"
            );
            return;
        }
        let report = file_users(&path).unwrap();
        let me = report
            .users
            .iter()
            .find(|u| u.pid == std::process::id())
            .unwrap_or_else(|| panic!("own process not found in {report:?}"));
        assert!(me.uses.contains(&FileUse::Open));
        assert!(me.path.ends_with("held.txt"), "{}", me.path);
        assert!(!me.name.is_empty());

        drop(file);
        let report = file_users(&path).unwrap();
        assert!(
            report.users.iter().all(|u| u.pid != std::process::id()),
            "released after closing"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_folder_counts_the_files_inside() {
        let dir = temp_dir("folder");
        std::fs::create_dir_all(dir.join("sub")).unwrap();
        let file = std::fs::File::create(dir.join("sub").join("inner.log")).unwrap();
        if !cfg!(any(target_os = "linux", windows)) {
            assert!(
                file_users(&dir).is_err(),
                "no implementation on this platform yet"
            );
            return;
        }
        let report = file_users(&dir).unwrap();
        assert!(report.users.iter().any(|u| u.pid == std::process::id()));
        assert!(!report.truncated);
        drop(file);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_missing_path_is_an_error() {
        let missing = std::env::temp_dir().join("tm-locks-does-not-exist-42");
        assert!(matches!(
            file_users(&missing),
            Err(FileLockError::NotFound(_))
        ));
    }

    #[test]
    fn drops_the_verbatim_prefix_of_drive_paths_only() {
        let strip = |p: &str| without_verbatim_prefix(PathBuf::from(p));
        assert_eq!(
            strip(r"\\?\C:\Users\a.txt"),
            PathBuf::from(r"C:\Users\a.txt")
        );
        assert_eq!(
            strip(r"\\?\UNC\server\share"),
            PathBuf::from(r"\\?\UNC\server\share")
        );
        assert_eq!(strip("/home/a"), PathBuf::from("/home/a"));
    }

    #[test]
    fn lists_files_up_to_a_limit() {
        let dir = temp_dir("limit");
        for i in 0..5 {
            std::fs::File::create(dir.join(format!("{i}.txt"))).unwrap();
        }
        let (files, more) = files_in(&dir, 3);
        assert_eq!(files.len(), 3);
        assert!(more);
        let (files, more) = files_in(&dir, 10);
        assert_eq!(files.len(), 5);
        assert!(!more);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn finds_the_program_file_and_working_directory() {
        let exe = std::env::current_exe().unwrap();
        let report = file_users(&exe).unwrap();
        let me = report
            .users
            .iter()
            .find(|u| u.pid == std::process::id())
            .unwrap();
        assert_eq!(me.uses, vec![FileUse::Executable]);

        let cwd = std::env::current_dir().unwrap();
        let report = file_users(&cwd).unwrap();
        let me = report
            .users
            .iter()
            .find(|u| u.pid == std::process::id())
            .unwrap();
        assert!(me.uses.contains(&FileUse::WorkingDirectory));
    }
}
