//! `tm-core` – the platform-independent heart of a-better-taskmanager.
//!
//! It collects system metrics, keeps a short in-memory history and exposes
//! plain data types that any frontend (Flutter, CLI, remote agent) can use.

mod collector;
mod history;
mod snapshot;

pub use collector::{Collector, CollectorError};
pub use history::History;
pub use snapshot::{CpuSnapshot, MemorySnapshot, SystemSnapshot};

/// Shortest sensible interval between two [`Collector::sample`] calls.
/// Shorter intervals yield inaccurate CPU usage values.
pub const MIN_SAMPLE_INTERVAL: std::time::Duration = sysinfo::MINIMUM_CPU_UPDATE_INTERVAL;
