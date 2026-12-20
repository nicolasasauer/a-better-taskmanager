//! What Windows itself knows about every process, read for all processes at
//! once with `NtQuerySystemInformation(SystemProcessInformation)` – the way
//! the Windows Task Manager reads it.
//!
//! Unlike the per-process calls (`OpenProcess` and friends), this needs no
//! access to the process: it covers protected ones too (the virus scanner,
//! Windows Update, system services), which otherwise read as 0 % CPU and
//! 0 bytes. And it is one call instead of one per process.

use std::collections::HashMap;
use std::time::Duration;

use crate::process::ProcessSnapshot;

/// The counters of one process at one moment.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct NtProcess {
    /// Kernel plus user time, in 100 ns units.
    pub cpu_time: u64,
    pub working_set: u64,
    /// Private memory committed (the "commit size").
    pub private_bytes: u64,
    /// The private part of the working set.
    pub private_working_set: u64,
    /// Start time, seconds since the Unix epoch; 0 for the idle and system
    /// processes.
    pub start_time_s: u64,
    /// Bytes read and written, all I/O (files, network, devices).
    pub read_bytes: u64,
    pub write_bytes: u64,
    pub handles: u32,
    pub threads: u32,
}

/// Windows file time (100 ns since 1601) as seconds since 1970.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn unix_seconds(file_time: i64) -> u64 {
    const EPOCH_DIFF_S: i64 = 11_644_473_600;
    u64::try_from(file_time / 10_000_000 - EPOCH_DIFF_S).unwrap_or(0)
}

/// Sets each process's memory to its private working set, where the
/// counters `now` have one: unlike the working set, it doesn't count pages
/// shared with other processes, so the processes add up to no more than
/// the memory in use.
pub(crate) fn use_private_working_set(list: &mut [ProcessSnapshot], now: &HashMap<u32, NtProcess>) {
    for p in list.iter_mut() {
        if let Some(n) = now.get(&p.pid).filter(|n| n.private_working_set > 0) {
            p.memory_bytes = n.private_working_set;
        }
    }
}

/// Fills in what the regular process reading could not get – because the
/// process is protected – from the counters `now`, using those of the
/// previous reading (`before`, `elapsed` ago) for rates. A process counts as
/// unreadable when it shows no memory at all. `cores` is the number of
/// logical processors.
pub(crate) fn fill_unreadable(
    list: &mut [ProcessSnapshot],
    now: &HashMap<u32, NtProcess>,
    before: &HashMap<u32, NtProcess>,
    elapsed: Option<Duration>,
    cores: usize,
) {
    let secs = elapsed.map(|e| e.as_secs_f64()).filter(|s| *s > 0.0);
    for p in list.iter_mut() {
        // Pid 0 is the idle process: its "CPU time" is the time the
        // processors had nothing to do.
        if p.pid == 0 {
            continue;
        }
        let Some(n) = now.get(&p.pid) else { continue };
        if p.start_time_s == 0 {
            p.start_time_s = n.start_time_s;
        }
        if p.memory_bytes != 0 {
            continue;
        }
        p.memory_bytes = n.working_set;
        // The same process only if it started at the same time (pids are
        // reused).
        let Some(b) = before
            .get(&p.pid)
            .filter(|b| b.start_time_s == n.start_time_s)
        else {
            continue;
        };
        let Some(secs) = secs else { continue };
        if cores > 0 {
            let used = n.cpu_time.saturating_sub(b.cpu_time) as f64 / 1e7;
            p.cpu_percent = (used / secs / cores as f64 * 100.0).clamp(0.0, 100.0) as f32;
        }
        let rate = |a: u64, b: u64| (a.saturating_sub(b) as f64 / secs) as u64;
        p.disk_read_bytes_per_sec = rate(n.read_bytes, b.read_bytes);
        p.disk_write_bytes_per_sec = rate(n.write_bytes, b.write_bytes);
    }
}

/// Thread id → the id of the process it belongs to.
pub type Threads = HashMap<u32, u32>;

/// The counters of every process, by pid; empty if Windows refuses.
pub fn read() -> HashMap<u32, NtProcess> {
    read_with_threads().0
}

/// [`read`], plus which process each thread belongs to (from the same
/// reading).
#[cfg(windows)]
pub fn read_with_threads() -> (HashMap<u32, NtProcess>, Threads) {
    imp::read()
}

/// Only Windows has these counters.
#[cfg(not(windows))]
pub fn read_with_threads() -> (HashMap<u32, NtProcess>, Threads) {
    (HashMap::new(), Threads::new())
}

#[cfg(windows)]
mod imp {
    use super::{unix_seconds, NtProcess, Threads};
    use std::collections::HashMap;

    #[repr(C)]
    struct UnicodeString {
        length: u16,
        maximum_length: u16,
        buffer: *mut u16,
    }

    /// `SYSTEM_PROCESS_INFORMATION` as Windows lays it out (the public
    /// headers hide most fields as "reserved").
    #[repr(C)]
    struct SystemProcessInformation {
        next_entry_offset: u32,
        number_of_threads: u32,
        working_set_private_size: i64,
        hard_fault_count: u32,
        number_of_threads_high_watermark: u32,
        cycle_time: u64,
        create_time: i64,
        user_time: i64,
        kernel_time: i64,
        image_name: UnicodeString,
        base_priority: i32,
        unique_process_id: usize,
        inherited_from_unique_process_id: usize,
        handle_count: u32,
        session_id: u32,
        unique_process_key: usize,
        peak_virtual_size: usize,
        virtual_size: usize,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
        private_page_count: usize,
        read_operation_count: i64,
        write_operation_count: i64,
        other_operation_count: i64,
        read_transfer_count: i64,
        write_transfer_count: i64,
        other_transfer_count: i64,
    }

    /// `SYSTEM_THREAD_INFORMATION`: `number_of_threads` of them follow
    /// each process entry.
    #[repr(C)]
    struct SystemThreadInformation {
        kernel_time: i64,
        user_time: i64,
        create_time: i64,
        wait_time: u32,
        start_address: usize,
        unique_process: usize,
        unique_thread: usize,
        priority: i32,
        base_priority: i32,
        context_switches: u32,
        thread_state: u32,
        wait_reason: u32,
    }

    const SYSTEM_PROCESS_INFORMATION_CLASS: i32 = 5;
    const STATUS_INFO_LENGTH_MISMATCH: i32 = 0xC000_0004_u32 as i32;

    #[link(name = "ntdll")]
    extern "system" {
        fn NtQuerySystemInformation(
            class: i32,
            buffer: *mut core::ffi::c_void,
            length: u32,
            return_length: *mut u32,
        ) -> i32;
    }

    pub fn read() -> (HashMap<u32, NtProcess>, Threads) {
        // Grows until the list fits; it changes between calls, so with room
        // to spare.
        let mut size: usize = 512 * 1024;
        for _ in 0..6 {
            // u64 elements keep the entries 8-byte aligned.
            let mut buffer = vec![0u64; size / 8];
            let mut needed = 0u32;
            // SAFETY: the buffer is writable for `size` bytes.
            let status = unsafe {
                NtQuerySystemInformation(
                    SYSTEM_PROCESS_INFORMATION_CLASS,
                    buffer.as_mut_ptr().cast(),
                    size as u32,
                    &mut needed,
                )
            };
            if status == STATUS_INFO_LENGTH_MISMATCH {
                size = (needed as usize).max(size) + 64 * 1024;
                continue;
            }
            if status < 0 {
                return Default::default();
            }
            return parse(&buffer, size);
        }
        Default::default()
    }

    fn parse(buffer: &[u64], size: usize) -> (HashMap<u32, NtProcess>, Threads) {
        let base = buffer.as_ptr().cast::<u8>();
        let entry_size = std::mem::size_of::<SystemProcessInformation>();
        let thread_size = std::mem::size_of::<SystemThreadInformation>();
        let mut out = HashMap::new();
        let mut threads = Threads::new();
        let mut offset = 0usize;
        while offset + entry_size <= size {
            // SAFETY: inside the buffer (checked above) and 8-byte aligned:
            // Windows aligns every entry.
            let e = unsafe { &*base.add(offset).cast::<SystemProcessInformation>() };
            let cpu = e.kernel_time.max(0) as u64 + e.user_time.max(0) as u64;
            out.insert(
                e.unique_process_id as u32,
                NtProcess {
                    cpu_time: cpu,
                    working_set: e.working_set_size as u64,
                    private_bytes: e.private_page_count as u64,
                    private_working_set: e.working_set_private_size.max(0) as u64,
                    start_time_s: if e.create_time > 0 {
                        unix_seconds(e.create_time)
                    } else {
                        0
                    },
                    read_bytes: e.read_transfer_count.max(0) as u64,
                    write_bytes: e.write_transfer_count.max(0) as u64,
                    handles: e.handle_count,
                    threads: e.number_of_threads,
                },
            );
            let first = offset + entry_size;
            let count = e.number_of_threads as usize;
            let end = if e.next_entry_offset == 0 {
                size
            } else {
                offset + e.next_entry_offset as usize
            };
            for i in 0..count {
                let at = first + i * thread_size;
                if at + thread_size > end.min(size) {
                    break;
                }
                // SAFETY: inside this entry (checked above), 8-byte aligned
                // as the entry is and the thread entries are 80 bytes.
                let t = unsafe { &*base.add(at).cast::<SystemThreadInformation>() };
                threads.insert(t.unique_thread as u32, t.unique_process as u32);
            }
            if e.next_entry_offset == 0 {
                break;
            }
            offset += e.next_entry_offset as usize;
        }
        (out, threads)
    }

    #[cfg(test)]
    mod tests {
        #[test]
        fn reads_this_process() {
            let (all, threads) = super::read();
            // The thread running this test belongs to this process.
            // SAFETY: no preconditions.
            let me = unsafe { windows_sys::Win32::System::Threading::GetCurrentThreadId() };
            assert_eq!(threads.get(&me), Some(&std::process::id()));
            let me = all
                .get(&std::process::id())
                .expect("this process is listed");
            assert!(me.working_set > 0);
            assert!(me.threads >= 1);
            assert!(me.handles > 0);
            assert!(me.start_time_s > 1_600_000_000, "a real start time");
            // Protected system processes are listed too.
            assert!(all.len() > 20);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn snap(pid: u32, memory: u64) -> ProcessSnapshot {
        ProcessSnapshot {
            pid,
            parent_pid: None,
            name: format!("p{pid}"),
            exe_path: None,
            cpu_percent: 0.0,
            memory_bytes: memory,
            disk_read_bytes_per_sec: 0,
            disk_write_bytes_per_sec: 0,
            gpu_percent: None,
            start_time_s: 0,
            swap_bytes: None,
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        }
    }

    #[test]
    fn file_time_to_unix() {
        // 2026-01-01T00:00:00Z.
        assert_eq!(unix_seconds(134_116_992_000_000_000), 1_767_225_600);
    }

    #[test]
    fn protected_processes_get_real_figures() {
        let counters = |cpu_s: u64, read: u64| NtProcess {
            cpu_time: cpu_s * 10_000_000,
            working_set: 300 << 20,
            start_time_s: 1_700_000_000,
            read_bytes: read,
            ..Default::default()
        };
        let before = HashMap::from([(7, counters(10, 0)), (8, counters(0, 0))]);
        // 4 s of CPU time in 2 s on 8 cores: a quarter of the machine.
        let now = HashMap::from([(7, counters(14, 40 << 20)), (8, counters(1, 0))]);
        let mut list = vec![snap(7, 0), snap(8, 50 << 20)];
        list[1].cpu_percent = 3.0;
        fill_unreadable(&mut list, &now, &before, Some(Duration::from_secs(2)), 8);
        assert_eq!(list[0].memory_bytes, 300 << 20);
        assert!((list[0].cpu_percent - 25.0).abs() < 0.01);
        assert_eq!(list[0].disk_read_bytes_per_sec, 20 << 20);
        assert_eq!(list[0].start_time_s, 1_700_000_000);
        // A readable process keeps its own figures; only the start time is
        // filled in when missing.
        assert_eq!(list[1].memory_bytes, 50 << 20);
        assert_eq!(list[1].cpu_percent, 3.0);
        assert_eq!(list[1].start_time_s, 1_700_000_000);
    }

    #[test]
    fn memory_is_the_private_working_set() {
        let counters = |ws: u64, private_ws: u64| NtProcess {
            working_set: ws,
            private_working_set: private_ws,
            ..Default::default()
        };
        let mut list = vec![snap(7, 300 << 20), snap(8, 50 << 20)];
        // 8: no private figure (not reported): keeps what it had.
        let now = HashMap::from([
            (7, counters(300 << 20, 120 << 20)),
            (8, counters(50 << 20, 0)),
        ]);
        use_private_working_set(&mut list, &now);
        assert_eq!(list[0].memory_bytes, 120 << 20);
        assert_eq!(list[1].memory_bytes, 50 << 20);
    }

    #[test]
    fn a_reused_pid_has_no_rate_yet() {
        let mut list = vec![snap(7, 0)];
        let old = NtProcess {
            cpu_time: 0,
            start_time_s: 1,
            ..Default::default()
        };
        let new = NtProcess {
            cpu_time: 99 * 10_000_000,
            working_set: 1 << 20,
            start_time_s: 2,
            ..Default::default()
        };
        fill_unreadable(
            &mut list,
            &HashMap::from([(7, new)]),
            &HashMap::from([(7, old)]),
            Some(Duration::from_secs(1)),
            4,
        );
        assert_eq!(list[0].memory_bytes, 1 << 20);
        assert_eq!(list[0].cpu_percent, 0.0);
    }

    #[test]
    fn the_idle_process_gets_no_load() {
        let idle = |cpu_s: u64| NtProcess {
            cpu_time: cpu_s * 10_000_000,
            ..Default::default()
        };
        let mut list = vec![snap(0, 0)];
        fill_unreadable(
            &mut list,
            &HashMap::from([(0, idle(16))]),
            &HashMap::from([(0, idle(0))]),
            Some(Duration::from_secs(2)),
            8,
        );
        assert_eq!(list[0].cpu_percent, 0.0);
    }
}
