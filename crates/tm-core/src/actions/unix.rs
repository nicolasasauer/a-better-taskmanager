use std::path::Path;
use std::process::Command;

use super::{ActionError, Priority};

fn last_error() -> ActionError {
    let err = std::io::Error::last_os_error();
    match err.raw_os_error() {
        Some(libc::ESRCH) => ActionError::NotFound,
        Some(libc::EPERM) | Some(libc::EACCES) => ActionError::AccessDenied,
        _ => ActionError::Other(err.to_string()),
    }
}

fn to_pid(pid: u32) -> Result<libc::pid_t, ActionError> {
    libc::pid_t::try_from(pid).map_err(|_| ActionError::NotFound)
}

pub(super) fn terminate(pid: u32, force: bool) -> Result<(), ActionError> {
    let signal = if force { libc::SIGKILL } else { libc::SIGTERM };
    // SAFETY: kill() has no memory-safety preconditions.
    if unsafe { libc::kill(to_pid(pid)?, signal) } == 0 {
        Ok(())
    } else {
        Err(last_error())
    }
}

/// Nice values for each priority (lower = more CPU time).
fn nice_of(priority: Priority) -> libc::c_int {
    match priority {
        Priority::Low => 19,
        Priority::BelowNormal => 10,
        Priority::Normal => 0,
        Priority::AboveNormal => -5,
        Priority::High => -10,
    }
}

pub(super) fn priority(pid: u32) -> Result<Priority, ActionError> {
    let id = libc::id_t::try_from(pid).map_err(|_| ActionError::NotFound)?;
    // getpriority can legitimately return -1, so errno is cleared first.
    // SAFETY: errno location and getpriority have no preconditions.
    let nice = unsafe {
        *errno_location() = 0;
        libc::getpriority(libc::PRIO_PROCESS, id)
    };
    if nice == -1 && std::io::Error::last_os_error().raw_os_error().unwrap_or(0) != 0 {
        return Err(last_error());
    }
    Ok(match nice {
        n if n >= 15 => Priority::Low,
        n if n >= 5 => Priority::BelowNormal,
        n if n > -5 => Priority::Normal,
        n if n > -10 => Priority::AboveNormal,
        _ => Priority::High,
    })
}

pub(super) fn set_priority(pid: u32, priority: Priority) -> Result<(), ActionError> {
    let id = libc::id_t::try_from(pid).map_err(|_| ActionError::NotFound)?;
    // SAFETY: setpriority has no memory-safety preconditions.
    if unsafe { libc::setpriority(libc::PRIO_PROCESS, id, nice_of(priority)) } == 0 {
        Ok(())
    } else {
        Err(last_error())
    }
}

pub(super) fn reveal(path: &Path) -> Result<(), ActionError> {
    let folder = if path.is_dir() {
        path
    } else {
        path.parent().ok_or(ActionError::NotFound)?
    };
    Command::new("xdg-open")
        .arg(folder)
        .spawn()
        .map(drop)
        .map_err(|e| ActionError::Other(e.to_string()))
}

#[cfg(target_os = "linux")]
unsafe fn errno_location() -> *mut libc::c_int {
    libc::__errno_location()
}

#[cfg(not(target_os = "linux"))]
unsafe fn errno_location() -> *mut libc::c_int {
    libc::__error()
}
