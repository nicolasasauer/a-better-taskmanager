/// CPU usage at one point in time, in percent (0–100).
#[derive(Debug, Clone, PartialEq)]
pub struct CpuSnapshot {
    /// Average usage over all logical cores.
    pub total: f32,
    /// Usage per logical core.
    pub per_core: Vec<f32>,
}

/// Memory usage at one point in time, in bytes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MemorySnapshot {
    pub used: u64,
    pub total: u64,
    pub swap_used: u64,
    pub swap_total: u64,
}

impl MemorySnapshot {
    /// Used memory in percent (0–100). Returns 0 if total is unknown.
    pub fn used_percent(&self) -> f32 {
        if self.total == 0 {
            0.0
        } else {
            (self.used as f64 / self.total as f64 * 100.0) as f32
        }
    }
}

/// Everything collected during one sampling tick.
#[derive(Debug, Clone, PartialEq)]
pub struct SystemSnapshot {
    /// Milliseconds since the Unix epoch.
    pub timestamp_ms: u64,
    pub cpu: CpuSnapshot,
    pub memory: MemorySnapshot,
    pub process_count: usize,
    /// The full process list, present only on samples where it was
    /// refreshed (see [`crate::Collector::process_interval`]).
    pub processes: Option<Vec<crate::ProcessSnapshot>>,
    /// Paging activity and commit charge, present on the same samples as
    /// [`SystemSnapshot::processes`].
    pub paging: Option<crate::PagingSnapshot>,
    /// Physical drives, present on the same samples as the process list.
    pub drives: Option<Vec<crate::DriveSnapshot>>,
    /// Physical network adapters, present on the same samples as the
    /// process list.
    pub networks: Option<Vec<crate::NetworkSnapshot>>,
    /// Graphics adapters, present on the same samples as the process list.
    pub gpus: Option<Vec<crate::GpuSnapshot>>,
    /// Temperatures, fans, CPU clock and battery, present on the same
    /// samples as the process list.
    pub sensors: Option<crate::SensorsSnapshot>,
    /// The disk reads and writes per process in [`SystemSnapshot::processes`]
    /// count all I/O – network, pipes and devices too – not only the disk:
    /// Windows' own counters, where neither this program (without
    /// administrator rights) nor the background service count the real
    /// disk traffic (see [`crate::process_disk`]).
    pub process_disk_all_io: bool,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn used_percent_handles_zero_total() {
        let m = MemorySnapshot {
            used: 10,
            total: 0,
            swap_used: 0,
            swap_total: 0,
        };
        assert_eq!(m.used_percent(), 0.0);
    }

    #[test]
    fn used_percent_computes_ratio() {
        let m = MemorySnapshot {
            used: 25,
            total: 100,
            swap_used: 0,
            swap_total: 0,
        };
        assert!((m.used_percent() - 25.0).abs() < f32::EPSILON);
    }
}
