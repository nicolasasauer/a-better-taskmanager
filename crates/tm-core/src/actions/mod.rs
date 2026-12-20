//! Actions on processes: end, end tree, suspend/resume, priority, affinity,
//! reveal executable.
//!
//! Every action takes the process's start time along with its PID and
//! checks that the PID still belongs to the same process. Operating systems
//! reuse PIDs, so without this check an action could hit an unrelated
//! process that started after the user looked at the list.

use std::path::Path;
use std::sync::Mutex;

use sysinfo::{Pid, ProcessRefreshKind, ProcessesToUpdate, System};

#[cfg(unix)]
mod unix;
#[cfg(windows)]
mod windows;

#[cfg(unix)]
use unix as platform;
#[cfg(windows)]
use windows as platform;

/// Why an action failed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ActionError {
    /// The process no longer exists.
    NotFound,
    /// The PID now belongs to a different process.
    Changed,
    /// The operating system refused: the process belongs to another user or
    /// is protected. Usually needs admin/root rights.
    AccessDenied,
    /// Not available on this platform.
    Unsupported,
    /// Any other failure, with the system's message.
    Other(String),
}

impl std::fmt::Display for ActionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::NotFound => f.write_str("the process no longer exists"),
            Self::Changed => f.write_str("the process ID now belongs to another process"),
            Self::AccessDenied => f.write_str("access denied"),
            Self::Unsupported => f.write_str("not supported on this platform"),
            Self::Other(msg) => f.write_str(msg),
        }
    }
}

impl std::error::Error for ActionError {}

/// Scheduling priority, from the user's point of view. "Realtime" is left
/// out on purpose: it can starve the whole system.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Priority {
    Low,
    BelowNormal,
    Normal,
    AboveNormal,
    High,
}

/// A process the user picked, identified by PID and start time.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ProcessRef {
    pub pid: u32,
    /// Seconds since the Unix epoch, as reported in the process list.
    pub start_time_s: u64,
}

/// Ends a process. On Unix it is asked to terminate (SIGTERM) unless
/// [force] is set (SIGKILL); Windows has no polite variant for arbitrary
/// processes and always terminates.
pub fn end_process(process: ProcessRef, force: bool) -> Result<(), ActionError> {
    verify(process)?;
    platform::terminate(process.pid, force)
}

/// Ends a process and all its descendants, children first so they can't be
/// re-parented and survive. Returns how many processes were ended. Fails
/// only if the root process could not be ended; descendants that exit on
/// their own or can't be ended are skipped.
pub fn end_process_tree(process: ProcessRef, force: bool) -> Result<usize, ActionError> {
    let system = all_processes()?;
    check_identity(&system, process)?;
    let order = descendants_first(&system, process.pid);
    let mut ended = 0;
    for pid in order {
        if pid == process.pid {
            platform::terminate(pid, force)?;
            ended += 1;
        } else if platform::terminate(pid, force).is_ok() {
            ended += 1;
        }
    }
    Ok(ended)
}

/// Current priority of a process, if it can be read.
pub fn priority(process: ProcessRef) -> Result<Priority, ActionError> {
    verify(process)?;
    platform::priority(process.pid)
}

/// Changes the priority of a process. Raising it above normal usually needs
/// admin/root rights.
pub fn set_priority(process: ProcessRef, priority: Priority) -> Result<(), ActionError> {
    verify(process)?;
    platform::set_priority(process.pid, priority)
}

/// Opens the system file manager: a folder [path] itself, a file's folder
/// with the file selected (Windows) or just its folder (Linux).
pub fn reveal_in_file_manager(path: &Path) -> Result<(), ActionError> {
    if !path.exists() {
        return Err(ActionError::NotFound);
    }
    platform::reveal(path)
}

/// Processes this app suspended, by PID and start time. Windows can't tell
/// whether a process is suspended; Linux shows it as stopped anyway.
static SUSPENDED: Mutex<Vec<ProcessRef>> = Mutex::new(Vec::new());

/// Pauses all threads of a process (Linux: SIGSTOP). It keeps its memory
/// and open files and continues where it stopped on [resume].
pub fn suspend(process: ProcessRef) -> Result<(), ActionError> {
    verify(process)?;
    platform::suspend(process.pid)?;
    let mut suspended = SUSPENDED.lock().unwrap_or_else(|e| e.into_inner());
    if !suspended.contains(&process) {
        suspended.push(process);
    }
    Ok(())
}

/// Lets a suspended process run again (Linux: SIGCONT).
pub fn resume(process: ProcessRef) -> Result<(), ActionError> {
    verify(process)?;
    platform::resume(process.pid)?;
    SUSPENDED
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .retain(|p| *p != process);
    Ok(())
}

/// Whether this app suspended `process` and hasn't resumed it.
pub fn is_suspended(process: ProcessRef) -> bool {
    SUSPENDED
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .contains(&process)
}

/// The logical CPUs (0-based) the process may run on.
pub fn affinity(process: ProcessRef) -> Result<Vec<usize>, ActionError> {
    verify(process)?;
    platform::affinity(process.pid)
}

/// Restricts the process to the given logical CPUs (at least one).
pub fn set_affinity(process: ProcessRef, cpus: &[usize]) -> Result<(), ActionError> {
    if cpus.is_empty() {
        return Err(ActionError::Other("no CPU selected".into()));
    }
    verify(process)?;
    platform::set_affinity(process.pid, cpus)
}

/// Opens an `https://` address in the default browser.
pub fn open_in_browser(url: &str) -> Result<(), ActionError> {
    if !url.starts_with("https://") || url.chars().any(char::is_whitespace) {
        return Err(ActionError::Other("not an https address".into()));
    }
    platform::open_url(url)
}

/// Opens the system's own list of apps that start at sign-in (Windows:
/// Settings > Apps > Startup), where a user switches an app back on that
/// was switched off there.
pub fn open_startup_settings() -> Result<(), ActionError> {
    if cfg!(windows) {
        platform::open_url("ms-settings:startupapps")
    } else {
        Err(ActionError::Unsupported)
    }
}

fn new_system() -> Result<System, ActionError> {
    System::new().map_err(|e| ActionError::Other(e.to_string()))
}

/// Fails unless `process` still runs with the same start time.
pub(crate) fn verify(process: ProcessRef) -> Result<(), ActionError> {
    let mut system = new_system()?;
    let pid = Pid::from_u32(process.pid);
    system.refresh_processes_specifics(
        ProcessesToUpdate::Some(&[pid]),
        true,
        ProcessRefreshKind::nothing(),
    );
    check_identity(&system, process)
}

fn all_processes() -> Result<System, ActionError> {
    let mut system = new_system()?;
    system.refresh_processes_specifics(ProcessesToUpdate::All, true, ProcessRefreshKind::nothing());
    Ok(system)
}

fn check_identity(system: &System, process: ProcessRef) -> Result<(), ActionError> {
    let found = system
        .process(Pid::from_u32(process.pid))
        .ok_or(ActionError::NotFound)?;
    if found.start_time() != process.start_time_s {
        return Err(ActionError::Changed);
    }
    Ok(())
}

/// [root] and all its descendants, deepest first.
fn descendants_first(system: &System, root: u32) -> Vec<u32> {
    let mut children: std::collections::HashMap<u32, Vec<u32>> = Default::default();
    for (pid, p) in system.processes() {
        if let Some(parent) = p.parent() {
            // A parent that started after the child is a reused PID.
            let reused = system
                .process(parent)
                .is_some_and(|pp| pp.start_time() > p.start_time());
            if !reused && parent != *pid {
                children
                    .entry(parent.as_u32())
                    .or_default()
                    .push(pid.as_u32());
            }
        }
    }
    let mut order = Vec::new();
    let mut seen = std::collections::HashSet::new();
    fn visit(
        pid: u32,
        children: &std::collections::HashMap<u32, Vec<u32>>,
        seen: &mut std::collections::HashSet<u32>,
        order: &mut Vec<u32>,
    ) {
        if !seen.insert(pid) {
            return;
        }
        for &child in children.get(&pid).into_iter().flatten() {
            visit(child, children, seen, order);
        }
        order.push(pid);
    }
    visit(root, &children, &mut seen, &mut order);
    order
}

#[cfg(test)]
mod tests;
