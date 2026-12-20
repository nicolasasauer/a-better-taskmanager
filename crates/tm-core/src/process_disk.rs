//! Real disk traffic per process (Windows): the bytes each process had
//! read from and written to a drive since the previous reading.
//!
//! The counters Windows keeps per process (`ReadTransferCount`, what the
//! process list shows otherwise) count *all* I/O: files served from the
//! cache, network sockets, pipes and devices. A VPN client that reads its
//! virtual adapter then looks like it keeps the disk busy, while a program
//! that walks the folders of a drive – whose reads of the file system's
//! own tables go through the cache manager and never count as "read" –
//! looks idle.
//!
//! The kernel's disk events (the system trace provider's `DiskIo` events,
//! as Resource Monitor uses them) say how many bytes went to or came from
//! a disk and which thread asked for them. A thread is mapped to its
//! process with the thread list read with the process counters
//! ([`crate::nt_process::read_with_threads`]). What the cache manager
//! reads ahead or writes back later is done by system threads and counts
//! for "System", as in Resource Monitor.
//!
//! Windows lets only elevated programs start such a session, so this
//! works in an app run as administrator and in the background service,
//! which hands its readings to the app through a file (as for the network,
//! see [`crate::process_net`]). Elsewhere [`ProcessDiskReader::new`] finds
//! no source; Linux's per-process counters already count storage only.

use std::collections::HashMap;
use std::path::Path;
use std::time::Instant;

use crate::nt_process::Threads;

/// Bytes per second per process, averaged since the previous reading.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct ProcessDiskReading {
    /// Process id → (read, written) bytes per second; processes without
    /// disk traffic are left out.
    pub per_pid: HashMap<u32, (u64, u64)>,
}

/// What the source counted since it was last asked: issuing thread id →
/// (read, written) bytes.
type Counted = HashMap<u32, (u64, u64)>;

/// Reads [`ProcessDiskReading`]s.
pub struct ProcessDiskReader {
    source: imp::Source,
    last: Instant,
    /// The thread list of the previous reading: a thread that read and
    /// ended since is in that one, not in the current list.
    threads_before: Threads,
}

impl ProcessDiskReader {
    /// Starts counting, or `None` where this platform or these rights give
    /// no disk traffic per process.
    pub fn new() -> Option<Self> {
        Some(Self {
            source: imp::Source::start()?,
            last: Instant::now(),
            threads_before: Threads::new(),
        })
    }

    /// The disk traffic since the previous call (or since
    /// [`ProcessDiskReader::new`]), `threads` the current thread list.
    pub fn read(&mut self, threads: &Threads) -> ProcessDiskReading {
        let counted = self.source.take();
        let now = Instant::now();
        let secs = now.duration_since(self.last).as_secs_f64();
        self.last = now;
        let per_pid = per_process(counted, threads, &self.threads_before);
        self.threads_before = threads.clone();
        ProcessDiskReading {
            per_pid: rates(per_pid, secs),
        }
    }
}

/// The bytes counted per thread, added up per process. Threads in neither
/// list (started and ended between two readings) can't be placed and are
/// left out.
fn per_process(counted: Counted, now: &Threads, before: &Threads) -> HashMap<u32, (u64, u64)> {
    let mut out: HashMap<u32, (u64, u64)> = HashMap::new();
    for (tid, (read, written)) in counted {
        let Some(&pid) = now.get(&tid).or_else(|| before.get(&tid)) else {
            continue;
        };
        let e = out.entry(pid).or_default();
        e.0 += read;
        e.1 += written;
    }
    out
}

/// Bytes counted over `secs` seconds as bytes per second.
fn rates(counted: HashMap<u32, (u64, u64)>, secs: f64) -> HashMap<u32, (u64, u64)> {
    if secs <= 0.0 {
        return HashMap::new();
    }
    let per_sec = |b: u64| (b as f64 / secs).round() as u64;
    counted
        .into_iter()
        .filter(|(_, (r, w))| r + w > 0)
        .map(|(pid, (r, w))| (pid, (per_sec(r), per_sec(w))))
        .collect()
}

// ---------------------------------------------------------------------------
// The background service's readings, for an app that can't count itself.

/// File in the service's data folder with its latest reading.
const LIVE_FILE: &str = "process-disk.live";
const LIVE_HEADER: &str = "glasstask-process-disk 1";

/// Writes `reading`, taken at `timestamp_ms`, for the app to pick up (the
/// background service, once a second).
pub fn write_live(
    data: &Path,
    timestamp_ms: u64,
    reading: &ProcessDiskReading,
) -> std::io::Result<()> {
    let mut text = format!("{LIVE_HEADER}\n{timestamp_ms}\n");
    let mut pids: Vec<_> = reading.per_pid.iter().collect();
    pids.sort_by_key(|(pid, _)| **pid);
    for (pid, (r, w)) in pids {
        text.push_str(&format!("{pid} {r} {w}\n"));
    }
    let tmp = data.join(format!("{LIVE_FILE}.tmp"));
    std::fs::write(&tmp, text)?;
    std::fs::rename(tmp, data.join(LIVE_FILE))
}

/// Removes the service's reading, so the app stops using it at once.
pub fn remove_live(data: &Path) {
    let _ = std::fs::remove_file(data.join(LIVE_FILE));
}

/// The service's latest reading, if it is at most `max_age_ms` old at
/// `now_ms` (the service samples once a second).
pub fn read_live(data: &Path, now_ms: u64, max_age_ms: u64) -> Option<ProcessDiskReading> {
    let text = std::fs::read_to_string(data.join(LIVE_FILE)).ok()?;
    let (timestamp_ms, reading) = parse_live(&text)?;
    (now_ms.abs_diff(timestamp_ms) <= max_age_ms).then_some(reading)
}

fn parse_live(text: &str) -> Option<(u64, ProcessDiskReading)> {
    let mut lines = text.lines();
    if lines.next()? != LIVE_HEADER {
        return None;
    }
    let timestamp_ms = lines.next()?.trim().parse().ok()?;
    let mut per_pid = HashMap::new();
    for line in lines {
        let mut parts = line.split_ascii_whitespace().map(str::parse::<u64>);
        if let (Some(Ok(pid)), Some(Ok(r)), Some(Ok(w))) =
            (parts.next(), parts.next(), parts.next())
        {
            if let Ok(pid) = u32::try_from(pid) {
                per_pid.insert(pid, (r, w));
            }
        }
    }
    Some((timestamp_ms, ProcessDiskReading { per_pid }))
}

/// The size and issuing thread of a `DiskIo` read or write event
/// (`DiskIo_TypeGroup1`): `DiskNumber`, `IrpFlags`, `TransferSize`,
/// `Reserved`, `ByteOffset`, `FileObject` and `Irp` (pointers, 4 or 8
/// bytes as the kernel's), `HighResResponseTime`, `IssuingThreadId`.
#[cfg_attr(not(windows), allow(dead_code))]
fn parse_disk_event(data: &[u8], pointer_size: usize) -> Option<(u32, u32)> {
    let u32_at = |at: usize| -> Option<u32> {
        Some(u32::from_le_bytes(data.get(at..at + 4)?.try_into().ok()?))
    };
    let size = u32_at(8)?;
    let thread = u32_at(16 + 8 + 2 * pointer_size + 8)?;
    Some((thread, size))
}

// ---------------------------------------------------------------------------
// Windows: the kernel's disk events (ETW, a private system logger session).

#[cfg(windows)]
mod imp {
    use std::sync::{Arc, Mutex};

    use windows_sys::core::GUID;
    use windows_sys::Win32::Foundation::{ERROR_ALREADY_EXISTS, ERROR_SUCCESS};
    use windows_sys::Win32::System::Diagnostics::Etw::{
        CloseTrace, ControlTraceW, OpenTraceW, ProcessTrace, StartTraceW, CONTROLTRACE_HANDLE,
        EVENT_HEADER_FLAG_32_BIT_HEADER, EVENT_RECORD, EVENT_TRACE_CONTROL_STOP,
        EVENT_TRACE_FLAG_DISK_IO, EVENT_TRACE_LOGFILEW, EVENT_TRACE_PROPERTIES,
        EVENT_TRACE_REAL_TIME_MODE, EVENT_TRACE_SYSTEM_LOGGER_MODE, PROCESSTRACE_HANDLE,
        PROCESS_TRACE_MODE_EVENT_RECORD, PROCESS_TRACE_MODE_REAL_TIME, WNODE_FLAG_TRACED_GUID,
    };

    use super::Counted;

    /// The `DiskIo` event class of the system trace provider.
    const DISK_IO: GUID = GUID::from_u128(0x3d6fa8d4_fe05_11d0_9dda_00c04fd7ba7c);
    const READ: u8 = 10;
    const WRITE: u8 = 11;

    type Shared = Arc<Mutex<Counted>>;

    pub struct Source {
        counted: Shared,
        name: Vec<u16>,
        thread: Option<std::thread::JoinHandle<()>>,
    }

    // SAFETY: the handles are plain numbers, usable from any thread.
    unsafe impl Send for Source {}

    /// The session's name, one per program (app, service, MCP server), so a
    /// session left behind by a crash is taken over by the next start.
    fn session_name() -> Vec<u16> {
        let program = std::env::current_exe()
            .ok()
            .and_then(|p| p.file_stem().map(|s| s.to_string_lossy().into_owned()))
            .unwrap_or_else(|| "glasstask".into());
        format!("GlassTask disk ({program})")
            .encode_utf16()
            .chain(Some(0))
            .collect()
    }

    /// Properties with room for the session name behind them.
    #[repr(C)]
    struct Properties {
        props: EVENT_TRACE_PROPERTIES,
        name: [u16; 256],
    }

    fn properties() -> Box<Properties> {
        // SAFETY: all-zero is a valid EVENT_TRACE_PROPERTIES.
        let mut p: Box<Properties> = Box::new(unsafe { std::mem::zeroed() });
        p.props.Wnode.BufferSize = std::mem::size_of::<Properties>() as u32;
        p.props.Wnode.Flags = WNODE_FLAG_TRACED_GUID;
        p.props.Wnode.ClientContext = 1; // QPC time stamps
                                         // A private session of the kernel's own events (Windows 8 and
                                         // later), so the one "NT Kernel Logger" stays free for others.
        p.props.LogFileMode = EVENT_TRACE_REAL_TIME_MODE | EVENT_TRACE_SYSTEM_LOGGER_MODE;
        p.props.EnableFlags = EVENT_TRACE_FLAG_DISK_IO;
        p.props.BufferSize = 64; // KB
        p.props.MinimumBuffers = 4;
        p.props.MaximumBuffers = 64;
        p.props.FlushTimer = 1; // second
        p.props.LoggerNameOffset = std::mem::offset_of!(Properties, name) as u32;
        p
    }

    fn stop(name: &[u16]) {
        let mut p = properties();
        // SAFETY: the name is NUL-terminated, the properties sized above.
        unsafe {
            ControlTraceW(
                CONTROLTRACE_HANDLE { Value: 0 },
                name.as_ptr(),
                &mut p.props,
                EVENT_TRACE_CONTROL_STOP,
            );
        }
    }

    impl Source {
        pub fn start() -> Option<Self> {
            let name = session_name();
            let mut session = CONTROLTRACE_HANDLE { Value: 0 };
            let mut started = || {
                let mut p = properties();
                // SAFETY: as in [stop].
                unsafe { StartTraceW(&mut session, name.as_ptr(), &mut p.props) }
            };
            let mut status = started();
            if status == ERROR_ALREADY_EXISTS {
                // Left behind by a crashed run of this program.
                stop(&name);
                status = started();
            }
            // ERROR_ACCESS_DENIED without administrator rights.
            if status != ERROR_SUCCESS {
                return None;
            }
            let counted: Shared = Arc::default();
            let context = Arc::into_raw(counted.clone()) as usize;
            let consumer_name = name.clone();
            let thread = std::thread::Builder::new()
                .name("tm-process-disk".into())
                .spawn(move || consume(consumer_name, context));
            let Ok(thread) = thread else {
                // SAFETY: the reference handed to the thread is taken back.
                drop(unsafe { Arc::from_raw(context as *const Mutex<Counted>) });
                stop(&name);
                return None;
            };
            Some(Self {
                counted,
                name,
                thread: Some(thread),
            })
        }

        pub fn take(&mut self) -> Counted {
            std::mem::take(&mut *self.counted.lock().unwrap_or_else(|e| e.into_inner()))
        }
    }

    impl Drop for Source {
        fn drop(&mut self) {
            stop(&self.name); // ends ProcessTrace on the thread
            if let Some(t) = self.thread.take() {
                let _ = t.join();
            }
        }
    }

    /// Reads the session's events until it is stopped. `context` is a
    /// reference to the shared counts, given up when done.
    fn consume(mut name: Vec<u16>, context: usize) {
        // SAFETY: all-zero is a valid EVENT_TRACE_LOGFILEW.
        let mut log: EVENT_TRACE_LOGFILEW = unsafe { std::mem::zeroed() };
        log.LoggerName = name.as_mut_ptr();
        log.Anonymous1.ProcessTraceMode =
            PROCESS_TRACE_MODE_REAL_TIME | PROCESS_TRACE_MODE_EVENT_RECORD;
        log.Anonymous2.EventRecordCallback = Some(on_event);
        log.Context = context as *mut _;
        // SAFETY: `log` and the name live until ProcessTrace returns.
        unsafe {
            let handle: PROCESSTRACE_HANDLE = OpenTraceW(&mut log);
            if handle.Value != u64::MAX {
                ProcessTrace(&handle, 1, std::ptr::null(), std::ptr::null());
                CloseTrace(handle);
            }
            drop(Arc::from_raw(context as *const Mutex<Counted>));
        }
    }

    unsafe extern "system" fn on_event(record: *mut EVENT_RECORD) {
        // SAFETY: ETW passes a valid record for the duration of the call;
        // its context is the counts kept alive by [consume].
        let record = unsafe { &*record };
        let header = &record.EventHeader;
        let (a, b) = (&header.ProviderId, &DISK_IO);
        if (a.data1, a.data2, a.data3, a.data4) != (b.data1, b.data2, b.data3, b.data4) {
            return;
        }
        let opcode = header.EventDescriptor.Opcode;
        if opcode != READ && opcode != WRITE {
            return;
        }
        let len = record.UserDataLength as usize;
        if record.UserData.is_null() {
            return;
        }
        // SAFETY: UserData holds UserDataLength bytes.
        let data = unsafe { std::slice::from_raw_parts(record.UserData as *const u8, len) };
        let pointer_size = if u32::from(header.Flags) & EVENT_HEADER_FLAG_32_BIT_HEADER != 0 {
            4
        } else {
            8
        };
        let Some((thread, size)) = super::parse_disk_event(data, pointer_size) else {
            return;
        };
        // SAFETY: see above.
        let counted = unsafe { &*(record.UserContext as *const Mutex<Counted>) };
        let mut counted = counted.lock().unwrap_or_else(|e| e.into_inner());
        let entry = counted.entry(thread).or_default();
        if opcode == READ {
            entry.0 += u64::from(size);
        } else {
            entry.1 += u64::from(size);
        }
    }
}

#[cfg(not(windows))]
mod imp {
    use super::Counted;

    pub struct Source;

    impl Source {
        pub fn start() -> Option<Self> {
            None
        }

        pub fn take(&mut self) -> Counted {
            Counted::new()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn threads_are_added_up_per_process_and_ended_ones_found_in_the_last_list() {
        let counted = Counted::from([(11, (100, 0)), (12, (0, 50)), (21, (7, 7)), (99, (1, 1))]);
        let now = Threads::from([(11, 1), (12, 1)]);
        let before = Threads::from([(21, 2)]);
        let got = per_process(counted, &now, &before);
        assert_eq!(got, HashMap::from([(1, (100, 50)), (2, (7, 7))]));
    }

    #[test]
    fn counted_bytes_become_rates_and_idle_processes_are_left_out() {
        let got = rates(HashMap::from([(1, (200, 100)), (2, (0, 0))]), 2.0);
        assert_eq!(got, HashMap::from([(1, (100, 50))]));
        assert!(rates(HashMap::from([(1, (1, 1))]), 0.0).is_empty());
    }

    #[test]
    fn disk_events_name_size_and_issuing_thread() {
        // 64-bit kernel: 52 bytes.
        let mut e = vec![0u8; 52];
        e[8..12].copy_from_slice(&4096u32.to_le_bytes());
        e[48..52].copy_from_slice(&1234u32.to_le_bytes());
        assert_eq!(parse_disk_event(&e, 8), Some((1234, 4096)));
        // 32-bit kernel: 44 bytes.
        let mut e = vec![0u8; 44];
        e[8..12].copy_from_slice(&512u32.to_le_bytes());
        e[40..44].copy_from_slice(&77u32.to_le_bytes());
        assert_eq!(parse_disk_event(&e, 4), Some((77, 512)));
        // Too short (an older layout without the thread).
        assert_eq!(parse_disk_event(&[0u8; 40], 8), None);
    }

    /// Needs administrator rights; skipped without.
    #[cfg(windows)]
    #[test]
    fn counts_this_processs_own_disk_writes() {
        use std::io::Write;
        let Some(mut reader) = ProcessDiskReader::new() else {
            eprintln!("skipped: no administrator rights");
            return;
        };
        let path = std::env::temp_dir().join(format!("tm-disk-{}.bin", std::process::id()));
        let mut written = 0u64;
        let mut found = None;
        for _ in 0..10 {
            let mut f = std::fs::File::create(&path).unwrap();
            f.write_all(&vec![7u8; 4 << 20]).unwrap();
            f.sync_all().unwrap(); // to the disk now, from this thread
            written += 4 << 20;
            std::thread::sleep(std::time::Duration::from_millis(1500));
            let (_, threads) = crate::nt_process::read_with_threads();
            let reading = reader.read(&threads);
            if let Some(&(_, w)) = reading.per_pid.get(&std::process::id()) {
                found = Some(w);
                break;
            }
        }
        let _ = std::fs::remove_file(&path);
        assert!(
            found.is_some_and(|w| w > 0),
            "no writes counted after {written} bytes"
        );
    }

    #[test]
    fn the_services_reading_goes_through_its_file() {
        let dir = std::env::temp_dir().join(format!("tm-disk-live-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let reading = ProcessDiskReading {
            per_pid: HashMap::from([(4, (1000, 2000)), (42, (5, 0))]),
        };
        write_live(&dir, 10_000, &reading).unwrap();
        assert_eq!(read_live(&dir, 11_000, 3000), Some(reading));
        assert_eq!(read_live(&dir, 20_000, 3000), None, "too old");
        remove_live(&dir);
        assert_eq!(read_live(&dir, 10_000, 3000), None);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
