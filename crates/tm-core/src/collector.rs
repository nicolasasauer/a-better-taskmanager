use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use sysinfo::{
    CpuRefreshKind, MemoryRefreshKind, ProcessRefreshKind, ProcessesToUpdate, RefreshKind, System,
};

use crate::{CpuSnapshot, MemorySnapshot, SystemSnapshot};

/// Samples system metrics.
///
/// CPU usage is computed as the difference between two refreshes, so the
/// first sample after construction may report 0 %. Call [`Collector::sample`]
/// at a fixed interval (at least [`crate::MIN_SAMPLE_INTERVAL`]).
///
/// System-wide metrics are refreshed on every call; the process list only
/// when [`Collector::process_interval`] has elapsed since its last refresh,
/// because enumerating processes is by far the most expensive part.
pub struct Collector {
    system: System,
    process_interval: Duration,
    last_process_refresh: Option<Instant>,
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
        Ok(Self {
            system,
            process_interval: crate::DEFAULT_PROCESS_INTERVAL,
            last_process_refresh: None,
        })
    }

    /// How often the process list is refreshed.
    pub fn process_interval(&self) -> Duration {
        self.process_interval
    }

    pub fn set_process_interval(&mut self, interval: Duration) {
        self.process_interval = interval;
    }

    pub fn sample(&mut self) -> SystemSnapshot {
        self.system.refresh_cpu_usage();
        self.system.refresh_memory();

        let processes_due = self
            .last_process_refresh
            .is_none_or(|t| t.elapsed() >= self.process_interval);
        if processes_due {
            self.system.refresh_processes_specifics(
                ProcessesToUpdate::All,
                true,
                ProcessRefreshKind::nothing(),
            );
            self.last_process_refresh = Some(Instant::now());
        }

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

    #[test]
    fn works_at_the_minimum_interval() {
        let mut c = Collector::new().expect("collector should initialise");
        for _ in 0..5 {
            std::thread::sleep(crate::MIN_SAMPLE_INTERVAL);
            let s = c.sample();
            assert!((0.0..=100.0).contains(&s.cpu.total));
            assert!(s.cpu.per_core.iter().all(|v| (0.0..=100.0).contains(v)));
        }
    }

    #[test]
    fn process_list_is_refreshed_only_when_due() {
        let mut c = Collector::new().expect("collector should initialise");
        c.set_process_interval(Duration::from_secs(3600));
        let first = c.sample();
        assert!(first.process_count > 0, "first sample refreshes processes");
        let refreshed_at = c.last_process_refresh;
        c.sample();
        assert_eq!(c.last_process_refresh, refreshed_at, "not due yet");

        c.set_process_interval(Duration::ZERO);
        c.sample();
        assert_ne!(c.last_process_refresh, refreshed_at, "due again");
    }
}
