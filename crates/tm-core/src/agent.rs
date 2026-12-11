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
pub const SERVICE_DISPLAY_NAME: &str = "Afterlag – background service";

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
