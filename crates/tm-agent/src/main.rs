//! `tm-agent` – the optional background service of a-better-taskmanager.
//!
//! It records the system history while the app is closed, into a database
//! the app reads too (see `tm_core::agent`). The app installs and removes
//! it; it can also be run by hand:
//!
//! ```text
//! tm-agent install      copy to a protected folder, register and start
//! tm-agent uninstall    stop, unregister, remove the program and its data
//! tm-agent run [--data DIR] [--for SECONDS]   record in the foreground
//! ```

use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use tm_core::agent::{self, AgentStatus, HEARTBEAT};
use tm_core::{Collector, HistoryRecorder, HistoryStore, Record, Retention};

mod install;

/// How often the service samples: coarser than the app's live view, which
/// keeps its own cost far below 1 % of one core.
const INTERVAL: Duration = Duration::from_secs(1);

/// How often the drives' fill level is checked (it is written only when
/// due or changed, see `tm_core::storage_history`).
const SPACE_CHECK: Duration = Duration::from_secs(60);

fn record_space(space: &mut tm_core::storage_history::StorageHistory) {
    let volumes: Vec<(String, u64, u64)> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| (v.mount_point, v.total_bytes, v.available_bytes))
        .collect();
    let _ = space.record_space(agent::now_ms(), &volumes);
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("run") => run_cli(&args[1..]),
        Some("install") => install::install(),
        Some("uninstall") => install::uninstall(),
        #[cfg(windows)]
        Some("service") => install::run_as_service(),
        _ => {
            eprintln!("usage: tm-agent install | uninstall | run [--data DIR] [--for SECONDS]");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("tm-agent: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run_cli(args: &[String]) -> Result<(), String> {
    let mut data = agent::data_dir();
    let mut until = None;
    let mut it = args.iter();
    while let Some(arg) = it.next() {
        match arg.as_str() {
            "--data" => data = PathBuf::from(it.next().ok_or("--data needs a folder")?),
            "--for" => {
                let s: u64 = it
                    .next()
                    .and_then(|v| v.parse().ok())
                    .ok_or("--for needs seconds")?;
                until = Some(Duration::from_secs(s));
            }
            other => return Err(format!("unknown argument {other}")),
        }
    }
    let stop = std::sync::Arc::new(AtomicBool::new(false));
    record(&data, &stop, until)
}

/// Samples every [INTERVAL] and records into the history in `data` until
/// `stop` is set or `until` has passed.
pub fn record(data: &Path, stop: &AtomicBool, until: Option<Duration>) -> Result<(), String> {
    let history = agent::history_dir(data);
    std::fs::create_dir_all(&history).map_err(|e| format!("{}: {e}", history.display()))?;
    let store = HistoryStore::open(&history, Retention::default()).map_err(|e| e.to_string())?;
    let recorder = HistoryRecorder::start(store).map_err(|e| e.to_string())?;
    let mut collector = Collector::new().map_err(|e| e.to_string())?;
    tm_core::storage::lower_priority();
    // How full each drive is, next to the history (the app reads it too).
    let mut space = tm_core::storage_history::StorageHistory::open(&history).ok();
    let mut last_space: Option<Instant> = None;

    let started = Instant::now();
    let mut status = AgentStatus {
        version: env!("CARGO_PKG_VERSION").to_string(),
        pid: std::process::id(),
        started_ms: agent::now_ms(),
        heartbeat_ms: 0,
    };
    let mut next = Instant::now();
    let mut last_heartbeat: Option<Instant> = None;
    while !stop.load(Ordering::Relaxed) && until.is_none_or(|u| started.elapsed() < u) {
        recorder.record(Record::of(&collector.sample()));
        if let Some(space) = space.as_mut() {
            if last_space.is_none_or(|t| t.elapsed() >= SPACE_CHECK) {
                record_space(space);
                last_space = Some(Instant::now());
            }
        }
        if last_heartbeat.is_none_or(|t| t.elapsed() >= HEARTBEAT) {
            status.heartbeat_ms = agent::now_ms();
            // A failed write only makes the app think we're stopped.
            let _ = status.write(data);
            last_heartbeat = Some(Instant::now());
        }
        next += INTERVAL;
        let now = Instant::now();
        if next > now {
            // Short naps, so a stop request is answered quickly.
            let mut left = next - now;
            while left > Duration::ZERO && !stop.load(Ordering::Relaxed) {
                let nap = left.min(Duration::from_millis(200));
                std::thread::sleep(nap);
                left = left.saturating_sub(nap);
            }
        } else {
            next = now; // Fell behind (e.g. suspend): don't burst.
        }
    }
    drop(recorder); // writes what is buffered
    AgentStatus::remove(data);
    Ok(())
}
