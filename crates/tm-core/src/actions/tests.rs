use std::process::{Child, Command};
use std::time::{Duration, Instant};

use sysinfo::{Pid, ProcessRefreshKind, ProcessesToUpdate, System};

use super::*;

/// A child process that sleeps until it is ended.
fn spawn_sleeper() -> Child {
    #[cfg(unix)]
    let child = Command::new("sleep").arg("60").spawn();
    #[cfg(windows)]
    let child = Command::new("powershell")
        .args(["-NoProfile", "-Command", "Start-Sleep -Seconds 60"])
        .spawn();
    child.expect("spawn a test process")
}

fn reference(pid: u32) -> ProcessRef {
    let mut system = System::new().unwrap();
    system.refresh_processes_specifics(
        ProcessesToUpdate::Some(&[Pid::from_u32(pid)]),
        true,
        ProcessRefreshKind::nothing(),
    );
    ProcessRef {
        pid,
        start_time_s: system.process(Pid::from_u32(pid)).unwrap().start_time(),
    }
}

fn wait_for_exit(child: &mut Child) -> bool {
    let deadline = Instant::now() + Duration::from_secs(10);
    while Instant::now() < deadline {
        if child.try_wait().unwrap().is_some() {
            return true;
        }
        std::thread::sleep(Duration::from_millis(50));
    }
    false
}

#[test]
fn ends_a_process() {
    let mut child = spawn_sleeper();
    end_process(reference(child.id()), false).unwrap();
    assert!(wait_for_exit(&mut child), "process should have exited");
}

#[test]
fn refuses_a_reused_pid() {
    let mut child = spawn_sleeper();
    let mut process = reference(child.id());
    process.start_time_s += 1000;
    assert_eq!(end_process(process, true), Err(ActionError::Changed));
    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn reports_a_missing_process() {
    let mut child = spawn_sleeper();
    let process = reference(child.id());
    child.kill().unwrap();
    child.wait().unwrap();
    assert_eq!(end_process(process, true), Err(ActionError::NotFound));
}

#[test]
fn reads_and_lowers_priority() {
    let mut child = spawn_sleeper();
    let process = reference(child.id());
    // The starting priority is inherited (CI runners often run below
    // normal), so only check that it can be read and then lowered.
    priority(process).unwrap();
    set_priority(process, Priority::Low).unwrap();
    assert_eq!(priority(process), Ok(Priority::Low));
    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn orders_descendants_before_their_parent() {
    let system = all_processes().unwrap();
    let me = std::process::id();
    let order = descendants_first(&system, me);
    assert_eq!(order.last(), Some(&me));
}

#[test]
fn reveal_rejects_missing_paths() {
    assert_eq!(
        reveal_in_file_manager(Path::new("/definitely/not/here")),
        Err(ActionError::NotFound)
    );
}

#[test]
fn suspends_and_resumes_a_process() {
    let mut child = spawn_sleeper();
    let process = reference(child.id());
    assert!(!is_suspended(process));
    suspend(process).unwrap();
    assert!(is_suspended(process));
    #[cfg(target_os = "linux")]
    {
        // The kernel shows it as stopped.
        std::thread::sleep(Duration::from_millis(100));
        let stat = std::fs::read_to_string(format!("/proc/{}/stat", child.id())).unwrap();
        let state = stat.rsplit(") ").next().unwrap().chars().next().unwrap();
        assert_eq!(state, 'T');
    }
    resume(process).unwrap();
    assert!(!is_suspended(process));
    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn restricts_a_process_to_some_cpus() {
    let mut child = spawn_sleeper();
    let process = reference(child.id());
    if cfg!(any(target_os = "linux", windows)) {
        let all = affinity(process).unwrap();
        assert!(!all.is_empty());
        set_affinity(process, &all[..1]).unwrap();
        assert_eq!(affinity(process).unwrap(), all[..1].to_vec());
        set_affinity(process, &all).unwrap();
        assert_eq!(affinity(process).unwrap(), all);
    }
    assert!(set_affinity(process, &[]).is_err(), "at least one CPU");
    child.kill().unwrap();
    child.wait().unwrap();
}

#[test]
fn opens_only_https_addresses() {
    assert!(open_in_browser("file:///etc/passwd").is_err());
    assert!(open_in_browser("https://example.com/a b").is_err());
}
