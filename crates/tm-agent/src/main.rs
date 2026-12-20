//! `tm-agent` – the optional background service of GlassTask.
//!
//! It records the system history while the app is closed, into a database
//! the app reads too (see `tm_core::agent`). With the rights it runs with it
//! also notices big new files and growing caches on the whole of every
//! fixed drive (see `tm_core::file_journal`). The app installs and removes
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
use std::sync::mpsc;
use std::time::{Duration, Instant};

use tm_core::agent::{self, AgentStatus, HEARTBEAT};
use tm_core::file_journal::FileJournal;
use tm_core::file_watch::Activity;
use tm_core::storage::RecentFile;
use tm_core::{Collector, HistoryRecorder, HistoryStore, Record, Retention};

mod install;

/// How often the service samples: coarser than the app's live view, which
/// keeps its own cost far below 1 % of one core.
const INTERVAL: Duration = Duration::from_secs(1);

/// How often the drives' fill level is checked (it is written only when
/// due or changed, see `tm_core::storage_history`).
const SPACE_CHECK: Duration = Duration::from_secs(5);

fn record_space(space: &mut tm_core::storage_history::StorageHistory) {
    let volumes: Vec<(String, u64, u64)> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| (v.mount_point, v.total_bytes, v.available_bytes))
        .collect();
    let _ = space.record_space(agent::now_ms(), &volumes);
}

/// What the file journal noticed: notable changes, and new files.
type FileChanges = (Vec<Activity>, Vec<RecentFile>);

/// Starts reading the fixed drives' file changes; what is noticed arrives
/// on the returned channel. `None` when it isn't possible (no rights).
fn start_file_journal(data: &Path) -> Option<(FileJournal, mpsc::Receiver<FileChanges>)> {
    let mounts: Vec<String> = tm_core::storage::volumes()
        .into_iter()
        .filter(|v| !v.removable)
        .map(|v| v.mount_point)
        .collect();
    let (tx, rx) = mpsc::channel();
    let (journal, covered) = FileJournal::start(mounts, data.to_path_buf(), move |a, r| {
        let _ = tx.send((a, r));
    })?;
    eprintln!("tm-agent: noticing file changes on {}", covered.join(", "));
    Some((journal, rx))
}

/// Stores what the file journal noticed: events into the history, new
/// files into the storage history (per drive).
fn store_file_changes(
    recorder: &HistoryRecorder,
    space: Option<&mut tm_core::storage_history::StorageHistory>,
    mounts: &[String],
    activity: Vec<Activity>,
    recent: Vec<RecentFile>,
) {
    if !activity.is_empty() {
        recorder.record_events(activity.iter().map(Activity::to_event).collect());
    }
    let Some(space) = space else {
        return;
    };
    let mut by_drive: std::collections::HashMap<&String, Vec<RecentFile>> = Default::default();
    for f in recent {
        if let Some(m) = tm_core::storage::mount_of(mounts, &f.path) {
            by_drive.entry(m).or_default().push(f);
        }
    }
    for (root, files) in by_drive {
        let _ = space.note_files(root, &files);
    }
}

/// The slow part of recording, at background priority: checks how full
/// the drives are every [SPACE_CHECK] and stores what the file journal
/// noticed, until `done` is set; then stops the journal and stores what is
/// left.
fn side_work(
    recorder: &HistoryRecorder,
    mut space: Option<tm_core::storage_history::StorageHistory>,
    journal: Option<(FileJournal, mpsc::Receiver<FileChanges>)>,
    done: &AtomicBool,
) {
    tm_core::storage::lower_priority();
    let mounts: Vec<String> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| v.mount_point)
        .collect();
    let mut last_space: Option<Instant> = None;
    let nap = Duration::from_millis(200);
    while !done.load(Ordering::Relaxed) {
        if let Some(space) = space.as_mut() {
            if last_space.is_none_or(|t| t.elapsed() >= SPACE_CHECK) {
                record_space(space);
                last_space = Some(Instant::now());
            }
        }
        match &journal {
            Some((_, changes)) => {
                if let Ok((activity, recent)) = changes.recv_timeout(nap) {
                    store_file_changes(recorder, space.as_mut(), &mounts, activity, recent);
                }
            }
            None => std::thread::sleep(nap),
        }
    }
    if let Some((journal, changes)) = journal {
        drop(journal); // keeps where it read up to
        for (activity, recent) in changes.try_iter() {
            store_file_changes(recorder, space.as_mut(), &mounts, activity, recent);
        }
    }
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
    stop_on_signals();
    record(&data, &STOP, until)
}

/// Hands the traffic per process to the app, which can't count it without
/// administrator (Windows) or root (Linux) rights.
fn share_network(data: &Path, snapshot: &tm_core::SystemSnapshot) {
    let Some(list) = &snapshot.processes else {
        return;
    };
    let reading = tm_core::process_net::ProcessNetReading {
        per_pid: list
            .iter()
            .filter_map(|p| {
                let (rx, tx) = (p.net_received_bytes_per_sec?, p.net_sent_bytes_per_sec?);
                (rx + tx > 0).then_some((p.pid, (rx, tx)))
            })
            .collect(),
    };
    // A failed write only leaves the app without the traffic per process.
    let _ = tm_core::process_net::write_live(data, snapshot.timestamp_ms, &reading);
}

/// Hands the real disk traffic per process to the app, which can't count
/// it without administrator rights (Windows).
fn share_disk(data: &Path, snapshot: &tm_core::SystemSnapshot) {
    let Some(list) = &snapshot.processes else {
        return;
    };
    let reading = tm_core::process_disk::ProcessDiskReading {
        per_pid: list
            .iter()
            .filter(|p| p.disk_read_bytes_per_sec + p.disk_write_bytes_per_sec > 0)
            .map(|p| {
                (
                    p.pid,
                    (p.disk_read_bytes_per_sec, p.disk_write_bytes_per_sec),
                )
            })
            .collect(),
    };
    // A failed write only leaves the app with Windows' all-I/O counters.
    let _ = tm_core::process_disk::write_live(data, snapshot.timestamp_ms, &reading);
}

/// Set when the service is asked to stop (see [stop_on_signals]).
static STOP: AtomicBool = AtomicBool::new(false);

/// systemd stops the service with SIGTERM (on a stop, a restart and every
/// shutdown), a terminal with SIGINT: both end the loop in [record], so
/// what is buffered is written and the heartbeat removed instead of the
/// process being killed on the spot.
#[cfg(unix)]
fn stop_on_signals() {
    extern "C" fn on_signal(_: libc::c_int) {
        // Only an atomic store: safe in a signal handler.
        STOP.store(true, Ordering::Relaxed);
    }
    let handler: extern "C" fn(libc::c_int) = on_signal;
    for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        // SAFETY: installs a handler that only stores to an atomic.
        unsafe {
            libc::signal(signal, handler as libc::sighandler_t);
        }
    }
}

#[cfg(not(unix))]
fn stop_on_signals() {}

/// Samples every [INTERVAL] and records into the history in `data` until
/// `stop` is set or `until` has passed.
///
/// Sampling runs on this thread, slightly above normal priority, so the
/// history has no gaps exactly when the computer struggles; everything
/// slower (drive space, the file journal) runs on a second thread at
/// background priority (see [side_work]).
pub fn record(data: &Path, stop: &AtomicBool, until: Option<Duration>) -> Result<(), String> {
    let history = agent::history_dir(data);
    std::fs::create_dir_all(&history).map_err(|e| format!("{}: {e}", history.display()))?;
    let store = HistoryStore::open(&history, Retention::default()).map_err(|e| e.to_string())?;
    let recorder = HistoryRecorder::start(store).map_err(|e| e.to_string())?;
    let mut collector = Collector::new().map_err(|e| e.to_string())?;
    // How full each drive is, next to the history (the app reads it too).
    let space = tm_core::storage_history::StorageHistory::open(&history).ok();
    // Big new files and growing caches, on the whole of each drive.
    let journal = start_file_journal(data);
    let done = AtomicBool::new(false);

    std::thread::scope(|scope| {
        let side = std::thread::Builder::new()
            .name("tm-agent-side".into())
            .spawn_scoped(scope, || side_work(&recorder, space, journal, &done));
        if let Err(e) = side {
            eprintln!("tm-agent: drive space and file changes are not recorded: {e}");
        }
        tm_core::priority::raise_for_sampling();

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
            let snapshot = collector.sample();
            if collector.counts_all_network() {
                share_network(data, &snapshot);
            }
            if collector.counts_disk() {
                share_disk(data, &snapshot);
            }
            recorder.record(Record::of(&snapshot));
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
        done.store(true, Ordering::Relaxed);
    });
    drop(recorder); // writes what is buffered
    AgentStatus::remove(data);
    tm_core::process_net::remove_live(data);
    tm_core::process_disk::remove_live(data);
    Ok(())
}
