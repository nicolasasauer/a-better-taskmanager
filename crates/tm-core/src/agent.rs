//! What the app and the background service (`tm-agent`) share: where the
//! service lives, where it keeps its data, and how it says it's running.
//!
//! The service is optional. Installed, it runs with administrator (Windows)
//! or root (Linux) rights, independent of the app, and records the history
//! while the app is closed.

use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// Name of the Windows service and the systemd unit (without `.service`).
pub const SERVICE_NAME: &str = "a-better-taskmanager-agent";
/// Shown in the Windows service list and by systemd.
pub const SERVICE_DISPLAY_NAME: &str = "Glasstask – background service";

/// File name of the service program.
pub const AGENT_EXE: &str = if cfg!(windows) {
    "tm-agent.exe"
} else {
    "tm-agent"
};

const STATUS_FILE: &str = "agent.status";
/// The service writes its status this often; older means it's not running.
pub const HEARTBEAT: Duration = Duration::from_secs(5);

/// Where the installed service program lives: a folder only administrators
/// (root) can write to, so nobody else can replace what runs with its rights.
pub fn install_dir() -> PathBuf {
    if cfg!(windows) {
        std::env::var_os("ProgramFiles")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\Program Files"))
            .join("a-better-taskmanager")
    } else {
        PathBuf::from("/usr/local/lib/a-better-taskmanager")
    }
}

/// Where the service keeps its history and status; readable by everyone.
pub fn data_dir() -> PathBuf {
    if cfg!(windows) {
        std::env::var_os("ProgramData")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(r"C:\ProgramData"))
            .join("a-better-taskmanager")
    } else {
        PathBuf::from("/var/lib/a-better-taskmanager")
    }
}

/// Makes `dir` the service's data folder: a folder only the service and
/// administrators can write to, and everyone can read. Called when the
/// service is installed, with administrator rights.
///
/// The service opens what it finds there with the system's rights, so it
/// must not be a folder somebody else prepared: Windows lets every user
/// create folders in `C:\ProgramData`. A folder (or link) that is already
/// there and doesn't belong to the system or the administrators is renamed
/// to `<name>.set-aside-<time>` and a new one is made; so are files inside
/// a folder that is kept.
pub fn secure_data_dir(dir: &Path) -> Result<(), String> {
    #[cfg(windows)]
    {
        secure_with(dir, acl::trusted_owner)?;
        acl::protect(dir)
    }
    #[cfg(not(windows))]
    {
        // /var/lib is root's: nobody else can have put anything there.
        std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))
    }
}

/// [`secure_data_dir`] without the access rights; `trusted` tells whether
/// a file or folder belongs to the system or the administrators.
#[cfg(windows)]
fn secure_with(dir: &Path, trusted: impl Fn(&Path) -> bool) -> Result<(), String> {
    let set_aside = |path: &Path| -> Result<(), String> {
        let mut aside = path.as_os_str().to_owned();
        aside.push(format!(".set-aside-{}", now_ms()));
        std::fs::rename(path, &aside).map_err(|e| format!("{}: {e}", path.display()))
    };
    if let Ok(meta) = std::fs::symlink_metadata(dir) {
        // A link (or junction) would send the service's files elsewhere.
        if meta.file_type().is_symlink() || !meta.is_dir() || !trusted(dir) {
            set_aside(dir)?;
        }
    }
    std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    for folder in [dir.to_path_buf(), history_dir(dir)] {
        let Ok(entries) = std::fs::read_dir(&folder) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if !trusted(&path) {
                set_aside(&path)?;
            }
        }
    }
    Ok(())
}

#[cfg(windows)]
mod acl {
    use std::os::windows::ffi::OsStrExt;
    use std::path::Path;
    use std::ptr::{null, null_mut};

    use windows_sys::Win32::Foundation::LocalFree;
    use windows_sys::Win32::Security::Authorization::{
        ConvertStringSecurityDescriptorToSecurityDescriptorW, GetNamedSecurityInfoW,
        SetNamedSecurityInfoW, SDDL_REVISION_1, SE_FILE_OBJECT,
    };
    use windows_sys::Win32::Security::{
        GetSecurityDescriptorDacl, IsWellKnownSid, WinBuiltinAdministratorsSid, WinLocalSystemSid,
        ACL, DACL_SECURITY_INFORMATION, OWNER_SECURITY_INFORMATION,
        PROTECTED_DACL_SECURITY_INFORMATION, PSECURITY_DESCRIPTOR, PSID,
    };

    /// Full access for the system and the administrators, reading for
    /// users; for the folder and everything in it (OICI), and nothing
    /// inherited from the folder above (P).
    pub(super) const RIGHTS: &str = "D:PAI(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;BU)";

    fn wide(path: &Path) -> Vec<u16> {
        path.as_os_str().encode_wide().chain([0]).collect()
    }

    /// Whether `path` belongs to the system or the administrators group
    /// (what an administrator creates belongs to the group).
    pub(super) fn trusted_owner(path: &Path) -> bool {
        let name = wide(path);
        let mut owner: PSID = null_mut();
        let mut descriptor: PSECURITY_DESCRIPTOR = null_mut();
        // SAFETY: `name` is NUL-terminated; the out pointers are valid, and
        // `owner` points into `descriptor`, which is freed below.
        let rc = unsafe {
            GetNamedSecurityInfoW(
                name.as_ptr(),
                SE_FILE_OBJECT,
                OWNER_SECURITY_INFORMATION,
                &mut owner,
                null_mut(),
                null_mut(),
                null_mut(),
                &mut descriptor,
            )
        };
        if rc != 0 {
            return false;
        }
        // SAFETY: `owner` is a valid SID while `descriptor` lives.
        let trusted = !owner.is_null()
            && unsafe {
                IsWellKnownSid(owner, WinLocalSystemSid) != 0
                    || IsWellKnownSid(owner, WinBuiltinAdministratorsSid) != 0
            };
        // SAFETY: allocated by GetNamedSecurityInfoW.
        unsafe { LocalFree(descriptor) };
        trusted
    }

    /// Sets [`RIGHTS`] on the folder `path`.
    pub(super) fn protect(path: &Path) -> Result<(), String> {
        let name = wide(path);
        let rights: Vec<u16> = RIGHTS.encode_utf16().chain([0]).collect();
        let mut descriptor: PSECURITY_DESCRIPTOR = null_mut();
        // SAFETY: `rights` is NUL-terminated; `descriptor` is freed below.
        let ok = unsafe {
            ConvertStringSecurityDescriptorToSecurityDescriptorW(
                rights.as_ptr(),
                SDDL_REVISION_1,
                &mut descriptor,
                null_mut(),
            )
        };
        if ok == 0 {
            return Err(std::io::Error::last_os_error().to_string());
        }
        let (mut present, mut defaulted) = (0, 0);
        let mut dacl: *mut ACL = null_mut();
        // SAFETY: `descriptor` is valid; `dacl` points into it.
        let ok = unsafe {
            GetSecurityDescriptorDacl(descriptor, &mut present, &mut dacl, &mut defaulted)
        };
        let rc = if ok == 0 || present == 0 {
            1
        } else {
            // SAFETY: `name` is NUL-terminated, `dacl` valid until the free.
            unsafe {
                SetNamedSecurityInfoW(
                    name.as_ptr(),
                    SE_FILE_OBJECT,
                    DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                    null_mut(),
                    null_mut(),
                    dacl,
                    null(),
                )
            }
        };
        // SAFETY: allocated by the conversion above.
        unsafe { LocalFree(descriptor) };
        if rc == 0 {
            Ok(())
        } else {
            Err(format!(
                "{}: {}",
                path.display(),
                std::io::Error::from_raw_os_error(rc as i32)
            ))
        }
    }

    /// The access rights of `path` as text, for the tests.
    #[cfg(test)]
    pub(super) fn rights_of(path: &Path) -> String {
        use windows_sys::Win32::Security::Authorization::ConvertSecurityDescriptorToStringSecurityDescriptorW;
        let name = wide(path);
        let mut descriptor: PSECURITY_DESCRIPTOR = null_mut();
        // SAFETY: as in `trusted_owner`.
        let rc = unsafe {
            GetNamedSecurityInfoW(
                name.as_ptr(),
                SE_FILE_OBJECT,
                DACL_SECURITY_INFORMATION,
                null_mut(),
                null_mut(),
                null_mut(),
                null_mut(),
                &mut descriptor,
            )
        };
        assert_eq!(rc, 0);
        let mut text: *mut u16 = null_mut();
        let mut len = 0;
        // SAFETY: `descriptor` is valid; `text` is freed below.
        let ok = unsafe {
            ConvertSecurityDescriptorToStringSecurityDescriptorW(
                descriptor,
                SDDL_REVISION_1,
                DACL_SECURITY_INFORMATION,
                &mut text,
                &mut len,
            )
        };
        assert_ne!(ok, 0);
        // SAFETY: `text` holds `len` characters, the last one NUL.
        let out = String::from_utf16_lossy(unsafe {
            std::slice::from_raw_parts(text, (len as usize).saturating_sub(1))
        });
        // SAFETY: both were allocated by the calls above.
        unsafe {
            LocalFree(text.cast());
            LocalFree(descriptor);
        }
        out
    }
}

/// The history the service records (pass to `HistoryStore::open`).
pub fn history_dir(data: &Path) -> PathBuf {
    data.join("history")
}

/// The service program shipped next to the app, if this build has one.
pub fn bundled_agent() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let path = exe.parent()?.join(AGENT_EXE);
    path.is_file().then_some(path)
}

/// What the running service writes every [`HEARTBEAT`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentStatus {
    pub version: String,
    pub pid: u32,
    pub started_ms: u64,
    pub heartbeat_ms: u64,
}

impl AgentStatus {
    fn to_text(&self) -> String {
        format!(
            "version={}\npid={}\nstarted_ms={}\nheartbeat_ms={}\n",
            self.version, self.pid, self.started_ms, self.heartbeat_ms
        )
    }

    fn parse(text: &str) -> Option<Self> {
        let get = |key: &str| {
            text.lines()
                .find_map(|l| l.strip_prefix(key)?.strip_prefix('='))
                .map(str::trim)
        };
        Some(Self {
            version: get("version")?.to_string(),
            pid: get("pid")?.parse().ok()?,
            started_ms: get("started_ms")?.parse().ok()?,
            heartbeat_ms: get("heartbeat_ms")?.parse().ok()?,
        })
    }

    /// Writes the status file so a reader never sees half of it.
    pub fn write(&self, data: &Path) -> std::io::Result<()> {
        let tmp = data.join(format!("{STATUS_FILE}.tmp"));
        std::fs::write(&tmp, self.to_text())?;
        std::fs::rename(tmp, data.join(STATUS_FILE))
    }

    /// Removes the status file, so the app sees the service stopped at once.
    pub fn remove(data: &Path) {
        let _ = std::fs::remove_file(data.join(STATUS_FILE));
    }

    pub fn read(data: &Path) -> Option<Self> {
        Self::parse(&std::fs::read_to_string(data.join(STATUS_FILE)).ok()?)
    }

    /// Whether the heartbeat is recent, i.e. the service is running.
    /// A heartbeat further ahead than that (the clock was set back after the
    /// service stopped) doesn't count either.
    pub fn is_fresh(&self, now_ms: u64) -> bool {
        let limit = 3 * HEARTBEAT.as_millis() as u64;
        now_ms.abs_diff(self.heartbeat_ms) <= limit
    }
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AgentState {
    NotInstalled,
    /// Installed, but no recent heartbeat.
    Stopped,
    Running(AgentStatus),
}

/// Whether the service is installed and running on this computer.
pub fn agent_state() -> AgentState {
    state_in(&install_dir(), &data_dir(), now_ms())
}

fn state_in(install: &Path, data: &Path, now_ms: u64) -> AgentState {
    match AgentStatus::read(data) {
        Some(status) if status.is_fresh(now_ms) => AgentState::Running(status),
        _ if install.join(AGENT_EXE).is_file() => AgentState::Stopped,
        _ => AgentState::NotInstalled,
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ElevatedError {
    /// The user declined the administrator (UAC / polkit) prompt.
    Declined,
    /// The program ran but reported failure (its exit code).
    Failed(i32),
    /// It couldn't be started at all.
    Unavailable(String),
}

/// Runs `program args` with administrator (Windows: UAC prompt) or root
/// (Linux: polkit prompt via `pkexec`) rights and waits for it.
pub fn run_elevated(program: &Path, args: &[&str]) -> Result<(), ElevatedError> {
    imp::run_elevated(program, args)
}

#[cfg(unix)]
mod imp {
    use super::ElevatedError;
    use std::path::Path;
    use std::process::Command;

    pub fn run_elevated(program: &Path, args: &[&str]) -> Result<(), ElevatedError> {
        // Already root: no prompt needed.
        // SAFETY: geteuid has no preconditions.
        let status = if unsafe { libc::geteuid() } == 0 {
            Command::new(program).args(args).status()
        } else {
            Command::new("pkexec").arg(program).args(args).status()
        }
        .map_err(|e| ElevatedError::Unavailable(e.to_string()))?;
        match status.code() {
            Some(0) => Ok(()),
            // pkexec: 126 = not authorised / dismissed, 127 = no agent.
            Some(126) => Err(ElevatedError::Declined),
            Some(127) => Err(ElevatedError::Unavailable("pkexec".into())),
            Some(code) => Err(ElevatedError::Failed(code)),
            None => Err(ElevatedError::Failed(-1)),
        }
    }
}

#[cfg(windows)]
mod imp {
    use super::ElevatedError;
    use std::path::Path;
    use windows_sys::Win32::Foundation::{CloseHandle, GetLastError, ERROR_CANCELLED};
    use windows_sys::Win32::System::Threading::{
        GetExitCodeProcess, WaitForSingleObject, INFINITE,
    };
    use windows_sys::Win32::UI::Shell::{
        ShellExecuteExW, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
    };

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain([0]).collect()
    }

    pub fn run_elevated(program: &Path, args: &[&str]) -> Result<(), ElevatedError> {
        let verb = wide("runas");
        let file = wide(&program.to_string_lossy());
        let params = wide(&args.join(" "));
        // SAFETY: an all-zero SHELLEXECUTEINFOW is a valid empty request.
        let mut info: SHELLEXECUTEINFOW = unsafe { std::mem::zeroed() };
        info.cbSize = std::mem::size_of::<SHELLEXECUTEINFOW>() as u32;
        info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
        info.lpVerb = verb.as_ptr();
        info.lpFile = file.as_ptr();
        info.lpParameters = params.as_ptr();
        info.nShow = 0; // SW_HIDE
                        // SAFETY: the strings outlive the call; `info` is initialised.
        if unsafe { ShellExecuteExW(&mut info) } == 0 {
            // SAFETY: no preconditions.
            let error = unsafe { GetLastError() };
            return Err(if error == ERROR_CANCELLED {
                ElevatedError::Declined
            } else {
                ElevatedError::Unavailable(format!("error {error}"))
            });
        }
        if info.hProcess.is_null() {
            return Ok(());
        }
        let mut code = 0u32;
        // SAFETY: `hProcess` was returned for us and is closed below.
        unsafe {
            WaitForSingleObject(info.hProcess, INFINITE);
            GetExitCodeProcess(info.hProcess, &mut code);
            CloseHandle(info.hProcess);
        }
        if code == 0 {
            Ok(())
        } else {
            Err(ElevatedError::Failed(code as i32))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The service runs with the system's rights: what a user put where
    /// its data goes must not be opened by it.
    #[cfg(windows)]
    #[test]
    fn a_prepared_data_folder_is_set_aside() {
        let tmp = tempfile::tempdir().unwrap();
        let data = tmp.path().join("data");
        std::fs::create_dir_all(history_dir(&data)).unwrap();
        std::fs::write(history_dir(&data).join("history.sqlite3"), b"planted").unwrap();

        secure_with(&data, |_| false).unwrap();

        assert!(data.is_dir());
        assert_eq!(std::fs::read_dir(&data).unwrap().count(), 0, "a new one");
        let aside: Vec<_> = std::fs::read_dir(tmp.path())
            .unwrap()
            .flatten()
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| n.starts_with("data.set-aside-"))
            .collect();
        assert_eq!(aside.len(), 1, "kept beside, not deleted");
    }

    #[cfg(windows)]
    #[test]
    fn planted_files_in_the_services_own_folder_are_set_aside() {
        let tmp = tempfile::tempdir().unwrap();
        let data = tmp.path().join("data");
        let history = history_dir(&data);
        std::fs::create_dir_all(&history).unwrap();
        std::fs::write(history.join("history.sqlite3"), b"the service's").unwrap();
        std::fs::write(history.join("history.sqlite3-shm"), b"planted").unwrap();
        std::fs::write(data.join(STATUS_FILE), b"the service's").unwrap();

        secure_with(&data, |p| !p.to_string_lossy().ends_with("-shm")).unwrap();

        assert!(history.join("history.sqlite3").is_file());
        assert!(data.join(STATUS_FILE).is_file());
        assert!(!history.join("history.sqlite3-shm").exists());
    }

    #[cfg(windows)]
    #[test]
    fn the_data_folder_is_written_by_the_system_and_read_by_users() {
        let tmp = tempfile::tempdir().unwrap();
        let data = tmp.path().join("data");
        std::fs::create_dir_all(&data).unwrap();
        acl::protect(&data).unwrap();
        let rights = acl::rights_of(&data);
        assert!(rights.starts_with("D:PAI"), "nothing inherited: {rights}");
        assert!(rights.contains("(A;OICI;FA;;;SY)"), "{rights}");
        assert!(rights.contains("(A;OICI;FA;;;BA)"), "{rights}");
        assert!(rights.contains("(A;OICI;0x1200a9;;;BU)"), "{rights}");
        assert_eq!(rights.matches("(A;").count(), 3, "nobody else: {rights}");
    }

    /// A heartbeat from the future (the clock was set back after the service
    /// stopped) doesn't mean the service runs.
    #[test]
    fn a_heartbeat_far_in_the_future_is_not_fresh() {
        assert!(!status(3_600_000).is_fresh(0));
        assert!(status(1_000).is_fresh(0), "a little ahead is fine");
    }

    fn status(heartbeat_ms: u64) -> AgentStatus {
        AgentStatus {
            version: "0.1.0".into(),
            pid: 42,
            started_ms: 1_000,
            heartbeat_ms,
        }
    }

    #[test]
    fn status_survives_a_round_trip() {
        let dir = tempfile::tempdir().unwrap();
        status(5_000).write(dir.path()).unwrap();
        assert_eq!(AgentStatus::read(dir.path()), Some(status(5_000)));
        assert_eq!(AgentStatus::parse("version=1\npid=x"), None);
    }

    #[test]
    fn tells_running_from_stopped_and_missing() {
        let install = tempfile::tempdir().unwrap();
        let data = tempfile::tempdir().unwrap();
        assert_eq!(
            state_in(install.path(), data.path(), 0),
            AgentState::NotInstalled
        );

        std::fs::write(install.path().join(AGENT_EXE), b"").unwrap();
        assert_eq!(
            state_in(install.path(), data.path(), 0),
            AgentState::Stopped
        );

        status(100_000).write(data.path()).unwrap();
        assert_eq!(
            state_in(install.path(), data.path(), 105_000),
            AgentState::Running(status(100_000))
        );
        // No heartbeat for a minute: it has stopped.
        assert_eq!(
            state_in(install.path(), data.path(), 160_000),
            AgentState::Stopped
        );
    }
}
