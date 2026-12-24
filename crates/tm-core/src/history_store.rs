//! Persistent history in a local SQLite database: full resolution for the
//! recent past, one-minute buckets (average and maximum, so spikes survive)
//! for longer. Nothing leaves the machine.
//!
//! Writing happens on its own thread ([`HistoryRecorder`]): the sampling
//! loop only hands over a compact [`Record`] and never waits for the disk.
//! If the writer falls behind (e.g. a saturated disk), records are dropped
//! instead of queued, so the task manager stays responsive under load.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver, SyncSender, TrySendError};
use std::time::{Duration, Instant};

use rusqlite::{params, Connection, OpenFlags, OptionalExtension};

use crate::{ProcessSnapshot, SystemSnapshot};

/// How long data is kept.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Retention {
    /// Every sample, as recorded.
    pub full: Duration,
    /// One-minute buckets.
    pub downsampled: Duration,
}

impl Default for Retention {
    /// 1 hour at full resolution, 7 days downsampled.
    fn default() -> Self {
        Self {
            full: Duration::from_secs(3600),
            downsampled: Duration::from_secs(7 * 24 * 3600),
        }
    }
}

/// Length of a downsampled bucket.
pub const BUCKET: Duration = Duration::from_secs(60);

/// Processes kept per process list: the busiest by CPU, memory, disk and
/// GPU (a process can be in several of these lists; it is stored once).
const TOP_PER_LIST: usize = 20;
const TOP_GPU_PER_LIST: usize = 10;

/// What is stored of one sample: system totals always, devices and the
/// busiest processes on samples with a process list.
#[derive(Debug, Clone, PartialEq)]
pub struct Record {
    pub timestamp_ms: u64,
    pub cpu: f32,
    pub memory_used: u64,
    pub memory_total: u64,
    pub swap_used: u64,
    pub devices: Option<DeviceRecord>,
    /// Each drive, adapter and GPU engine on its own (see [`DeviceKind`]).
    pub device_values: Vec<DeviceValue>,
    pub processes: Vec<ProcessRecord>,
    /// All processes of the list added up (`pid` 0, no name); `None` on
    /// samples without a process list. What [`Record::processes`] leaves
    /// out of it is stored as one sum, so a stacked chart can show it as
    /// "Other" and the apps add up to what all processes used, as in the
    /// live view.
    pub process_totals: Option<ProcessRecord>,
}

/// What a per-device value measures.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum DeviceKind {
    /// A drive's active time, 0–100.
    DriveActive = 0,
    /// An adapter's received + sent bytes per second; written by versions
    /// before [`Self::NetworkReceived`] and [`Self::NetworkSent`], still
    /// read for their history.
    Network = 1,
    /// A GPU engine type's usage (its busiest engine), 0–100.
    GpuEngine = 2,
    /// The hottest sensor of a chip, in °C (see [`temperature_key`]).
    Temperature = 3,
    /// A fan's speed, in RPM.
    Fan = 4,
    /// The CPU's clock in MHz: the average over all cores (`average`) and
    /// the fastest core (`fastest`).
    CpuClock = 5,
    /// A battery's charge, 0–100.
    BatteryCharge = 6,
    /// Power into or out of a battery, in watts.
    BatteryPower = 7,
    /// An adapter's received bytes per second.
    NetworkReceived = 8,
    /// An adapter's sent bytes per second.
    NetworkSent = 9,
}

impl DeviceKind {
    fn of(code: i64) -> Option<Self> {
        match code {
            0 => Some(Self::DriveActive),
            1 => Some(Self::Network),
            2 => Some(Self::GpuEngine),
            3 => Some(Self::Temperature),
            4 => Some(Self::Fan),
            5 => Some(Self::CpuClock),
            6 => Some(Self::BatteryCharge),
            7 => Some(Self::BatteryPower),
            8 => Some(Self::NetworkReceived),
            9 => Some(Self::NetworkSent),
            _ => None,
        }
    }
}

/// One device's value at one moment.
#[derive(Debug, Clone, PartialEq)]
pub struct DeviceValue {
    pub kind: DeviceKind,
    /// The drive's or adapter's name; for a GPU engine, the GPU's id and
    /// the engine type (see [`gpu_engine_key`]).
    pub device: String,
    /// How the device is shown: a drive's model, a GPU's name. For a
    /// network adapter, [`VIRTUAL_ADAPTER`] or nothing.
    pub label: Option<String>,
    pub value: f32,
}

/// Label of a virtual network adapter, whose traffic is not part of the
/// total (see [`crate::NetworkSnapshot::is_virtual`]). The app compares it.
pub const VIRTUAL_ADAPTER: &str = "virtual";

/// Key of a GPU engine type's line: the GPU's id, a NUL, and the type in
/// camelCase (as the app's enum names it).
pub fn gpu_engine_key(gpu_id: &str, kind: crate::gpu::GpuEngineKind) -> String {
    use crate::gpu::GpuEngineKind as K;
    let name = match kind {
        K::Graphics => "graphics",
        K::Compute => "compute",
        K::Copy => "copy",
        K::Video => "video",
        K::VideoDecode => "videoDecode",
        K::VideoEncode => "videoEncode",
        K::VideoProcessing => "videoProcessing",
        K::Other => "other",
    };
    format!("{gpu_id}\u{0}{name}")
}

/// Key of a chip's temperature line: what it measures (camelCase, as the
/// app's enum names it), a NUL, and the chip's id.
pub fn temperature_key(kind: crate::SensorKind, chip: &str) -> String {
    format!("{}\u{0}{chip}", kind.name())
}

/// Keys of the two CPU clock lines.
pub const CLOCK_AVERAGE: &str = "average";
pub const CLOCK_FASTEST: &str = "fastest";

/// Device totals at one moment; `None` where the platform has no value.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct DeviceRecord {
    pub page_in: Option<u64>,
    pub page_out: Option<u64>,
    /// Active time of the busiest drive, 0–100.
    pub disk_active: Option<f32>,
    /// Read and write rates summed over all physical drives.
    pub disk_read: Option<u64>,
    pub disk_write: Option<u64>,
    pub net_received: Option<u64>,
    pub net_sent: Option<u64>,
    /// Usage of the busiest GPU, 0–100.
    pub gpu: Option<f32>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ProcessRecord {
    pub pid: u32,
    pub name: String,
    pub cpu: f32,
    pub memory: u64,
    /// Read + write bytes per second.
    pub disk: u64,
    pub gpu: Option<f32>,
    /// Bytes not in RAM (see [`ProcessSnapshot::swap_bytes`]).
    pub swap: Option<u64>,
    /// Network bytes received and sent per second; `None` where unknown.
    pub net_rx: Option<u64>,
    pub net_tx: Option<u64>,
}

impl Record {
    /// The part of `s` that is stored.
    pub fn of(s: &SystemSnapshot) -> Self {
        let network = s.networks.as_deref().and_then(crate::network_total);
        let devices = s.processes.as_ref().map(|_| {
            let sum = |values: Vec<u64>| (!values.is_empty()).then(|| values.iter().sum());
            DeviceRecord {
                page_in: s.paging.as_ref().and_then(|p| p.page_in_bytes_per_sec),
                page_out: s.paging.as_ref().and_then(|p| p.page_out_bytes_per_sec),
                disk_active: s
                    .drives
                    .as_ref()
                    .and_then(|d| d.iter().map(|d| d.active_percent).reduce(f32::max)),
                disk_read: s
                    .drives
                    .as_ref()
                    .and_then(|d| sum(d.iter().map(|d| d.read_bytes_per_sec).collect())),
                disk_write: s
                    .drives
                    .as_ref()
                    .and_then(|d| sum(d.iter().map(|d| d.write_bytes_per_sec).collect())),
                net_received: network.map(|(received, _)| received),
                net_sent: network.map(|(_, sent)| sent),
                gpu: s
                    .gpus
                    .as_ref()
                    .and_then(|g| g.iter().filter_map(|g| g.usage()).reduce(f32::max)),
            }
        });
        Self {
            timestamp_ms: s.timestamp_ms,
            cpu: s.cpu.total,
            memory_used: s.memory.used,
            memory_total: s.memory.total,
            swap_used: s.memory.swap_used,
            device_values: if devices.is_some() {
                device_values(s)
            } else {
                Vec::new()
            },
            devices,
            processes: s.processes.as_deref().map(busiest).unwrap_or_default(),
            process_totals: s.processes.as_deref().map(totals),
        }
    }
}

/// All processes of `list` added up.
fn totals(list: &[ProcessSnapshot]) -> ProcessRecord {
    let mut sum = ProcessRecord {
        pid: 0,
        name: String::new(),
        cpu: 0.0,
        memory: 0,
        disk: 0,
        gpu: None,
        swap: None,
        net_rx: None,
        net_tx: None,
    };
    let add = |total: &mut Option<u64>, v: Option<u64>| {
        if let Some(v) = v {
            *total = Some(total.unwrap_or(0).saturating_add(v));
        }
    };
    for p in list {
        sum.cpu += p.cpu_percent;
        sum.memory = sum.memory.saturating_add(p.memory_bytes);
        sum.disk = sum
            .disk
            .saturating_add(p.disk_read_bytes_per_sec + p.disk_write_bytes_per_sec);
        if let Some(g) = p.gpu_percent {
            sum.gpu = Some(sum.gpu.unwrap_or(0.0) + g);
        }
        add(&mut sum.swap, p.swap_bytes);
        add(&mut sum.net_rx, p.net_received_bytes_per_sec);
        add(&mut sum.net_tx, p.net_sent_bytes_per_sec);
    }
    sum
}

/// Each drive, adapter and GPU engine type of `s`.
fn device_values(s: &SystemSnapshot) -> Vec<DeviceValue> {
    let mut out = Vec::new();
    for d in s.drives.iter().flatten() {
        out.push(DeviceValue {
            kind: DeviceKind::DriveActive,
            device: d.name.clone(),
            label: d.model.clone(),
            value: d.active_percent,
        });
    }
    // Download and upload apart, so the chart can show them on either
    // side of its axis.
    for n in s.networks.iter().flatten() {
        let label = n.is_virtual.then(|| VIRTUAL_ADAPTER.to_string());
        out.push(DeviceValue {
            kind: DeviceKind::NetworkReceived,
            device: n.name.clone(),
            label: label.clone(),
            value: n.received_bytes_per_sec as f32,
        });
        out.push(DeviceValue {
            kind: DeviceKind::NetworkSent,
            device: n.name.clone(),
            label,
            value: n.sent_bytes_per_sec as f32,
        });
    }
    for g in s.gpus.iter().flatten() {
        let mut by_kind: std::collections::BTreeMap<_, f32> = Default::default();
        for e in &g.engines {
            let v = by_kind.entry(e.kind).or_insert(0.0);
            *v = v.max(e.percent);
        }
        for (kind, value) in by_kind {
            out.push(DeviceValue {
                kind: DeviceKind::GpuEngine,
                device: gpu_engine_key(&g.id, kind),
                label: Some(g.name.clone()),
                value,
            });
        }
    }
    if let Some(sensors) = &s.sensors {
        sensor_values(sensors, &mut out);
    }
    out
}

/// The sensors as they are kept: one temperature per chip (its hottest
/// sensor), each fan, the CPU clock (average and fastest core) and each
/// battery's charge and power.
fn sensor_values(s: &crate::SensorsSnapshot, out: &mut Vec<DeviceValue>) {
    for (chip, model, kind, celsius) in s.hottest_per_chip() {
        out.push(DeviceValue {
            kind: DeviceKind::Temperature,
            device: temperature_key(kind, chip),
            label: model.map(Into::into),
            value: celsius,
        });
    }
    for f in &s.fans {
        out.push(DeviceValue {
            kind: DeviceKind::Fan,
            device: f.id.clone(),
            label: (!f.label.is_empty()).then(|| f.label.clone()),
            value: f.rpm as f32,
        });
    }
    if let Some(clock) = &s.cpu_clock {
        for (key, mhz) in [
            (CLOCK_AVERAGE, clock.average_mhz()),
            (CLOCK_FASTEST, clock.fastest_mhz()),
        ] {
            if let Some(mhz) = mhz {
                out.push(DeviceValue {
                    kind: DeviceKind::CpuClock,
                    device: key.into(),
                    label: None,
                    value: mhz as f32,
                });
            }
        }
    }
    for b in &s.batteries {
        out.push(DeviceValue {
            kind: DeviceKind::BatteryCharge,
            device: b.id.clone(),
            label: b.model.clone(),
            value: b.charge_percent,
        });
        if let Some(w) = b.power_watts {
            out.push(DeviceValue {
                kind: DeviceKind::BatteryPower,
                device: b.id.clone(),
                label: b.model.clone(),
                value: w,
            });
        }
    }
}

/// What `kept` leaves out of `all` (see [`Record::process_totals`]), never
/// below zero: after [`thin_processes`] both are the highest values of a
/// few seconds, which need not fall on the same moment.
fn left_out(all: &ProcessRecord, kept: &[ProcessRecord]) -> ProcessRecord {
    let sub = |total: Option<u64>, part: fn(&ProcessRecord) -> Option<u64>| {
        total.map(|t| t.saturating_sub(kept.iter().filter_map(part).sum()))
    };
    ProcessRecord {
        pid: 0,
        name: String::new(),
        cpu: (all.cpu - kept.iter().map(|p| p.cpu).sum::<f32>()).max(0.0),
        memory: all
            .memory
            .saturating_sub(kept.iter().map(|p| p.memory).sum()),
        disk: all.disk.saturating_sub(kept.iter().map(|p| p.disk).sum()),
        gpu: all
            .gpu
            .map(|t| (t - kept.iter().filter_map(|p| p.gpu).sum::<f32>()).max(0.0)),
        swap: sub(all.swap, |p| p.swap),
        net_rx: sub(all.net_rx, |p| p.net_rx),
        net_tx: sub(all.net_tx, |p| p.net_tx),
    }
}

/// The busiest processes of a list, each once.
fn busiest(list: &[ProcessSnapshot]) -> Vec<ProcessRecord> {
    let disk = |p: &ProcessSnapshot| p.disk_read_bytes_per_sec + p.disk_write_bytes_per_sec;
    let mut chosen: Vec<&ProcessSnapshot> = Vec::new();
    let mut add_top = |key: &dyn Fn(&ProcessSnapshot) -> f64, n: usize| {
        let mut sorted: Vec<&ProcessSnapshot> = list.iter().filter(|p| key(p) > 0.0).collect();
        sorted.sort_by(|a, b| key(b).total_cmp(&key(a)));
        for p in sorted.into_iter().take(n) {
            if !chosen.iter().any(|c| c.pid == p.pid) {
                chosen.push(p);
            }
        }
    };
    add_top(&|p| f64::from(p.cpu_percent), TOP_PER_LIST);
    add_top(&|p| p.memory_bytes as f64, TOP_PER_LIST);
    add_top(&|p| disk(p) as f64, TOP_PER_LIST);
    add_top(
        &|p| f64::from(p.gpu_percent.unwrap_or(0.0)),
        TOP_GPU_PER_LIST,
    );
    add_top(&|p| p.swap_bytes.unwrap_or(0) as f64, TOP_PER_LIST);
    add_top(
        &|p| {
            (p.net_received_bytes_per_sec.unwrap_or(0) + p.net_sent_bytes_per_sec.unwrap_or(0))
                as f64
        },
        TOP_PER_LIST,
    );
    chosen
        .into_iter()
        .map(|p| ProcessRecord {
            pid: p.pid,
            name: p.name.clone(),
            cpu: p.cpu_percent,
            memory: p.memory_bytes,
            disk: disk(p),
            gpu: p.gpu_percent,
            swap: p.swap_bytes,
            net_rx: p.net_received_bytes_per_sec,
            net_tx: p.net_sent_bytes_per_sec,
        })
        .collect()
}

/// A notable moment, as detected by the UI (see its event detector).
#[derive(Debug, Clone, PartialEq)]
pub struct StoredEvent {
    pub timestamp_ms: u64,
    /// Stable name of the kind, e.g. `cpuSpike`.
    pub kind: String,
    pub process: Option<String>,
    pub pid: Option<u32>,
    pub percent: Option<f32>,
    /// Further detail, e.g. the drive of a busy-drive event.
    pub detail: Option<String>,
}

/// System totals over a span of time: the average and the maximum (so short
/// spikes stay visible after downsampling).
#[derive(Debug, Clone, PartialEq)]
pub struct HistoryPoint {
    /// Start of the span.
    pub timestamp_ms: u64,
    pub cpu_avg: f32,
    pub cpu_max: f32,
    pub memory_used_avg: u64,
    pub memory_used_max: u64,
    pub memory_total: u64,
    pub swap_used_max: u64,
    pub page_out_avg: Option<u64>,
    pub page_out_max: Option<u64>,
    pub disk_active_avg: Option<f32>,
    pub disk_active_max: Option<f32>,
    /// Read + write over all drives.
    pub disk_avg: Option<u64>,
    pub disk_max: Option<u64>,
    /// Received + sent over all adapters.
    pub net_avg: Option<u64>,
    pub net_max: Option<u64>,
    pub gpu_avg: Option<f32>,
    pub gpu_max: Option<f32>,
}

/// One device's values over time (see [`HistoryStore::device_points`]).
#[derive(Debug, Clone, PartialEq)]
pub struct DeviceSeries {
    pub kind: DeviceKind,
    pub device: String,
    pub label: Option<String>,
    pub points: Vec<DevicePoint>,
}

/// A device's average and maximum over a span.
#[derive(Debug, Clone, PartialEq)]
pub struct DevicePoint {
    pub timestamp_ms: u64,
    pub avg: f32,
    pub max: f32,
}

/// A process at a moment (full resolution) or over a minute (average CPU,
/// disk; maximum memory, GPU, swap).
#[derive(Debug, Clone, PartialEq)]
pub struct StoredProcess {
    pub pid: u32,
    pub name: String,
    pub cpu: f32,
    pub memory: u64,
    pub disk: u64,
    pub gpu: Option<f32>,
    /// `None` where unknown, also in history written before it was stored.
    pub swap: Option<u64>,
    /// Network bytes received and sent per second (averaged over a
    /// minute); `None` where unknown or written before they were stored.
    pub net_rx: Option<u64>,
    pub net_tx: Option<u64>,
}

/// The processes stored for one moment (see
/// [`HistoryStore::processes_between`]).
#[derive(Debug, Clone, PartialEq)]
pub struct ProcessesAt {
    pub timestamp_ms: u64,
    /// A one-minute summary (average CPU and disk; highest memory, GPU and
    /// swap) instead of a single moment.
    pub minute: bool,
    pub processes: Vec<StoredProcess>,
}

/// What an app's share in [`HistoryStore::app_points`] measures.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AppMetric {
    /// CPU, 0–100 of the whole machine.
    Cpu,
    /// Memory in bytes.
    Memory,
    /// Disk read + write, bytes per second.
    Disk,
    /// GPU, 0–100.
    Gpu,
    /// Bytes not in RAM.
    Swap,
    /// Network bytes received per second.
    NetReceived,
    /// Network bytes sent per second.
    NetSent,
}

/// The apps (processes added up by program name, case-insensitively) over
/// a time window, span by span: what each used on average in a span.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct AppPoints {
    /// Start of each span that has stored processes, oldest first.
    pub timestamps_ms: Vec<u64>,
    /// Each app with one value per span (0 where it didn't run), the
    /// busiest over the whole window first.
    pub apps: Vec<AppSeries>,
    /// All apps left out of [`AppPoints::apps`] (see
    /// [`AppPoints::keep_top`]), added up per span.
    pub rest: Vec<f32>,
}

/// One app in [`AppPoints`].
#[derive(Debug, Clone, PartialEq)]
pub struct AppSeries {
    /// The program name as stored (the first spelling seen).
    pub name: String,
    pub values: Vec<f32>,
}

impl AppPoints {
    /// Keeps the `limit` busiest apps and adds the others to
    /// [`AppPoints::rest`].
    pub fn keep_top(&mut self, limit: usize) {
        if self.apps.len() <= limit {
            return;
        }
        if self.rest.len() != self.timestamps_ms.len() {
            self.rest = vec![0.0; self.timestamps_ms.len()];
        }
        for app in self.apps.drain(limit..) {
            for (r, v) in self.rest.iter_mut().zip(app.values) {
                *r += v;
            }
        }
    }

    /// Adds the spans of `other` (e.g. the background service's history)
    /// that this one doesn't have; where both have a span, this one wins.
    pub fn merge(self, other: AppPoints) -> AppPoints {
        if other.timestamps_ms.is_empty() {
            return self;
        }
        if self.timestamps_ms.is_empty() {
            return other;
        }
        use std::collections::BTreeMap;
        // Span start → (app key → (name, value)), rest.
        type Span = (HashMap<String, (String, f32)>, f32);
        let mut spans: BTreeMap<u64, Span> = BTreeMap::new();
        let mut add = |points: AppPoints, overwrite: bool| {
            let mut fresh = std::collections::HashSet::new();
            for (i, &ts) in points.timestamps_ms.iter().enumerate() {
                if !overwrite && spans.contains_key(&ts) {
                    continue;
                }
                fresh.insert(ts);
                let span = spans.entry(ts).or_default();
                span.1 += points.rest.get(i).copied().unwrap_or(0.0);
                for app in &points.apps {
                    let v = app.values[i];
                    if v > 0.0 {
                        span.0
                            .entry(app.name.to_lowercase())
                            .or_insert_with(|| (app.name.clone(), 0.0))
                            .1 += v;
                    }
                }
            }
        };
        add(self, true);
        add(other, false);
        let timestamps_ms: Vec<u64> = spans.keys().copied().collect();
        let rest = spans.values().map(|s| s.1).collect();
        let mut apps: HashMap<String, AppSeries> = HashMap::new();
        for (i, (_, (values, _))) in spans.into_iter().enumerate() {
            for (key, (name, v)) in values {
                apps.entry(key)
                    .or_insert_with(|| AppSeries {
                        name,
                        values: vec![0.0; timestamps_ms.len()],
                    })
                    .values[i] = v;
            }
        }
        let mut apps: Vec<AppSeries> = apps.into_values().collect();
        sort_busiest_first(&mut apps);
        AppPoints {
            timestamps_ms,
            apps,
            rest,
        }
    }
}

/// Sorts by the sum of the values, highest first; by name on a tie.
fn sort_busiest_first(apps: &mut [AppSeries]) {
    let total = |a: &AppSeries| a.values.iter().map(|&v| f64::from(v)).sum::<f64>();
    apps.sort_by(|a, b| {
        total(b)
            .total_cmp(&total(a))
            .then_with(|| a.name.cmp(&b.name))
    });
}

/// The database could not be opened or written.
#[derive(Debug)]
pub struct HistoryError(rusqlite::Error);

impl std::fmt::Display for HistoryError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "history database: {}", self.0)
    }
}

impl std::error::Error for HistoryError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.0)
    }
}

impl From<rusqlite::Error> for HistoryError {
    fn from(e: rusqlite::Error) -> Self {
        Self(e)
    }
}

type Result<T> = std::result::Result<T, HistoryError>;

/// Name of the database file in the directory given to [`HistoryStore::open`].
pub const DATABASE_FILE: &str = "history.sqlite3";

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS samples (
    ts INTEGER PRIMARY KEY,
    cpu REAL NOT NULL, mem_used INTEGER NOT NULL, mem_total INTEGER NOT NULL,
    swap_used INTEGER NOT NULL,
    page_in INTEGER, page_out INTEGER, disk_active REAL, disk_read INTEGER,
    disk_write INTEGER, net_rx INTEGER, net_tx INTEGER, gpu REAL
);
CREATE TABLE IF NOT EXISTS processes (
    ts INTEGER NOT NULL, pid INTEGER NOT NULL, name TEXT NOT NULL,
    cpu REAL NOT NULL, mem INTEGER NOT NULL, disk INTEGER NOT NULL, gpu REAL,
    swap INTEGER
);
CREATE INDEX IF NOT EXISTS processes_ts ON processes (ts);
CREATE TABLE IF NOT EXISTS samples_min (
    ts INTEGER PRIMARY KEY, n INTEGER NOT NULL,
    cpu_avg REAL NOT NULL, cpu_max REAL NOT NULL,
    mem_avg INTEGER NOT NULL, mem_max INTEGER NOT NULL, mem_total INTEGER NOT NULL,
    swap_max INTEGER NOT NULL,
    page_out_avg INTEGER, page_out_max INTEGER,
    disk_active_avg REAL, disk_active_max REAL,
    disk_avg INTEGER, disk_max INTEGER,
    net_avg INTEGER, net_max INTEGER,
    gpu_avg REAL, gpu_max REAL
);
CREATE TABLE IF NOT EXISTS processes_min (
    ts INTEGER NOT NULL, pid INTEGER NOT NULL, name TEXT NOT NULL,
    cpu REAL NOT NULL, mem INTEGER NOT NULL, disk INTEGER NOT NULL, gpu REAL,
    swap INTEGER
);
CREATE INDEX IF NOT EXISTS processes_min_ts ON processes_min (ts);
CREATE TABLE IF NOT EXISTS process_rest (
    ts INTEGER PRIMARY KEY,
    cpu REAL NOT NULL, mem INTEGER NOT NULL, disk INTEGER NOT NULL, gpu REAL,
    swap INTEGER, net_rx INTEGER, net_tx INTEGER
);
CREATE TABLE IF NOT EXISTS process_rest_min (
    ts INTEGER PRIMARY KEY,
    cpu REAL NOT NULL, mem INTEGER NOT NULL, disk INTEGER NOT NULL, gpu REAL,
    swap INTEGER, net_rx INTEGER, net_tx INTEGER
);
CREATE TABLE IF NOT EXISTS events (
    ts INTEGER NOT NULL, kind TEXT NOT NULL, process TEXT, pid INTEGER,
    percent REAL, detail TEXT
);
CREATE INDEX IF NOT EXISTS events_ts ON events (ts);
CREATE TABLE IF NOT EXISTS device_samples (
    ts INTEGER NOT NULL, kind INTEGER NOT NULL, device TEXT NOT NULL, value REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS device_samples_ts ON device_samples (ts);
CREATE TABLE IF NOT EXISTS device_min (
    ts INTEGER NOT NULL, kind INTEGER NOT NULL, device TEXT NOT NULL,
    avg REAL NOT NULL, max REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS device_min_ts ON device_min (ts);
CREATE TABLE IF NOT EXISTS device_labels (
    kind INTEGER NOT NULL, device TEXT NOT NULL, label TEXT,
    PRIMARY KEY (kind, device)
);
";

const FULL_POINTS: &str = "
    SELECT (ts - ?1) / ?4, MIN(ts), AVG(cpu), MAX(cpu), AVG(mem_used), MAX(mem_used),
           MAX(mem_total), MAX(swap_used), AVG(page_out), MAX(page_out),
           AVG(disk_active), MAX(disk_active),
           AVG(disk_read + disk_write), MAX(disk_read + disk_write),
           AVG(net_rx + net_tx), MAX(net_rx + net_tx), AVG(gpu), MAX(gpu)
    FROM samples WHERE ts >= ?2 AND ts < ?3 GROUP BY 1 ORDER BY 1";

const BUCKET_POINTS: &str = "
    SELECT (ts - ?1) / ?4, MIN(ts), SUM(cpu_avg * n) / SUM(n), MAX(cpu_max),
           SUM(mem_avg * n) / SUM(n), MAX(mem_max), MAX(mem_total), MAX(swap_max),
           AVG(page_out_avg), MAX(page_out_max),
           AVG(disk_active_avg), MAX(disk_active_max),
           AVG(disk_avg), MAX(disk_max), AVG(net_avg), MAX(net_max),
           AVG(gpu_avg), MAX(gpu_max)
    FROM samples_min WHERE ts >= ?2 AND ts < ?3 GROUP BY 1 ORDER BY 1";

/// Tables that gained columns after the first release.
const PROCESS_TABLES: [&str; 2] = ["processes", "processes_min"];
/// The columns they gained, in order.
const ADDED_COLUMNS: [&str; 3] = ["swap", "net_rx", "net_tx"];

/// Whether `table` has a column named `column`.
fn has_column(conn: &Connection, table: &str, column: &str) -> Result<bool> {
    let mut stmt = conn.prepare(&format!("PRAGMA table_info({table})"))?;
    let names = stmt.query_map([], |r| r.get::<_, String>(1))?;
    for name in names {
        if name? == column {
            return Ok(true);
        }
    }
    Ok(false)
}

/// The history database.
pub struct HistoryStore {
    conn: Connection,
    path: Option<PathBuf>,
    retention: Retention,
    /// The process tables have the `swap` column. A read-only database
    /// written by an older version may not.
    has_swap: bool,
    /// The process tables have the `net_rx` and `net_tx` columns.
    has_net: bool,
    /// The per-device tables exist (an older read-only database may lack
    /// them).
    has_devices: bool,
    /// The tables of what the stored processes leave out exist (see
    /// [`Record::process_totals`]).
    has_rest: bool,
}

fn i64_of(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

fn u64_of(v: i64) -> u64 {
    u64::try_from(v).unwrap_or(0)
}

impl HistoryStore {
    /// Opens (or creates) the database in `dir`.
    ///
    /// A damaged file (not a database, or corrupt) is renamed to
    /// `history.sqlite3.damaged-<time>` and a new history is started, so a
    /// single bad write doesn't stop recording for good.
    pub fn open(dir: &Path, retention: Retention) -> Result<Self> {
        let path = dir.join(DATABASE_FILE);
        match Connection::open(&path)
            .map_err(HistoryError::from)
            .and_then(|conn| Self::init(conn, Some(path.clone()), retention))
        {
            Err(HistoryError(rusqlite::Error::SqliteFailure(e, _)))
                if matches!(
                    e.code,
                    rusqlite::ErrorCode::NotADatabase | rusqlite::ErrorCode::DatabaseCorrupt
                ) =>
            {
                let stamp = crate::collector::now_ms();
                let mut aside = path.clone().into_os_string();
                aside.push(format!(".damaged-{stamp}"));
                std::fs::rename(&path, &aside)
                    .map_err(|_| HistoryError(rusqlite::Error::SqliteFailure(e, None)))?;
                // Its log goes along (a new database must not replay it).
                for suffix in ["-wal", "-shm"] {
                    let mut side = path.clone().into_os_string();
                    side.push(suffix);
                    let mut side_aside = aside.clone();
                    side_aside.push(suffix);
                    let _ = std::fs::rename(side, side_aside);
                }
                Self::init(Connection::open(&path)?, Some(path), retention)
            }
            other => other,
        }
    }

    /// Opens an existing database for reading only – the background
    /// service's history, which belongs to another user. Fails if there is
    /// none yet.
    pub fn open_read_only(dir: &Path) -> Result<Self> {
        let path = dir.join(DATABASE_FILE);
        let flags = OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX;
        // Fails on a missing or empty file: there's nothing to read then.
        let probe = |conn: Connection| -> Result<Connection> {
            conn.busy_timeout(Duration::from_secs(2))?;
            conn.query_row("SELECT COUNT(*) FROM meta", [], |_| Ok(()))?;
            Ok(conn)
        };
        let conn = match Connection::open_with_flags(&path, flags)
            .map_err(Into::into)
            .and_then(probe)
        {
            Ok(conn) => conn,
            // A WAL database needs its shared-memory file, which a reader
            // without write access can't create once the writer has gone.
            // Then nothing changes it anyway: read it as immutable.
            Err(_) if path.is_file() => {
                let mut uri = path.to_string_lossy().replace('\\', "/");
                if !uri.starts_with('/') {
                    uri.insert(0, '/');
                }
                probe(Connection::open_with_flags(
                    format!("file:{uri}?immutable=1"),
                    flags | OpenFlags::SQLITE_OPEN_URI,
                )?)?
            }
            Err(e) => return Err(e),
        };
        let has_swap = has_column(&conn, "processes", "swap")?;
        let has_net = has_column(&conn, "processes", "net_rx")?;
        let has_table = |name: &str| -> Result<bool> {
            Ok(conn.query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE name = ?1",
                [name],
                |r| r.get::<_, i64>(0),
            )? > 0)
        };
        let has_devices = has_table("device_samples")?;
        let has_rest = has_table("process_rest")?;
        Ok(Self {
            conn,
            path: Some(path),
            retention: Retention::default(),
            has_swap,
            has_net,
            has_devices,
            has_rest,
        })
    }

    /// A database that lives only in memory (tests, previews).
    pub fn open_in_memory(retention: Retention) -> Result<Self> {
        Self::init(Connection::open_in_memory()?, None, retention)
    }

    fn init(conn: Connection, path: Option<PathBuf>, retention: Retention) -> Result<Self> {
        // A reader and the writer share the file; wait briefly for a lock
        // instead of failing.
        conn.busy_timeout(Duration::from_secs(2))?;
        // Must come before the first table, so the file can shrink later.
        conn.execute_batch("PRAGMA auto_vacuum = INCREMENTAL;")?;
        // WAL: readers don't block the writer; NORMAL sync is safe with WAL
        // and avoids a disk flush on every write.
        conn.query_row("PRAGMA journal_mode = WAL", [], |_| Ok(()))?;
        // Keep the write-ahead log from staying large after a burst.
        conn.execute_batch("PRAGMA synchronous = NORMAL; PRAGMA journal_size_limit = 4194304;")?;
        conn.execute_batch(SCHEMA)?;
        for table in PROCESS_TABLES {
            for column in ADDED_COLUMNS {
                if !has_column(&conn, table, column)? {
                    conn.execute_batch(&format!(
                        "ALTER TABLE {table} ADD COLUMN {column} INTEGER"
                    ))?;
                }
            }
        }
        Ok(Self {
            conn,
            path,
            retention,
            has_swap: true,
            has_net: true,
            has_devices: true,
            has_rest: true,
        })
    }

    pub fn retention(&self) -> Retention {
        self.retention
    }

    /// Takes effect at the next [`HistoryStore::maintain`].
    pub fn set_retention(&mut self, retention: Retention) {
        self.retention = retention;
    }

    /// Stores records in one transaction.
    pub fn record(&mut self, records: &[Record]) -> Result<()> {
        let tx = self.conn.transaction()?;
        {
            let mut sample = tx.prepare_cached(
                "INSERT OR REPLACE INTO samples VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
            )?;
            let mut process = tx.prepare_cached(
                "INSERT INTO processes (ts, pid, name, cpu, mem, disk, gpu, swap, net_rx, net_tx)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
            )?;
            let mut rest = tx.prepare_cached(
                "INSERT OR REPLACE INTO process_rest (ts, cpu, mem, disk, gpu, swap, net_rx, net_tx)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            )?;
            let mut device =
                tx.prepare_cached("INSERT INTO device_samples VALUES (?1, ?2, ?3, ?4)")?;
            let mut label =
                tx.prepare_cached("INSERT OR REPLACE INTO device_labels VALUES (?1, ?2, ?3)")?;
            let mut labelled = std::collections::HashSet::new();
            for r in records {
                for d in &r.device_values {
                    device.execute(params![
                        i64_of(r.timestamp_ms),
                        d.kind as i64,
                        d.device,
                        d.value,
                    ])?;
                    if labelled.insert((d.kind, d.device.as_str())) {
                        label.execute(params![d.kind as i64, d.device, d.label])?;
                    }
                }
                let d = r.devices.clone().unwrap_or_default();
                let opt = |v: Option<u64>| v.map(i64_of);
                sample.execute(params![
                    i64_of(r.timestamp_ms),
                    r.cpu,
                    i64_of(r.memory_used),
                    i64_of(r.memory_total),
                    i64_of(r.swap_used),
                    opt(d.page_in),
                    opt(d.page_out),
                    d.disk_active,
                    opt(d.disk_read),
                    opt(d.disk_write),
                    opt(d.net_received),
                    opt(d.net_sent),
                    d.gpu,
                ])?;
                for p in &r.processes {
                    process.execute(params![
                        i64_of(r.timestamp_ms),
                        p.pid,
                        p.name,
                        p.cpu,
                        i64_of(p.memory),
                        i64_of(p.disk),
                        p.gpu,
                        p.swap.map(i64_of),
                        p.net_rx.map(i64_of),
                        p.net_tx.map(i64_of),
                    ])?;
                }
                if let Some(all) = &r.process_totals {
                    let o = left_out(all, &r.processes);
                    rest.execute(params![
                        i64_of(r.timestamp_ms),
                        o.cpu,
                        i64_of(o.memory),
                        i64_of(o.disk),
                        o.gpu,
                        o.swap.map(i64_of),
                        o.net_rx.map(i64_of),
                        o.net_tx.map(i64_of),
                    ])?;
                }
            }
        }
        tx.commit()?;
        Ok(())
    }

    pub fn record_events(&mut self, events: &[StoredEvent]) -> Result<()> {
        let tx = self.conn.transaction()?;
        {
            let mut insert =
                tx.prepare_cached("INSERT INTO events VALUES (?1, ?2, ?3, ?4, ?5, ?6)")?;
            for e in events {
                insert.execute(params![
                    i64_of(e.timestamp_ms),
                    e.kind,
                    e.process,
                    e.pid,
                    e.percent,
                    e.detail,
                ])?;
            }
        }
        tx.commit()?;
        Ok(())
    }

    /// Downsamples completed minutes and removes data older than the
    /// retention. Call about once a minute.
    pub fn maintain(&mut self, now_ms: u64) -> Result<()> {
        let bucket = BUCKET.as_millis() as u64;
        let done_until = now_ms / bucket * bucket;
        let tx = self.conn.transaction()?;
        let stored: Option<i64> = tx
            .query_row(
                "SELECT value FROM meta WHERE key = 'downsampled_until'",
                [],
                |r| r.get(0),
            )
            .optional()?;
        let to = i64_of(done_until);
        let oldest = |tx: &rusqlite::Transaction<'_>| -> Result<Option<i64>> {
            Ok(tx.query_row("SELECT MIN(ts) FROM samples", [], |r| r.get(0))?)
        };
        let b = bucket as i64;
        let from = match stored {
            Some(v) if v <= to => v,
            // Beyond now: the clock went back (or had jumped ahead). Without
            // this nothing would be downsampled until the clock catches up.
            // Redo the minutes still at full resolution (idempotent); the
            // first one only if all of it is still there.
            Some(_) => oldest(&tx)?
                .map(|ts| (ts + b - 1).div_euclid(b) * b)
                .unwrap_or(to)
                .min(to),
            None => oldest(&tx)?.map(|ts| ts / b * b).unwrap_or(to),
        };
        if from < to {
            downsample(&tx, from, to, bucket as i64)?;
        }
        if from < to || stored.is_some_and(|v| v > to) {
            tx.execute(
                "INSERT OR REPLACE INTO meta VALUES ('downsampled_until', ?1)",
                [to],
            )?;
        }
        let full_cutoff = i64_of(now_ms.saturating_sub(self.retention.full.as_millis() as u64));
        let down_cutoff =
            i64_of(now_ms.saturating_sub(self.retention.downsampled.as_millis() as u64));
        tx.execute("DELETE FROM samples WHERE ts < ?1", [full_cutoff])?;
        tx.execute("DELETE FROM processes WHERE ts < ?1", [full_cutoff])?;
        tx.execute("DELETE FROM samples_min WHERE ts < ?1", [down_cutoff])?;
        tx.execute("DELETE FROM processes_min WHERE ts < ?1", [down_cutoff])?;
        tx.execute("DELETE FROM process_rest WHERE ts < ?1", [full_cutoff])?;
        tx.execute("DELETE FROM process_rest_min WHERE ts < ?1", [down_cutoff])?;
        tx.execute("DELETE FROM device_samples WHERE ts < ?1", [full_cutoff])?;
        tx.execute("DELETE FROM device_min WHERE ts < ?1", [down_cutoff])?;
        // Events are kept as long as the longer of the two.
        tx.execute(
            "DELETE FROM events WHERE ts < ?1",
            [full_cutoff.min(down_cutoff)],
        )?;
        tx.commit()?;
        // Give freed pages back to the file system, a bounded amount at a time.
        self.conn
            .execute_batch("PRAGMA incremental_vacuum(2000);")?;
        Ok(())
    }

    /// Deletes all stored history.
    pub fn clear(&mut self) -> Result<()> {
        self.conn.execute_batch(
            "DELETE FROM samples; DELETE FROM processes; DELETE FROM samples_min;
             DELETE FROM processes_min; DELETE FROM events; DELETE FROM meta;
             DELETE FROM process_rest; DELETE FROM process_rest_min;
             DELETE FROM device_samples; DELETE FROM device_min; DELETE FROM device_labels;",
        )?;
        self.conn
            .execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);")?;
        Ok(())
    }

    /// Space the database takes on disk, in bytes.
    pub fn size_bytes(&self) -> u64 {
        match &self.path {
            Some(path) => {
                let len = |p: PathBuf| std::fs::metadata(p).map(|m| m.len()).unwrap_or(0);
                let mut wal = path.clone().into_os_string();
                wal.push("-wal");
                len(path.clone()) + len(PathBuf::from(wal))
            }
            None => self
                .conn
                .query_row(
                    "SELECT page_count * page_size FROM pragma_page_count(), pragma_page_size()",
                    [],
                    |r| r.get::<_, i64>(0),
                )
                .map(u64_of)
                .unwrap_or(0),
        }
    }

    /// System totals between `from_ms` and `to_ms`, in at most `max_points`
    /// spans. Full-resolution data where it is still kept, one-minute
    /// buckets before that.
    pub fn points(&self, from_ms: u64, to_ms: u64, max_points: u32) -> Result<Vec<HistoryPoint>> {
        if to_ms <= from_ms || max_points == 0 {
            return Ok(Vec::new());
        }
        let span = i64_of(((to_ms - from_ms) / u64::from(max_points)).max(1));
        let (from, to) = (i64_of(from_ms), i64_of(to_ms));
        let oldest_full: Option<i64> =
            self.conn
                .query_row("SELECT MIN(ts) FROM samples", [], |r| r.get(0))?;
        // The span holding the oldest full sample and all after it come from
        // the full data; a span is never mixed.
        let split = match oldest_full {
            Some(ts) if ts > from => from + (ts - from) / span * span,
            Some(_) => from,
            None => to + 1,
        };
        let mut points = Vec::new();
        if split > from {
            points.extend(self.query_points(BUCKET_POINTS, from, from, split.min(to + 1), span)?);
        }
        if split <= to {
            points.extend(self.query_points(FULL_POINTS, from, split, to + 1, span)?);
        }
        Ok(points)
    }

    /// Runs one of the point queries for `[lower, upper)`, in spans of
    /// `span` counted from `origin`.
    fn query_points(
        &self,
        sql: &str,
        origin: i64,
        lower: i64,
        upper: i64,
        span: i64,
    ) -> Result<Vec<HistoryPoint>> {
        let mut stmt = self.conn.prepare_cached(sql)?;
        let rows = stmt.query_map(params![origin, lower, upper, span], |r| {
            let int = |i: usize| -> rusqlite::Result<Option<u64>> {
                Ok(r.get::<_, Option<f64>>(i)?
                    .map(|v| v.max(0.0).round() as u64))
            };
            let real = |i: usize| -> rusqlite::Result<Option<f32>> {
                Ok(r.get::<_, Option<f64>>(i)?.map(|v| v as f32))
            };
            Ok(HistoryPoint {
                timestamp_ms: u64_of(r.get(1)?),
                cpu_avg: real(2)?.unwrap_or(0.0),
                cpu_max: real(3)?.unwrap_or(0.0),
                memory_used_avg: int(4)?.unwrap_or(0),
                memory_used_max: int(5)?.unwrap_or(0),
                memory_total: int(6)?.unwrap_or(0),
                swap_used_max: int(7)?.unwrap_or(0),
                page_out_avg: int(8)?,
                page_out_max: int(9)?,
                disk_active_avg: real(10)?,
                disk_active_max: real(11)?,
                disk_avg: int(12)?,
                disk_max: int(13)?,
                net_avg: int(14)?,
                net_max: int(15)?,
                gpu_avg: real(16)?,
                gpu_max: real(17)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Each device's values between `from_ms` and `to_ms`, in at most
    /// `max_points` spans per device, split like [`HistoryStore::points`].
    /// Empty in a database written before devices were stored.
    pub fn device_points(
        &self,
        from_ms: u64,
        to_ms: u64,
        max_points: u32,
    ) -> Result<Vec<DeviceSeries>> {
        if to_ms <= from_ms || max_points == 0 || !self.has_devices {
            return Ok(Vec::new());
        }
        let span = i64_of(((to_ms - from_ms) / u64::from(max_points)).max(1));
        let (from, to) = (i64_of(from_ms), i64_of(to_ms));
        let oldest_full: Option<i64> =
            self.conn
                .query_row("SELECT MIN(ts) FROM device_samples", [], |r| r.get(0))?;
        let split = match oldest_full {
            Some(ts) if ts > from => from + (ts - from) / span * span,
            Some(_) => from,
            None => to + 1,
        };
        let mut series: std::collections::BTreeMap<(DeviceKind, String), Vec<DevicePoint>> =
            Default::default();
        let mut add = |sql: &str, lower: i64, upper: i64| -> Result<()> {
            let mut stmt = self.conn.prepare_cached(sql)?;
            let mut rows = stmt.query(params![from, lower, upper, span])?;
            while let Some(r) = rows.next()? {
                let Some(kind) = DeviceKind::of(r.get(1)?) else {
                    continue;
                };
                series
                    .entry((kind, r.get(2)?))
                    .or_default()
                    .push(DevicePoint {
                        timestamp_ms: u64_of(r.get(3)?),
                        avg: r.get::<_, f64>(4)? as f32,
                        max: r.get::<_, f64>(5)? as f32,
                    });
            }
            Ok(())
        };
        if split > from {
            add(
                "SELECT (ts - ?1) / ?4, kind, device, MIN(ts), AVG(avg), MAX(max)
                 FROM device_min WHERE ts >= ?2 AND ts < ?3
                 GROUP BY 1, kind, device ORDER BY 1",
                from,
                split.min(to + 1),
            )?;
        }
        if split <= to {
            add(
                "SELECT (ts - ?1) / ?4, kind, device, MIN(ts), AVG(value), MAX(value)
                 FROM device_samples WHERE ts >= ?2 AND ts < ?3
                 GROUP BY 1, kind, device ORDER BY 1",
                split,
                to + 1,
            )?;
        }
        let mut labels = self
            .conn
            .prepare_cached("SELECT label FROM device_labels WHERE kind = ?1 AND device = ?2")?;
        series
            .into_iter()
            .map(|((kind, device), points)| {
                let label = labels
                    .query_row(params![kind as i64, device], |r| r.get(0))
                    .optional()?
                    .flatten();
                Ok(DeviceSeries {
                    kind,
                    device,
                    label,
                    points,
                })
            })
            .collect()
    }

    /// What each app used between `from_ms` and `to_ms`, in the spans of
    /// [`HistoryStore::points`]: per span, the app's processes added up in
    /// each stored process list (or minute), averaged over the lists of the
    /// span. Only the busiest processes of each list are stored on their
    /// own; the others, added up, are in [`AppPoints::rest`] (zero in
    /// history written before they were stored).
    pub fn app_points(
        &self,
        from_ms: u64,
        to_ms: u64,
        max_points: u32,
        metrics: &[AppMetric],
    ) -> Result<Vec<AppPoints>> {
        if to_ms <= from_ms || max_points == 0 || metrics.is_empty() {
            return Ok(vec![AppPoints::default(); metrics.len()]);
        }
        let span = i64_of(((to_ms - from_ms) / u64::from(max_points)).max(1));
        let (from, to) = (i64_of(from_ms), i64_of(to_ms));
        let oldest_full: Option<i64> =
            self.conn
                .query_row("SELECT MIN(ts) FROM processes", [], |r| r.get(0))?;
        let split = match oldest_full {
            Some(ts) if ts > from => from + (ts - from) / span * span,
            Some(_) => from,
            None => to + 1,
        };
        // All metrics in one pass over the rows, added up here: cheaper than
        // grouping by name in SQL.
        let columns = metrics
            .iter()
            .map(|m| match m {
                AppMetric::Cpu => "cpu",
                AppMetric::Memory => "mem",
                AppMetric::Disk => "disk",
                AppMetric::Gpu => "gpu",
                AppMetric::Swap if self.has_swap => "swap",
                AppMetric::Swap => "NULL",
                AppMetric::NetReceived if self.has_net => "net_rx",
                AppMetric::NetSent if self.has_net => "net_tx",
                AppMetric::NetReceived | AppMetric::NetSent => "NULL",
            })
            .collect::<Vec<_>>()
            .join(", ");
        // The same metrics from the rest tables, which have every column.
        let rest_columns = metrics
            .iter()
            .map(|m| match m {
                AppMetric::Cpu => "cpu",
                AppMetric::Memory => "mem",
                AppMetric::Disk => "disk",
                AppMetric::Gpu => "gpu",
                AppMetric::Swap => "swap",
                AppMetric::NetReceived => "net_rx",
                AppMetric::NetSent => "net_tx",
            })
            .collect::<Vec<_>>()
            .join(", ");
        let n = metrics.len();
        // Span index → (start, process lists in it, the last list's time,
        // app key → (name, sum per metric)).
        type Span = (i64, i64, i64, HashMap<String, (String, Vec<f64>)>);
        let mut spans: std::collections::BTreeMap<i64, Span> = Default::default();
        // Span index → what the stored processes leave out, summed per
        // metric over the span's lists (see `Record::process_totals`).
        let mut rests: HashMap<i64, Vec<f64>> = HashMap::new();
        let mut add_rest = |table: &str, lower: i64, upper: i64| -> Result<()> {
            if !self.has_rest {
                return Ok(());
            }
            let mut stmt = self.conn.prepare_cached(&format!(
                "SELECT ts, {rest_columns} FROM {table} WHERE ts >= ?1 AND ts < ?2"
            ))?;
            let mut rows = stmt.query(params![lower, upper])?;
            while let Some(r) = rows.next()? {
                let ts: i64 = r.get(0)?;
                let sums = rests
                    .entry((ts - from) / span)
                    .or_insert_with(|| vec![0.0; n]);
                for (k, sum) in sums.iter_mut().enumerate() {
                    *sum += r.get::<_, Option<f64>>(1 + k)?.unwrap_or(0.0);
                }
            }
            Ok(())
        };
        let mut add = |table: &str, lower: i64, upper: i64| -> Result<()> {
            let mut stmt = self.conn.prepare_cached(&format!(
                "SELECT ts, name, {columns} FROM {table}
                 WHERE ts >= ?1 AND ts < ?2 ORDER BY ts"
            ))?;
            let mut rows = stmt.query(params![lower, upper])?;
            while let Some(r) = rows.next()? {
                let ts: i64 = r.get(0)?;
                let s = spans
                    .entry((ts - from) / span)
                    .or_insert_with(|| (ts, 0, i64::MIN, HashMap::new()));
                if s.2 != ts {
                    // Rows come by time: a new list.
                    s.1 += 1;
                    s.2 = ts;
                }
                let rusqlite::types::ValueRef::Text(raw) = r.get_ref(1)? else {
                    continue;
                };
                let name = String::from_utf8_lossy(raw);
                // Most names are lower case already; look up without a copy.
                let sums = match s.3.get_mut(name.as_ref()) {
                    Some(app) => &mut app.1,
                    None => {
                        let key = name.to_lowercase();
                        &mut s
                            .3
                            .entry(key)
                            .or_insert_with(|| (name.into_owned(), vec![0.0; n]))
                            .1
                    }
                };
                for (k, sum) in sums.iter_mut().enumerate() {
                    *sum += r.get::<_, Option<f64>>(2 + k)?.unwrap_or(0.0);
                }
            }
            Ok(())
        };
        if split > from {
            add("processes_min", from, split.min(to + 1))?;
            add_rest("process_rest_min", from, split.min(to + 1))?;
        }
        if split <= to {
            add("processes", split, to + 1)?;
            add_rest("process_rest", split, to + 1)?;
        }
        let timestamps_ms: Vec<u64> = spans.values().map(|s| u64_of(s.0)).collect();
        let mut apps: Vec<HashMap<String, AppSeries>> = vec![HashMap::new(); n];
        let mut rest = vec![vec![0.0f32; timestamps_ms.len()]; n];
        for (i, (index, (_, lists, _, sums))) in spans.into_iter().enumerate() {
            let lists = lists.max(1) as f64;
            if let Some(sums) = rests.get(&index) {
                for (k, &sum) in sums.iter().enumerate() {
                    rest[k][i] = (sum / lists) as f32;
                }
            }
            for (key, (name, values)) in sums {
                for (k, sum) in values.into_iter().enumerate() {
                    if sum <= 0.0 {
                        continue;
                    }
                    apps[k]
                        .entry(key.clone())
                        .or_insert_with(|| AppSeries {
                            name: name.clone(),
                            values: vec![0.0; timestamps_ms.len()],
                        })
                        .values[i] = (sum / lists) as f32;
                }
            }
        }
        Ok(apps
            .into_iter()
            .zip(rest)
            .map(|(apps, rest)| {
                let mut apps: Vec<AppSeries> = apps.into_values().collect();
                sort_busiest_first(&mut apps);
                AppPoints {
                    rest,
                    timestamps_ms: timestamps_ms.clone(),
                    apps,
                }
            })
            .collect())
    }

    /// The processes stored for the moment closest to `ts_ms`: the process
    /// list within `tolerance` at full resolution, else the minute bucket.
    /// Busiest by CPU first.
    pub fn processes_at(&self, ts_ms: u64, tolerance: Duration) -> Result<Vec<StoredProcess>> {
        let ts = i64_of(ts_ms);
        let tol = tolerance.as_millis() as i64;
        let nearest: Option<i64> = self
            .conn
            .query_row(
                "SELECT ts FROM processes WHERE ts BETWEEN ?1 - ?2 AND ?1 + ?2
             ORDER BY ABS(ts - ?1) LIMIT 1",
                [ts, tol],
                |r| r.get(0),
            )
            .optional()?;
        let (table, at) = match nearest {
            Some(at) => ("processes", at),
            None => {
                let bucket = BUCKET.as_millis() as i64;
                ("processes_min", ts / bucket * bucket)
            }
        };
        let swap = if self.has_swap { "swap" } else { "NULL" };
        let net = self.net_columns();
        let mut stmt = self.conn.prepare_cached(&format!(
            "SELECT pid, name, cpu, mem, disk, gpu, {swap}, {net} FROM {table}
             WHERE ts = ?1 ORDER BY cpu DESC"
        ))?;
        let rows = stmt.query_map([at], |r| {
            Ok(StoredProcess {
                pid: r.get(0)?,
                name: r.get(1)?,
                cpu: r.get::<_, f64>(2)? as f32,
                memory: u64_of(r.get(3)?),
                disk: u64_of(r.get(4)?),
                gpu: r.get::<_, Option<f64>>(5)?.map(|v| v as f32),
                swap: r.get::<_, Option<i64>>(6)?.map(u64_of),
                net_rx: r.get::<_, Option<i64>>(7)?.map(u64_of),
                net_tx: r.get::<_, Option<i64>>(8)?.map(u64_of),
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Every stored process list between `from_ms` and `to_ms`, oldest
    /// first and busiest by CPU first within a moment: the full-resolution
    /// lists where they are still kept, the one-minute summaries before that
    /// (as in [`HistoryStore::points`], a moment never comes from both).
    /// For an export; the history keeps only the busiest processes of each
    /// moment.
    pub fn processes_between(&self, from_ms: u64, to_ms: u64) -> Result<Vec<ProcessesAt>> {
        if to_ms <= from_ms {
            return Ok(Vec::new());
        }
        let (from, to) = (i64_of(from_ms), i64_of(to_ms));
        let oldest_full: Option<i64> =
            self.conn
                .query_row("SELECT MIN(ts) FROM processes", [], |r| r.get(0))?;
        let split = match oldest_full {
            Some(ts) => ts.max(from),
            None => to + 1,
        };
        let swap = if self.has_swap { "swap" } else { "NULL" };
        let net = self.net_columns();
        let mut out: Vec<ProcessesAt> = Vec::new();
        let mut read = |table: &str, minute: bool, lower: i64, upper: i64| -> Result<()> {
            let mut stmt = self.conn.prepare_cached(&format!(
                "SELECT ts, pid, name, cpu, mem, disk, gpu, {swap}, {net} FROM {table}
                 WHERE ts >= ?1 AND ts < ?2 ORDER BY ts, cpu DESC, pid"
            ))?;
            let mut rows = stmt.query([lower, upper])?;
            while let Some(r) = rows.next()? {
                let ts = u64_of(r.get(0)?);
                let process = StoredProcess {
                    pid: r.get(1)?,
                    name: r.get(2)?,
                    cpu: r.get::<_, f64>(3)? as f32,
                    memory: u64_of(r.get(4)?),
                    disk: u64_of(r.get(5)?),
                    gpu: r.get::<_, Option<f64>>(6)?.map(|v| v as f32),
                    swap: r.get::<_, Option<i64>>(7)?.map(u64_of),
                    net_rx: r.get::<_, Option<i64>>(8)?.map(u64_of),
                    net_tx: r.get::<_, Option<i64>>(9)?.map(u64_of),
                };
                match out.last_mut() {
                    Some(last) if last.timestamp_ms == ts => last.processes.push(process),
                    _ => out.push(ProcessesAt {
                        timestamp_ms: ts,
                        minute,
                        processes: vec![process],
                    }),
                }
            }
            Ok(())
        };
        if split > from {
            read("processes_min", true, from, split.min(to + 1))?;
        }
        if split <= to {
            read("processes", false, split, to + 1)?;
        }
        Ok(out)
    }

    /// The network columns to read: NULL in a database written before
    /// they were stored.
    fn net_columns(&self) -> &'static str {
        if self.has_net {
            "net_rx, net_tx"
        } else {
            "NULL, NULL"
        }
    }

    /// Timestamp of the oldest stored data, if any.
    pub fn oldest_ms(&self) -> Result<Option<u64>> {
        let oldest: Option<i64> = self.conn.query_row(
            "SELECT MIN(ts) FROM (SELECT MIN(ts) AS ts FROM samples
                                  UNION ALL SELECT MIN(ts) FROM samples_min)",
            [],
            |r| r.get(0),
        )?;
        Ok(oldest.map(u64_of))
    }

    /// Events between `from_ms` and `to_ms`, oldest first.
    pub fn events(&self, from_ms: u64, to_ms: u64) -> Result<Vec<StoredEvent>> {
        let mut stmt = self.conn.prepare_cached(
            "SELECT ts, kind, process, pid, percent, detail FROM events
             WHERE ts >= ?1 AND ts <= ?2 ORDER BY ts",
        )?;
        let rows = stmt.query_map([i64_of(from_ms), i64_of(to_ms)], |r| {
            Ok(StoredEvent {
                timestamp_ms: u64_of(r.get(0)?),
                kind: r.get(1)?,
                process: r.get(2)?,
                pid: r.get(3)?,
                percent: r.get::<_, Option<f64>>(4)?.map(|v| v as f32),
                detail: r.get(5)?,
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }
}

/// Aggregates `[from, to)` into one-minute buckets, replacing buckets done
/// before (after the clock went back, a minute is downsampled again).
fn downsample(tx: &rusqlite::Transaction<'_>, from: i64, to: i64, bucket: i64) -> Result<()> {
    for table in [
        "samples_min",
        "device_min",
        "processes_min",
        "process_rest_min",
    ] {
        tx.execute(
            &format!("DELETE FROM {table} WHERE ts >= ?1 AND ts < ?2"),
            [from, to],
        )?;
    }
    tx.execute(
        "INSERT OR REPLACE INTO samples_min
         SELECT ts / ?3 * ?3, COUNT(*), AVG(cpu), MAX(cpu), AVG(mem_used), MAX(mem_used),
                MAX(mem_total), MAX(swap_used), AVG(page_out), MAX(page_out),
                AVG(disk_active), MAX(disk_active),
                AVG(disk_read + disk_write), MAX(disk_read + disk_write),
                AVG(net_rx + net_tx), MAX(net_rx + net_tx), AVG(gpu), MAX(gpu)
         FROM samples WHERE ts >= ?1 AND ts < ?2 GROUP BY ts / ?3",
        [from, to, bucket],
    )?;
    tx.execute(
        "INSERT INTO device_min
         SELECT ts / ?3 * ?3, kind, device, AVG(value), MAX(value)
         FROM device_samples WHERE ts >= ?1 AND ts < ?2
         GROUP BY ts / ?3, kind, device",
        [from, to, bucket],
    )?;

    // Processes: per bucket, the average CPU and disk over all process lists
    // of the minute (a process missing from a list counts as idle), the
    // highest memory and GPU; then the busiest of each kind.
    struct Agg {
        name: String,
        cpu: f64,
        disk: f64,
        mem: i64,
        gpu: Option<f64>,
        swap: Option<i64>,
        net_rx: Option<f64>,
        net_tx: Option<f64>,
    }
    let mut lists: HashMap<i64, std::collections::HashSet<i64>> = HashMap::new();
    let mut by_bucket: HashMap<i64, HashMap<i64, Agg>> = HashMap::new();
    {
        let mut stmt = tx.prepare(
            "SELECT ts, pid, name, cpu, mem, disk, gpu, swap, net_rx, net_tx FROM processes
             WHERE ts >= ?1 AND ts < ?2",
        )?;
        let mut rows = stmt.query([from, to])?;
        while let Some(r) = rows.next()? {
            let ts: i64 = r.get(0)?;
            let b = ts / bucket * bucket;
            lists.entry(b).or_default().insert(ts);
            let a = by_bucket
                .entry(b)
                .or_default()
                .entry(r.get(1)?)
                .or_insert_with(|| Agg {
                    name: String::new(),
                    cpu: 0.0,
                    disk: 0.0,
                    mem: 0,
                    gpu: None,
                    swap: None,
                    net_rx: None,
                    net_tx: None,
                });
            a.name = r.get(2)?;
            a.cpu += r.get::<_, f64>(3)?;
            a.mem = a.mem.max(r.get(4)?);
            a.disk += r.get::<_, i64>(5)? as f64;
            if let Some(g) = r.get::<_, Option<f64>>(6)? {
                a.gpu = Some(a.gpu.unwrap_or(0.0).max(g));
            }
            if let Some(v) = r.get::<_, Option<i64>>(7)? {
                a.swap = Some(a.swap.unwrap_or(0).max(v));
            }
            // Traffic is averaged like CPU and disk: summed here.
            if let Some(v) = r.get::<_, Option<i64>>(8)? {
                a.net_rx = Some(a.net_rx.unwrap_or(0.0) + v as f64);
            }
            if let Some(v) = r.get::<_, Option<i64>>(9)? {
                a.net_tx = Some(a.net_tx.unwrap_or(0.0) + v as f64);
            }
        }
    }
    // What the stored processes left out, per bucket: averaged over the
    // minute's lists like CPU and disk (memory too: it is one sum of many
    // processes, not one process's highest).
    struct Rest {
        cpu: f64,
        mem: f64,
        disk: f64,
        gpu: Option<f64>,
        swap: Option<f64>,
        net_rx: Option<f64>,
        net_tx: Option<f64>,
    }
    fn add(total: &mut Option<f64>, v: Option<f64>) {
        if let Some(v) = v {
            *total = Some(total.unwrap_or(0.0) + v);
        }
    }
    let mut rests: HashMap<i64, Rest> = HashMap::new();
    {
        let mut stmt = tx.prepare(
            "SELECT ts, cpu, mem, disk, gpu, swap, net_rx, net_tx FROM process_rest
             WHERE ts >= ?1 AND ts < ?2",
        )?;
        let mut rows = stmt.query([from, to])?;
        while let Some(r) = rows.next()? {
            let ts: i64 = r.get(0)?;
            let rest = rests.entry(ts / bucket * bucket).or_insert(Rest {
                cpu: 0.0,
                mem: 0.0,
                disk: 0.0,
                gpu: None,
                swap: None,
                net_rx: None,
                net_tx: None,
            });
            rest.cpu += r.get::<_, f64>(1)?;
            rest.mem += r.get::<_, f64>(2)?;
            rest.disk += r.get::<_, f64>(3)?;
            add(&mut rest.gpu, r.get(4)?);
            add(&mut rest.swap, r.get(5)?);
            add(&mut rest.net_rx, r.get(6)?);
            add(&mut rest.net_tx, r.get(7)?);
        }
    }
    let mut insert = tx.prepare(
        "INSERT INTO processes_min (ts, pid, name, cpu, mem, disk, gpu, swap, net_rx, net_tx)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
    )?;
    let mut insert_rest = tx.prepare(
        "INSERT OR REPLACE INTO process_rest_min (ts, cpu, mem, disk, gpu, swap, net_rx, net_tx)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
    )?;
    for (b, procs) in by_bucket {
        let n = lists.get(&b).map_or(1, |l| l.len().max(1)) as f64;
        let mut all: Vec<(i64, Agg)> = procs.into_iter().collect();
        let mut keep = std::collections::HashSet::new();
        let mut top = |key: &dyn Fn(&Agg) -> f64| {
            all.sort_by(|a, b| key(&b.1).total_cmp(&key(&a.1)));
            for (pid, a) in all.iter().take(TOP_PER_LIST) {
                if key(a) > 0.0 {
                    keep.insert(*pid);
                }
            }
        };
        top(&|a| a.cpu);
        top(&|a| a.mem as f64);
        top(&|a| a.disk);
        top(&|a| a.swap.unwrap_or(0) as f64);
        top(&|a| a.net_rx.unwrap_or(0.0) + a.net_tx.unwrap_or(0.0));
        let mut rest = rests.remove(&b);
        for (pid, a) in &all {
            if keep.contains(pid) {
                insert.execute(params![
                    b,
                    pid,
                    a.name,
                    a.cpu / n,
                    a.mem,
                    (a.disk / n).round() as i64,
                    a.gpu,
                    a.swap,
                    a.net_rx.map(|v| (v / n).round() as i64),
                    a.net_tx.map(|v| (v / n).round() as i64),
                ])?;
                continue;
            }
            // Left out of the minute: it goes to the rest, as the minute's
            // lists would have had it (sums, so it comes out right below).
            let r = rest.get_or_insert(Rest {
                cpu: 0.0,
                mem: 0.0,
                disk: 0.0,
                gpu: None,
                swap: None,
                net_rx: None,
                net_tx: None,
            });
            r.cpu += a.cpu;
            r.mem += a.mem as f64 * n;
            r.disk += a.disk;
            add(&mut r.gpu, a.gpu.map(|g| g * n));
            add(&mut r.swap, a.swap.map(|v| v as f64 * n));
            add(&mut r.net_rx, a.net_rx);
            add(&mut r.net_tx, a.net_tx);
        }
        if let Some(r) = rest {
            write_rest(&mut insert_rest, b, n, &r)?;
        }
    }
    // Minutes with a rest but no stored process (not expected).
    for (b, r) in rests {
        let n = lists.get(&b).map_or(1, |l| l.len().max(1)) as f64;
        write_rest(&mut insert_rest, b, n, &r)?;
    }
    fn write_rest(
        insert: &mut rusqlite::Statement<'_>,
        bucket: i64,
        n: f64,
        r: &Rest,
    ) -> Result<()> {
        let avg = |v: f64| (v / n).round() as i64;
        insert.execute(params![
            bucket,
            r.cpu / n,
            avg(r.mem),
            avg(r.disk),
            r.gpu.map(|v| v / n),
            r.swap.map(avg),
            r.net_rx.map(avg),
            r.net_tx.map(avg),
        ])?;
        Ok(())
    }
    Ok(())
}

/// Expected size of the database for a retention, in bytes, when sampling
/// system totals every `sample_interval` and processes every
/// `process_interval`. Measured with a typical process list; the real size
/// can differ by some tens of percent.
pub fn estimate_bytes(
    retention: Retention,
    sample_interval: Duration,
    process_interval: Duration,
) -> u64 {
    let secs = |d: Duration| d.as_secs_f64();
    let full = secs(retention.full);
    let samples = full / secs(sample_interval).max(0.001);
    let lists = full / secs(process_interval).max(0.001);
    let buckets = secs(retention.downsampled) / secs(BUCKET);
    let bytes = samples * BYTES_PER_SAMPLE
        + lists
            * (BYTES_PER_DEVICE_SAMPLE
                + DEVICES * BYTES_PER_DEVICE_VALUE
                + PROCESSES_PER_LIST * BYTES_PER_PROCESS)
        + buckets
            * (BYTES_PER_BUCKET
                + DEVICES * BYTES_PER_BUCKET_DEVICE
                + PROCESSES_PER_BUCKET * BYTES_PER_BUCKET_PROCESS);
    (bytes + BYTES_EMPTY) as u64
}

// Calibrated with `estimate_matches_a_real_database` and
// `estimate_matches_downsampled_data` (bytes on disk,
// including index and page overhead).
const BYTES_EMPTY: f64 = 64.0 * 1024.0;
const BYTES_PER_SAMPLE: f64 = 40.0;
const BYTES_PER_DEVICE_SAMPLE: f64 = 40.0;
const BYTES_PER_PROCESS: f64 = 48.0;
const PROCESSES_PER_LIST: f64 = 45.0;
const BYTES_PER_BUCKET: f64 = 110.0;
const PROCESSES_PER_BUCKET: f64 = 45.0;
const BYTES_PER_BUCKET_PROCESS: f64 = 60.0;
/// Drives, adapters, GPU engine types and sensors stored one by one: a
/// typical PC has a drive or two, an adapter or two, a few engine types,
/// a few temperature chips, a fan or two and the CPU clock's two lines
/// (an adapter counts twice: download and upload).
const DEVICES: f64 = 10.0;
const BYTES_PER_DEVICE_VALUE: f64 = 75.0;
const BYTES_PER_BUCKET_DEVICE: f64 = 88.0;

enum Command {
    Record(Box<Record>),
    Events(Vec<StoredEvent>),
    SetRetention(Retention),
    Clear(mpsc::Sender<()>),
    Size(mpsc::Sender<u64>),
    Flush(mpsc::Sender<()>),
    Stop,
}

/// Writes the history on a background thread. Cheap to call from the
/// sampling loop: records are handed over without waiting, and dropped if
/// the writer is behind.
pub struct HistoryRecorder {
    tx: SyncSender<Command>,
    thread: Option<std::thread::JoinHandle<()>>,
}

/// Records buffered before they are written in one transaction. Each write
/// rewrites the touched pages (and an index page) in the write-ahead log, so
/// writing every second cost about three times the disk writes of writing
/// every 30 seconds (measured: ~85 vs ~27 MiB an hour for the service on
/// Linux); every minute, with the upkeep every five minutes, writes about
/// 30 % less again (13 vs 9 MiB an hour of the service's own writes). The
/// newest minute is in memory only until then (a crash loses it); the app
/// asks for it to be written before it reads ([`HistoryRecorder::flush`]).
const FLUSH_INTERVAL: Duration = Duration::from_secs(60);
const MAINTAIN_INTERVAL: Duration = Duration::from_secs(300);
/// Commands that may wait for the writer; beyond that, records are dropped.
const QUEUE: usize = 256;

impl HistoryRecorder {
    /// Starts writing to `store`.
    pub fn start(store: HistoryStore) -> std::io::Result<Self> {
        let (tx, rx) = mpsc::sync_channel(QUEUE);
        let thread = std::thread::Builder::new()
            .name("tm-history".into())
            .spawn(move || writer(store, rx))?;
        Ok(Self {
            tx,
            thread: Some(thread),
        })
    }

    /// Hands a record to the writer; never blocks. Returns `false` if it
    /// was dropped because the writer is behind.
    pub fn record(&self, record: Record) -> bool {
        !matches!(
            self.tx.try_send(Command::Record(Box::new(record))),
            Err(TrySendError::Full(_))
        )
    }

    pub fn record_events(&self, events: Vec<StoredEvent>) {
        let _ = self.tx.send(Command::Events(events));
    }

    pub fn set_retention(&self, retention: Retention) {
        let _ = self.tx.send(Command::SetRetention(retention));
    }

    /// Deletes all stored history; returns when done.
    pub fn clear(&self) {
        let (done, wait) = mpsc::channel();
        if self.tx.send(Command::Clear(done)).is_ok() {
            let _ = wait.recv();
        }
    }

    /// Writes what is buffered now; returns when done. For a reader of the
    /// file that needs the newest records (they are otherwise written only
    /// every [`FLUSH_INTERVAL`]).
    pub fn flush(&self) {
        let (done, wait) = mpsc::channel();
        if self.tx.send(Command::Flush(done)).is_ok() {
            let _ = wait.recv();
        }
    }

    /// Current size of the database on disk.
    pub fn size_bytes(&self) -> u64 {
        let (reply, wait) = mpsc::channel();
        if self.tx.send(Command::Size(reply)).is_err() {
            return 0;
        }
        wait.recv().unwrap_or(0)
    }
}

impl Drop for HistoryRecorder {
    /// Writes what is buffered and waits for the writer to finish.
    fn drop(&mut self) {
        let _ = self.tx.send(Command::Stop);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn writer(mut store: HistoryStore, rx: Receiver<Command>) {
    let mut buffer: Vec<Record> = Vec::new();
    let mut last_flush = Instant::now();
    let mut last_maintain: Option<Instant> = None;
    let now_ms = || crate::collector::now_ms();
    loop {
        let timeout = FLUSH_INTERVAL.saturating_sub(last_flush.elapsed());
        let command = match rx.recv_timeout(timeout) {
            Ok(c) => Some(c),
            Err(mpsc::RecvTimeoutError::Timeout) => None,
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        };
        match command {
            Some(Command::Record(r)) => buffer.push(*r),
            Some(Command::Events(e)) => {
                let _ = store.record_events(&e);
            }
            Some(Command::SetRetention(r)) => {
                store.set_retention(r);
                last_maintain = None;
            }
            Some(Command::Clear(done)) => {
                buffer.clear();
                let _ = store.clear();
                let _ = done.send(());
            }
            Some(Command::Size(reply)) => {
                let _ = reply.send(store.size_bytes());
            }
            Some(Command::Flush(done)) => {
                write(&mut store, &mut buffer);
                let _ = done.send(());
            }
            Some(Command::Stop) => break,
            None => {}
        }
        if last_flush.elapsed() >= FLUSH_INTERVAL {
            write(&mut store, &mut buffer);
            last_flush = Instant::now();
            if last_maintain.is_none_or(|t| t.elapsed() >= MAINTAIN_INTERVAL) {
                let _ = store.maintain(now_ms());
                last_maintain = Some(Instant::now());
            }
        }
    }
    write(&mut store, &mut buffer);
}

/// Stores and empties `buffer`. A failed write (e.g. disk full) loses these
/// records but never stops the task manager.
fn write(store: &mut HistoryStore, buffer: &mut Vec<Record>) {
    if buffer.is_empty() {
        return;
    }
    thin_processes(buffer, PROCESS_STEP);
    let _ = store.record(buffer);
    buffer.clear();
}

/// How far apart the stored process lists are: the most written part of the
/// history, so kept coarser than the system values (each second).
pub const PROCESS_STEP: Duration = Duration::from_secs(3);

/// Keeps one process list per `step`: on the first record of each step, with
/// each process's highest values in that step, so a short peak still shows.
fn thin_processes(records: &mut [Record], step: Duration) {
    let step = step.as_millis().max(1) as u64;
    let mut i = 0;
    while i < records.len() {
        let window = records[i].timestamp_ms / step;
        let mut end = i + 1;
        while end < records.len() && records[end].timestamp_ms / step == window {
            end += 1;
        }
        let (head, rest) = records[i..end].split_at_mut(1);
        for r in rest.iter_mut() {
            let Some(t) = r.process_totals.take() else {
                continue;
            };
            let k = head[0].process_totals.get_or_insert_with(|| t.clone());
            k.cpu = k.cpu.max(t.cpu);
            k.memory = k.memory.max(t.memory);
            k.disk = k.disk.max(t.disk);
            k.gpu = match (k.gpu, t.gpu) {
                (Some(a), Some(b)) => Some(a.max(b)),
                (a, b) => a.or(b),
            };
            k.swap = k.swap.max(t.swap);
            k.net_rx = k.net_rx.max(t.net_rx);
            k.net_tx = k.net_tx.max(t.net_tx);
        }
        let kept = &mut head[0].processes;
        for r in rest {
            for p in std::mem::take(&mut r.processes) {
                match kept.iter_mut().find(|k| k.pid == p.pid) {
                    Some(k) => {
                        k.cpu = k.cpu.max(p.cpu);
                        k.memory = k.memory.max(p.memory);
                        k.disk = k.disk.max(p.disk);
                        k.gpu = match (k.gpu, p.gpu) {
                            (Some(a), Some(b)) => Some(a.max(b)),
                            (a, b) => a.or(b),
                        };
                        k.swap = k.swap.max(p.swap);
                    }
                    None => kept.push(p),
                }
            }
        }
        i = end;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MIN: u64 = 60_000;

    fn record(ts: u64, cpu: f32, processes: Vec<ProcessRecord>) -> Record {
        Record {
            timestamp_ms: ts,
            cpu,
            memory_used: 4 << 30,
            memory_total: 16 << 30,
            swap_used: 0,
            devices: (!processes.is_empty()).then(|| DeviceRecord {
                disk_active: Some(cpu / 2.0),
                disk_read: Some(1000),
                disk_write: Some(500),
                net_received: Some(10),
                net_sent: Some(5),
                ..Default::default()
            }),
            device_values: if processes.is_empty() {
                Vec::new()
            } else {
                vec![
                    dev(DeviceKind::DriveActive, "0 C:", Some("NVMe SSD"), cpu / 2.0),
                    dev(DeviceKind::DriveActive, "1 E:", None, 1.0),
                    // As versions before the split stored it.
                    dev(DeviceKind::Network, "Ethernet", None, 15.0),
                    dev(DeviceKind::NetworkReceived, "Ethernet", None, 10.0),
                    dev(DeviceKind::NetworkSent, "Ethernet", None, 5.0),
                    dev(DeviceKind::GpuEngine, "gpu0\u{0}graphics", Some("GPU"), 3.0),
                    dev(
                        DeviceKind::Temperature,
                        "cpu\u{0}coretemp",
                        None,
                        40.0 + cpu / 2.0,
                    ),
                    dev(DeviceKind::Fan, "nct6798:1", Some("CPU fan"), 800.0),
                    dev(DeviceKind::CpuClock, CLOCK_AVERAGE, None, 2400.0),
                    dev(DeviceKind::CpuClock, CLOCK_FASTEST, None, 4700.0),
                    dev(DeviceKind::BatteryCharge, "BAT0", Some("5B10W51867"), 84.0),
                ]
            },
            processes,
            process_totals: None,
        }
    }

    fn dev(kind: DeviceKind, device: &str, label: Option<&str>, value: f32) -> DeviceValue {
        DeviceValue {
            kind,
            device: device.into(),
            label: label.map(Into::into),
            value,
        }
    }

    #[test]
    fn devices_are_kept_one_by_one_and_downsampled() {
        let mut store = HistoryStore::open_in_memory(Retention {
            full: Duration::from_secs(120),
            downsampled: Duration::from_secs(3600),
        })
        .unwrap();
        let p = || vec![proc(1, "a", 1.0)];
        // Two minutes of one list a second; the drive at cpu / 2.
        let records: Vec<_> = (0..120)
            .map(|s| record(s * 1000, if s == 30 { 90.0 } else { 10.0 }, p()))
            .collect();
        store.record(&records).unwrap();

        let series = store.device_points(0, 120_000, 4).unwrap();
        let keys: Vec<_> = series.iter().map(|s| (s.kind, s.device.as_str())).collect();
        assert_eq!(
            keys,
            [
                (DeviceKind::DriveActive, "0 C:"),
                (DeviceKind::DriveActive, "1 E:"),
                (DeviceKind::Network, "Ethernet"),
                (DeviceKind::GpuEngine, "gpu0\u{0}graphics"),
                (DeviceKind::Temperature, "cpu\u{0}coretemp"),
                (DeviceKind::Fan, "nct6798:1"),
                (DeviceKind::CpuClock, "average"),
                (DeviceKind::CpuClock, "fastest"),
                (DeviceKind::BatteryCharge, "BAT0"),
                (DeviceKind::NetworkReceived, "Ethernet"),
                (DeviceKind::NetworkSent, "Ethernet"),
            ]
        );
        assert_eq!(series[0].label.as_deref(), Some("NVMe SSD"));
        assert_eq!(series[0].points.len(), 4);
        assert_eq!(series[0].points[1].max, 45.0, "the spike survives");
        assert_eq!(series[5].label.as_deref(), Some("CPU fan"));
        assert_eq!(series[4].points[1].max, 85.0, "the hottest moment survives");

        // After the full data is gone, the minute buckets still hold it.
        store.maintain(10 * MIN).unwrap();
        let series = store.device_points(0, 120_000, 2).unwrap();
        assert_eq!(series.len(), 11);
        assert_eq!(series[4].points[0].max, 85.0);
        assert_eq!(series[0].points.len(), 2);
        assert_eq!(series[0].points[0].max, 45.0);
        assert!((series[0].points[1].avg - 5.0).abs() < 0.01);
    }

    #[test]
    fn keeps_the_sensors_of_a_sample() {
        use crate::{BatteryReading, BatteryState, CpuClock, FanReading, SensorKind};
        let temp = |chip: &str, kind, label: &str, celsius| crate::TemperatureReading {
            chip: chip.into(),
            model: None,
            kind,
            label: label.into(),
            celsius,
            high_celsius: None,
            critical_celsius: None,
        };
        let snapshot = SystemSnapshot {
            timestamp_ms: 1000,
            cpu: crate::CpuSnapshot {
                total: 1.0,
                per_core: vec![1.0],
            },
            memory: crate::MemorySnapshot {
                used: 1,
                total: 2,
                swap_used: 0,
                swap_total: 0,
            },
            process_count: 0,
            processes: Some(Vec::new()),
            paging: None,
            drives: None,
            networks: None,
            gpus: None,
            sensors: Some(crate::SensorsSnapshot {
                temperatures: vec![
                    temp("coretemp", SensorKind::Cpu, "Core 0", 52.0),
                    temp("coretemp", SensorKind::Cpu, "Core 1", 61.0),
                    temp("acpitz", SensorKind::System, "", 28.0),
                ],
                fans: vec![FanReading {
                    id: "nct6798:1".into(),
                    label: String::new(),
                    rpm: 812,
                }],
                cpu_clock: Some(CpuClock {
                    per_core_mhz: vec![800, 4700],
                    max_mhz: None,
                }),
                batteries: vec![BatteryReading {
                    id: "BAT0".into(),
                    model: None,
                    charge_percent: 84.0,
                    state: BatteryState::Discharging,
                    power_watts: Some(7.25),
                    health_percent: Some(80.0),
                }],
                on_ac_power: Some(false),
            }),
            process_disk_all_io: false,
        };
        let values: Vec<_> = Record::of(&snapshot)
            .device_values
            .into_iter()
            .map(|d| (d.kind, d.device, d.value))
            .collect();
        assert_eq!(
            values,
            [
                // One line per chip: its hottest sensor.
                (DeviceKind::Temperature, "cpu\u{0}coretemp".into(), 61.0),
                (DeviceKind::Temperature, "system\u{0}acpitz".into(), 28.0),
                (DeviceKind::Fan, "nct6798:1".into(), 812.0),
                (DeviceKind::CpuClock, "average".into(), 2750.0),
                (DeviceKind::CpuClock, "fastest".into(), 4700.0),
                (DeviceKind::BatteryCharge, "BAT0".into(), 84.0),
                (DeviceKind::BatteryPower, "BAT0".into(), 7.25),
            ]
        );
    }

    #[test]
    fn keeps_download_and_upload_of_each_adapter_apart() {
        let snapshot = SystemSnapshot {
            timestamp_ms: 1000,
            cpu: crate::CpuSnapshot {
                total: 1.0,
                per_core: vec![1.0],
            },
            memory: crate::MemorySnapshot {
                used: 1,
                total: 2,
                swap_used: 0,
                swap_total: 0,
            },
            process_count: 0,
            processes: Some(Vec::new()),
            paging: None,
            drives: None,
            networks: Some(vec![
                crate::NetworkSnapshot {
                    name: "eth0".into(),
                    is_virtual: false,
                    received_bytes_per_sec: 3000,
                    sent_bytes_per_sec: 200,
                },
                // The same download on its way to a virtual machine.
                crate::NetworkSnapshot {
                    name: "vEthernet".into(),
                    is_virtual: true,
                    received_bytes_per_sec: 190,
                    sent_bytes_per_sec: 2900,
                },
            ]),
            gpus: None,
            sensors: None,
            process_disk_all_io: false,
        };
        let record = Record::of(&snapshot);
        let total = record.devices.unwrap();
        assert_eq!(
            (total.net_received, total.net_sent),
            (Some(3000), Some(200))
        );
        let values: Vec<_> = record
            .device_values
            .into_iter()
            .map(|d| (d.kind, d.device, d.label, d.value))
            .collect();
        let marked = || Some(VIRTUAL_ADAPTER.to_string());
        assert_eq!(
            values,
            [
                (DeviceKind::NetworkReceived, "eth0".into(), None, 3000.0),
                (DeviceKind::NetworkSent, "eth0".into(), None, 200.0),
                (
                    DeviceKind::NetworkReceived,
                    "vEthernet".into(),
                    marked(),
                    190.0
                ),
                (
                    DeviceKind::NetworkSent,
                    "vEthernet".into(),
                    marked(),
                    2900.0
                ),
            ]
        );
    }

    fn proc(pid: u32, name: &str, cpu: f32) -> ProcessRecord {
        ProcessRecord {
            pid,
            name: name.into(),
            cpu,
            memory: u64::from(pid) << 20,
            disk: 100,
            gpu: None,
            swap: None,
            net_rx: None,
            net_tx: None,
        }
    }

    #[test]
    fn processes_between_reads_minutes_then_full_lists() {
        let mut store = HistoryStore::open_in_memory(Retention {
            full: Duration::from_secs(120),
            downsampled: Duration::from_secs(3600),
        })
        .unwrap();
        let records: Vec<_> = (0..12)
            .map(|m| record(m * MIN, 10.0, vec![proc(1, "a", 5.0), proc(2, "b", 9.0)]))
            .collect();
        store.record(&records).unwrap();
        // Everything older than two minutes becomes minute summaries.
        store.maintain(12 * MIN).unwrap();

        let all = store.processes_between(0, 12 * MIN).unwrap();
        assert!(all.first().unwrap().minute);
        assert!(!all.last().unwrap().minute);
        assert!(all
            .windows(2)
            .all(|w| w[0].timestamp_ms < w[1].timestamp_ms));
        // Busiest first within a moment.
        let names: Vec<_> = all[0].processes.iter().map(|p| p.name.as_str()).collect();
        assert_eq!(names, ["b", "a"]);

        let recent = store.processes_between(11 * MIN, 12 * MIN).unwrap();
        assert_eq!(recent.len(), 1);
        assert_eq!(recent[0].timestamp_ms, 11 * MIN);
        assert!(store.processes_between(5, 5).unwrap().is_empty());
    }

    #[test]
    fn keeps_one_process_list_per_step_with_the_peaks() {
        let mut records = vec![
            record(3_000, 10.0, vec![proc(1, "a", 5.0)]),
            record(4_000, 10.0, vec![proc(1, "a", 80.0), proc(2, "b", 1.0)]),
            record(5_000, 10.0, vec![proc(1, "a", 7.0)]),
            record(6_000, 10.0, vec![proc(1, "a", 3.0)]),
        ];
        records[2].processes[0].gpu = Some(40.0);
        thin_processes(&mut records, Duration::from_secs(3));
        let kept: Vec<(u64, usize)> = records
            .iter()
            .map(|r| (r.timestamp_ms, r.processes.len()))
            .collect();
        assert_eq!(kept, [(3_000, 2), (4_000, 0), (5_000, 0), (6_000, 1)]);
        let a = &records[0].processes[0];
        // The short peak in the middle of the step is kept.
        assert_eq!(a.cpu, 80.0);
        assert_eq!(a.gpu, Some(40.0));
        assert_eq!(records[0].processes[1].name, "b");
        assert_eq!(records[3].processes[0].cpu, 3.0);
    }

    #[test]
    fn keeps_only_the_busiest_processes() {
        let list: Vec<ProcessSnapshot> = (0..100)
            .map(|i| ProcessSnapshot {
                pid: i,
                parent_pid: None,
                name: format!("p{i}"),
                exe_path: None,
                cpu_percent: if i == 7 { 50.0 } else { 0.0 },
                memory_bytes: u64::from(i),
                disk_read_bytes_per_sec: if i == 3 { 1 << 20 } else { 0 },
                disk_write_bytes_per_sec: 0,
                gpu_percent: None,
                start_time_s: 0,
                swap_bytes: Some(if i == 5 { 1 << 30 } else { 0 }),
                net_received_bytes_per_sec: None,
                net_sent_bytes_per_sec: None,
            })
            .collect();
        let kept = busiest(&list);
        let pids: Vec<u32> = kept.iter().map(|p| p.pid).collect();
        assert_eq!(pids[0], 7, "busiest CPU first");
        assert!(pids.contains(&99) && pids.contains(&90), "top memory");
        assert!(pids.contains(&3), "top disk");
        assert!(pids.contains(&5), "top swap");
        assert_eq!(
            kept.iter().find(|p| p.pid == 5).unwrap().swap,
            Some(1 << 30)
        );
        assert!(kept.len() <= 4 * TOP_PER_LIST);
        let mut unique = pids.clone();
        unique.dedup();
        assert_eq!(unique.len(), pids.len(), "each process once");
    }

    #[test]
    fn stores_swap_per_process_and_keeps_the_most_per_minute() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        let swapped = |ts: u64, swap: u64| {
            let mut p = proc(4, "browser", 0.0);
            p.swap = Some(swap);
            record(ts, 5.0, vec![p, proc(1, "idle", 1.0)])
        };
        store
            .record(&[
                swapped(10 * MIN, 100 << 20),
                swapped(10 * MIN + 1000, 300 << 20),
            ])
            .unwrap();
        let at = store
            .processes_at(10 * MIN + 1000, Duration::from_millis(100))
            .unwrap();
        let browser = at.iter().find(|p| p.pid == 4).unwrap();
        assert_eq!(browser.swap, Some(300 << 20));
        assert_eq!(at.iter().find(|p| p.pid == 1).unwrap().swap, None);

        store.maintain(12 * MIN).unwrap();
        store.conn.execute("DELETE FROM processes", []).unwrap();
        let minute = store
            .processes_at(10 * MIN + 30_000, Duration::from_millis(100))
            .unwrap();
        assert_eq!(
            minute.iter().find(|p| p.pid == 4).unwrap().swap,
            Some(300 << 20),
            "the most of the minute"
        );
    }

    #[test]
    fn stores_traffic_per_process_and_averages_it_per_minute() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        let busy = |ts: u64, rx: u64, tx: u64| {
            let mut p = proc(4, "browser", 0.0);
            p.net_rx = Some(rx);
            p.net_tx = Some(tx);
            record(ts, 5.0, vec![p, proc(1, "idle", 1.0)])
        };
        store
            .record(&[busy(10 * MIN, 1000, 100), busy(10 * MIN + 1000, 3000, 300)])
            .unwrap();
        let at = store
            .processes_at(10 * MIN + 1000, Duration::from_millis(100))
            .unwrap();
        let browser = at.iter().find(|p| p.pid == 4).unwrap();
        assert_eq!((browser.net_rx, browser.net_tx), (Some(3000), Some(300)));
        assert_eq!(at.iter().find(|p| p.pid == 1).unwrap().net_rx, None);

        let apps = store
            .app_points(
                10 * MIN,
                11 * MIN,
                1,
                &[AppMetric::NetReceived, AppMetric::NetSent],
            )
            .unwrap();
        assert_eq!(apps[0].apps[0].name, "browser");
        assert_eq!(apps[0].apps[0].values, vec![2000.0], "average of the lists");
        assert_eq!(apps[1].apps[0].values, vec![200.0]);

        store.maintain(12 * MIN).unwrap();
        store.conn.execute("DELETE FROM processes", []).unwrap();
        let minute = store
            .processes_at(10 * MIN + 30_000, Duration::from_millis(100))
            .unwrap();
        let browser = minute.iter().find(|p| p.pid == 4).unwrap();
        assert_eq!(
            (browser.net_rx, browser.net_tx),
            (Some(2000), Some(200)),
            "the minute's average"
        );
    }

    #[test]
    fn adds_the_swap_column_to_an_older_database() {
        let dir = std::env::temp_dir().join(format!("tm-history-old-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        {
            let conn = Connection::open(dir.join(DATABASE_FILE)).unwrap();
            conn.execute_batch(
                "CREATE TABLE meta (key TEXT PRIMARY KEY, value INTEGER NOT NULL);
                 CREATE TABLE processes (
                     ts INTEGER NOT NULL, pid INTEGER NOT NULL, name TEXT NOT NULL,
                     cpu REAL NOT NULL, mem INTEGER NOT NULL, disk INTEGER NOT NULL, gpu REAL);
                 INSERT INTO processes VALUES (1000, 7, 'old', 5.0, 1, 0, NULL);",
            )
            .unwrap();
        }
        // An older version's database read as is: no swap or traffic, but
        // no error.
        let reader = HistoryStore::open_read_only(&dir).unwrap();
        let old = reader.processes_at(1000, Duration::ZERO).unwrap();
        assert_eq!((old[0].name.as_str(), old[0].swap), ("old", None));
        assert_eq!(old[0].net_rx, None);
        let apps = reader
            .app_points(0, 5000, 1, &[AppMetric::NetReceived])
            .unwrap();
        assert!(apps[0].apps.is_empty());
        drop(reader);

        let mut store = HistoryStore::open(&dir, Retention::default()).unwrap();
        let mut p = proc(8, "new", 1.0);
        p.swap = Some(42);
        p.net_tx = Some(7);
        store.record(&[record(2000, 1.0, vec![p])]).unwrap();
        let new = store.processes_at(2000, Duration::ZERO).unwrap();
        assert_eq!(new[0].swap, Some(42));
        assert_eq!(new[0].net_tx, Some(7));
        assert_eq!(
            store.processes_at(1000, Duration::ZERO).unwrap()[0].swap,
            None
        );
        drop(store);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn records_queries_and_downsamples_with_peaks() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        // Two minutes at 100 ms, process lists every second, one spike.
        let mut records = Vec::new();
        for i in 0..1200u64 {
            let ts = 10 * MIN + i * 100;
            let cpu = if i == 600 { 99.0 } else { 10.0 };
            let procs = if i % 10 == 0 {
                vec![proc(1, "idle", 1.0), proc(2, "build", 40.0)][..if i < 600 { 2 } else { 1 }]
                    .to_vec()
            } else {
                Vec::new()
            };
            records.push(record(ts, cpu, procs));
        }
        store.record(&records).unwrap();

        let points = store.points(10 * MIN, 12 * MIN, 2).unwrap();
        assert_eq!(points.len(), 2);
        assert_eq!(points[1].cpu_max, 99.0, "the spike survives");
        assert!((points[0].cpu_avg - 10.0).abs() < 0.01);
        assert_eq!(points[0].disk_avg, Some(1500));
        assert_eq!(points[0].net_max, Some(15));

        let at = store
            .processes_at(10 * MIN + 30_000, Duration::from_millis(1500))
            .unwrap();
        assert_eq!(at[0].name, "build");

        store.maintain(12 * MIN + 1).unwrap();
        let rows: i64 = store
            .conn
            .query_row("SELECT COUNT(*) FROM samples_min", [], |r| r.get(0))
            .unwrap();
        assert_eq!(rows, 2, "one bucket per minute");
        let (avg, max): (f64, f64) = store
            .conn
            .query_row(
                "SELECT cpu_avg, cpu_max FROM samples_min WHERE ts = ?1",
                [i64_of(11 * MIN)],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert!(avg < 11.0 && max == 99.0);

        // Per-minute processes: average over all lists of the minute.
        let minute = store
            .processes_at(10 * MIN + 30_000, Duration::ZERO)
            .unwrap();
        let build = minute.iter().find(|p| p.name == "build").unwrap();
        assert!((build.cpu - 40.0).abs() < 0.01, "{}", build.cpu);
        let minute = store
            .processes_at(11 * MIN + 30_000, Duration::ZERO)
            .unwrap();
        assert!(minute.iter().all(|p| p.name != "build"), "ended, not kept");

        // Running maintenance again doesn't duplicate buckets.
        store.maintain(12 * MIN + 2).unwrap();
        let rows: i64 = store
            .conn
            .query_row("SELECT COUNT(*) FROM processes_min", [], |r| r.get(0))
            .unwrap();
        assert_eq!(rows, 3, "idle in two buckets, build in one");
        assert_eq!(store.oldest_ms().unwrap(), Some(10 * MIN));
    }

    #[test]
    fn app_points_add_up_an_apps_processes_per_span() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        // Two minutes, a process list every 3 s; "Code" runs as two
        // processes (one spelled differently), "build" only in the first
        // minute.
        let mut records = Vec::new();
        for i in 0..40u64 {
            let ts = 10 * MIN + i * 3000;
            let mut procs = vec![proc(1, "Code", 10.0), proc(2, "code", 5.0)];
            if i < 20 {
                procs.push(proc(3, "build", 60.0));
            }
            records.push(record(ts, 80.0, procs));
        }
        store.record(&records).unwrap();

        let [points, memory]: [AppPoints; 2] = store
            .app_points(10 * MIN, 12 * MIN, 2, &[AppMetric::Cpu, AppMetric::Memory])
            .unwrap()
            .try_into()
            .unwrap();
        assert_eq!(points.timestamps_ms, vec![10 * MIN, 11 * MIN]);
        let names: Vec<&str> = points.apps.iter().map(|a| a.name.as_str()).collect();
        assert_eq!(names, ["build", "Code"], "busiest first, one entry per app");
        assert_eq!(points.apps[0].values, vec![60.0, 0.0]);
        assert_eq!(points.apps[1].values, vec![15.0, 15.0]);
        assert_eq!(points.rest, vec![0.0, 0.0]);

        // Memory in bytes, per span the sum of the app's processes.
        let code = memory.apps.iter().find(|a| a.name == "Code").unwrap();
        assert_eq!(code.values[0], ((1u64 << 20) + (2u64 << 20)) as f32);

        // Downsampled minutes give the same averages.
        store.maintain(12 * MIN + 1).unwrap();
        store.conn.execute("DELETE FROM processes", []).unwrap();
        let minutes = store
            .app_points(10 * MIN, 12 * MIN, 2, &[AppMetric::Cpu])
            .unwrap()
            .remove(0);
        let build = minutes.apps.iter().find(|a| a.name == "build").unwrap();
        assert!((build.values[0] - 60.0).abs() < 0.01, "{:?}", build.values);
        let code = minutes
            .apps
            .iter()
            .find(|a| a.name.eq_ignore_ascii_case("code"))
            .unwrap();
        assert!((code.values[1] - 15.0).abs() < 0.01, "{:?}", code.values);
    }

    /// Only the busiest processes are stored one by one; the others must
    /// still count, as "Other", or the stacked apps stay well below the
    /// total that the live view (which has every process) shows.
    #[test]
    fn app_points_count_the_processes_left_out_as_rest() {
        const MB: u64 = 1 << 20;
        let snapshot = |ts: u64| SystemSnapshot {
            timestamp_ms: ts,
            cpu: crate::CpuSnapshot {
                total: 50.0,
                per_core: vec![50.0],
            },
            memory: crate::MemorySnapshot {
                used: 8 << 30,
                total: 16 << 30,
                swap_used: 0,
                swap_total: 0,
            },
            process_count: 80,
            // 80 processes, far more than are stored one by one.
            processes: Some(
                (1..=80u32)
                    .map(|pid| ProcessSnapshot {
                        pid,
                        parent_pid: None,
                        name: format!("app{}", pid % 20),
                        exe_path: None,
                        cpu_percent: 0.5,
                        memory_bytes: u64::from(pid) * MB,
                        disk_read_bytes_per_sec: 100,
                        disk_write_bytes_per_sec: 0,
                        gpu_percent: None,
                        start_time_s: 0,
                        swap_bytes: None,
                        net_received_bytes_per_sec: None,
                        net_sent_bytes_per_sec: None,
                    })
                    .collect(),
            ),
            paging: None,
            drives: None,
            networks: None,
            gpus: None,
            sensors: None,
            process_disk_all_io: false,
        };
        let all_memory = (1..=80u64).sum::<u64>() * MB;
        let mut records: Vec<Record> = (0..40u64)
            .map(|i| Record::of(&snapshot(10 * MIN + i * 1000)))
            .collect();
        assert!(records[0].processes.len() < 80);
        thin_processes(&mut records, PROCESS_STEP);
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        store.record(&records).unwrap();

        let check = |store: &HistoryStore| {
            let [memory, cpu]: [AppPoints; 2] = store
                .app_points(10 * MIN, 11 * MIN, 1, &[AppMetric::Memory, AppMetric::Cpu])
                .unwrap()
                .try_into()
                .unwrap();
            let sum = |p: &AppPoints| p.rest[0] + p.apps.iter().map(|a| a.values[0]).sum::<f32>();
            assert!(memory.rest[0] > 0.0);
            let off = (sum(&memory) - all_memory as f32).abs() / all_memory as f32;
            assert!(off < 0.001, "{} of {all_memory}", sum(&memory));
            assert!((sum(&cpu) - 40.0).abs() < 0.01, "{}", sum(&cpu));
        };
        check(&store);

        // The same from the minute kept after downsampling.
        store.maintain(11 * MIN + 1).unwrap();
        store
            .conn
            .execute_batch("DELETE FROM processes; DELETE FROM process_rest;")
            .unwrap();
        check(&store);
    }

    #[test]
    fn app_points_keep_the_busiest_and_merge_by_span() {
        let series = |name: &str, values: &[f32]| AppSeries {
            name: name.into(),
            values: values.to_vec(),
        };
        let mut points = AppPoints {
            timestamps_ms: vec![0, 10],
            apps: vec![
                series("a", &[5.0, 5.0]),
                series("b", &[3.0, 1.0]),
                series("c", &[1.0, 2.0]),
            ],
            rest: vec![0.0, 0.0],
        };
        points.keep_top(1);
        assert_eq!(points.apps.len(), 1);
        assert_eq!(points.rest, vec![4.0, 3.0]);

        let service = AppPoints {
            timestamps_ms: vec![10, 20],
            apps: vec![series("A", &[9.0, 9.0]), series("d", &[0.0, 1.0])],
            rest: vec![0.0, 0.5],
        };
        let merged = points.merge(service);
        assert_eq!(merged.timestamps_ms, vec![0, 10, 20]);
        let a = merged.apps.iter().find(|a| a.name == "a").unwrap();
        assert_eq!(a.values, vec![5.0, 5.0, 9.0], "own span wins, same app");
        assert_eq!(merged.rest, vec![4.0, 3.0, 0.5]);
        assert_eq!(merged.apps[0].name, "a");
    }

    /// Measures [`HistoryStore::app_points`] on a full default history:
    /// one hour of process lists every 3 s and seven days of minutes, 30
    /// processes each. Run with `cargo test -p tm-core --release --
    /// --ignored --nocapture app_points_timing`.
    #[test]
    #[ignore]
    fn app_points_timing() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        let now = 8 * 24 * 60 * MIN;
        let names: Vec<String> = (0..60).map(|i| format!("app{i}")).collect();
        let list = |k: u64| -> Vec<ProcessRecord> {
            (0..30u32)
                .map(|j| {
                    let pid = 100 + (j + k as u32 % 7) % 60;
                    proc(pid, &names[pid as usize % 60], (j % 9) as f32)
                })
                .collect()
        };
        // Seven days of minutes, written directly into the bucket table.
        let tx = store.conn.transaction().unwrap();
        {
            let mut insert = tx
                .prepare(
                    "INSERT INTO processes_min (ts, pid, name, cpu, mem, disk, gpu, swap)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, NULL, NULL)",
                )
                .unwrap();
            for m in 0..7 * 24 * 60u64 {
                let ts = now - 3_600_000 - (m + 1) * MIN;
                for p in list(m) {
                    insert
                        .execute(params![
                            i64_of(ts),
                            p.pid,
                            p.name,
                            p.cpu,
                            i64_of(p.memory),
                            i64_of(p.disk)
                        ])
                        .unwrap();
                }
            }
        }
        tx.commit().unwrap();
        let records: Vec<Record> = (0..1200u64)
            .map(|i| record(now - 3_600_000 + i * 3000, 50.0, list(i)))
            .collect();
        store.record(&records).unwrap();

        for (label, range) in [
            ("1 h", 3_600_000u64),
            ("24 h", 24 * 3_600_000),
            ("7 days", 7 * 24 * 3_600_000),
        ] {
            let start = Instant::now();
            let all = [
                AppMetric::Cpu,
                AppMetric::Memory,
                AppMetric::Disk,
                AppMetric::Gpu,
            ];
            let points = store.app_points(now - range, now, 720, &all).unwrap();
            let points = &points[0];
            let elapsed = start.elapsed();
            println!(
                "app_points {label}, four metrics: {elapsed:?} for {} spans, {} apps",
                points.timestamps_ms.len(),
                points.apps.len()
            );
        }
    }

    #[test]
    fn uses_buckets_once_full_resolution_is_gone() {
        let retention = Retention {
            full: Duration::from_secs(60),
            downsampled: Duration::from_secs(3600),
        };
        let mut store = HistoryStore::open_in_memory(retention).unwrap();
        let records: Vec<Record> = (0..300u64)
            .map(|i| record(i * 1000, if i == 30 { 90.0 } else { 20.0 }, Vec::new()))
            .collect();
        store.record(&records).unwrap();
        store.maintain(5 * MIN).unwrap();

        let full: i64 = store
            .conn
            .query_row("SELECT COUNT(*) FROM samples", [], |r| r.get(0))
            .unwrap();
        assert_eq!(full, 60, "only the last minute at full resolution");
        let points = store.points(0, 5 * MIN, 5).unwrap();
        assert_eq!(points.len(), 5);
        assert_eq!(points[0].cpu_max, 90.0, "from the buckets, with the peak");

        // Beyond the downsampled retention everything goes.
        store.maintain(5 * MIN + 3_600_000).unwrap();
        assert!(store.points(0, 5 * MIN, 5).unwrap().is_empty());
    }

    /// The clock once jumped far ahead (a wrong RTC, a VM resumed with a stale
    /// time) and was corrected: the minutes recorded after the correction
    /// must still be downsampled, or the long history stays empty until the
    /// clock catches up with the wrong time.
    #[test]
    fn keeps_downsampling_after_the_clock_jumped_ahead_and_back() {
        let retention = Retention {
            full: Duration::from_secs(600),
            downsampled: Duration::from_secs(7 * 24 * 3600),
        };
        let mut store = HistoryStore::open_in_memory(retention).unwrap();
        let year = 365 * 24 * 60 * MIN;
        store
            .record(&[record(year, 10.0, vec![proc(1, "a", 1.0)])])
            .unwrap();
        store.maintain(year + MIN).unwrap();

        // Corrected: ten minutes recorded at the real time.
        let records: Vec<Record> = (0..600u64)
            .map(|s| record(s * 1000, 30.0, vec![proc(1, "a", 5.0)]))
            .collect();
        store.record(&records).unwrap();
        store.maintain(10 * MIN).unwrap();
        // Later the full resolution is gone; the minutes must remain.
        store.maintain(30 * MIN).unwrap();
        let points = store.points(0, 10 * MIN, 10).unwrap();
        assert_eq!(points.len(), 10, "minute buckets after the correction");
        assert_eq!(points[0].cpu_max, 30.0);
        assert!(!store
            .processes_at(5 * MIN, Duration::ZERO)
            .unwrap()
            .is_empty());
    }

    /// The clock went back a few minutes (e.g. an NTP correction) after
    /// those minutes were downsampled: downsampling them again neither loses
    /// the new samples nor stores a process or device twice.
    #[test]
    fn downsamples_minutes_again_without_duplicates_after_the_clock_went_back() {
        let retention = Retention {
            full: Duration::from_secs(3600),
            downsampled: Duration::from_secs(7 * 24 * 3600),
        };
        let mut store = HistoryStore::open_in_memory(retention).unwrap();
        let first: Vec<Record> = (0..600u64)
            .map(|s| record(s * 1000, 10.0, vec![proc(1, "a", 5.0)]))
            .collect();
        store.record(&first).unwrap();
        store.maintain(10 * MIN).unwrap();
        // Back by five minutes; the repeated minutes get new samples.
        let again = |range: std::ops::Range<u64>| -> Vec<Record> {
            range
                .map(|s| record(s * 1000 + 500, 90.0, vec![proc(1, "a", 5.0)]))
                .collect()
        };
        store.record(&again(300..480)).unwrap();
        store.maintain(8 * MIN).unwrap();
        store.record(&again(480..600)).unwrap();
        store.maintain(11 * MIN).unwrap();

        let count = |sql: &str| -> i64 { store.conn.query_row(sql, [], |r| r.get(0)).unwrap() };
        assert_eq!(
            count("SELECT COUNT(*) FROM processes_min WHERE ts = 360000"),
            1,
            "a process once per minute"
        );
        assert_eq!(
            count("SELECT COUNT(*) FROM device_min WHERE ts = 360000 AND device = 'Ethernet' AND kind = 8"),
            1,
            "a device once per minute"
        );
        store.maintain(2 * 60 * MIN).unwrap();
        let points = store.points(0, 10 * MIN, 10).unwrap();
        assert_eq!(points.len(), 10);
        assert_eq!(
            points[6].cpu_max, 90.0,
            "the samples after the change count"
        );
    }

    /// A damaged file (power loss, a disk error) must not stop recording for
    /// good: it is set aside for inspection and a new history starts.
    #[test]
    fn sets_a_damaged_database_aside_and_starts_anew() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(DATABASE_FILE);
        std::fs::write(&path, vec![0x5a; 64 * 1024]).unwrap();
        let mut store = HistoryStore::open(dir.path(), Retention::default()).unwrap();
        store.record(&[record(1000, 10.0, Vec::new())]).unwrap();
        assert_eq!(store.points(0, 2000, 1).unwrap().len(), 1);
        let aside: Vec<_> = std::fs::read_dir(dir.path())
            .unwrap()
            .filter_map(|e| e.ok())
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| n.starts_with("history.sqlite3.damaged"))
            .collect();
        assert_eq!(aside.len(), 1, "the damaged file is kept: {aside:?}");
    }

    /// An unreadable folder is an error, not a reason to move anything.
    #[test]
    fn a_missing_folder_is_an_error() {
        let dir = tempfile::tempdir().unwrap();
        let missing = dir.path().join("does-not-exist");
        assert!(HistoryStore::open(&missing, Retention::default()).is_err());
        assert!(!missing.exists());
    }

    #[test]
    fn stores_events_and_clears() {
        let mut store = HistoryStore::open_in_memory(Retention::default()).unwrap();
        let event = StoredEvent {
            timestamp_ms: 5000,
            kind: "cpuSpike".into(),
            process: Some("ffmpeg".into()),
            pid: Some(7),
            percent: Some(97.0),
            detail: None,
        };
        store.record_events(std::slice::from_ref(&event)).unwrap();
        assert_eq!(store.events(0, 10_000).unwrap(), vec![event]);
        assert!(store.events(6000, 10_000).unwrap().is_empty());
        store.clear().unwrap();
        assert!(store.events(0, 10_000).unwrap().is_empty());
    }

    #[test]
    fn flush_writes_what_is_buffered() {
        let dir = tempfile::tempdir().unwrap();
        let store = HistoryStore::open(dir.path(), Retention::default()).unwrap();
        let reader = HistoryStore::open(dir.path(), Retention::default()).unwrap();
        let recorder = HistoryRecorder::start(store).unwrap();
        let now = crate::collector::now_ms();
        assert!(recorder.record(record(now, 10.0, vec![])));
        recorder.flush();
        let points = reader.points(now - 1000, now + 1000, 10).unwrap();
        assert!(
            !points.is_empty(),
            "written without waiting for the interval"
        );
    }

    #[test]
    fn recorder_writes_in_the_background() {
        let dir = std::env::temp_dir().join(format!("tm-history-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let store = HistoryStore::open(&dir, Retention::default()).unwrap();
        let recorder = HistoryRecorder::start(store).unwrap();
        let now = crate::collector::now_ms();
        assert!(recorder.record(record(now, 50.0, vec![proc(1, "a", 5.0)])));
        drop(recorder); // flushes and waits
        let store = HistoryStore::open(&dir, Retention::default()).unwrap();
        let points = store.points(now - 1, now + 1, 1).unwrap();
        assert_eq!(points.len(), 1);
        assert!(store.size_bytes() > 0);
        drop(store);
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Calibrates [`estimate_bytes`]: fills a real database with a typical
    /// load and compares.
    #[test]
    fn estimate_matches_a_real_database() {
        let dir = std::env::temp_dir().join(format!("tm-estimate-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let retention = Retention {
            full: Duration::from_secs(600),
            downsampled: Duration::from_secs(600),
        };
        let mut store = HistoryStore::open(&dir, retention).unwrap();
        // 10 minutes at 100 ms, process lists every second with ~45 kept.
        for chunk in 0..60u64 {
            let records: Vec<Record> = (0..100u64)
                .map(|i| {
                    let n = chunk * 100 + i;
                    let procs = if n % 10 == 0 {
                        (0..45u32)
                            .map(|p| proc(p, &format!("process-{p}.exe"), (n % 7) as f32))
                            .collect()
                    } else {
                        Vec::new()
                    };
                    record(n * 100, (n % 100) as f32, procs)
                })
                .collect();
            store.record(&records).unwrap();
        }
        store.maintain(10 * MIN + 1).unwrap();
        store
            .conn
            .execute_batch("PRAGMA wal_checkpoint(TRUNCATE);")
            .unwrap();
        let actual = store.size_bytes() as f64;
        let estimate = estimate_bytes(
            retention,
            Duration::from_millis(100),
            Duration::from_secs(1),
        ) as f64;
        drop(store);
        let _ = std::fs::remove_dir_all(&dir);
        let ratio = estimate / actual;
        assert!(
            (0.7..=1.3).contains(&ratio),
            "estimate {estimate} vs actual {actual} (ratio {ratio:.2})"
        );
    }

    /// Calibrates the downsampled part of [`estimate_bytes`]: a day of
    /// buckets with a varied process list.
    #[test]
    fn estimate_matches_downsampled_data() {
        let dir = std::env::temp_dir().join(format!("tm-estimate-min-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let day = 24 * 60 * MIN;
        let retention = Retention {
            full: Duration::ZERO,
            downsampled: Duration::from_millis(day),
        };
        let mut store = HistoryStore::open(&dir, retention).unwrap();
        for hour in 0..24u64 {
            let records: Vec<Record> = (0..3600u64)
                .map(|i| {
                    let n = hour * 3600 + i;
                    let procs = if n % 10 == 0 {
                        (0..80u32)
                            .map(|p| ProcessRecord {
                                pid: p,
                                name: format!("process-{p}.exe"),
                                cpu: ((n / 10 + u64::from(p)) % 80) as f32,
                                memory: u64::from(p) << 24,
                                disk: (u64::from(p * 7) + n) % 80 * 1000,
                                gpu: None,
                                swap: Some(u64::from(p) << 20),
                                net_rx: None,
                                net_tx: None,
                            })
                            .collect()
                    } else {
                        Vec::new()
                    };
                    record(n * 1000, (n % 100) as f32, procs)
                })
                .collect();
            store.record(&records).unwrap();
            store.maintain((hour + 1) * 60 * MIN).unwrap();
        }
        store.maintain(day).unwrap();
        store
            .conn
            .execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);")
            .unwrap();
        let per_bucket: f64 = store
            .conn
            .query_row(
                "SELECT CAST((SELECT COUNT(*) FROM processes_min) AS REAL) / COUNT(*) FROM samples_min",
                [],
                |r| r.get(0),
            )
            .unwrap();
        let actual = store.size_bytes() as f64;
        let estimate =
            estimate_bytes(retention, Duration::from_secs(1), Duration::from_secs(10)) as f64;
        drop(store);
        let _ = std::fs::remove_dir_all(&dir);
        let ratio = estimate / actual;
        assert!(
            (0.7..=1.3).contains(&ratio),
            "estimate {estimate} vs actual {actual} (ratio {ratio:.2})"
        );
        assert!(
            (PROCESSES_PER_BUCKET - per_bucket).abs() < 3.0,
            "{per_bucket} processes per bucket"
        );
    }

    #[test]
    fn default_estimate_is_a_few_dozen_megabytes_at_most() {
        let bytes = estimate_bytes(
            Retention::default(),
            Duration::from_millis(100),
            Duration::from_secs(1),
        );
        assert!(bytes > 1 << 20 && bytes < 100 << 20, "{bytes}");
    }
}
