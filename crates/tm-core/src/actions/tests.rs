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

/// Linux applies a nice value and a CPU mask to one thread: a process's
/// existing threads must all get them, or "Low priority" on a browser or a
/// game barely changes anything.
#[cfg(target_os = "linux")]
#[test]
fn priority_and_affinity_reach_every_thread() {
    // A child with a few threads; skipped where Python is missing.
    let Ok(mut child) = Command::new("python3")
        .args([
            "-c",
            "import threading,time\n\
             for _ in range(3): threading.Thread(target=time.sleep, args=(60,), daemon=True).start()\n\
             time.sleep(60)",
        ])
        .spawn()
    else {
        return;
    };
    let pid = child.id();
    let tasks = || -> Vec<u32> {
        std::fs::read_dir(format!("/proc/{pid}/task"))
            .unwrap()
            .filter_map(|e| e.ok()?.file_name().to_str()?.parse().ok())
            .collect()
    };
    let deadline = Instant::now() + Duration::from_secs(10);
    while tasks().len() < 4 && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(50));
    }
    assert!(tasks().len() >= 4, "the child has its threads");
    let process = reference(pid);

    set_priority(process, Priority::BelowNormal).unwrap();
    for tid in tasks() {
        let stat = std::fs::read_to_string(format!("/proc/{pid}/task/{tid}/stat")).unwrap();
        let nice: i32 = stat
            .rsplit(") ")
            .next()
            .unwrap()
            .split(' ')
            .nth(16)
            .unwrap()
            .parse()
            .unwrap();
        assert_eq!(nice, 10, "thread {tid}");
    }

    let all = affinity(process).unwrap();
    if all.len() > 1 {
        set_affinity(process, &all[..1]).unwrap();
        for tid in tasks() {
            // SAFETY: an all-zero set is valid; the size is passed.
            let first_only = unsafe {
                let mut set: libc::cpu_set_t = std::mem::zeroed();
                assert_eq!(
                    libc::sched_getaffinity(tid as i32, std::mem::size_of_val(&set), &mut set),
                    0
                );
                (0..libc::CPU_SETSIZE as usize)
                    .filter(|&c| libc::CPU_ISSET(c, &set))
                    .collect::<Vec<_>>()
            };
            assert_eq!(first_only, all[..1].to_vec(), "thread {tid}");
        }
    }
    child.kill().unwrap();
    child.wait().unwrap();
}
