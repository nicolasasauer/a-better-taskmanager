use std::time::Duration;

use sysinfo::{Process, ThreadKind};

/// One process at one point in time.
#[derive(Debug, Clone, PartialEq)]
pub struct ProcessSnapshot {
    pub pid: u32,
    pub parent_pid: Option<u32>,
    pub name: String,
    /// Full path of the executable, if the OS lets us read it.
    pub exe_path: Option<String>,
    /// Share of the **whole machine's** CPU capacity, 0–100 (like the
    /// Windows Task Manager), not percent of one core.
    pub cpu_percent: f32,
    /// Resident memory, in bytes: on Windows the private working set (as
    /// Task Manager shows it), elsewhere the resident set.
    pub memory_bytes: u64,
    pub disk_read_bytes_per_sec: u64,
    pub disk_write_bytes_per_sec: u64,
    /// GPU usage, 0–100, where the platform reports it per process.
    pub gpu_percent: Option<f32>,
    /// Start time in seconds since the Unix epoch.
    pub start_time_s: u64,
    /// Memory of the process that is not in RAM, in bytes; `None` if
    /// unknown (see [`swapped_bytes`]).
    pub swap_bytes: Option<u64>,
    /// Network traffic of the process, bytes per second; `None` where it
    /// isn't known (see [`crate::process_net`]).
    pub net_received_bytes_per_sec: Option<u64>,
    pub net_sent_bytes_per_sec: Option<u64>,
}

impl ProcessSnapshot {
    /// Builds a snapshot from a `sysinfo` process.
    ///
    /// `cpu_count` normalises the per-core CPU value to the whole machine;
    /// `elapsed` is the time since the previous process refresh, used to turn
    /// byte counters into rates (zero on the first refresh).
    pub(crate) fn from_sysinfo(p: &Process, cpu_count: usize, elapsed: Option<Duration>) -> Self {
        let disk = p.disk_usage();
        let per_sec = |bytes: u64| match elapsed {
            Some(e) if !e.is_zero() => (bytes as f64 / e.as_secs_f64()) as u64,
            _ => 0,
        };
        Self {
            pid: p.pid().as_u32(),
            parent_pid: p.parent().map(|pid| pid.as_u32()),
            name: p.name().to_string_lossy().into_owned(),
            exe_path: p.exe().map(|path| path.to_string_lossy().into_owned()),
            cpu_percent: normalise_cpu(p.cpu_usage(), cpu_count),
            memory_bytes: p.memory(),
            disk_read_bytes_per_sec: per_sec(disk.read_bytes),
            disk_write_bytes_per_sec: per_sec(disk.written_bytes),
            gpu_percent: p.gpu_usage(),
            start_time_s: p.start_time(),
            // Filled in by the collector.
            swap_bytes: None,
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        }
    }
}

/// Memory of process `pid` that is not in RAM.
///
/// Linux: the bytes in swap (`VmSwap`). Windows has no per-process page
/// file figure; this is the private memory outside the working set – paged
/// out, compressed in RAM, or reserved but never touched – so it is an upper
/// bound of what the process has in the page file.
pub fn swapped_bytes(pid: u32) -> Option<u64> {
    imp::swapped_bytes(pid)
}

/// The `VmSwap` line of a `/proc/<pid>/status` file, in bytes.
#[allow(dead_code)] // only used on Linux
fn parse_vm_swap(status: &str) -> Option<u64> {
    let line = status.lines().find(|l| l.starts_with("VmSwap:"))?;
    let kib: u64 = line.split_whitespace().nth(1)?.parse().ok()?;
    Some(kib * 1024)
}

#[cfg(target_os = "linux")]
mod imp {
    pub fn swapped_bytes(pid: u32) -> Option<u64> {
        // Kernel threads have no VmSwap line: they have no memory of their own.
        let status = std::fs::read_to_string(format!("/proc/{pid}/status")).ok()?;
        super::parse_vm_swap(&status)
    }
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::ProcessStatus::{
        K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS, PROCESS_MEMORY_COUNTERS_EX2,
    };
    use windows_sys::Win32::System::Threading::{OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION};

    pub fn swapped_bytes(pid: u32) -> Option<u64> {
        // SAFETY: plain FFI calls; the handle is closed below.
        unsafe {
            let handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
            if handle.is_null() {
                return None;
            }
            let mut counters: PROCESS_MEMORY_COUNTERS_EX2 = std::mem::zeroed();
            let size = std::mem::size_of::<PROCESS_MEMORY_COUNTERS_EX2>() as u32;
            counters.cb = size;
            let ok = K32GetProcessMemoryInfo(
                handle,
                (&mut counters as *mut PROCESS_MEMORY_COUNTERS_EX2)
                    .cast::<PROCESS_MEMORY_COUNTERS>(),
                size,
            ) != 0;
            CloseHandle(handle);
            ok.then(|| {
                (counters.PrivateUsage as u64).saturating_sub(counters.PrivateWorkingSetSize as u64)
            })
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    pub fn swapped_bytes(_pid: u32) -> Option<u64> {
        None
    }
}

/// Converts "percent of one core" (can exceed 100) to "percent of the machine".
fn normalise_cpu(per_core_percent: f32, cpu_count: usize) -> f32 {
    if cpu_count == 0 {
        return 0.0;
    }
    (per_core_percent / cpu_count as f32).clamp(0.0, 100.0)
}

/// Userland threads are listed as processes on Linux; we only show processes.
pub(crate) fn is_listed(p: &Process) -> bool {
    p.thread_kind() != Some(ThreadKind::Userland)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cpu_is_normalised_to_the_whole_machine() {
        assert_eq!(normalise_cpu(200.0, 8), 25.0);
        assert_eq!(normalise_cpu(50.0, 1), 50.0);
        assert_eq!(normalise_cpu(900.0, 8), 100.0);
        assert_eq!(normalise_cpu(10.0, 0), 0.0);
    }

    #[test]
    fn reads_the_swapped_size_from_proc_status() {
        let status = "Name:\tbash\nVmRSS:\t   4096 kB\nVmSwap:\t    12 kB\nThreads:\t1\n";
        assert_eq!(parse_vm_swap(status), Some(12 * 1024));
        assert_eq!(parse_vm_swap("Name:\tkthreadd\n"), None);
    }

    #[test]
    fn knows_how_much_of_this_process_is_swapped() {
        if cfg!(any(target_os = "linux", windows)) {
            assert!(swapped_bytes(std::process::id()).is_some());
        }
    }
}
