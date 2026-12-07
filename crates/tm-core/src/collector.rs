use std::time::{SystemTime, UNIX_EPOCH};

use sysinfo::{
    CpuRefreshKind, MemoryRefreshKind, ProcessRefreshKind, ProcessesToUpdate, RefreshKind, System,
};

use crate::{CpuSnapshot, MemorySnapshot, SystemSnapshot};

/// Samples system metrics.
///
/// CPU usage is computed as the difference between two refreshes, so the
/// first sample after construction may report 0 %. Call [`Collector::sample`]
/// at a fixed interval (at least [`crate::MIN_SAMPLE_INTERVAL`]).
pub struct Collector {
    system: System,
}

impl Collector {
    /// Creates a collector. Fails if the platform's metric sources are unavailable.
    pub fn new() -> Result<Self, CollectorError> {
        let system = System::new_with_specifics(
            RefreshKind::nothing()
                .with_cpu(CpuRefreshKind::nothing().with_usage())
                .with_memory(MemoryRefreshKind::everything()),
        )
        .map_err(CollectorError)?;
        Ok(Self { system })
    }

    pub fn sample(&mut self) -> SystemSnapshot {
        self.system.refresh_cpu_usage();
        self.system.refresh_memory();
        self.system.refresh_processes_specifics(
            ProcessesToUpdate::All,
            true,
            ProcessRefreshKind::nothing(),
        );

        let cpu = CpuSnapshot {
            total: self.system.global_cpu_usage(),
            per_core: self.system.cpus().iter().map(|c| c.usage()).collect(),
        };
        let memory = MemorySnapshot {
            used: self.system.used_memory(),
            total: self.system.total_memory(),
            swap_used: self.system.used_swap(),
            swap_total: self.system.total_swap(),
        };

        SystemSnapshot {
            timestamp_ms: now_ms(),
            cpu,
            memory,
            process_count: self.system.processes().len(),
        }
    }
}

/// The platform's metric sources could not be initialised.
#[derive(Debug)]
pub struct CollectorError(sysinfo::Error);

impl std::fmt::Display for CollectorError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "failed to initialise system metrics: {}", self.0)
    }
}

impl std::error::Error for CollectorError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.0)
    }
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sample_returns_plausible_values() {
        let mut c = Collector::new().expect("collector should initialise");
        std::thread::sleep(crate::MIN_SAMPLE_INTERVAL);
        let s = c.sample();
        assert!(!s.cpu.per_core.is_empty());
        assert!((0.0..=100.0).contains(&s.cpu.total));
        assert!(s.memory.total > 0);
        assert!(s.memory.used <= s.memory.total);
        assert!(s.process_count > 0);
        assert!(s.timestamp_ms > 0);
    }
}
