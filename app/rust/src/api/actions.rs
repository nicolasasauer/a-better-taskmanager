//! Process actions for the Flutter UI. Each call names the process by PID
//! and start time, so an action never hits a process that reused the PID.

use tm_core::actions::{self, ActionError, Priority, ProcessRef};

/// How an action ended.
pub enum ActionStatus {
    Done,
    /// The process exited in the meantime.
    Gone,
    /// The PID now belongs to another process; nothing was done.
    Changed,
    /// The system refused; usually needs admin/root rights.
    AccessDenied,
    Unsupported,
    Failed,
}

/// Result of an action, as sent to Dart.
pub struct ActionOutcome {
    pub status: ActionStatus,
    /// The system's message for [ActionStatus::Failed].
    pub message: Option<String>,
}

/// Scheduling priority (mirrors `tm_core::actions::Priority`).
pub enum ProcessPriority {
    Low,
    BelowNormal,
    Normal,
    AboveNormal,
    High,
}

fn process(pid: u32, start_time_s: i64) -> ProcessRef {
    ProcessRef {
        pid,
        start_time_s: u64::try_from(start_time_s).unwrap_or(0),
    }
}

fn outcome<T>(result: Result<T, ActionError>) -> ActionOutcome {
    let (status, message) = match result {
        Ok(_) => (ActionStatus::Done, None),
        Err(ActionError::NotFound) => (ActionStatus::Gone, None),
        Err(ActionError::Changed) => (ActionStatus::Changed, None),
        Err(ActionError::AccessDenied) => (ActionStatus::AccessDenied, None),
        Err(ActionError::Unsupported) => (ActionStatus::Unsupported, None),
        Err(ActionError::Other(msg)) => (ActionStatus::Failed, Some(msg)),
    };
    ActionOutcome { status, message }
}

/// Ends a process; with [tree], also all processes it started.
pub fn end_process(pid: u32, start_time_s: i64, tree: bool) -> ActionOutcome {
    let p = process(pid, start_time_s);
    if tree {
        outcome(actions::end_process_tree(p, false))
    } else {
        outcome(actions::end_process(p, false))
    }
}

/// Current priority, or `None` if it can't be read.
pub fn process_priority(pid: u32, start_time_s: i64) -> Option<ProcessPriority> {
    actions::priority(process(pid, start_time_s))
        .ok()
        .map(|p| match p {
            Priority::Low => ProcessPriority::Low,
            Priority::BelowNormal => ProcessPriority::BelowNormal,
            Priority::Normal => ProcessPriority::Normal,
            Priority::AboveNormal => ProcessPriority::AboveNormal,
            Priority::High => ProcessPriority::High,
        })
}

pub fn set_process_priority(
    pid: u32,
    start_time_s: i64,
    priority: ProcessPriority,
) -> ActionOutcome {
    let priority = match priority {
        ProcessPriority::Low => Priority::Low,
        ProcessPriority::BelowNormal => Priority::BelowNormal,
        ProcessPriority::Normal => Priority::Normal,
        ProcessPriority::AboveNormal => Priority::AboveNormal,
        ProcessPriority::High => Priority::High,
    };
    outcome(actions::set_priority(process(pid, start_time_s), priority))
}

/// Opens the file manager at the executable.
pub fn reveal_in_file_manager(path: String) -> ActionOutcome {
    outcome(actions::reveal_in_file_manager(std::path::Path::new(&path)))
}
