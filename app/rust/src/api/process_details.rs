//! Details of one process, read on request.

use tm_core::actions::{ActionError, ProcessRef};
use tm_core::file_info::SignatureState;
use tm_core::process_details::{self, RunState};

use super::actions::ActionStatus;

/// What the process is doing (mirrors `tm_core::process_details::RunState`).
pub enum ProcessRunState {
    Running,
    Sleeping,
    Suspended,
    Zombie,
    Unknown,
}

/// Whether the program file is signed (mirrors `SignatureState`).
pub enum FileSignature {
    Valid,
    Unsigned,
    Invalid,
    Unknown,
}

pub struct ProcessInfo {
    pub pid: u32,
    pub parent_pid: Option<u32>,
    pub name: String,
    pub exe_path: Option<String>,
    /// Program and arguments; empty if they can't be read.
    pub command_line: Vec<String>,
    pub working_dir: Option<String>,
    pub user: Option<String>,
    pub start_time_s: i64,
    pub state: ProcessRunState,
    pub threads: Option<u32>,
    /// Open handles (Windows) or file descriptors (Linux).
    pub handles: Option<u32>,
    pub company: Option<String>,
    pub description: Option<String>,
    pub version: Option<String>,
    pub signature: FileSignature,
    pub signer: Option<String>,
}

/// The details, or why there are none.
pub struct ProcessInfoResult {
    pub status: ActionStatus,
    pub info: Option<ProcessInfo>,
}

/// Reads the details of a process. Checking the signature can take a
/// moment on Windows.
pub fn process_info(pid: u32, start_time_s: i64) -> ProcessInfoResult {
    let process = ProcessRef {
        pid,
        start_time_s: u64::try_from(start_time_s).unwrap_or(0),
    };
    match process_details::details(process) {
        Ok(d) => ProcessInfoResult {
            status: ActionStatus::Done,
            info: Some(ProcessInfo {
                pid: d.pid,
                parent_pid: d.parent_pid,
                name: d.name,
                exe_path: d.exe_path,
                command_line: d.command_line,
                working_dir: d.working_dir,
                user: d.user,
                start_time_s: i64::try_from(d.start_time_s).unwrap_or(i64::MAX),
                state: match d.state {
                    RunState::Running => ProcessRunState::Running,
                    RunState::Sleeping => ProcessRunState::Sleeping,
                    RunState::Suspended => ProcessRunState::Suspended,
                    RunState::Zombie => ProcessRunState::Zombie,
                    RunState::Unknown => ProcessRunState::Unknown,
                },
                threads: d.threads,
                handles: d.handles,
                company: d.file.company,
                description: d.file.description,
                version: d.file.version,
                signature: match d.file.signature {
                    SignatureState::Valid => FileSignature::Valid,
                    SignatureState::Unsigned => FileSignature::Unsigned,
                    SignatureState::Invalid => FileSignature::Invalid,
                    SignatureState::Unknown => FileSignature::Unknown,
                },
                signer: d.file.signer,
            }),
        },
        Err(e) => ProcessInfoResult {
            status: match e {
                ActionError::NotFound => ActionStatus::Gone,
                ActionError::Changed => ActionStatus::Changed,
                ActionError::AccessDenied => ActionStatus::AccessDenied,
                ActionError::Unsupported => ActionStatus::Unsupported,
                ActionError::Other(_) => ActionStatus::Failed,
            },
            info: None,
        },
    }
}

/// Where one thread ran last and its CPU time so far (Linux).
pub struct ThreadCpuSample {
    pub thread_id: u32,
    /// The logical CPU it ran on last.
    pub cpu: u32,
    /// User plus kernel time in clock ticks.
    pub cpu_ticks: i64,
}

/// The threads of a process with the CPU each ran on last; `None` where the
/// system doesn't tell (Windows without the elevated service) or the
/// process is gone.
pub fn process_thread_cpus(pid: u32, start_time_s: i64) -> Option<Vec<ThreadCpuSample>> {
    let process = ProcessRef {
        pid,
        start_time_s: u64::try_from(start_time_s).unwrap_or(0),
    };
    process_details::thread_cpus(process).ok().map(|threads| {
        threads
            .into_iter()
            .map(|t| ThreadCpuSample {
                thread_id: t.thread_id,
                cpu: t.cpu,
                cpu_ticks: i64::try_from(t.cpu_ticks).unwrap_or(i64::MAX),
            })
            .collect()
    })
}

/// A process, by PID and start time (a reused PID is a different process).
pub struct ProcessKey {
    pub pid: u32,
    pub start_time_s: i64,
}

/// What the process list's search looks at beyond name and path.
pub struct ProcessSearchInfo {
    pub pid: u32,
    pub start_time_s: i64,
    /// Program and arguments joined by spaces; empty if unreadable.
    pub command_line: String,
    /// The company in the program file (Windows); `None` elsewhere.
    pub publisher: Option<String>,
}

/// Publishers by program path; a program file rarely changes its version
/// resource while the app runs.
static PUBLISHERS: std::sync::Mutex<Option<std::collections::HashMap<String, Option<String>>>> =
    std::sync::Mutex::new(None);

/// Command line and publisher of `processes`, for the search. Processes
/// that ended (or whose PID was reused) are left out.
pub fn process_search_info(processes: Vec<ProcessKey>) -> Vec<ProcessSearchInfo> {
    let refs: Vec<ProcessRef> = processes
        .iter()
        .map(|k| ProcessRef {
            pid: k.pid,
            start_time_s: u64::try_from(k.start_time_s).unwrap_or(0),
        })
        .collect();
    let mut cache = PUBLISHERS.lock().unwrap_or_else(|e| e.into_inner());
    let cache = cache.get_or_insert_with(Default::default);
    if cache.len() > 4096 {
        cache.clear();
    }
    process_details::search_info(&refs, |path| {
        cache
            .entry(path.to_string())
            .or_insert_with(|| process_details::publisher(path))
            .clone()
    })
    .into_iter()
    .map(|i| ProcessSearchInfo {
        pid: i.pid,
        start_time_s: i64::try_from(i.start_time_s).unwrap_or(i64::MAX),
        command_line: i.command_line,
        publisher: i.publisher,
    })
    .collect()
}
