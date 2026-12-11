//! Runs the real program for a few seconds and reads what it recorded.

use std::process::Command;

use tm_core::agent::{self, AgentStatus};
use tm_core::{HistoryStore, Retention};

#[test]
fn records_the_history_and_cleans_up_its_status() {
    let data = tempfile::tempdir().unwrap();
    let status = Command::new(env!("CARGO_BIN_EXE_tm-agent"))
        .args(["run", "--data"])
        .arg(data.path())
        .args(["--for", "3"])
        .status()
        .unwrap();
    assert!(status.success());

    let store = HistoryStore::open(&agent::history_dir(data.path()), Retention::default()).unwrap();
    let points = store.points(0, agent::now_ms(), 100).unwrap();
    assert!(!points.is_empty(), "recorded samples");
    // The app reads it read-only, as it belongs to another user.
    let reader = HistoryStore::open_read_only(&agent::history_dir(data.path())).unwrap();
    assert_eq!(
        reader.points(0, agent::now_ms(), 100).unwrap().len(),
        points.len()
    );
    assert!(
        HistoryStore::open_read_only(data.path()).is_err(),
        "no database there"
    );
    assert!(
        AgentStatus::read(data.path()).is_none(),
        "a stopped service leaves no heartbeat behind"
    );
}

#[test]
fn explains_its_usage() {
    let out = Command::new(env!("CARGO_BIN_EXE_tm-agent"))
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&out.stderr).contains("usage"));
}

/// Needs root (fanotify on Linux, the change journal on Windows); skipped
/// otherwise.
#[test]
fn notes_big_new_files_on_the_whole_drive() {
    use std::io::{BufRead, BufReader};
    use std::process::Stdio;

    let data = tempfile::tempdir().unwrap();
    let mut agent = Command::new(env!("CARGO_BIN_EXE_tm-agent"))
        .args(["run", "--data"])
        .arg(data.path())
        .args(["--for", "12"])
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let mut stderr = BufReader::new(agent.stderr.take().unwrap());
    let mut line = String::new();
    stderr.read_line(&mut line).unwrap();
    if !line.contains("noticing file changes") {
        let _ = agent.kill();
        let _ = agent.wait();
        eprintln!("no rights to read file changes here: skipped");
        return;
    }
    let files = tempfile::tempdir().unwrap();
    let big = files.path().join("big.bin");
    std::fs::write(
        &big,
        vec![0u8; (tm_core::file_watch::BIG_FILE + 1) as usize],
    )
    .unwrap();
    assert!(agent.wait().unwrap().success());

    // The full path, as the system reports it (not e.g. a Windows short
    // name like `RUNNER~1` the temporary folder may have).
    let full = std::fs::canonicalize(&big).unwrap();
    let full = full.to_string_lossy();
    let path = full.strip_prefix(r"\\?\").unwrap_or(&full).to_owned();
    let store = HistoryStore::open_read_only(&agent::history_dir(data.path())).unwrap();
    let events = store.events(0, agent::now_ms()).unwrap();
    assert!(
        events
            .iter()
            .any(|e| e.kind == "bigFile" && e.detail.as_deref().is_some_and(|d| d.ends_with(&path))),
        "the big file is an event: {events:?}"
    );
    let mounts: Vec<String> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| v.mount_point)
        .collect();
    let root = tm_core::storage::mount_of(&mounts, &path).unwrap();
    let history =
        tm_core::storage_history::StorageHistory::open_read_only(&agent::history_dir(data.path()))
            .unwrap();
    assert!(
        history
            .recent_files(root, 100)
            .unwrap()
            .iter()
            .any(|f| f.path == path),
        "and a new file"
    );
}

/// systemd stops the service with SIGTERM (on a stop, a restart and every
/// shutdown): what is buffered (up to a minute) must still be written, and
/// the heartbeat removed so the app sees the stop at once.
#[cfg(unix)]
#[test]
fn a_termination_signal_writes_the_buffer_and_removes_the_status() {
    let data = tempfile::tempdir().unwrap();
    let mut agent = Command::new(env!("CARGO_BIN_EXE_tm-agent"))
        .args(["run", "--data"])
        .arg(data.path())
        .spawn()
        .unwrap();
    // Until the first heartbeat is written, i.e. it is recording.
    let started = std::time::Instant::now();
    while AgentStatus::read(data.path()).is_none() {
        assert!(
            started.elapsed().as_secs() < 20,
            "the service never started"
        );
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    std::thread::sleep(std::time::Duration::from_secs(2));
    unsafe { libc::kill(agent.id() as i32, libc::SIGTERM) };
    let status = agent.wait().unwrap();
    assert!(status.success(), "stops cleanly: {status:?}");

    let store = HistoryStore::open_read_only(&agent::history_dir(data.path())).unwrap();
    assert!(
        !store.points(0, agent::now_ms(), 100).unwrap().is_empty(),
        "the buffered samples were written"
    );
    assert!(
        AgentStatus::read(data.path()).is_none(),
        "no heartbeat left"
    );
}
