//! `tm-core` – the platform-independent heart of GlassTask.
//!
//! It collects system metrics, keeps a short in-memory history and exposes
//! plain data types that any frontend (Flutter, CLI, remote agent) can use.

pub mod actions;
pub mod agent;
pub mod autostart;
mod capabilities;
pub mod cleanup;
mod collector;
mod connections;
pub mod daily_scan;
mod drives;
pub mod export;
pub mod file_info;
pub mod file_journal;
mod file_locks;
pub mod file_watch;
mod gpu;
mod history;
pub mod history_store;
pub mod icons;
pub mod mcp;
mod network;
pub mod nt_process;
mod paging;
#[cfg(windows)]
mod pdh;
pub mod priority;
mod process;
pub mod process_details;
pub mod process_disk;
pub mod process_net;
mod sensors;
mod services;
mod snapshot;
mod startup;
pub mod status;
pub mod storage;
pub mod storage_history;
pub mod system_log;

pub use capabilities::{capabilities, Availability, Capabilities, CapabilityItem, Feature, Reason};
pub use collector::{Collector, CollectorError};
pub use connections::{connections, Connection, ConnectionState, Protocol};
pub use drives::{DriveReader, DriveSnapshot};
pub use file_locks::{
    file_users, FileLockError, FileLockReport, FileUse, FileUser, MAX_FILES as FILE_LOCK_MAX_FILES,
};
pub use gpu::{GpuEngine, GpuEngineKind, GpuReader, GpuReading, GpuSnapshot};
pub use history::History;
pub use history_store::{HistoryRecorder, HistoryStore, Record, Retention};
pub use network::{network_total, NetworkReader, NetworkSnapshot};
pub use paging::{PagingReader, PagingSnapshot};
pub use process::ProcessSnapshot;
pub use sensors::{
    BatteryReading, BatteryState, CpuClock, FanReading, SensorKind, SensorReader, SensorsSnapshot,
    TemperatureReading,
};
pub use services::{
    control_service, services, ServiceAction, ServiceError, ServiceInfo, ServiceStartMode,
    ServiceState,
};
pub use snapshot::{CpuSnapshot, MemorySnapshot, SystemSnapshot};
pub use startup::{
    executable_of, set_startup_enabled, startup_items, StartupError, StartupItem, StartupScope,
    StartupSource,
};

use std::time::Duration;

/// Shortest supported interval between two [`Collector::sample`] calls.
///
/// Operating systems account CPU time in clock ticks (Linux: 10 ms,
/// Windows: typically ~15.6 ms). Below ~100 ms a single core only sees a
/// handful of ticks per sample, so values degrade into quantisation noise.
/// This is deliberately lower than `sysinfo`'s conservative 200 ms default.
pub const MIN_SAMPLE_INTERVAL: Duration = Duration::from_millis(100);

/// Default interval for system-wide metrics (CPU, memory).
pub const DEFAULT_SAMPLE_INTERVAL: Duration = Duration::from_millis(100);

/// Default interval for refreshing the process list, which is the most
/// expensive part of a sample.
pub const DEFAULT_PROCESS_INTERVAL: Duration = Duration::from_secs(1);
