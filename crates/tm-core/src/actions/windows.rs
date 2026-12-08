use std::path::Path;
use std::process::Command;

use windows_sys::Win32::Foundation::{
    CloseHandle, GetLastError, ERROR_ACCESS_DENIED, ERROR_INVALID_PARAMETER, HANDLE, STILL_ACTIVE,
};
use windows_sys::Win32::System::Threading::{
    GetExitCodeProcess, GetPriorityClass, OpenProcess, SetPriorityClass, TerminateProcess,
    ABOVE_NORMAL_PRIORITY_CLASS, BELOW_NORMAL_PRIORITY_CLASS, HIGH_PRIORITY_CLASS,
    IDLE_PRIORITY_CLASS, NORMAL_PRIORITY_CLASS, PROCESS_ACCESS_RIGHTS,
    PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_SET_INFORMATION, PROCESS_TERMINATE,
};

use super::{ActionError, Priority};

fn last_error() -> ActionError {
    // SAFETY: GetLastError has no preconditions.
    match unsafe { GetLastError() } {
        ERROR_ACCESS_DENIED => ActionError::AccessDenied,
        ERROR_INVALID_PARAMETER => ActionError::NotFound,
        code => ActionError::Other(std::io::Error::from_raw_os_error(code as i32).to_string()),
    }
}

/// An open process handle that is closed on drop.
struct Process(HANDLE);

impl Process {
    fn open(pid: u32, access: PROCESS_ACCESS_RIGHTS) -> Result<Self, ActionError> {
        // SAFETY: OpenProcess has no memory-safety preconditions; a null
        // handle signals failure.
        let handle = unsafe { OpenProcess(access, 0, pid) };
        if handle.is_null() {
            Err(last_error())
        } else {
            Ok(Self(handle))
        }
    }
}

impl Process {
    /// Whether the process has already exited (its object can outlive it
    /// while someone still holds a handle).
    fn has_exited(&self) -> bool {
        let mut code = 0u32;
        // SAFETY: valid handle; the handle needs query access.
        unsafe { GetExitCodeProcess(self.0, &mut code) != 0 && code != STILL_ACTIVE as u32 }
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        // SAFETY: the handle came from OpenProcess and is closed once.
        unsafe { CloseHandle(self.0) };
    }
}

pub(super) fn terminate(pid: u32, _force: bool) -> Result<(), ActionError> {
    let process = Process::open(pid, PROCESS_TERMINATE | PROCESS_QUERY_LIMITED_INFORMATION)
        .or_else(|_| Process::open(pid, PROCESS_TERMINATE))?;
    // SAFETY: valid handle with PROCESS_TERMINATE access.
    if unsafe { TerminateProcess(process.0, 1) } != 0 {
        return Ok(());
    }
    let error = last_error();
    // Windows refuses to end a process that has already exited.
    if error == ActionError::AccessDenied && process.has_exited() {
        return Err(ActionError::NotFound);
    }
    Err(error)
}

pub(super) fn priority(pid: u32) -> Result<Priority, ActionError> {
    let process = Process::open(pid, PROCESS_QUERY_LIMITED_INFORMATION)?;
    // SAFETY: valid handle with query access.
    let class = unsafe { GetPriorityClass(process.0) };
    match class {
        0 => Err(last_error()),
        IDLE_PRIORITY_CLASS => Ok(Priority::Low),
        BELOW_NORMAL_PRIORITY_CLASS => Ok(Priority::BelowNormal),
        NORMAL_PRIORITY_CLASS => Ok(Priority::Normal),
        ABOVE_NORMAL_PRIORITY_CLASS => Ok(Priority::AboveNormal),
        // High and realtime both show as "high".
        _ => Ok(Priority::High),
    }
}

pub(super) fn set_priority(pid: u32, priority: Priority) -> Result<(), ActionError> {
    let class = match priority {
        Priority::Low => IDLE_PRIORITY_CLASS,
        Priority::BelowNormal => BELOW_NORMAL_PRIORITY_CLASS,
        Priority::Normal => NORMAL_PRIORITY_CLASS,
        Priority::AboveNormal => ABOVE_NORMAL_PRIORITY_CLASS,
        Priority::High => HIGH_PRIORITY_CLASS,
    };
    let process = Process::open(pid, PROCESS_SET_INFORMATION)?;
    // SAFETY: valid handle with PROCESS_SET_INFORMATION access.
    if unsafe { SetPriorityClass(process.0, class) } != 0 {
        Ok(())
    } else {
        Err(last_error())
    }
}

pub(super) fn reveal(path: &Path) -> Result<(), ActionError> {
    // `explorer /select,<path>` opens the folder with the file selected.
    let mut arg = std::ffi::OsString::from("/select,");
    arg.push(path.as_os_str());
    Command::new("explorer")
        .arg(arg)
        .spawn()
        .map(drop)
        .map_err(|e| ActionError::Other(e.to_string()))
}
