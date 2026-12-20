use std::collections::HashMap;
use std::path::PathBuf;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use sysinfo::{
    CpuRefreshKind, MemoryRefreshKind, ProcessRefreshKind, ProcessesToUpdate, RefreshKind, System,
    UpdateKind,
};

use crate::nt_process::NtProcess;
use crate::process::is_listed;
use crate::process_disk::ProcessDiskReader;
use crate::process_net::{NetCoverage, ProcessNetReader};
use crate::{
    CpuSnapshot, DriveReader, GpuReader, MemorySnapshot, NetworkReader, PagingReader,
    ProcessSnapshot, SensorReader, SystemSnapshot,
};

/// Samples system metrics.
///
/// CPU usage is computed as the difference between two refreshes, so the
/// first sample after construction may report 0 %. Call [`Collector::sample`]
/// at a fixed interval (at least [`crate::MIN_SAMPLE_INTERVAL`]).
///
/// System-wide metrics are refreshed on every call; the process list only
/// when [`Collector::process_interval`] has elapsed since its last refresh,
/// because enumerating processes is by far the most expensive part.
pub struct Collector {
    system: System,
    process_interval: Duration,
    /// When the last process refresh actually started, for the rates.
    last_process_refresh: Option<Instant>,
    /// When the last process refresh was due: the grid the next ones are
    /// scheduled on (see [`process_schedule`]).
    process_due: Option<Instant>,
    paging: PagingReader,
    /// Page file usage from the last paging reading (Windows), 0–100.
    page_file_usage: Option<f32>,
    drives: DriveReader,
    networks: NetworkReader,
    gpus: GpuReader,
    sensors: SensorReader,
    /// Windows' own process counters at the last process refresh.
    nt_before: HashMap<u32, NtProcess>,
    /// Each process's start time and CPU time (ms) at the last process
    /// refresh (Linux, see [`own_cpu_percent`]).
    cpu_before: HashMap<u32, (u64, u64)>,
    /// The kernel's boot time when [`Collector::system`] was created, which
    /// sysinfo keeps for its start times (see [`shift_start`]).
    boot_time_s: u64,
    /// Network traffic per process, where these rights allow it.
    process_net: Option<ProcessNetReader>,
    /// The background service's data folder, whose readings of the traffic
    /// per process are used where [`Collector::process_net`] can't count
    /// every process (see [`Collector::use_service_network`]).
    service_net: Option<PathBuf>,
    /// Real disk traffic per process (Windows), where these rights allow it.
    process_disk: Option<ProcessDiskReader>,
    /// The thread list read with the process counters at the last process
    /// refresh, for [`Collector::process_disk`].
    threads: crate::nt_process::Threads,
}

impl Collector {
    /// Creates a collector. Fails if the platform's metric sources are unavailable.
    pub fn new() -> Result<Self, CollectorError> {
        let system = System::new_with_specifics(
            RefreshKind::nothing()
                .with_cpu(CpuRefreshKind::nothing().with_usage())
                .with_memory(MemoryRefreshKind::everything()),
        )
        .map_err(CollectorError)?;
        Ok(Self {
            system,
            process_interval: crate::DEFAULT_PROCESS_INTERVAL,
            last_process_refresh: None,
            process_due: None,
            paging: PagingReader::new(),
            page_file_usage: None,
            drives: DriveReader::new(),
            networks: NetworkReader::new(),
            gpus: GpuReader::new(),
            sensors: SensorReader::new(),
            nt_before: HashMap::new(),
            cpu_before: HashMap::new(),
            boot_time_s: System::boot_time().unwrap_or(0),
            process_net: ProcessNetReader::new(),
            service_net: None,
            process_disk: ProcessDiskReader::new(),
            threads: Default::default(),
        })
    }

    /// How often the process list is refreshed.
    pub fn process_interval(&self) -> Duration {
        self.process_interval
    }

    pub fn set_process_interval(&mut self, interval: Duration) {
        self.process_interval = interval;
    }

    /// Takes the traffic per process from the background service whose
    /// data folder is `data`, while it runs and this program can't count
    /// every process itself (without administrator or root rights).
    pub fn use_service_network(&mut self, data: Option<PathBuf>) {
        self.service_net = data;
    }

    /// Whether this program counts the network traffic of every process
    /// itself.
    pub fn counts_all_network(&self) -> bool {
        self.process_net
            .as_ref()
            .is_some_and(|r| r.coverage() == NetCoverage::All)
    }

    /// Whether this program counts the real disk traffic of every process
    /// itself (Windows, as administrator).
    pub fn counts_disk(&self) -> bool {
        self.process_disk.is_some()
    }

    pub fn sample(&mut self) -> SystemSnapshot {
        self.system.refresh_cpu_usage();
        self.system.refresh_memory();

        let due = process_schedule(Instant::now(), self.process_due, self.process_interval);
        let processes_due = due.is_some();
        if due.is_some() {
            self.process_due = due;
        }
        let mut processes = processes_due.then(|| self.refresh_processes());
        let mut process_disk_all_io = false;
        if let Some(list) = &mut processes {
            self.apply_network(list);
            process_disk_all_io = !self.apply_disk(list);
        }
        let gpu = processes_due.then(|| self.gpus.read());
        if let (Some(list), Some(gpu)) = (&mut processes, &gpu) {
            apply_gpu(list, gpu);
        }
        // Paging rates are averages, so reading them as often as the process
        // list is enough and keeps the 100 ms tick cheap.
        let paging = processes_due.then(|| self.paging.read());
        if let Some(p) = &paging {
            self.page_file_usage = p.page_file_usage_percent;
        }
        let drives = processes_due.then(|| self.drives.read());
        let networks = processes_due.then(|| self.networks.read());
        // Temperatures and the battery change slowly; the process list's
        // pace is plenty.
        let sensors = processes_due.then(|| self.sensors.read());
        let cpu = CpuSnapshot {
            total: self.system.global_cpu_usage(),
            per_core: self.system.cpus().iter().map(|c| c.usage()).collect(),
        };
        let memory = MemorySnapshot {
            used: self.system.used_memory(),
            total: self.system.total_memory(),
            swap_used: match self.page_file_usage {
                // sysinfo's Windows value is commit charge beyond RAM, not
                // what is in the page file.
                Some(percent) => {
                    (self.system.total_swap() as f64 * f64::from(percent) / 100.0) as u64
                }
                None => self.system.used_swap(),
            },
            swap_total: self.system.total_swap(),
        };

        SystemSnapshot {
            timestamp_ms: now_ms(),
            cpu,
            memory,
            process_count: self
                .system
                .processes()
                .values()
                .filter(|p| is_listed(p))
                .count(),
            processes,
            paging,
            drives,
            networks,
            gpus: gpu.map(|g| g.gpus),
            sensors,
            process_disk_all_io,
        }
    }

    /// Windows: replaces each process's disk reads and writes – counted by
    /// Windows over all I/O, network and devices included – by its real
    /// disk traffic, counted here as administrator, else the background
    /// service's reading while it runs. Returns whether the list now holds
    /// disk traffic only (always elsewhere: Linux counts storage only).
    fn apply_disk(&mut self, list: &mut [ProcessSnapshot]) -> bool {
        if !cfg!(windows) {
            return true;
        }
        let reading = match (&mut self.process_disk, &self.service_net) {
            (Some(r), _) => Some(r.read(&self.threads)),
            (None, Some(dir)) => {
                crate::process_disk::read_live(dir, now_ms(), SERVICE_NET_MAX_AGE_MS)
            }
            (None, None) => None,
        };
        let Some(reading) = reading else {
            return false;
        };
        for p in list.iter_mut() {
            let (read, written) = reading.per_pid.get(&p.pid).copied().unwrap_or_default();
            p.disk_read_bytes_per_sec = read;
            p.disk_write_bytes_per_sec = written;
        }
        true
    }

    /// Fills in each process's network traffic: counted here where these
    /// rights allow it for every process, else the background service's
    /// reading while it runs, else counted here for the processes that can
    /// be looked into (Linux: the user's own).
    fn apply_network(&mut self, list: &mut [ProcessSnapshot]) {
        let own = self.process_net.as_mut().map(|r| r.read());
        let service = match &self.service_net {
            Some(dir) if !self.counts_all_network() => {
                crate::process_net::read_live(dir, now_ms(), SERVICE_NET_MAX_AGE_MS)
            }
            _ => None,
        };
        let reader = self.process_net.as_ref();
        for p in list.iter_mut() {
            let value = match (&service, &own, reader) {
                (Some(s), ..) => Some(s.per_pid.get(&p.pid).copied().unwrap_or_default()),
                (None, Some(own), Some(r)) if r.covers(p.pid) => {
                    Some(own.per_pid.get(&p.pid).copied().unwrap_or_default())
                }
                _ => None,
            };
            p.net_received_bytes_per_sec = value.map(|v| v.0);
            p.net_sent_bytes_per_sec = value.map(|v| v.1);
        }
    }

    fn refresh_processes(&mut self) -> Vec<ProcessSnapshot> {
        // From the start of one refresh to the next: a refresh that takes a
        // good part of the tick (thousands of processes, a slow machine)
        // must not make the next tick look early.
        let now = Instant::now();
        self.system.refresh_processes_specifics(
            ProcessesToUpdate::All,
            true,
            ProcessRefreshKind::nothing()
                .with_cpu()
                .with_memory()
                .with_disk_usage()
                .with_gpu_usage()
                .with_exe(UpdateKind::OnlyIfNotSet),
        );
        let elapsed = self.last_process_refresh.map(|t| now - t);
        self.last_process_refresh = Some(now);

        let cpu_count = self.system.cpus().len();
        let (nt, threads) = crate::nt_process::read_with_threads();
        self.threads = threads;
        let own_cpu = cfg!(any(target_os = "linux", target_os = "android"));
        // Linux derives start times from the boot time, which moves when the
        // clock is stepped; actions compare with a fresh reading.
        let boot_now = if own_cpu {
            System::boot_time().unwrap_or(self.boot_time_s)
        } else {
            self.boot_time_s
        };
        let boot_then = self.boot_time_s;
        let before = std::mem::take(&mut self.cpu_before);
        let cpu_now = &mut self.cpu_before;
        let mut list: Vec<ProcessSnapshot> = self
            .system
            .processes()
            .values()
            .filter(|p| is_listed(p))
            .map(|p| {
                let mut s = ProcessSnapshot::from_sysinfo(p, cpu_count, elapsed);
                s.start_time_s = shift_start(s.start_time_s, boot_then, boot_now);
                if own_cpu {
                    let now = (p.start_time(), p.accumulated_cpu_time());
                    cpu_now.insert(s.pid, now);
                    s.cpu_percent = match (before.get(&s.pid), elapsed) {
                        (Some(&(start, cpu_ms)), Some(elapsed)) if start == now.0 => {
                            own_cpu_percent(now.1.saturating_sub(cpu_ms), elapsed, cpu_count)
                        }
                        // New (or a reused PID): nothing to compare with yet.
                        _ => 0.0,
                    };
                }
                if let Some(n) = nt.get(&s.pid) {
                    // Windows: private memory outside the working set, from
                    // the counters read for all processes at once.
                    s.swap_bytes = Some(n.private_bytes.saturating_sub(n.private_working_set));
                } else if !cfg!(windows) {
                    s.swap_bytes = crate::process::swapped_bytes(s.pid);
                }
                s
            })
            .collect();
        // Protected processes (Windows) read as 0 through the regular calls.
        crate::nt_process::fill_unreadable(&mut list, &nt, &self.nt_before, elapsed, cpu_count);
        // Windows: memory as the private working set, as Task Manager shows
        // it. The working set counts shared pages (DLLs, mapped files) for
        // every process that uses them, so the processes added up to more
        // than the memory in use.
        crate::nt_process::use_private_working_set(&mut list, &nt);
        self.nt_before = nt;
        list
    }
}

/// How old the background service's reading of the traffic per process
/// may be (it writes one a second).
const SERVICE_NET_MAX_AGE_MS: u64 = 3000;

/// Whether a process refresh is due `now`, given when the last one was due
/// (`last_due`): the time it is counted as due, or `None` if it isn't.
///
/// Refreshes are scheduled on a grid of `interval`, not from when the last
/// one actually ran: a tick that ran late (timer jitter, a slow refresh
/// that overran the tick) must not make the next, punctual tick look early
/// and leave it without a list. A tick a little early (up to half a tick,
/// at most half the interval) still counts. Fallen behind by more than an
/// interval (a suspended computer), the grid starts again from now instead
/// of refreshing on every tick to catch up.
fn process_schedule(
    now: Instant,
    last_due: Option<Instant>,
    interval: Duration,
) -> Option<Instant> {
    let Some(last_due) = last_due else {
        return Some(now);
    };
    let slack = (crate::MIN_SAMPLE_INTERVAL / 2).min(interval / 2);
    let next = last_due + interval;
    if now + slack < next {
        return None;
    }
    Some(if now > next + interval { now } else { next })
}

/// Our GPU reading per process (busiest engine, all engine types) where
/// the GPUs report engine use. Without a GPU, or one without engine figures
/// (NVIDIA, nouveau, radeon on Linux), nothing is known about processes:
/// they read unknown instead of the 0 % sysinfo gives.
fn apply_gpu(list: &mut [ProcessSnapshot], gpu: &crate::gpu::GpuReading) {
    if !gpu.gpus.iter().any(|g| !g.engines.is_empty()) {
        for p in list.iter_mut() {
            p.gpu_percent = None;
        }
        return;
    }
    for p in list.iter_mut() {
        p.gpu_percent = Some(gpu.per_process.get(&p.pid).copied().unwrap_or(0.0));
    }
}

/// `start_s`, computed by sysinfo from the boot time `boot_then`, as it
/// reads with the boot time `boot_now` (they differ after a clock step).
fn shift_start(start_s: u64, boot_then: u64, boot_now: u64) -> u64 {
    if start_s == 0 {
        return 0; // unknown
    }
    (start_s + boot_now).saturating_sub(boot_then)
}

/// A process's CPU use in percent of the whole machine: `cpu_ms` of CPU
/// time over `elapsed` on `cpu_count` logical processors.
///
/// On Linux sysinfo divides a process's CPU time since the last *process*
/// refresh by the machine's CPU time since the last *CPU* refresh; the
/// collector refreshes the CPUs every tick (100 ms) but processes only every
/// second, so every process read about ten times too high (QA 2026-12).
fn own_cpu_percent(cpu_ms: u64, elapsed: Duration, cpu_count: usize) -> f32 {
    let available = elapsed.as_secs_f64() * 1000.0 * cpu_count as f64;
    if available <= 0.0 {
        return 0.0;
    }
    ((cpu_ms as f64 / available * 100.0) as f32).clamp(0.0, 100.0)
}

/// The platform's metric sources could not be initialised.
#[derive(Debug)]
pub struct CollectorError(sysinfo::Error);

impl std::fmt::Display for CollectorError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "failed to initialise system metrics: {}", self.0)
    }
}

impl std::error::Error for CollectorError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        Some(&self.0)
    }
}

pub(crate) fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// After the clock was stepped (NTP after boot or resume, a manual
    /// change), the kernel's boot time moves; actions check a process with a
    /// fresh reading, so the listed start time must move with it, or every
    /// action fails with "changed".
    #[test]
    fn start_times_follow_a_clock_step() {
        assert_eq!(shift_start(1_000, 500, 500), 1_000);
        assert_eq!(shift_start(1_000, 500, 530), 1_030, "clock stepped ahead");
        assert_eq!(shift_start(1_000, 500, 470), 970, "clock stepped back");
        assert_eq!(shift_start(0, 500, 530), 0, "unknown stays unknown");
    }

    #[test]
    fn own_cpu_percent_is_a_share_of_the_machine() {
        let second = Duration::from_secs(1);
        assert_eq!(own_cpu_percent(1000, second, 4), 25.0);
        assert_eq!(own_cpu_percent(4000, second, 4), 100.0);
        assert_eq!(own_cpu_percent(9000, second, 4), 100.0, "clamped");
        assert_eq!(own_cpu_percent(500, second, 1), 50.0);
        assert_eq!(own_cpu_percent(10, Duration::ZERO, 4), 0.0);
        assert_eq!(own_cpu_percent(10, second, 0), 0.0);
        assert!((own_cpu_percent(1000, second, 128) - 0.78125).abs() < 1e-6);
    }

    /// The background service samples once a second with a one-second
    /// process interval: every sample must carry a process list, not every
    /// other one (the refresh itself takes time).
    #[test]
    fn a_list_on_every_tick_when_ticks_match_the_process_interval() {
        let mut c = Collector::new().expect("collector should initialise");
        // A tick must have room for a refresh plus the extra work below; a
        // slow runner (the macOS CI one) takes most of 200 ms for a refresh
        // alone, and then every tick ran late until the grid started over.
        // So the tick is at least twice the slowest of a few refreshes.
        c.set_process_interval(Duration::ZERO);
        let mut refresh = Duration::ZERO;
        for _ in 0..5 {
            let started = Instant::now();
            let _ = c.sample();
            refresh = refresh.max(started.elapsed());
        }
        let work = Duration::from_millis(30);
        let step = Duration::from_millis(200).max((refresh + work) * 2);
        c.set_process_interval(step);
        // On the collector's grid, which starts when the first sample began.
        let mut next = Instant::now();
        let _ = c.sample();
        let mut lists = 0;
        for _ in 0..10 {
            next += step;
            std::thread::sleep(next.saturating_duration_since(Instant::now()));
            let s = c.sample();
            // Like a slow refresh with thousands of processes.
            std::thread::sleep(work);
            lists += usize::from(s.processes.is_some());
        }
        assert!(lists >= 9, "{lists} of 10 ticks had a process list");
    }

    /// A refresh that takes a good part of the tick (thousands of
    /// processes, a slow machine; the macOS CI runner at 200 ms ticks): the
    /// next tick is still due, as refreshes are scheduled on a grid.
    #[test]
    fn a_list_on_every_tick_when_the_refresh_takes_most_of_a_tick() {
        let mut c = Collector::new().expect("collector should initialise");
        c.set_process_interval(Duration::ZERO);
        let _ = c.sample();
        // The slowest of a few refreshes: a busy runner varies a lot, and an
        // average left the step shorter than many single refreshes.
        let mut refresh = Duration::ZERO;
        for _ in 0..5 {
            let started = Instant::now();
            let _ = c.sample();
            refresh = refresh.max(started.elapsed());
        }
        // Longer than a refresh, but by less than the slack (half a tick).
        let step = refresh * 3 / 2;
        c.set_process_interval(step);
        // The ticks' grid starts where the collector's does: when the first
        // sample began, not when it ended (a slow runner's refresh would
        // put every tick late by that much).
        let mut next = Instant::now();
        let _ = c.sample();
        let mut lists = 0;
        for _ in 0..10 {
            next += step;
            std::thread::sleep(next.saturating_duration_since(Instant::now()));
            lists += usize::from(c.sample().processes.is_some());
        }
        assert!(
            lists >= 9,
            "{lists} of 10 ticks of {step:?} had a process list"
        );
    }

    /// One tick that runs late must not cost the next, punctual tick its
    /// list (it used to count from when the late refresh ran).
    #[test]
    fn a_late_tick_does_not_cost_the_next_one_its_list() {
        let mut c = Collector::new().expect("collector should initialise");
        let step = Duration::from_millis(200);
        c.set_process_interval(step);
        // On the collector's grid, which starts when the first sample began.
        let mut next = Instant::now();
        let _ = c.sample();
        let mut lists = Vec::new();
        for i in 0..4 {
            next += step;
            // The second tick wakes 80 ms late: more than the slack.
            let late = if i == 1 {
                Duration::from_millis(80)
            } else {
                Duration::ZERO
            };
            std::thread::sleep((next + late).saturating_duration_since(Instant::now()));
            lists.push(c.sample().processes.is_some());
        }
        assert_eq!(lists, [true; 4], "a list on every tick");
    }

    #[test]
    fn refreshes_are_scheduled_on_a_grid() {
        let t0 = Instant::now();
        let ms = Duration::from_millis;
        let second = Duration::from_secs(1);
        assert_eq!(process_schedule(t0, None, second), Some(t0), "first");
        // Not yet; a little early (within 50 ms) counts on the grid.
        assert_eq!(process_schedule(t0 + ms(900), Some(t0), second), None);
        assert_eq!(
            process_schedule(t0 + ms(960), Some(t0), second),
            Some(t0 + second)
        );
        // Late: still counted at its grid point, so the next punctual tick
        // is due.
        let late = process_schedule(t0 + ms(1300), Some(t0), second).unwrap();
        assert_eq!(late, t0 + second);
        assert!(process_schedule(t0 + ms(2000), Some(late), second).is_some());
        // Behind by more than an interval: start again from now.
        assert_eq!(
            process_schedule(t0 + ms(3500), Some(t0), second),
            Some(t0 + ms(3500))
        );
        // A zero interval refreshes every time.
        assert_eq!(
            process_schedule(t0 + ms(1), Some(t0), Duration::ZERO),
            Some(t0 + ms(1))
        );
    }

    #[test]
    fn gpu_per_process_only_where_the_gpu_reports_engines() {
        use crate::gpu::{GpuEngine, GpuEngineKind, GpuReading, GpuSnapshot};
        let process = |pid| ProcessSnapshot {
            pid,
            parent_pid: None,
            name: "p".into(),
            exe_path: None,
            cpu_percent: 0.0,
            memory_bytes: 0,
            disk_read_bytes_per_sec: 0,
            disk_write_bytes_per_sec: 0,
            gpu_percent: None,
            start_time_s: 0,
            swap_bytes: None,
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        };
        let card = |engines: Vec<GpuEngine>| GpuSnapshot {
            id: "0000:01:00.0".into(),
            name: "GPU".into(),
            engines,
            dedicated_used: None,
            dedicated_total: None,
            shared_used: None,
            shared_total: None,
        };
        // NVIDIA on Linux: listed, but without engine figures.
        let mut list = vec![process(1)];
        let nvidia = GpuReading {
            gpus: vec![card(Vec::new())],
            per_process: HashMap::new(),
        };
        apply_gpu(&mut list, &nvidia);
        assert_eq!(list[0].gpu_percent, None, "unknown, not 0 %");
        // No GPU at all (a VM, a server): sysinfo's 0 % says nothing either.
        let mut list = vec![ProcessSnapshot {
            gpu_percent: Some(0.0),
            ..process(1)
        }];
        apply_gpu(&mut list, &GpuReading::default());
        assert_eq!(list[0].gpu_percent, None, "no GPU: unknown");

        let amd = GpuReading {
            gpus: vec![card(vec![GpuEngine {
                kind: GpuEngineKind::Graphics,
                percent: 30.0,
            }])],
            per_process: HashMap::from([(1, 30.0)]),
        };
        let mut list = vec![process(1), process(2)];
        apply_gpu(&mut list, &amd);
        assert_eq!(list[0].gpu_percent, Some(30.0));
        assert_eq!(list[1].gpu_percent, Some(0.0));
    }

    #[test]
    fn sample_returns_plausible_values() {
        let mut c = Collector::new().expect("collector should initialise");
        std::thread::sleep(crate::MIN_SAMPLE_INTERVAL);
        let s = c.sample();
        assert!(!s.cpu.per_core.is_empty());
        assert!((0.0..=100.0).contains(&s.cpu.total));
        assert!(s.memory.total > 0);
        assert!(s.memory.used <= s.memory.total);
        assert!(s.process_count > 0);
        assert!(s.timestamp_ms > 0);
    }

    #[test]
    fn works_at_the_minimum_interval() {
        let mut c = Collector::new().expect("collector should initialise");
        for _ in 0..5 {
            std::thread::sleep(crate::MIN_SAMPLE_INTERVAL);
            let s = c.sample();
            assert!((0.0..=100.0).contains(&s.cpu.total));
            assert!(s.cpu.per_core.iter().all(|v| (0.0..=100.0).contains(v)));
        }
    }

    #[test]
    fn process_list_is_refreshed_only_when_due() {
        let mut c = Collector::new().expect("collector should initialise");
        c.set_process_interval(Duration::from_secs(3600));
        let first = c.sample();
        assert!(first.process_count > 0, "first sample refreshes processes");
        assert!(first.processes.is_some());
        let refreshed_at = c.last_process_refresh;
        let second = c.sample();
        assert_eq!(c.last_process_refresh, refreshed_at, "not due yet");
        assert!(second.processes.is_none());
        assert!(first.paging.is_some() && second.paging.is_none());
        assert!(first.sensors.is_some() && second.sensors.is_none());

        c.set_process_interval(Duration::ZERO);
        let third = c.sample();
        assert_ne!(c.last_process_refresh, refreshed_at, "due again");
        assert!(third.processes.is_some());
    }

    #[test]
    fn process_list_contains_this_process() {
        let mut c = Collector::new().expect("collector should initialise");
        c.set_process_interval(Duration::ZERO);
        c.sample();
        std::thread::sleep(crate::MIN_SAMPLE_INTERVAL);
        let s = c.sample();
        let list = s.processes.expect("process list refreshed");
        assert_eq!(list.len(), s.process_count);

        let me = list
            .iter()
            .find(|p| p.pid == std::process::id())
            .expect("own process is listed");
        assert!(!me.name.is_empty());
        assert!(me.memory_bytes > 0);
        assert!((0.0..=100.0).contains(&me.cpu_percent));
        assert!(me.start_time_s > 0);
        assert!(list.iter().all(|p| (0.0..=100.0).contains(&p.cpu_percent)));
    }
}
