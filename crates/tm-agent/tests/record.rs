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
