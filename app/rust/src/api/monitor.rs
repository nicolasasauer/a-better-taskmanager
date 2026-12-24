//! Live system metrics for the Flutter UI.

use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use tm_core::{
    BatteryState, Collector, DriveSnapshot, GpuEngineKind, GpuSnapshot, NetworkSnapshot,
    PagingSnapshot, ProcessSnapshot, SensorKind, SensorsSnapshot, SystemSnapshot,
};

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
    /// Full process list; only present on samples where it was refreshed
    /// (about once per second), `None` otherwise.
    pub processes: Option<Vec<ProcessSample>>,
    /// Paging activity and commit charge; present on the same samples as
    /// [`SystemSample::processes`].
    pub paging: Option<PagingSample>,
    /// Physical drives; present on the same samples as the process list.
    pub drives: Option<Vec<DriveSample>>,
    /// Network adapters; present on the same samples as the
    /// process list.
    pub networks: Option<Vec<NetworkSample>>,
    /// Graphics adapters; present on the same samples as the process list.
    pub gpus: Option<Vec<GpuSample>>,
    /// Temperatures, fans, CPU clock and battery; present on the same
    /// samples as the process list.
    pub sensors: Option<SensorsSample>,
    /// The disk reads and writes per process count all I/O (network,
    /// pipes and devices too), not only the disk: Windows without
    /// administrator rights or the background service.
    pub process_disk_all_io: bool,
}

/// Where a temperature is measured.
pub enum SensorPlace {
    Cpu,
    Gpu,
    Drive,
    Battery,
    /// Mainboard, chipset or an ACPI thermal zone.
    System,
    Wireless,
    Other,
}

/// One temperature sensor, as sent to Dart.
pub struct TemperatureSample {
    /// Stable id of the chip the sensor belongs to; several sensors can
    /// share one (a CPU's package and cores).
    pub chip: String,
    /// The device's product name where known (a drive's model).
    pub model: Option<String>,
    pub place: SensorPlace,
    /// The sensor's own label (`Core 3`), empty where the chip has none.
    pub label: String,
    pub celsius: f32,
    pub high_celsius: Option<f32>,
    pub critical_celsius: Option<f32>,
}

/// One fan, as sent to Dart.
pub struct FanSample {
    pub id: String,
    /// The fan's own label, empty where the chip has none.
    pub label: String,
    pub rpm: u32,
}

/// The current clock of each logical core, as sent to Dart.
pub struct CpuClockSample {
    pub per_core_mhz: Vec<u32>,
    /// The highest clock the CPU is rated for, where known.
    pub max_mhz: Option<u32>,
}

pub enum BatteryChargeState {
    Charging,
    Discharging,
    Full,
    /// Plugged in but not charging (e.g. held below 100 %).
    NotCharging,
    Unknown,
}

/// One battery of the computer, as sent to Dart.
pub struct BatterySample {
    pub id: String,
    pub model: Option<String>,
    /// 0–100.
    pub charge_percent: f32,
    pub state: BatteryChargeState,
    /// Power into or out of the battery, in watts (always positive).
    pub power_watts: Option<f32>,
    /// Capacity when full now, against when new, in percent.
    pub health_percent: Option<f32>,
}

/// Everything the sensors said at one moment. Empty lists and `None`:
/// this computer doesn't report that sensor (or not without rights).
pub struct SensorsSample {
    pub temperatures: Vec<TemperatureSample>,
    pub fans: Vec<FanSample>,
    pub cpu_clock: Option<CpuClockSample>,
    pub batteries: Vec<BatterySample>,
    pub on_ac_power: Option<bool>,
}

impl From<SensorsSnapshot> for SensorsSample {
    fn from(s: SensorsSnapshot) -> Self {
        Self {
            temperatures: s
                .temperatures
                .into_iter()
                .map(|t| TemperatureSample {
                    chip: t.chip,
                    model: t.model,
                    place: match t.kind {
                        SensorKind::Cpu => SensorPlace::Cpu,
                        SensorKind::Gpu => SensorPlace::Gpu,
                        SensorKind::Drive => SensorPlace::Drive,
                        SensorKind::Battery => SensorPlace::Battery,
                        SensorKind::System => SensorPlace::System,
                        SensorKind::Wireless => SensorPlace::Wireless,
                        SensorKind::Other => SensorPlace::Other,
                    },
                    label: t.label,
                    celsius: t.celsius,
                    high_celsius: t.high_celsius,
                    critical_celsius: t.critical_celsius,
                })
                .collect(),
            fans: s
                .fans
                .into_iter()
                .map(|f| FanSample {
                    id: f.id,
                    label: f.label,
                    rpm: f.rpm,
                })
                .collect(),
            cpu_clock: s.cpu_clock.map(|c| CpuClockSample {
                per_core_mhz: c.per_core_mhz,
                max_mhz: c.max_mhz,
            }),
            batteries: s
                .batteries
                .into_iter()
                .map(|b| BatterySample {
                    id: b.id,
                    model: b.model,
                    charge_percent: b.charge_percent,
                    state: match b.state {
                        BatteryState::Charging => BatteryChargeState::Charging,
                        BatteryState::Discharging => BatteryChargeState::Discharging,
                        BatteryState::Full => BatteryChargeState::Full,
                        BatteryState::NotCharging => BatteryChargeState::NotCharging,
                        BatteryState::Unknown => BatteryChargeState::Unknown,
                    },
                    power_watts: b.power_watts,
                    health_percent: b.health_percent,
                })
                .collect(),
            on_ac_power: s.on_ac_power,
        }
    }
}

/// What a GPU engine is for.
pub enum GpuEngineType {
    Graphics,
    Compute,
    Copy,
    /// Video decoding and encoding on a shared engine.
    Video,
    VideoDecode,
    VideoEncode,
    VideoProcessing,
    Other,
}

/// Utilization of one kind of GPU engine (the busiest engine of that kind).
pub struct GpuEngineSample {
    pub engine: GpuEngineType,
    /// 0–100.
    pub percent: f32,
}

/// One graphics adapter, as sent to Dart. `None` values are not reported
/// on this platform or by this driver.
pub struct GpuSample {
    pub id: String,
    pub name: String,
    /// Empty when the driver doesn't report engine usage.
    pub engines: Vec<GpuEngineSample>,
    pub dedicated_used_bytes: Option<i64>,
    pub dedicated_total_bytes: Option<i64>,
    pub shared_used_bytes: Option<i64>,
    pub shared_total_bytes: Option<i64>,
}

impl From<GpuSnapshot> for GpuSample {
    fn from(g: GpuSnapshot) -> Self {
        Self {
            id: g.id,
            name: g.name,
            engines: g
                .engines
                .into_iter()
                .map(|e| GpuEngineSample {
                    engine: match e.kind {
                        GpuEngineKind::Graphics => GpuEngineType::Graphics,
                        GpuEngineKind::Compute => GpuEngineType::Compute,
                        GpuEngineKind::Copy => GpuEngineType::Copy,
                        GpuEngineKind::Video => GpuEngineType::Video,
                        GpuEngineKind::VideoDecode => GpuEngineType::VideoDecode,
                        GpuEngineKind::VideoEncode => GpuEngineType::VideoEncode,
                        GpuEngineKind::VideoProcessing => GpuEngineType::VideoProcessing,
                        GpuEngineKind::Other => GpuEngineType::Other,
                    },
                    percent: e.percent,
                })
                .collect(),
            dedicated_used_bytes: g.dedicated_used.map(to_i64),
            dedicated_total_bytes: g.dedicated_total.map(to_i64),
            shared_used_bytes: g.shared_used.map(to_i64),
            shared_total_bytes: g.shared_total.map(to_i64),
        }
    }
}

/// One physical drive, as sent to Dart.
pub struct DriveSample {
    /// Device name (Linux) or `<disk number> <drive letters>` (Windows).
    pub name: String,
    pub model: Option<String>,
    /// Share of the time the drive was busy, 0–100.
    pub active_percent: f32,
    pub read_bytes_per_sec: i64,
    pub write_bytes_per_sec: i64,
}

impl From<DriveSnapshot> for DriveSample {
    fn from(d: DriveSnapshot) -> Self {
        Self {
            name: d.name,
            model: d.model,
            active_percent: d.active_percent,
            read_bytes_per_sec: to_i64(d.read_bytes_per_sec),
            write_bytes_per_sec: to_i64(d.write_bytes_per_sec),
        }
    }
}

/// One network adapter, as sent to Dart.
pub struct NetworkSample {
    pub name: String,
    /// Made of software (WSL, Hyper-V, a VPN): not part of the total, as its
    /// traffic also passes a physical adapter or stays on the computer.
    pub is_virtual: bool,
    pub received_bytes_per_sec: i64,
    pub sent_bytes_per_sec: i64,
}

impl From<NetworkSnapshot> for NetworkSample {
    fn from(n: NetworkSnapshot) -> Self {
        Self {
            name: n.name,
            is_virtual: n.is_virtual,
            received_bytes_per_sec: to_i64(n.received_bytes_per_sec),
            sent_bytes_per_sec: to_i64(n.sent_bytes_per_sec),
        }
    }
}

/// Memory moved between RAM and the disk, and the commit charge, as sent to
/// Dart. `None` fields are not available on this platform.
pub struct PagingSample {
    pub page_in_bytes_per_sec: Option<i64>,
    pub page_out_bytes_per_sec: Option<i64>,
    pub commit_used_bytes: Option<i64>,
    pub commit_limit_bytes: Option<i64>,
}

impl From<PagingSnapshot> for PagingSample {
    fn from(p: PagingSnapshot) -> Self {
        Self {
            page_in_bytes_per_sec: p.page_in_bytes_per_sec.map(to_i64),
            page_out_bytes_per_sec: p.page_out_bytes_per_sec.map(to_i64),
            commit_used_bytes: p.commit_used.map(to_i64),
            commit_limit_bytes: p.commit_limit.map(to_i64),
        }
    }
}

/// One process, as sent to Dart.
pub struct ProcessSample {
    pub pid: u32,
    pub parent_pid: Option<u32>,
    pub name: String,
    pub exe_path: Option<String>,
    /// Share of the whole machine's CPU, 0–100.
    pub cpu_percent: f32,
    pub memory_bytes: i64,
    pub disk_read_bytes_per_sec: i64,
    pub disk_write_bytes_per_sec: i64,
    /// GPU usage 0–100 where the platform reports it per process.
    pub gpu_percent: Option<f32>,
    /// Seconds since the Unix epoch.
    pub start_time_s: i64,
    /// Memory not in RAM, in bytes: in swap (Linux); outside the working set
    /// (Windows – paged out or compressed). `None` where unknown.
    pub swap_bytes: Option<i64>,
    /// Network bytes received and sent per second; `None` where unknown
    /// (Windows without administrator rights or the background service).
    pub net_received_bytes_per_sec: Option<i64>,
    pub net_sent_bytes_per_sec: Option<i64>,
}

impl From<ProcessSnapshot> for ProcessSample {
    fn from(p: ProcessSnapshot) -> Self {
        Self {
            pid: p.pid,
            parent_pid: p.parent_pid,
            name: p.name,
            exe_path: p.exe_path,
            cpu_percent: p.cpu_percent,
            memory_bytes: to_i64(p.memory_bytes),
            disk_read_bytes_per_sec: to_i64(p.disk_read_bytes_per_sec),
            disk_write_bytes_per_sec: to_i64(p.disk_write_bytes_per_sec),
            gpu_percent: p.gpu_percent,
            start_time_s: to_i64(p.start_time_s),
            swap_bytes: p.swap_bytes.map(to_i64),
            net_received_bytes_per_sec: p.net_received_bytes_per_sec.map(to_i64),
            net_sent_bytes_per_sec: p.net_sent_bytes_per_sec.map(to_i64),
        }
    }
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
            processes: s
                .processes
                .map(|list| list.into_iter().map(Into::into).collect()),
            paging: s.paging.map(Into::into),
            drives: s
                .drives
                .map(|list| list.into_iter().map(Into::into).collect()),
            networks: s
                .networks
                .map(|list| list.into_iter().map(Into::into).collect()),
            gpus: s
                .gpus
                .map(|list| list.into_iter().map(Into::into).collect()),
            sensors: s.sensors.map(Into::into),
            process_disk_all_io: s.process_disk_all_io,
        }
    }
}

fn to_i64(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

/// Current sampling interval in milliseconds, shared by all running watchers
/// so it can be changed while a stream is active.
static SAMPLE_INTERVAL_MS: AtomicU32 = AtomicU32::new(millis(tm_core::DEFAULT_SAMPLE_INTERVAL));

const fn millis(d: Duration) -> u32 {
    d.as_millis() as u32
}

/// Shortest interval accepted by [`set_sample_interval`].
#[flutter_rust_bridge::frb(sync)]
pub fn min_sample_interval_ms() -> u32 {
    millis(tm_core::MIN_SAMPLE_INTERVAL)
}

/// Current sampling interval in milliseconds.
#[flutter_rust_bridge::frb(sync)]
pub fn sample_interval_ms() -> u32 {
    SAMPLE_INTERVAL_MS.load(Ordering::Relaxed)
}

/// Changes the sampling interval of all running streams, effective from the
/// next tick. Values below [`min_sample_interval_ms`] are raised to it.
/// Returns the interval actually used.
#[flutter_rust_bridge::frb(sync)]
pub fn set_sample_interval(interval_ms: u32) -> u32 {
    let ms = interval_ms.max(min_sample_interval_ms());
    SAMPLE_INTERVAL_MS.store(ms, Ordering::Relaxed);
    ms
}

/// Streams a [`SystemSample`] at the current sampling interval (see
/// [`set_sample_interval`]) until the Dart side cancels the subscription.
///
/// Ticks are scheduled at a fixed rate, so the time a sample takes does not
/// accumulate as drift.
pub fn watch_system(sink: StreamSink<SystemSample>) -> anyhow::Result<()> {
    let mut collector = Collector::new()?;
    // Without administrator rights, the background service counts the
    // traffic per process while it runs.
    collector.use_service_network(Some(tm_core::agent::data_dir()));
    std::thread::Builder::new()
        .name("tm-collector".into())
        .spawn(move || {
            // On time even under full load; slow work stays off this thread.
            tm_core::priority::raise_for_sampling();
            let mut next = Instant::now();
            loop {
                next += Duration::from_millis(sample_interval_ms().into());
                let now = Instant::now();
                if next > now {
                    std::thread::sleep(next - now);
                } else {
                    next = now; // We fell behind (e.g. system suspend): don't burst.
                }
                let snapshot = collector.sample();
                super::history::record_sample(&snapshot);
                if sink.add(snapshot.into()).is_err() {
                    break; // Dart side has gone away.
                }
            }
        })?;
    Ok(())
}
