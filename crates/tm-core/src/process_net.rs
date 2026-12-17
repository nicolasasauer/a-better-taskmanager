//! Network traffic per process: how many bytes each process received and
//! sent since the previous reading.
//!
//! - **Windows:** the kernel's network events (ETW provider
//!   `Microsoft-Windows-Kernel-Network`), TCP and UDP over IPv4 and IPv6.
//!   Windows lets only elevated programs listen to them, so this works in
//!   an app run as administrator and in the background service; otherwise
//!   [`ProcessNetReader::new`] finds no source.
//! - **Linux:** the kernel's socket statistics (`sock_diag`, the counters
//!   `ss -ti` shows), TCP only: the kernel counts no bytes for UDP sockets.
//!   A socket belongs to the process that has it open; without root only
//!   the user's own processes can be looked into.
//!
//! Traffic over the loopback adapter (`127.0.0.1`, `::1`) is left out, as
//! in the adapter totals: it never leaves the computer.

use std::collections::HashMap;
use std::path::Path;
use std::time::Instant;

/// Which processes a reading covers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NetCoverage {
    /// Every process.
    All,
    /// Only the processes of the user this program runs as (Linux without
    /// root): others read as unknown, not as idle.
    OwnUser,
}

/// Bytes per second per process, averaged since the previous reading.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct ProcessNetReading {
    /// Process id → (received, sent) bytes per second; processes without
    /// traffic are left out.
    pub per_pid: HashMap<u32, (u64, u64)>,
}

/// What a source counted since it was last asked: process id →
/// (received, sent) bytes.
type Counted = HashMap<u32, (u64, u64)>;

/// Reads [`ProcessNetReading`]s.
pub struct ProcessNetReader {
    source: imp::Source,
    coverage: NetCoverage,
    last: Instant,
}

impl ProcessNetReader {
    /// Starts counting, or `None` where this platform or these rights
    /// give no traffic per process.
    pub fn new() -> Option<Self> {
        let (source, coverage) = imp::Source::start()?;
        Some(Self {
            source,
            coverage,
            last: Instant::now(),
        })
    }

    pub fn coverage(&self) -> NetCoverage {
        self.coverage
    }

    /// Whether the traffic of process `pid` is counted.
    pub fn covers(&self, pid: u32) -> bool {
        match self.coverage {
            NetCoverage::All => true,
            NetCoverage::OwnUser => is_own_process(pid),
        }
    }

    /// The traffic since the previous call (or since [`ProcessNetReader::new`]).
    pub fn read(&mut self) -> ProcessNetReading {
        let counted = self.source.take();
        let now = Instant::now();
        let secs = now.duration_since(self.last).as_secs_f64();
        self.last = now;
        ProcessNetReading {
            per_pid: rates(counted, secs),
        }
    }
}

/// Bytes counted over `secs` seconds as bytes per second.
fn rates(counted: Counted, secs: f64) -> HashMap<u32, (u64, u64)> {
    if secs <= 0.0 {
        return HashMap::new();
    }
    let per_sec = |b: u64| (b as f64 / secs).round() as u64;
    counted
        .into_iter()
        .filter(|(_, (rx, tx))| rx + tx > 0)
        .map(|(pid, (rx, tx))| (pid, (per_sec(rx), per_sec(tx))))
        .collect()
}

/// Whether process `pid` belongs to the user this program runs as (Linux),
/// so its open sockets can be looked into.
#[cfg(unix)]
fn is_own_process(pid: u32) -> bool {
    use std::os::unix::fs::MetadataExt;
    // SAFETY: geteuid has no preconditions.
    let me = unsafe { libc::geteuid() };
    me == 0
        || std::fs::metadata(format!("/proc/{pid}"))
            .map(|m| m.uid() == me)
            .unwrap_or(false)
}

#[cfg(not(unix))]
fn is_own_process(_pid: u32) -> bool {
    true
}

// ---------------------------------------------------------------------------
// The background service's readings, for an app that can't count itself.

/// File in the service's data folder with its latest reading.
const LIVE_FILE: &str = "process-network.live";
/// Kept from before the rename to GlassTask: a service installed by an older
/// version writes it, and an app that updates first must still read it.
const LIVE_HEADER: &str = "afterlag-process-network 1";

/// Writes `reading`, taken at `timestamp_ms`, for the app to pick up (the
/// background service, once a second).
pub fn write_live(
    data: &Path,
    timestamp_ms: u64,
    reading: &ProcessNetReading,
) -> std::io::Result<()> {
    let mut text = format!("{LIVE_HEADER}\n{timestamp_ms}\n");
    let mut pids: Vec<_> = reading.per_pid.iter().collect();
    pids.sort_by_key(|(pid, _)| **pid);
    for (pid, (rx, tx)) in pids {
        text.push_str(&format!("{pid} {rx} {tx}\n"));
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
pub fn read_live(data: &Path, now_ms: u64, max_age_ms: u64) -> Option<ProcessNetReading> {
    let text = std::fs::read_to_string(data.join(LIVE_FILE)).ok()?;
    let (timestamp_ms, reading) = parse_live(&text)?;
    (now_ms.abs_diff(timestamp_ms) <= max_age_ms).then_some(reading)
}

fn parse_live(text: &str) -> Option<(u64, ProcessNetReading)> {
    let mut lines = text.lines();
    if lines.next()? != LIVE_HEADER {
        return None;
    }
    let timestamp_ms = lines.next()?.trim().parse().ok()?;
    let mut per_pid = HashMap::new();
    for line in lines {
        let mut parts = line.split_ascii_whitespace().map(str::parse::<u64>);
        if let (Some(Ok(pid)), Some(Ok(rx)), Some(Ok(tx))) =
            (parts.next(), parts.next(), parts.next())
        {
            if let Ok(pid) = u32::try_from(pid) {
                per_pid.insert(pid, (rx, tx));
            }
        }
    }
    Some((timestamp_ms, ProcessNetReading { per_pid }))
}

// ---------------------------------------------------------------------------
// Linux: socket statistics.

#[cfg(target_os = "linux")]
mod imp {
    use std::collections::{HashMap, HashSet};
    use std::time::{Duration, Instant};

    use super::{Counted, NetCoverage};

    /// How often the processes' open sockets are looked up again even
    /// when no unknown socket carried traffic (to forget closed ones).
    const RESCAN: Duration = Duration::from_secs(30);

    pub struct Source {
        /// Each socket's (received, sent) bytes at the previous reading.
        before: HashMap<u64, (u64, u64)>,
        /// Socket inode → process id.
        owners: HashMap<u64, u32>,
        scanned: Option<Instant>,
        /// The first reading only sets [`Source::before`]: what sockets
        /// carried before counting started isn't traffic since then.
        primed: bool,
    }

    impl Source {
        pub fn start() -> Option<(Self, NetCoverage)> {
            // Fails where the kernel has no socket statistics (or no TCP
            // byte counters, before 4.1): nothing to count then.
            let sockets = diag::tcp_sockets().ok()?;
            let mut source = Self {
                before: HashMap::new(),
                owners: HashMap::new(),
                scanned: None,
                primed: false,
            };
            source.update(sockets);
            // SAFETY: geteuid has no preconditions.
            let root = unsafe { libc::geteuid() } == 0;
            Some((
                source,
                if root {
                    NetCoverage::All
                } else {
                    NetCoverage::OwnUser
                },
            ))
        }

        pub fn take(&mut self) -> Counted {
            match diag::tcp_sockets() {
                Ok(sockets) => self.update(sockets),
                Err(_) => Counted::new(),
            }
        }

        fn update(&mut self, sockets: Vec<diag::Socket>) -> Counted {
            let mut deltas: Vec<(u64, u64, u64)> = Vec::new();
            let mut now = HashMap::with_capacity(sockets.len());
            for s in sockets {
                if s.inode == 0 || s.loopback {
                    continue;
                }
                let (rx0, tx0) = self.before.get(&s.inode).copied().unwrap_or((0, 0));
                // A socket new since the last reading counts from zero.
                let (rx, tx) = (s.received.saturating_sub(rx0), s.sent.saturating_sub(tx0));
                if self.primed && rx + tx > 0 {
                    deltas.push((s.inode, rx, tx));
                }
                now.insert(s.inode, (s.received, s.sent));
            }
            self.before = now;
            self.primed = true;
            let unknown = deltas
                .iter()
                .any(|(ino, ..)| !self.owners.contains_key(ino));
            if unknown || self.scanned.is_none_or(|t| t.elapsed() >= RESCAN) {
                self.owners = socket_owners();
                self.scanned = Some(Instant::now());
            }
            let mut counted = Counted::new();
            for (ino, rx, tx) in deltas {
                if let Some(&pid) = self.owners.get(&ino) {
                    let e = counted.entry(pid).or_default();
                    e.0 += rx;
                    e.1 += tx;
                }
            }
            counted
        }
    }

    /// Which process has each socket open, from `/proc/<pid>/fd` (only
    /// the processes whose descriptors can be read). A socket shared by
    /// several processes (inherited) goes to the oldest, the lowest pid.
    fn socket_owners() -> HashMap<u64, u32> {
        let mut owners = HashMap::new();
        let Ok(dir) = std::fs::read_dir("/proc") else {
            return owners;
        };
        let mut pids: Vec<u32> = dir
            .flatten()
            .filter_map(|e| e.file_name().to_str()?.parse().ok())
            .collect();
        pids.sort_unstable();
        let mut seen = HashSet::new();
        for pid in pids {
            let Ok(fds) = std::fs::read_dir(format!("/proc/{pid}/fd")) else {
                continue;
            };
            for fd in fds.flatten() {
                let Ok(target) = std::fs::read_link(fd.path()) else {
                    continue;
                };
                if let Some(ino) = socket_inode(&target.to_string_lossy()) {
                    if seen.insert(ino) {
                        owners.insert(ino, pid);
                    }
                }
            }
        }
        owners
    }

    /// The inode of a descriptor link like `socket:[12345]`.
    pub(super) fn socket_inode(link: &str) -> Option<u64> {
        link.strip_prefix("socket:[")?
            .strip_suffix(']')?
            .parse()
            .ok()
    }

    /// The kernel's socket statistics over netlink (`NETLINK_SOCK_DIAG`).
    pub(super) mod diag {
        use std::io;

        /// One TCP socket and the bytes it carried since it was opened.
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        pub struct Socket {
            pub inode: u64,
            pub received: u64,
            pub sent: u64,
            /// Connected to this computer itself.
            pub loopback: bool,
        }

        const SOCK_DIAG_BY_FAMILY: u16 = 20;
        const NLMSG_ERROR: u16 = 2;
        const NLMSG_DONE: u16 = 3;
        const INET_DIAG_INFO: u16 = 2;
        const TCP_LISTEN: u32 = 10;
        const NLMSG_HDR: usize = 16;
        /// `struct inet_diag_msg`.
        const DIAG_MSG: usize = 72;
        /// Offsets in `struct tcp_info`.
        const BYTES_ACKED: usize = 120;
        const BYTES_RECEIVED: usize = 128;
        const BYTES_SENT: usize = 200;

        /// Every TCP socket of this network namespace (IPv4 and IPv6)
        /// except listening ones.
        pub fn tcp_sockets() -> io::Result<Vec<Socket>> {
            // SAFETY: a plain socket call; the descriptor is closed by Fd.
            let fd = unsafe {
                libc::socket(
                    libc::AF_NETLINK,
                    libc::SOCK_RAW | libc::SOCK_CLOEXEC,
                    libc::NETLINK_SOCK_DIAG,
                )
            };
            if fd < 0 {
                return Err(io::Error::last_os_error());
            }
            let fd = Fd(fd);
            let mut out = Vec::new();
            for family in [libc::AF_INET as u8, libc::AF_INET6 as u8] {
                request(&fd, family)?;
                receive(&fd, family, &mut out)?;
            }
            Ok(out)
        }

        struct Fd(libc::c_int);
        impl Drop for Fd {
            fn drop(&mut self) {
                // SAFETY: the descriptor is ours and closed once.
                unsafe { libc::close(self.0) };
            }
        }

        fn request(fd: &Fd, family: u8) -> io::Result<()> {
            let mut msg = [0u8; NLMSG_HDR + 56];
            let len = msg.len() as u32;
            msg[0..4].copy_from_slice(&len.to_ne_bytes());
            msg[4..6].copy_from_slice(&SOCK_DIAG_BY_FAMILY.to_ne_bytes());
            let flags = (libc::NLM_F_REQUEST | libc::NLM_F_DUMP) as u16;
            msg[6..8].copy_from_slice(&flags.to_ne_bytes());
            msg[8..12].copy_from_slice(&1u32.to_ne_bytes()); // sequence
            let req = &mut msg[NLMSG_HDR..];
            req[0] = family;
            req[1] = libc::IPPROTO_TCP as u8;
            req[2] = 1 << (INET_DIAG_INFO - 1); // ask for tcp_info
            let states: u32 = 0xfff & !(1 << TCP_LISTEN);
            req[4..8].copy_from_slice(&states.to_ne_bytes());
            // SAFETY: an all-zero sockaddr_nl addresses the kernel.
            let mut addr: libc::sockaddr_nl = unsafe { std::mem::zeroed() };
            addr.nl_family = libc::AF_NETLINK as u16;
            // SAFETY: the buffer and address are valid for the given lengths.
            let sent = unsafe {
                libc::sendto(
                    fd.0,
                    msg.as_ptr().cast(),
                    msg.len(),
                    0,
                    (&addr as *const libc::sockaddr_nl).cast(),
                    std::mem::size_of::<libc::sockaddr_nl>() as u32,
                )
            };
            if sent < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        }

        fn receive(fd: &Fd, family: u8, out: &mut Vec<Socket>) -> io::Result<()> {
            let mut buf = vec![0u8; 64 * 1024];
            loop {
                // SAFETY: the buffer is valid for its length.
                let n = unsafe { libc::recv(fd.0, buf.as_mut_ptr().cast(), buf.len(), 0) };
                if n < 0 {
                    let e = io::Error::last_os_error();
                    if e.kind() == io::ErrorKind::Interrupted {
                        continue;
                    }
                    return Err(e);
                }
                if n == 0 {
                    return Ok(());
                }
                if parse_messages(&buf[..n as usize], family, out)? {
                    return Ok(());
                }
            }
        }

        fn u16_at(b: &[u8], at: usize) -> u16 {
            u16::from_ne_bytes([b[at], b[at + 1]])
        }
        fn u32_at(b: &[u8], at: usize) -> u32 {
            u32::from_ne_bytes(b[at..at + 4].try_into().unwrap())
        }
        fn u64_at(b: &[u8], at: usize) -> u64 {
            u64::from_ne_bytes(b[at..at + 8].try_into().unwrap())
        }

        /// Parses one batch of netlink messages into `out`; `true` once the
        /// dump is complete.
        pub(crate) fn parse_messages(
            mut b: &[u8],
            family: u8,
            out: &mut Vec<Socket>,
        ) -> io::Result<bool> {
            while b.len() >= NLMSG_HDR {
                let len = u32_at(b, 0) as usize;
                if len < NLMSG_HDR || len > b.len() {
                    return Ok(true); // malformed: stop rather than loop
                }
                let kind = u16_at(b, 4);
                let body = &b[NLMSG_HDR..len];
                match kind {
                    NLMSG_DONE => return Ok(true),
                    NLMSG_ERROR => {
                        let code = if body.len() >= 4 {
                            u32_at(body, 0) as i32
                        } else {
                            0
                        };
                        return if code == 0 {
                            Ok(true)
                        } else {
                            Err(io::Error::from_raw_os_error(-code))
                        };
                    }
                    SOCK_DIAG_BY_FAMILY if body.len() >= DIAG_MSG => {
                        if let Some(s) = parse_socket(body, family) {
                            out.push(s);
                        }
                    }
                    _ => {}
                }
                let next = (len + 3) & !3;
                b = &b[next.min(b.len())..];
            }
            Ok(false)
        }

        fn parse_socket(msg: &[u8], family: u8) -> Option<Socket> {
            // inet_diag_msg: family, state, timer, retrans, then the
            // socket id: sport, dport, src[16], dst[16], if, cookie[8].
            let dst = &msg[4 + 4 + 16..4 + 4 + 32];
            let loopback = if family == libc::AF_INET as u8 {
                dst[0] == 127
            } else {
                dst == std::net::Ipv6Addr::LOCALHOST.octets()
                    // An IPv4 address mapped into IPv6 (::ffff:127.x.x.x).
                    || (dst[..10].iter().all(|&b| b == 0)
                        && dst[10] == 0xff
                        && dst[11] == 0xff
                        && dst[12] == 127)
            };
            let inode = u64::from(u32_at(msg, 68));
            // The attributes after the message: look for tcp_info.
            let mut attrs = &msg[DIAG_MSG..];
            while attrs.len() >= 4 {
                let len = u16_at(attrs, 0) as usize;
                let kind = u16_at(attrs, 2);
                if len < 4 || len > attrs.len() {
                    break;
                }
                if kind == INET_DIAG_INFO {
                    let info = &attrs[4..len];
                    if info.len() < BYTES_RECEIVED + 8 {
                        return None; // before Linux 4.1: no byte counters
                    }
                    let received = u64_at(info, BYTES_RECEIVED);
                    // Bytes sent (with retransmissions, like the adapter
                    // counters) from Linux 4.19; before, the acknowledged.
                    let sent = if info.len() >= BYTES_SENT + 8 {
                        u64_at(info, BYTES_SENT)
                    } else {
                        u64_at(info, BYTES_ACKED)
                    };
                    return Some(Socket {
                        inode,
                        received,
                        sent,
                        loopback,
                    });
                }
                attrs = &attrs[((len + 3) & !3).min(attrs.len())..];
            }
            None
        }
    }
}

// ---------------------------------------------------------------------------
// Windows: the kernel's network events (ETW).

#[cfg(windows)]
mod imp {
    use std::sync::{Arc, Mutex};

    use windows_sys::core::GUID;
    use windows_sys::Win32::Foundation::{ERROR_ALREADY_EXISTS, ERROR_SUCCESS};
    use windows_sys::Win32::System::Diagnostics::Etw::{
        CloseTrace, ControlTraceW, EnableTraceEx2, OpenTraceW, ProcessTrace, StartTraceW,
        CONTROLTRACE_HANDLE, EVENT_CONTROL_CODE_ENABLE_PROVIDER, EVENT_RECORD,
        EVENT_TRACE_CONTROL_STOP, EVENT_TRACE_LOGFILEW, EVENT_TRACE_PROPERTIES,
        EVENT_TRACE_REAL_TIME_MODE, PROCESSTRACE_HANDLE, PROCESS_TRACE_MODE_EVENT_RECORD,
        PROCESS_TRACE_MODE_REAL_TIME, WNODE_FLAG_TRACED_GUID,
    };

    use super::{Counted, NetCoverage};

    /// Microsoft-Windows-Kernel-Network.
    const PROVIDER: GUID = GUID::from_u128(0x7dd42a49_5329_4832_8dfd_43d979153a88);
    /// KERNEL_NETWORK_KEYWORD_IPV4 | KERNEL_NETWORK_KEYWORD_IPV6.
    const KEYWORDS: u64 = 0x10 | 0x20;
    /// TCP and UDP "data sent" events, IPv4 and IPv6.
    const SENT: [u16; 4] = [10, 26, 42, 58];
    /// TCP and UDP "data received" events.
    const RECEIVED: [u16; 4] = [11, 27, 43, 59];
    /// IPv6 events carry 16-byte addresses.
    const IPV6: [u16; 4] = [26, 27, 58, 59];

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
        format!("GlassTask network ({program})")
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
        p.props.LogFileMode = EVENT_TRACE_REAL_TIME_MODE;
        p.props.BufferSize = 64; // KB
        p.props.MinimumBuffers = 4;
        p.props.MaximumBuffers = 32;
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
        pub fn start() -> Option<(Self, NetCoverage)> {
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
            // SAFETY: the session was just started; the GUID outlives the call.
            let enabled = unsafe {
                EnableTraceEx2(
                    session,
                    &PROVIDER,
                    EVENT_CONTROL_CODE_ENABLE_PROVIDER,
                    4, // informational
                    KEYWORDS,
                    0,
                    0,
                    std::ptr::null(),
                )
            };
            if enabled != ERROR_SUCCESS {
                stop(&name);
                return None;
            }
            let counted: Shared = Arc::default();
            let context = Arc::into_raw(counted.clone()) as usize;
            let consumer_name = name.clone();
            let thread = std::thread::Builder::new()
                .name("tm-process-network".into())
                .spawn(move || consume(consumer_name, context));
            let Ok(thread) = thread else {
                // SAFETY: the reference handed to the thread is taken back.
                drop(unsafe { Arc::from_raw(context as *const Mutex<Counted>) });
                stop(&name);
                return None;
            };
            Some((
                Self {
                    counted,
                    name,
                    thread: Some(thread),
                },
                NetCoverage::All,
            ))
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
        let (a, b) = (&header.ProviderId, &PROVIDER);
        if (a.data1, a.data2, a.data3, a.data4) != (b.data1, b.data2, b.data3, b.data4) {
            return;
        }
        let id = header.EventDescriptor.Id;
        let received = RECEIVED.contains(&id);
        if !received && !SENT.contains(&id) {
            return;
        }
        let len = record.UserDataLength as usize;
        if record.UserData.is_null() || len < 8 {
            return;
        }
        // SAFETY: UserData holds UserDataLength bytes.
        let data = unsafe { std::slice::from_raw_parts(record.UserData as *const u8, len) };
        let Some((pid, size)) = parse_event(data, IPV6.contains(&id)) else {
            return;
        };
        // SAFETY: see above.
        let counted = unsafe { &*(record.UserContext as *const Mutex<Counted>) };
        let mut counted = counted.lock().unwrap_or_else(|e| e.into_inner());
        let entry = counted.entry(pid).or_default();
        if received {
            entry.0 += u64::from(size);
        } else {
            entry.1 += u64::from(size);
        }
    }

    /// The process id and size of a send or receive event: `PID`, `size`,
    /// then the remote and local address (4 bytes, or 16 for IPv6);
    /// `None` for loopback traffic.
    pub(super) fn parse_event(data: &[u8], ipv6: bool) -> Option<(u32, u32)> {
        let pid = u32::from_le_bytes(data.get(0..4)?.try_into().ok()?);
        let size = u32::from_le_bytes(data.get(4..8)?.try_into().ok()?);
        let loopback = if ipv6 {
            data.get(8..24)? == std::net::Ipv6Addr::LOCALHOST.octets()
        } else {
            *data.get(8)? == 127
        };
        (!loopback).then_some((pid, size))
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::{Counted, NetCoverage};

    pub struct Source;

    impl Source {
        pub fn start() -> Option<(Self, NetCoverage)> {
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
    fn counted_bytes_become_rates_and_idle_processes_are_left_out() {
        let counted = HashMap::from([(1, (1000, 500)), (2, (0, 0))]);
        let r = rates(counted, 0.5);
        assert_eq!(r, HashMap::from([(1, (2000, 1000))]));
        assert!(rates(HashMap::from([(1, (5, 5))]), 0.0).is_empty());
    }

    #[test]
    fn the_services_reading_goes_through_its_file() {
        let dir = tempfile::tempdir().unwrap();
        let reading = ProcessNetReading {
            per_pid: HashMap::from([(42, (1234, 56)), (7, (0, 9))]),
        };
        write_live(dir.path(), 10_000, &reading).unwrap();
        assert_eq!(read_live(dir.path(), 11_000, 3000), Some(reading.clone()));
        assert_eq!(read_live(dir.path(), 20_000, 3000), None, "too old");
        remove_live(dir.path());
        assert_eq!(read_live(dir.path(), 11_000, 3000), None);
        assert!(parse_live("something else\n1\n").is_none());
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn socket_links_name_their_inode() {
        assert_eq!(imp::socket_inode("socket:[12345]"), Some(12345));
        assert_eq!(imp::socket_inode("pipe:[12345]"), None);
        assert_eq!(imp::socket_inode("/dev/null"), None);
    }

    #[cfg(windows)]
    #[test]
    fn events_name_process_and_size_and_loopback_is_left_out() {
        let mut v4 = vec![0u8; 32];
        v4[0..4].copy_from_slice(&1234u32.to_le_bytes());
        v4[4..8].copy_from_slice(&1500u32.to_le_bytes());
        v4[8..12].copy_from_slice(&[93, 184, 216, 34]);
        assert_eq!(imp::parse_event(&v4, false), Some((1234, 1500)));
        v4[8..12].copy_from_slice(&[127, 0, 0, 1]);
        assert_eq!(imp::parse_event(&v4, false), None);
        let mut v6 = vec![0u8; 48];
        v6[0..4].copy_from_slice(&7u32.to_le_bytes());
        v6[4..8].copy_from_slice(&100u32.to_le_bytes());
        v6[23] = 1; // ::1
        assert_eq!(imp::parse_event(&v6, true), None);
        v6[8] = 0x20;
        assert_eq!(imp::parse_event(&v6, true), Some((7, 100)));
        assert_eq!(imp::parse_event(&v6[..6], true), None);
    }

    /// A download from a server in this process shows up as this
    /// process's traffic (Linux: TCP to a non-loopback address of this
    /// computer is still counted per socket).
    #[cfg(target_os = "linux")]
    #[test]
    fn counts_this_processs_own_tcp_traffic() {
        use std::io::{Read, Write};
        let Some(mut reader) = ProcessNetReader::new() else {
            return; // no socket statistics here
        };
        // A non-loopback address of this computer, if there is one.
        let Some(addr) = own_address() else {
            return;
        };
        let listener = std::net::TcpListener::bind((addr, 0)).unwrap();
        let target = listener.local_addr().unwrap();
        // Both sockets stay open until read: a socket closed in between
        // is no longer listed.
        let server = std::thread::spawn(move || {
            let (mut s, _) = listener.accept().unwrap();
            s.write_all(&vec![7u8; 1 << 20]).unwrap();
            s
        });
        let mut client = std::net::TcpStream::connect(target).unwrap();
        let mut got = vec![0u8; 1 << 20];
        client.read_exact(&mut got).unwrap();
        let server = server.join().unwrap();
        let me = std::process::id();
        assert!(reader.covers(me));
        let reading = reader.read();
        let (rx, tx) = reading.per_pid.get(&me).copied().unwrap_or_default();
        // Both ends are this process: 1 MiB each way, as a rate over the
        // (short) time since the reader started.
        assert!(rx >= 1 << 20 && tx >= 1 << 20, "{reading:?}");
        drop((client, server));
    }

    #[cfg(target_os = "linux")]
    fn own_address() -> Option<std::net::IpAddr> {
        // The address used to reach the outside; no packet is sent.
        let probe = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
        probe.connect("192.0.2.1:9").ok()?;
        let ip = probe.local_addr().ok()?.ip();
        (!ip.is_loopback() && !ip.is_unspecified()).then_some(ip)
    }
}
