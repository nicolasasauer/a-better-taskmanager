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
    /// Resident memory (working set on Windows), in bytes.
    pub memory_bytes: u64,
    pub disk_read_bytes_per_sec: u64,
    pub disk_write_bytes_per_sec: u64,
    /// GPU usage, 0–100, where the platform reports it per process.
    pub gpu_percent: Option<f32>,
    /// Start time in seconds since the Unix epoch.
    pub start_time_s: u64,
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
        }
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
}
