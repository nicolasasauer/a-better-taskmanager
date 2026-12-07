//! Live system metrics for the Flutter UI.

use std::time::Duration;

use tm_core::{Collector, SystemSnapshot};

use crate::frb_generated::StreamSink;

/// One sample of system-wide metrics, as sent to Dart.
pub struct SystemSample {
    /// Milliseconds since the Unix epoch.
    pub timestamp_ms: i64,
    /// Average CPU usage over all cores, 0–100.
    pub cpu_total: f32,
    /// CPU usage per logical core, 0–100.
    pub cpu_per_core: Vec<f32>,
    pub memory_used_bytes: i64,
    pub memory_total_bytes: i64,
    pub swap_used_bytes: i64,
    pub swap_total_bytes: i64,
    pub process_count: u32,
}

impl From<SystemSnapshot> for SystemSample {
    fn from(s: SystemSnapshot) -> Self {
        Self {
            timestamp_ms: to_i64(s.timestamp_ms),
            cpu_total: s.cpu.total,
            cpu_per_core: s.cpu.per_core,
            memory_used_bytes: to_i64(s.memory.used),
            memory_total_bytes: to_i64(s.memory.total),
            swap_used_bytes: to_i64(s.memory.swap_used),
            swap_total_bytes: to_i64(s.memory.swap_total),
            process_count: u32::try_from(s.process_count).unwrap_or(u32::MAX),
        }
    }
}

fn to_i64(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

/// Streams a [`SystemSample`] every `interval_ms` milliseconds until the Dart
/// side cancels the subscription. Intervals below the collector's minimum
/// are raised to that minimum.
pub fn watch_system(interval_ms: u32, sink: StreamSink<SystemSample>) -> anyhow::Result<()> {
    let interval = Duration::from_millis(interval_ms.into()).max(tm_core::MIN_SAMPLE_INTERVAL);
    let mut collector = Collector::new()?;
    std::thread::Builder::new()
        .name("tm-collector".into())
        .spawn(move || {
            loop {
                std::thread::sleep(interval);
                if sink.add(collector.sample().into()).is_err() {
                    break; // Dart side has gone away.
                }
            }
        })?;
    Ok(())
}
