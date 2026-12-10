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

/// What the process list's search looks at beyond name and path.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SearchInfo {
    pub pid: u32,
    pub start_time_s: u64,
    /// Program and arguments joined by spaces; empty if unreadable.
    pub command_line: String,
    /// The company in the program file's version resource (Windows).
    pub publisher: Option<String>,
}

/// Command line and publisher of each of `processes` that still runs, read
/// in one pass. `publisher_of` looks up a program file's publisher, so the
/// caller can cache it per path. Cheap enough to run once per new process
/// while a search is active, not on every tick.
pub fn search_info(
    processes: &[ProcessRef],
    mut publisher_of: impl FnMut(&str) -> Option<String>,
) -> Vec<SearchInfo> {
    let Ok(mut system) = System::new() else {
        return Vec::new();
    };
    let pids: Vec<Pid> = processes.iter().map(|p| Pid::from_u32(p.pid)).collect();
    system.refresh_processes_specifics(
        ProcessesToUpdate::Some(&pids),
        true,
        ProcessRefreshKind::nothing()
            .with_cmd(UpdateKind::Always)
            .with_exe(UpdateKind::Always),
    );
    processes
        .iter()
        .filter_map(|r| {
            let p = system.process(Pid::from_u32(r.pid))?;
            if p.start_time() != r.start_time_s {
                return None;
            }
            let command_line = p
                .cmd()
                .iter()
                .map(|a| a.to_string_lossy())
                .collect::<Vec<_>>()
                .join(" ");
            let publisher = p.exe().and_then(|e| publisher_of(&e.to_string_lossy()));
            Some(SearchInfo {
                pid: r.pid,
                start_time_s: r.start_time_s,
                command_line,
                publisher,
            })
        })
        .collect()
}

/// The publisher of a program file (see [`file_info::company`]).
pub fn publisher(exe_path: &str) -> Option<String> {
    file_info::company(std::path::Path::new(exe_path))
}

/// Where one thread ran last and how much CPU time it has used so far.
/// Two readings a moment apart show which logical CPUs the process kept
/// busy in between.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ThreadCpu {
    pub thread_id: u32,
    /// The logical CPU the thread ran on last.
    pub cpu: u32,
    /// User plus kernel time, in clock ticks (usually 1/100 s).
    pub cpu_ticks: u64,
}

/// The threads of `process` with the CPU each ran on last. Linux only:
/// Windows tells this only through ETW, which needs administrator rights.
pub fn thread_cpus(process: ProcessRef) -> Result<Vec<ThreadCpu>, ActionError> {
    actions::verify(process)?;
    imp::thread_cpus(process.pid)
}

/// The fields of a `/proc/<pid>/task/<tid>/stat` line that [ThreadCpu]
/// needs: (last CPU, utime + stime).
#[allow(dead_code)] // only used on Linux
fn parse_thread_stat(stat: &str) -> Option<(u32, u64)> {
    // The name (field 2) can hold spaces and parentheses; the fields after
    // the last ')' start with the state (field 3).
    let rest = &stat[stat.rfind(')')? + 1..];
    let fields: Vec<&str> = rest.split_whitespace().collect();
    let utime: u64 = fields.get(11)?.parse().ok()?;
    let stime: u64 = fields.get(12)?.parse().ok()?;
    let cpu: u32 = fields.get(36)?.parse().ok()?;
    Some((cpu, utime + stime))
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

    pub fn thread_cpus(pid: u32) -> Result<Vec<super::ThreadCpu>, super::ActionError> {
        let tasks = std::fs::read_dir(format!("/proc/{pid}/task"))
            .map_err(|_| super::ActionError::NotFound)?;
        let mut threads = Vec::new();
        for task in tasks.flatten() {
            let Some(thread_id) = task.file_name().to_str().and_then(|t| t.parse().ok()) else {
                continue;
            };
            // A thread can end between listing and reading; skip it.
            let Ok(stat) = std::fs::read_to_string(task.path().join("stat")) else {
                continue;
            };
            if let Some((cpu, cpu_ticks)) = super::parse_thread_stat(&stat) {
                threads.push(super::ThreadCpu {
                    thread_id,
                    cpu,
                    cpu_ticks,
                });
            }
        }
        Ok(threads)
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

    /// Needs ETW (administrator rights); see `thread_cpus`.
    pub fn thread_cpus(_pid: u32) -> Result<Vec<super::ThreadCpu>, super::ActionError> {
        Err(super::ActionError::Unsupported)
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

    pub fn thread_cpus(_pid: u32) -> Result<Vec<super::ThreadCpu>, super::ActionError> {
        Err(super::ActionError::Unsupported)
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
    fn search_info_reads_the_command_line_and_skips_reused_pids() {
        let mut asked = Vec::new();
        let infos = search_info(
            &[
                me(),
                ProcessRef {
                    pid: std::process::id(),
                    start_time_s: 1,
                },
            ],
            |path| {
                asked.push(path.to_string());
                Some("Maker".into())
            },
        );
        assert_eq!(infos.len(), 1, "the second has the wrong start time");
        let info = &infos[0];
        assert_eq!(info.pid, std::process::id());
        // The test binary's own arguments are there.
        let arg0 = std::env::args().next().unwrap();
        assert!(info.command_line.contains(&arg0), "{}", info.command_line);
        assert_eq!(info.publisher.as_deref(), Some("Maker"));
        assert_eq!(asked.len(), 1);
    }

    #[test]
    fn reads_the_threads_line() {
        assert_eq!(parse_threads("Name:\tx\nThreads:\t12\n"), Some(12));
        assert_eq!(parse_threads("Name:\tx\n"), None);
    }

    #[test]
    fn reads_a_thread_stat_line() {
        // Field 2 with a space and a ')' inside; processor is field 39.
        let mut fields = vec!["S"; 50];
        fields[11] = "120"; // utime (field 14)
        fields[12] = "30"; // stime (field 15)
        fields[36] = "5"; // processor (field 39)
        let line = format!("4242 (my (odd) app) {}", fields.join(" "));
        assert_eq!(parse_thread_stat(&line), Some((5, 150)));
        assert_eq!(parse_thread_stat("4242 (x) S 1"), None);
    }

    #[test]
    fn tells_where_the_threads_of_this_process_ran() {
        let result = thread_cpus(me());
        if cfg!(target_os = "linux") {
            let threads = result.unwrap();
            assert!(!threads.is_empty());
            let cpus = std::thread::available_parallelism().unwrap().get() as u32;
            // Containers can hide CPUs, so only check that the numbers are sane.
            assert!(threads.iter().all(|t| t.cpu < cpus.max(1024)));
            assert!(threads.iter().any(|t| t.thread_id == std::process::id()));
        } else {
            assert_eq!(result, Err(ActionError::Unsupported));
        }
    }

    #[test]
    fn describes_this_process() {
        let d = details(me()).unwrap();
        assert_eq!(d.pid, std::process::id());
        assert!(!d.command_line.is_empty());
        assert!(d.working_dir.is_some());
        assert!(d.exe_path.is_some());
        assert!(d.user.is_some());
        if cfg!(any(target_os = "linux", windows)) {
            assert!(d.threads.unwrap() >= 1);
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
