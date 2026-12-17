//! Local history on disk (see `tm_core::history_store`).

use std::sync::{Arc, Mutex, RwLock};
use std::time::Duration;

use tm_core::file_watch::Activity;
use tm_core::history_store::{estimate_bytes, StoredEvent};
use tm_core::{HistoryRecorder, HistoryStore, Record, Retention, SystemSnapshot};

use super::monitor::sample_interval_ms;

/// The open history, if any. The collector only clones the `Arc` under the
/// lock, so a slow call here never holds up sampling.
static RECORDER: RwLock<Option<Arc<HistoryRecorder>>> = RwLock::new(None);

fn recorder() -> Option<Arc<HistoryRecorder>> {
    RECORDER.read().ok()?.clone()
}

fn retention(full_seconds: u32, downsampled_seconds: u32) -> Retention {
    Retention {
        full: Duration::from_secs(full_seconds.into()),
        downsampled: Duration::from_secs(downsampled_seconds.into()),
    }
}

/// Opens (or creates) the history database in `directory` and starts
/// recording every sample. Replaces a history opened before.
pub fn open_history(
    directory: String,
    full_seconds: u32,
    downsampled_seconds: u32,
) -> anyhow::Result<()> {
    let dir = std::path::PathBuf::from(directory);
    std::fs::create_dir_all(&dir)?;
    let retention = retention(full_seconds, downsampled_seconds);
    let store = HistoryStore::open(&dir, retention)?;
    let reader = HistoryStore::open(&dir, retention)?;
    super::storage::open_storage_history(&dir);
    let recorder = Arc::new(HistoryRecorder::start(store)?);
    if let Ok(mut slot) = RECORDER.write() {
        *slot = Some(recorder);
    }
    if let Ok(mut slot) = READER.lock() {
        *slot = Some(reader);
    }
    Ok(())
}

/// Changes how long history is kept; older data goes within a minute.
pub fn set_history_retention(full_seconds: u32, downsampled_seconds: u32) {
    if let Some(r) = recorder() {
        r.set_retention(retention(full_seconds, downsampled_seconds));
    }
}

/// Space the history takes on disk now, in bytes (0 if none is open).
pub fn history_size_bytes() -> u64 {
    recorder().map_or(0, |r| r.size_bytes())
}

/// Expected space for a retention at the current sampling interval, in bytes.
#[flutter_rust_bridge::frb(sync)]
pub fn estimate_history_bytes(full_seconds: u32, downsampled_seconds: u32) -> u64 {
    estimate_bytes(
        retention(full_seconds, downsampled_seconds),
        Duration::from_millis(sample_interval_ms().into()),
        tm_core::DEFAULT_PROCESS_INTERVAL,
    )
}

/// Deletes all stored history.
pub fn clear_history() {
    if let Some(r) = recorder() {
        r.clear();
    }
    super::storage::clear_storage_history();
}

/// A notable moment detected by the UI, to be kept with the history.
pub struct HistoryEvent {
    pub timestamp_ms: i64,
    /// Stable name of the kind, e.g. `cpuSpike`.
    pub kind: String,
    pub process: Option<String>,
    pub pid: Option<u32>,
    pub percent: Option<f32>,
    pub detail: Option<String>,
}

pub fn record_history_events(events: Vec<HistoryEvent>) {
    if let Some(r) = recorder() {
        r.record_events(
            events
                .into_iter()
                .map(|e| StoredEvent {
                    timestamp_ms: u64::try_from(e.timestamp_ms).unwrap_or(0),
                    kind: e.kind,
                    process: e.process,
                    pid: e.pid,
                    percent: e.percent,
                    detail: e.detail,
                })
                .collect(),
        );
    }
}

/// Hands a sample to the history writer, if one is open; never blocks.
pub(crate) fn record_sample(snapshot: &SystemSnapshot) {
    if let Some(r) = recorder() {
        r.record(Record::of(snapshot));
        super::storage::record_volume_space();
        super::storage::note_load(snapshot.cpu.total);
    }
}

/// Writes what is buffered and closes the history (e.g. before its files
/// are moved or deleted). Recording stops until it is opened again.
pub fn close_history() {
    super::storage::close_storage_history();
    if let Ok(mut reader) = READER.lock() {
        *reader = None;
    }
    let Some(mut recorder) = RECORDER.write().ok().and_then(|mut slot| slot.take()) else {
        return;
    };
    // The collector holds a reference only while handing over a sample;
    // once ours is the last, dropping it flushes and waits for the writer.
    for _ in 0..200 {
        match Arc::try_unwrap(recorder) {
            Ok(last) => return drop(last),
            Err(shared) => recorder = shared,
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}
/// A second connection for reading, so queries never wait behind the
/// writer's queue.
static READER: Mutex<Option<HistoryStore>> = Mutex::new(None);

fn with_reader<T>(f: impl FnOnce(&HistoryStore) -> anyhow::Result<T>) -> anyhow::Result<T> {
    // The writer keeps the newest records for a while; read them too.
    if let Some(r) = recorder() {
        r.flush();
    }
    let reader = READER
        .lock()
        .map_err(|_| anyhow::anyhow!("history reader unavailable"))?;
    match reader.as_ref() {
        Some(store) => f(store),
        None => Err(anyhow::anyhow!("no history open")),
    }
}

/// The background service's history, read-only; opened on first use and
/// kept, as the service may be installed while the app runs.
static AGENT_READER: Mutex<Option<HistoryStore>> = Mutex::new(None);

/// Runs `f` on the service's history, if there is one.
fn with_agent<T>(f: impl FnOnce(&HistoryStore) -> Option<T>) -> Option<T> {
    let mut slot = AGENT_READER.lock().ok()?;
    if slot.is_none() {
        let dir = tm_core::agent::history_dir(&tm_core::agent::data_dir());
        *slot = HistoryStore::open_read_only(&dir).ok();
    }
    let result = f(slot.as_ref()?);
    if result.is_none() {
        // Uninstalled meanwhile, or not readable: try afresh next time.
        *slot = None;
    }
    result
}

/// Closes the service's history, e.g. before it is uninstalled.
pub(crate) fn close_agent_history() {
    if let Ok(mut slot) = AGENT_READER.lock() {
        *slot = None;
    }
}

fn u64_of(v: i64) -> u64 {
    u64::try_from(v).unwrap_or(0)
}

fn i64_of(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

/// System totals over a span: average and peak.
pub struct HistoryPointSample {
    /// Start of the span.
    pub timestamp_ms: i64,
    pub cpu_avg: f32,
    pub cpu_max: f32,
    pub memory_used_avg: i64,
    pub memory_used_max: i64,
    pub memory_total: i64,
    /// Most swap / page file in use during the span.
    pub swap_used_max: i64,
    pub page_out_avg: Option<i64>,
    pub page_out_max: Option<i64>,
    pub disk_active_avg: Option<f32>,
    pub disk_active_max: Option<f32>,
    /// Read + write over all drives.
    pub disk_avg: Option<i64>,
    pub disk_max: Option<i64>,
    /// Received + sent over all adapters.
    pub net_avg: Option<i64>,
    pub net_max: Option<i64>,
    pub gpu_avg: Option<f32>,
    pub gpu_max: Option<f32>,
}

/// A process as stored in the history.
pub struct HistoryProcess {
    pub pid: u32,
    pub name: String,
    pub cpu: f32,
    pub memory: i64,
    /// Read + write bytes per second.
    pub disk: i64,
    pub gpu: Option<f32>,
    /// Bytes not in RAM; `None` where unknown.
    pub swap: Option<i64>,
    /// Network bytes received and sent per second; `None` where unknown.
    pub net_received: Option<i64>,
    pub net_sent: Option<i64>,
}

/// System totals between `from_ms` and `to_ms` in at most `max_points` spans.
pub fn history_points(
    from_ms: i64,
    to_ms: i64,
    max_points: u32,
) -> anyhow::Result<Vec<HistoryPointSample>> {
    let points = stored_points(u64_of(from_ms), u64_of(to_ms), max_points)?;
    let opt = |v: Option<u64>| v.map(i64_of);
    Ok(points
        .into_iter()
        .map(|p| HistoryPointSample {
            timestamp_ms: i64_of(p.timestamp_ms),
            cpu_avg: p.cpu_avg,
            cpu_max: p.cpu_max,
            memory_used_avg: i64_of(p.memory_used_avg),
            memory_used_max: i64_of(p.memory_used_max),
            memory_total: i64_of(p.memory_total),
            swap_used_max: i64_of(p.swap_used_max),
            page_out_avg: opt(p.page_out_avg),
            page_out_max: opt(p.page_out_max),
            disk_active_avg: p.disk_active_avg,
            disk_active_max: p.disk_active_max,
            disk_avg: opt(p.disk_avg),
            disk_max: opt(p.disk_max),
            net_avg: opt(p.net_avg),
            net_max: opt(p.net_max),
            gpu_avg: p.gpu_avg,
            gpu_max: p.gpu_max,
        })
        .collect())
}

/// System totals of the app's and the background service's history,
/// merged, oldest first.
pub(crate) fn stored_points(
    from: u64,
    to: u64,
    max_points: u32,
) -> anyhow::Result<Vec<tm_core::history_store::HistoryPoint>> {
    let own = with_reader(|store| Ok(store.points(from, to, max_points)?));
    // Where the app wasn't running, the background service may have
    // recorded. Both use the same spans, so they merge by start time.
    let service = with_agent(|store| store.points(from, to, max_points).ok());
    let mut points = match (own, service) {
        (Ok(own), None) => own,
        (Ok(mut own), Some(service)) => {
            let have: std::collections::HashSet<u64> = own.iter().map(|p| p.timestamp_ms).collect();
            own.extend(
                service
                    .into_iter()
                    .filter(|p| !have.contains(&p.timestamp_ms)),
            );
            own
        }
        (Err(_), Some(service)) => service,
        (Err(e), None) => return Err(e),
    };
    points.sort_by_key(|p| p.timestamp_ms);
    Ok(points)
}

/// Every stored process list of the app's and the background service's
/// history between `from` and `to`, merged, oldest first.
pub(crate) fn stored_processes_between(
    from: u64,
    to: u64,
) -> anyhow::Result<Vec<tm_core::history_store::ProcessesAt>> {
    let own = with_reader(|store| Ok(store.processes_between(from, to)?));
    let service = with_agent(|store| store.processes_between(from, to).ok());
    let mut moments = match (own, service) {
        (Ok(own), None) => own,
        (Ok(mut own), Some(service)) => {
            let have: std::collections::HashSet<u64> = own.iter().map(|m| m.timestamp_ms).collect();
            own.extend(
                service
                    .into_iter()
                    .filter(|m| !have.contains(&m.timestamp_ms)),
            );
            own
        }
        (Err(_), Some(service)) => service,
        (Err(e), None) => return Err(e),
    };
    moments.sort_by_key(|m| m.timestamp_ms);
    Ok(moments)
}

/// One drive, adapter or GPU engine type over time.
pub struct HistoryDeviceSeries {
    /// 0: a drive's active time (0–100); 1: an adapter's received + sent
    /// bytes per second (older history); 2: a GPU engine type's usage
    /// (0–100); 8 and 9: an adapter's received and sent bytes per second
    /// (see `DeviceKind` in `tm_core::history_store` for the others).
    pub kind: u8,
    /// The drive's or adapter's name; for a GPU engine, the GPU's id, a NUL
    /// and the engine type.
    pub device: String,
    /// A drive's model, a GPU's name.
    pub label: Option<String>,
    pub timestamps_ms: Vec<i64>,
    pub avg: Vec<f32>,
    pub max: Vec<f32>,
}

/// Each device's values between `from_ms` and `to_ms`, in the spans of
/// [`history_points`].
pub fn history_device_points(
    from_ms: i64,
    to_ms: i64,
    max_points: u32,
) -> anyhow::Result<Vec<HistoryDeviceSeries>> {
    use std::collections::BTreeMap;
    let (from, to) = (u64_of(from_ms), u64_of(to_ms));
    let own = with_reader(|store| Ok(store.device_points(from, to, max_points)?));
    let service = with_agent(|store| store.device_points(from, to, max_points).ok());
    let all = match (own, service) {
        (Ok(own), None) => own,
        (Ok(mut own), Some(service)) => {
            own.extend(service);
            own
        }
        (Err(_), Some(service)) => service,
        (Err(e), None) => return Err(e),
    };
    // Merge the app's and the service's series of a device by span start.
    let mut merged: BTreeMap<(u8, String), MergedDevice> = BTreeMap::new();
    for s in all {
        let entry = merged
            .entry((s.kind as u8, s.device))
            .or_insert_with(|| (None, BTreeMap::new()));
        if entry.0.is_none() {
            entry.0 = s.label;
        }
        for p in s.points {
            entry.1.entry(p.timestamp_ms).or_insert((p.avg, p.max));
        }
    }
    Ok(merged
        .into_iter()
        .map(|((kind, device), (label, points))| HistoryDeviceSeries {
            kind,
            device,
            label,
            timestamps_ms: points.keys().map(|&t| i64_of(t)).collect(),
            avg: points.values().map(|v| v.0).collect(),
            max: points.values().map(|v| v.1).collect(),
        })
        .collect())
}

/// A device's label and its (average, peak) per span start.
type MergedDevice = (Option<String>, std::collections::BTreeMap<u64, (f32, f32)>);

/// The processes stored for the moment closest to `timestamp_ms` (within
/// `tolerance_ms`, else the minute summary), busiest by CPU first.
pub fn history_processes_at(
    timestamp_ms: i64,
    tolerance_ms: u32,
) -> anyhow::Result<Vec<HistoryProcess>> {
    let (ts, tolerance) = (
        u64_of(timestamp_ms),
        Duration::from_millis(tolerance_ms.into()),
    );
    let own = with_reader(|store| Ok(store.processes_at(ts, tolerance)?));
    let list = match own {
        Ok(list) if !list.is_empty() => list,
        own => match with_agent(|store| store.processes_at(ts, tolerance).ok()) {
            Some(list) => list,
            None => own?,
        },
    };
    Ok(list
        .into_iter()
        .map(|p| HistoryProcess {
            pid: p.pid,
            name: p.name,
            cpu: p.cpu,
            memory: i64_of(p.memory),
            disk: i64_of(p.disk),
            gpu: p.gpu,
            swap: p.swap.map(i64_of),
            net_received: p.net_rx.map(i64_of),
            net_sent: p.net_tx.map(i64_of),
        })
        .collect())
}

/// What the apps used over a window, span by span (see
/// `HistoryStore::app_points`).
pub struct HistoryAppPoints {
    /// Start of each span with stored processes, oldest first.
    pub timestamps_ms: Vec<i64>,
    /// The busiest apps over the window, busiest first.
    pub apps: Vec<HistoryAppSeries>,
    /// All other stored apps, added up per span.
    pub rest: Vec<f32>,
}

/// One app's values, one per span of [`HistoryAppPoints::timestamps_ms`].
pub struct HistoryAppSeries {
    pub name: String,
    pub values: Vec<f32>,
}

/// What the `limit` busiest apps used between `from_ms` and `to_ms`, in the
/// spans of [`history_points`]: CPU (percent), memory (bytes), disk (bytes
/// per second), GPU (percent), network received and network sent (bytes
/// per second), in this order. The background service's
/// history fills spans the app didn't record.
pub fn history_app_points(
    from_ms: i64,
    to_ms: i64,
    max_points: u32,
    limit: u32,
) -> anyhow::Result<Vec<HistoryAppPoints>> {
    use tm_core::history_store::{AppMetric, AppPoints};
    const METRICS: [AppMetric; 6] = [
        AppMetric::Cpu,
        AppMetric::Memory,
        AppMetric::Disk,
        AppMetric::Gpu,
        AppMetric::NetReceived,
        AppMetric::NetSent,
    ];
    let (from, to) = (u64_of(from_ms), u64_of(to_ms));
    let own = with_reader(|store| Ok(store.app_points(from, to, max_points, &METRICS)?));
    let service = with_agent(|store| store.app_points(from, to, max_points, &METRICS).ok());
    let all: Vec<AppPoints> = match (own, service) {
        (Ok(own), None) => own,
        (Ok(own), Some(service)) => own
            .into_iter()
            .zip(service)
            .map(|(own, service)| own.merge(service))
            .collect(),
        (Err(_), Some(service)) => service,
        (Err(e), None) => return Err(e),
    };
    Ok(all
        .into_iter()
        .map(|mut points| {
            points.keep_top(limit as usize);
            HistoryAppPoints {
                timestamps_ms: points.timestamps_ms.into_iter().map(i64_of).collect(),
                apps: points
                    .apps
                    .into_iter()
                    .map(|a| HistoryAppSeries {
                        name: a.name,
                        values: a.values,
                    })
                    .collect(),
                rest: points.rest,
            }
        })
        .collect())
}

/// Stored events between `from_ms` and `to_ms`, oldest first. The
/// background service's file events (big new files, growing caches) are
/// added, unless the app noticed the same itself.
pub fn history_events(from_ms: i64, to_ms: i64) -> anyhow::Result<Vec<HistoryEvent>> {
    let (from, to) = (u64_of(from_ms), u64_of(to_ms));
    let own = with_reader(|store| Ok(store.events(from, to)?));
    let service = agent_file_events(from, to);
    let mut events = match own {
        Ok(own) => own,
        Err(e) if service.is_empty() => return Err(e),
        Err(_) => Vec::new(),
    };
    let seen: Vec<Activity> = events.iter().filter_map(Activity::from_event).collect();
    events.extend(
        service
            .into_iter()
            .filter(|a| !seen.iter().any(|s| s.same_as(a)))
            .map(|a| a.to_event()),
    );
    events.sort_by_key(|e| e.timestamp_ms);
    Ok(events
        .into_iter()
        .map(|e| HistoryEvent {
            timestamp_ms: i64_of(e.timestamp_ms),
            kind: e.kind,
            process: e.process,
            pid: e.pid,
            percent: e.percent,
            detail: e.detail,
        })
        .collect())
}

/// The file events the background service noted between `from` and `to`.
pub(crate) fn agent_file_events(from: u64, to: u64) -> Vec<Activity> {
    with_agent(|store| store.events(from, to).ok())
        .unwrap_or_default()
        .iter()
        .filter_map(Activity::from_event)
        .collect()
}

/// Timestamp of the oldest stored data, if any.
pub fn history_oldest_ms() -> anyhow::Result<Option<i64>> {
    let own = with_reader(|store| Ok(store.oldest_ms()?));
    let service = with_agent(|store| store.oldest_ms().ok()).flatten();
    let oldest = match own {
        Ok(own) => own.into_iter().chain(service).min(),
        Err(e) => match service {
            Some(ts) => Some(ts),
            None => return Err(e),
        },
    };
    Ok(oldest.map(i64_of))
}
