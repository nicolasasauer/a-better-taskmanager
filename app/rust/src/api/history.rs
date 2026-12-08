//! Local history on disk (see `tm_core::history_store`).

use std::sync::{Arc, RwLock};
use std::time::Duration;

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
    let store = HistoryStore::open(&dir, retention(full_seconds, downsampled_seconds))?;
    let recorder = Arc::new(HistoryRecorder::start(store)?);
    if let Ok(mut slot) = RECORDER.write() {
        *slot = Some(recorder);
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
    }
}

/// Writes what is buffered and closes the history (e.g. before its files
/// are moved or deleted). Recording stops until it is opened again.
pub fn close_history() {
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
