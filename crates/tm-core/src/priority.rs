//! Priority of the thread that samples the system.
//!
//! A sample takes a few milliseconds, but it has to happen on time exactly
//! when the computer is struggling – that is when the history matters most.
//! So the sampling thread runs a little above normal, while everything slow
//! around it (writing, scans, the file journal) stays at background
//! priority (see [`crate::storage::lower_priority`]).

/// Raises the calling thread's priority a little, so sampling keeps its
/// pace under full CPU load and heavy paging. Call it on the sampling
/// thread only, and keep slow work off that thread. Failures are ignored:
/// sampling then simply runs at the priority it had.
///
/// - Windows: `THREAD_PRIORITY_ABOVE_NORMAL` – within the process's normal
///   class, far from what would slow the rest of the computer down. The
///   thread also opts out of power throttling (EcoQoS), which Windows
///   applies to apps in the background or minimised: the history is
///   recorded from these samples, so they must keep their pace there too.
/// - Linux: nice -5 and normal (best-effort) I/O priority for this thread;
///   only possible with the rights to do so (the service has them, the app
///   usually not and then stays at normal priority).
pub fn raise_for_sampling() {
    imp::raise_for_sampling();
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::System::Threading::{
        GetCurrentThread, SetThreadInformation, SetThreadPriority, ThreadPowerThrottling,
        THREAD_POWER_THROTTLING_CURRENT_VERSION, THREAD_POWER_THROTTLING_EXECUTION_SPEED,
        THREAD_POWER_THROTTLING_STATE, THREAD_PRIORITY_ABOVE_NORMAL,
    };

    pub(super) fn raise_for_sampling() {
        // Control the execution speed, with throttling off.
        let state = THREAD_POWER_THROTTLING_STATE {
            Version: THREAD_POWER_THROTTLING_CURRENT_VERSION,
            ControlMask: THREAD_POWER_THROTTLING_EXECUTION_SPEED,
            StateMask: 0,
        };
        // SAFETY: affects only the calling thread; `state` outlives the
        // call and its size is passed along.
        unsafe {
            SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
            SetThreadInformation(
                GetCurrentThread(),
                ThreadPowerThrottling,
                std::ptr::from_ref(&state).cast(),
                std::mem::size_of::<THREAD_POWER_THROTTLING_STATE>() as u32,
            );
        }
    }
}

#[cfg(target_os = "linux")]
mod imp {
    pub(super) fn raise_for_sampling() {
        // SAFETY: plain syscalls on the calling thread; failures are ignored.
        unsafe {
            let tid = libc::syscall(libc::SYS_gettid) as libc::id_t;
            libc::setpriority(libc::PRIO_PROCESS, tid, -5);
            // ioprio_set(IOPRIO_WHO_PROCESS, tid, best-effort, level 4): the
            // service's unit puts the whole process in the idle I/O class.
            const IOPRIO_CLASS_BE: libc::c_long = 2;
            const IOPRIO_WHO_PROCESS: libc::c_long = 1;
            libc::syscall(
                libc::SYS_ioprio_set,
                IOPRIO_WHO_PROCESS,
                tid as libc::c_long,
                (IOPRIO_CLASS_BE << 13) | 4,
            );
        }
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
mod imp {
    pub(super) fn raise_for_sampling() {}
}

#[cfg(test)]
mod tests {
    #[test]
    fn raising_never_fails_the_caller() {
        std::thread::spawn(super::raise_for_sampling)
            .join()
            .unwrap();
    }
}
