//! Everything about one process that is too costly to read for the whole
//! list on every tick: command line, working directory, owner, threads,
//! handles, and (Windows) who made and who signed the program.

use sysinfo::{
    Pid, ProcessRefreshKind, ProcessStatus, ProcessesToUpdate, System, UpdateKind, Users,
};

use crate::actions::{self, ActionError, ProcessRef};
use crate::file_info::{self, FileInfo};

/// What the process is doing, as far as the system says.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RunState {
    Running,
    /// Waiting for something (most processes most of the time).
    Sleeping,
    /// Suspended (Windows: by this app) or stopped (Linux: SIGSTOP).
    Suspended,
    /// Ended, but its parent hasn't collected it yet (Linux).
    Zombie,
    Unknown,
}

/// Details of one process.
#[derive(Debug, Clone, PartialEq)]
pub struct ProcessDetails {
    pub pid: u32,
    pub parent_pid: Option<u32>,
    pub name: String,
    pub exe_path: Option<String>,
    /// Program and arguments; empty if the system doesn't let us read them.
    pub command_line: Vec<String>,
    pub working_dir: Option<String>,
    /// The account the process runs as.
    pub user: Option<String>,
    pub start_time_s: u64,
    pub state: RunState,
    pub threads: Option<u32>,
    /// Open handles (Windows) or open file descriptors (Linux).
    pub handles: Option<u32>,
    /// Company, description, version and signature of the program file.
    pub file: FileInfo,
}

/// Reads the details of `process`.
pub fn details(process: ProcessRef) -> Result<ProcessDetails, ActionError> {
    let mut system = System::new().map_err(|e| ActionError::Other(e.to_string()))?;
    let pid = Pid::from_u32(process.pid);
    system.refresh_processes_specifics(
        ProcessesToUpdate::Some(&[pid]),
        true,
        ProcessRefreshKind::nothing()
            .with_cmd(UpdateKind::Always)
            .with_cwd(UpdateKind::Always)
            .with_exe(UpdateKind::Always)
            .with_user(UpdateKind::Always),
    );
    let p = system.process(pid).ok_or(ActionError::NotFound)?;
    if p.start_time() != process.start_time_s {
        return Err(ActionError::Changed);
    }
    let user = p.user_id().and_then(|id| {
        Users::new_with_refreshed_list()
            .ok()?
            .get_user_by_id(id)
            .map(|u| u.name().to_string())
    });
    let exe_path = p.exe().map(|e| e.to_string_lossy().into_owned());
    let file = exe_path
        .as_deref()
        .map(|path| file_info::read(std::path::Path::new(path)))
        .unwrap_or_default();
    let state = if actions::is_suspended(process) {
        RunState::Suspended
    } else {
        match p.status() {
            ProcessStatus::Run => RunState::Running,
            ProcessStatus::Sleep
            | ProcessStatus::Idle
            | ProcessStatus::UninterruptibleDiskSleep => RunState::Sleeping,
            ProcessStatus::Stop | ProcessStatus::Tracing => RunState::Suspended,
            ProcessStatus::Zombie | ProcessStatus::Dead => RunState::Zombie,
            _ => RunState::Unknown,
        }
    };
    Ok(ProcessDetails {
        pid: process.pid,
        parent_pid: p.parent().map(|p| p.as_u32()),
        name: p.name().to_string_lossy().into_owned(),
        exe_path,
        command_line: p
            .cmd()
            .iter()
            .map(|a| a.to_string_lossy().into_owned())
            .collect(),
        working_dir: p.cwd().map(|c| c.to_string_lossy().into_owned()),
        user,
        start_time_s: p.start_time(),
        state,
        threads: imp::threads(process.pid),
        handles: imp::handles(process.pid),
        file,
    })
}

/// The `Threads:` line of a `/proc/<pid>/status` file.
#[allow(dead_code)] // only used on Linux
fn parse_threads(status: &str) -> Option<u32> {
    let line = status.lines().find(|l| l.starts_with("Threads:"))?;
    line.split_whitespace().nth(1)?.parse().ok()
}

#[cfg(target_os = "linux")]
mod imp {
    pub fn threads(pid: u32) -> Option<u32> {
        super::parse_threads(&std::fs::read_to_string(format!("/proc/{pid}/status")).ok()?)
    }

    /// Open file descriptors; only readable for one's own processes.
    pub fn handles(pid: u32) -> Option<u32> {
        let entries = std::fs::read_dir(format!("/proc/{pid}/fd")).ok()?;
        u32::try_from(entries.count()).ok()
    }
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
        TH32CS_SNAPPROCESS,
    };
    use windows_sys::Win32::System::Threading::{
        GetProcessHandleCount, OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION,
    };

    pub fn threads(pid: u32) -> Option<u32> {
        // SAFETY: plain FFI calls; the entry is sized before the first call
        // and the snapshot is closed below.
        unsafe {
            let snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
            if snapshot == INVALID_HANDLE_VALUE {
                return None;
            }
            let mut entry: PROCESSENTRY32W = std::mem::zeroed();
            entry.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as u32;
            let mut found = None;
            let mut ok = Process32FirstW(snapshot, &mut entry) != 0;
            while ok {
                if entry.th32ProcessID == pid {
                    found = Some(entry.cntThreads);
                    break;
                }
                ok = Process32NextW(snapshot, &mut entry) != 0;
            }
            CloseHandle(snapshot);
            found
        }
    }

    pub fn handles(pid: u32) -> Option<u32> {
        // SAFETY: plain FFI calls; the handle is closed below.
        unsafe {
            let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if process.is_null() {
                return None;
            }
            let mut count = 0u32;
            let ok = GetProcessHandleCount(process, &mut count) != 0;
            CloseHandle(process);
            ok.then_some(count)
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    pub fn threads(_pid: u32) -> Option<u32> {
        None
    }

    pub fn handles(_pid: u32) -> Option<u32> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn me() -> ProcessRef {
        let mut system = System::new().unwrap();
        let pid = Pid::from_u32(std::process::id());
        system.refresh_processes_specifics(
            ProcessesToUpdate::Some(&[pid]),
            true,
            ProcessRefreshKind::nothing(),
        );
        ProcessRef {
            pid: std::process::id(),
            start_time_s: system.process(pid).unwrap().start_time(),
        }
    }

    #[test]
    fn reads_the_threads_line() {
        assert_eq!(parse_threads("Name:\tx\nThreads:\t12\n"), Some(12));
        assert_eq!(parse_threads("Name:\tx\n"), None);
    }

    #[test]
    fn describes_this_process() {
        let d = details(me()).unwrap();
        assert_eq!(d.pid, std::process::id());
        assert!(!d.command_line.is_empty());
        assert!(d.working_dir.is_some());
        assert!(d.exe_path.is_some());
        assert!(d.user.is_some());
        assert!(d.threads.unwrap() >= 1);
        if cfg!(any(target_os = "linux", windows)) {
            assert!(d.handles.unwrap() >= 1);
        }
        assert_ne!(d.state, RunState::Suspended);
    }

    #[test]
    fn refuses_a_reused_pid() {
        let mut p = me();
        p.start_time_s += 1000;
        assert_eq!(details(p), Err(ActionError::Changed));
    }
}
