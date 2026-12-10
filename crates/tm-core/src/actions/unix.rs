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
    if unsafe { libc::setpriority(libc::PRIO_PROCESS, id, nice_of(priority)) } != 0 {
        return Err(last_error());
    }
    // Linux sets it for one thread only: the others follow.
    for tid in other_threads(pid) {
        // SAFETY: as above; a thread that ended meanwhile just fails.
        unsafe { libc::setpriority(libc::PRIO_PROCESS, tid, nice_of(priority)) };
    }
    Ok(())
}

/// The process's threads other than its main one (Linux); empty elsewhere.
/// Nice values and CPU masks belong to threads there, not to processes.
fn other_threads(pid: u32) -> Vec<libc::id_t> {
    if !cfg!(target_os = "linux") {
        return Vec::new();
    }
    std::fs::read_dir(format!("/proc/{pid}/task"))
        .into_iter()
        .flatten()
        .filter_map(|e| e.ok()?.file_name().to_str()?.parse::<libc::id_t>().ok())
        .filter(|&tid| tid != pid)
        .collect()
}

fn signal(pid: u32, signal: libc::c_int) -> Result<(), ActionError> {
    // SAFETY: kill() has no memory-safety preconditions.
    if unsafe { libc::kill(to_pid(pid)?, signal) } == 0 {
        Ok(())
    } else {
        Err(last_error())
    }
}

pub(super) fn suspend(pid: u32) -> Result<(), ActionError> {
    signal(pid, libc::SIGSTOP)
}

pub(super) fn resume(pid: u32) -> Result<(), ActionError> {
    signal(pid, libc::SIGCONT)
}

#[cfg(target_os = "linux")]
pub(super) fn affinity(pid: u32) -> Result<Vec<usize>, ActionError> {
    // SAFETY: an all-zero cpu_set_t is the empty set; the size is passed.
    unsafe {
        let mut set: libc::cpu_set_t = std::mem::zeroed();
        if libc::sched_getaffinity(
            to_pid(pid)?,
            std::mem::size_of::<libc::cpu_set_t>(),
            &mut set,
        ) != 0
        {
            return Err(last_error());
        }
        Ok((0..libc::CPU_SETSIZE as usize)
            .filter(|&cpu| libc::CPU_ISSET(cpu, &set))
            .collect())
    }
}

#[cfg(target_os = "linux")]
pub(super) fn set_affinity(pid: u32, cpus: &[usize]) -> Result<(), ActionError> {
    // SAFETY: as above; CPU_SET ignores nothing out of range since we check.
    unsafe {
        let mut set: libc::cpu_set_t = std::mem::zeroed();
        for &cpu in cpus {
            if cpu >= libc::CPU_SETSIZE as usize {
                return Err(ActionError::Other(format!("no CPU {cpu}")));
            }
            libc::CPU_SET(cpu, &mut set);
        }
        let size = std::mem::size_of::<libc::cpu_set_t>();
        if libc::sched_setaffinity(to_pid(pid)?, size, &set) != 0 {
            return Err(last_error());
        }
        // Per thread on Linux: the others follow (one that ended just fails).
        for tid in other_threads(pid) {
            if let Ok(tid) = libc::pid_t::try_from(tid) {
                libc::sched_setaffinity(tid, size, &set);
            }
        }
        Ok(())
    }
}

#[cfg(not(target_os = "linux"))]
pub(super) fn affinity(_pid: u32) -> Result<Vec<usize>, ActionError> {
    Err(ActionError::Unsupported)
}

#[cfg(not(target_os = "linux"))]
pub(super) fn set_affinity(_pid: u32, _cpus: &[usize]) -> Result<(), ActionError> {
    Err(ActionError::Unsupported)
}

pub(super) fn open_url(url: &str) -> Result<(), ActionError> {
    Command::new("xdg-open")
        .arg(url)
        .spawn()
        .map(drop)
        .map_err(|e| ActionError::Other(e.to_string()))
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

#[cfg(target_os = "android")]
unsafe fn errno_location() -> *mut libc::c_int {
    libc::__errno()
}

#[cfg(not(any(target_os = "linux", target_os = "android")))]
unsafe fn errno_location() -> *mut libc::c_int {
    libc::__error()
}
