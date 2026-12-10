//! "What's going on?": the answer in one line, with a traffic light.
//!
//! [`summarize`] turns what was measured over a short span (the last two
//! seconds live, or a moment or range the user scrolled back to) into a
//! [`Level`] and the few [`Cause`]s worth naming, each with the program
//! behind it. The frontend only words them.
//!
//! The rules are plain thresholds. Live, the previous [`Summary`] is passed
//! back in so a load that has been named stays named until it is clearly
//! lower (hysteresis), and the program named stays the same while it is
//! still about as busy as the top one: the line never flickers between
//! states or names.

use std::collections::HashMap;

/// The traffic light. Ordered: a higher level is worse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default)]
pub enum Level {
    /// Green: nothing is putting much load on the computer.
    #[default]
    Calm,
    /// Yellow: a resource is busy; the computer may react more slowly.
    Busy,
    /// Red: a resource is at its limit; this is likely why it is slow.
    Strained,
}

/// How hard the system is pressed for memory, as classified by the
/// frontend from available memory, the commit charge and the paging rate.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum MemoryPressure {
    #[default]
    Relaxed,
    Tight,
    Swapping,
}

/// The event markers this module knows about (the frontend's event kinds).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum EventKind {
    CpuSpike,
    DiskBusy,
    Swapping,
    SwapGrew,
    ProcessStarted,
    ProcessEnded,
    AntivirusScan,
    SystemUpdate,
    SearchIndexing,
    Maintenance,
    CrashReport,
    BigFile,
    CacheGrew,
}

impl EventKind {
    /// Background work that causes load without the user starting anything.
    pub fn is_background(self) -> bool {
        matches!(
            self,
            Self::AntivirusScan | Self::SystemUpdate | Self::SearchIndexing | Self::Maintenance
        )
    }
}

/// One process at the time (or averaged over the span) described.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct ProcessLoad {
    pub pid: u32,
    pub name: String,
    /// Share of the whole machine's CPU, 0–100.
    pub cpu_percent: f32,
    pub memory_bytes: u64,
    /// Read + write.
    pub disk_bytes_per_sec: u64,
    /// 0–100, where the platform reports it per process.
    pub gpu_percent: f32,
}

/// One drive's active time.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct DriveLoad {
    /// As the frontend names drives (e.g. `0 C:`).
    pub name: String,
    pub active_percent: f32,
}

/// An event marker in or near the span.
#[derive(Debug, Clone, PartialEq)]
pub struct EventMark {
    pub timestamp_ms: i64,
    pub kind: EventKind,
    pub process: Option<String>,
    pub pid: Option<u32>,
    /// CPU usage of a spike, active time of a busy drive.
    pub percent: Option<f32>,
    /// The drive of a busy-drive event.
    pub drive: Option<String>,
}

/// What was measured over the span described. `None`s are not measured on
/// this platform (or not kept for that time).
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Readings {
    /// The last moments (`true`), or a moment or range in the past. Event
    /// markers only raise the level for the past: live, what is measured
    /// now counts, and an event is just its trace.
    pub live: bool,
    /// The span described, in milliseconds since the Unix epoch.
    pub from_ms: i64,
    pub to_ms: i64,
    /// Whole machine, 0–100, averaged over the span.
    pub cpu_percent: Option<f32>,
    pub memory: MemoryPressure,
    pub drives: Vec<DriveLoad>,
    /// The busiest GPU engine, 0–100.
    pub gpu_percent: Option<f32>,
    /// Received + sent over all adapters.
    pub network_bytes_per_sec: Option<u64>,
    /// The processes of the span; may be empty (not kept that long).
    pub processes: Vec<ProcessLoad>,
    /// Event markers of the span. Live, also older ones: they tell which
    /// busy program is background work (a virus scan runs for minutes, its
    /// event is only at the start).
    pub events: Vec<EventMark>,
}

/// What a [`Cause`] is about.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum CauseKind {
    /// The processor is busy ([`Cause::value`]: percent).
    Cpu,
    /// A drive is busy ([`Cause::drive`], [`Cause::value`]: active percent).
    Disk,
    /// Memory ran out; the system moves it to the disk.
    MemorySwapping,
    /// Little memory is left.
    MemoryTight,
    /// The graphics card is busy ([`Cause::value`]: percent).
    Gpu,
    /// Much network traffic ([`Cause::value`]: bytes per second). Never
    /// raises the level on its own: a download doesn't slow a computer.
    Network,
    /// The processor was at its limit for a while ([`Cause::count`] times,
    /// the biggest at [`Cause::at_ms`] with [`Cause::value`] percent).
    CpuSpikes,
    /// A drive was busy all the time ([`Cause::count`] times).
    DiskBusySpells,
    /// The system started swapping ([`Cause::count`] times).
    Swapping,
    /// The swap in use grew notably ([`Cause::count`] times).
    SwapGrowth,
    /// Background work ran ([`Cause::background`]); just a note.
    Background,
    /// A program crashed; just a note.
    Crash,
}

/// The program behind a cause: all its processes added up by name, its
/// busiest process standing for it.
#[derive(Debug, Clone, PartialEq)]
pub struct Culprit {
    pub pid: u32,
    pub name: String,
    /// In the resource's unit: percent, bytes, bytes per second.
    pub value: f64,
    /// Known background work (a virus scan, an update…), from the events.
    pub background: Option<EventKind>,
}

/// One reason for the level.
#[derive(Debug, Clone, PartialEq)]
pub struct Cause {
    pub kind: CauseKind,
    /// How much this cause weighs; [`Level::Calm`] for a mere note.
    pub level: Level,
    /// See [`CauseKind`]; 0 where there is none.
    pub value: f64,
    pub drive: Option<String>,
    pub culprit: Option<Culprit>,
    /// For event causes: how many events; 1 otherwise.
    pub count: u32,
    /// For event causes: when the most notable one was.
    pub at_ms: Option<i64>,
    /// For [`CauseKind::Background`]: which kind of work.
    pub background: Option<EventKind>,
}

/// The answer: the traffic light and its causes, worst first.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Summary {
    pub level: Level,
    /// At most [`MAX_CAUSES`], worst first; notes ([`Level::Calm`]) last.
    pub causes: Vec<Cause>,
}

/// More would not fit in one line.
pub const MAX_CAUSES: usize = 3;

/// CPU usage (whole machine) from which the processor is busy, and at its
/// limit.
pub const CPU_BUSY: f32 = 80.0;
pub const CPU_STRAINED: f32 = 95.0;

/// Active time of a drive from which it is busy, and at its limit (the
/// infamous "disk at 100 %").
pub const DISK_BUSY: f32 = 80.0;
pub const DISK_STRAINED: f32 = 95.0;

/// GPU usage from which the graphics card is busy. A full GPU is what a
/// game wants, so it is never red.
pub const GPU_BUSY: f32 = 90.0;

/// Network traffic worth a note.
pub const NETWORK_NOTE_BYTES_PER_SEC: u64 = 25 << 20;

/// Once named, a load stays named until it is this many points (percent)
/// below its threshold; network traffic until it is below this share of
/// its threshold.
pub const HYSTERESIS_POINTS: f32 = 10.0;
pub const NETWORK_HYSTERESIS_SHARE: f64 = 0.6;

/// The share of a load a program must explain to be named as its cause;
/// below it, the load comes from many small processes or from ones this
/// app can't see into.
pub const CULPRIT_SHARE: f64 = 0.3;

/// The program named before stays named while it has at least this share
/// of the top program's value, so two similar programs don't take turns.
pub const CULPRIT_STICKY_SHARE: f64 = 0.8;

/// Live, a crash is noted for this long.
pub const CRASH_NOTE_MS: i64 = 60_000;

/// Summarizes [`Readings`]. Pass the previous live summary as `previous`
/// for hysteresis; `None` for a moment or range in the past.
pub fn summarize(readings: &Readings, previous: Option<&Summary>) -> Summary {
    let prev = |kind: CauseKind| previous.and_then(|p| p.causes.iter().find(|c| c.kind == kind));
    // The threshold to reach `enter`, lower while the cause was already
    // named at that level or above.
    let reached = |kind: CauseKind, value: f32, enter: f32, level: Level| {
        let held = prev(kind).is_some_and(|c| c.level >= level);
        value
            >= if held {
                enter - HYSTERESIS_POINTS
            } else {
                enter
            }
    };
    let background = background_by_name(&readings.events);
    let apps = Apps::of(&readings.processes, &background);
    let mut causes = Vec::new();

    // Measured loads. Memory first: when it runs out, the disk and the
    // processor are busy because of it.
    let memory = match readings.memory {
        MemoryPressure::Swapping => Some((CauseKind::MemorySwapping, Level::Strained)),
        MemoryPressure::Tight => Some((CauseKind::MemoryTight, Level::Busy)),
        MemoryPressure::Relaxed => None,
    };
    if let Some((kind, level)) = memory {
        // The program holding the most memory, whatever its share: memory
        // is full because of all of them, but this one frees the most.
        let culprit = apps.top(
            |p| p.memory_bytes as f64,
            prev(kind).or(prev(other_memory(kind))),
        );
        causes.push(Cause::new(kind, level, 0.0, culprit));
    }

    if let Some(cpu) = readings.cpu_percent {
        let level = if reached(CauseKind::Cpu, cpu, CPU_STRAINED, Level::Strained) {
            Some(Level::Strained)
        } else if reached(CauseKind::Cpu, cpu, CPU_BUSY, Level::Busy) {
            Some(Level::Busy)
        } else {
            None
        };
        if let Some(level) = level {
            let culprit = apps.culprit(
                |p| f64::from(p.cpu_percent),
                Some(f64::from(cpu)),
                prev(CauseKind::Cpu),
            );
            causes.push(Cause::new(CauseKind::Cpu, level, f64::from(cpu), culprit));
        }
    }

    if let Some(drive) = readings
        .drives
        .iter()
        .max_by(|a, b| a.active_percent.total_cmp(&b.active_percent))
    {
        let v = drive.active_percent;
        let level = if reached(CauseKind::Disk, v, DISK_STRAINED, Level::Strained) {
            Some(Level::Strained)
        } else if reached(CauseKind::Disk, v, DISK_BUSY, Level::Busy) {
            Some(Level::Busy)
        } else {
            None
        };
        if let Some(level) = level {
            // Shares of what the processes read and write together: the
            // drive's own byte count also holds what no process is charged
            // for.
            let culprit =
                apps.culprit(|p| p.disk_bytes_per_sec as f64, None, prev(CauseKind::Disk));
            let mut cause = Cause::new(CauseKind::Disk, level, f64::from(v), culprit);
            cause.drive = Some(drive.name.clone());
            causes.push(cause);
        }
    }

    if let Some(gpu) = readings.gpu_percent {
        if reached(CauseKind::Gpu, gpu, GPU_BUSY, Level::Busy) {
            let culprit = apps.culprit(
                |p| f64::from(p.gpu_percent),
                Some(f64::from(gpu)),
                prev(CauseKind::Gpu),
            );
            causes.push(Cause::new(
                CauseKind::Gpu,
                Level::Busy,
                f64::from(gpu),
                culprit,
            ));
        }
    }

    if let Some(net) = readings.network_bytes_per_sec {
        let enter = NETWORK_NOTE_BYTES_PER_SEC as f64;
        let limit = if prev(CauseKind::Network).is_some() {
            enter * NETWORK_HYSTERESIS_SHARE
        } else {
            enter
        };
        if net as f64 >= limit {
            causes.push(Cause::new(
                CauseKind::Network,
                Level::Calm,
                net as f64,
                None,
            ));
        }
    }

    events(readings, &apps, &mut causes);

    // Worst first; among equals, the measured loads in the order above
    // (the sort is stable).
    causes.sort_by_key(|c| std::cmp::Reverse(c.level));
    causes.truncate(MAX_CAUSES);
    Summary {
        level: causes.iter().map(|c| c.level).max().unwrap_or(Level::Calm),
        causes,
    }
}

fn other_memory(kind: CauseKind) -> CauseKind {
    if kind == CauseKind::MemorySwapping {
        CauseKind::MemoryTight
    } else {
        CauseKind::MemorySwapping
    }
}

impl Cause {
    fn new(kind: CauseKind, level: Level, value: f64, culprit: Option<Culprit>) -> Self {
        Self {
            kind,
            level,
            value,
            drive: None,
            culprit,
            count: 1,
            at_ms: None,
            background: None,
        }
    }
}

/// Causes from the event markers: in the past, what happened during the
/// span (unless a measured load already says it); live, only notes.
fn events(readings: &Readings, apps: &Apps, causes: &mut Vec<Cause>) {
    let has = |causes: &[Cause], kind: CauseKind| causes.iter().any(|c| c.kind == kind);
    let in_span =
        |e: &&EventMark| e.timestamp_ms >= readings.from_ms && e.timestamp_ms <= readings.to_ms;

    if !readings.live {
        let groups: [(EventKind, CauseKind, Level, &[CauseKind]); 4] = [
            (
                EventKind::Swapping,
                CauseKind::Swapping,
                Level::Strained,
                &[CauseKind::MemorySwapping],
            ),
            (
                EventKind::CpuSpike,
                CauseKind::CpuSpikes,
                Level::Busy,
                &[CauseKind::Cpu],
            ),
            (
                EventKind::DiskBusy,
                CauseKind::DiskBusySpells,
                Level::Busy,
                &[CauseKind::Disk],
            ),
            (
                EventKind::SwapGrew,
                CauseKind::SwapGrowth,
                Level::Busy,
                &[CauseKind::MemorySwapping, CauseKind::Swapping],
            ),
        ];
        for (event, kind, level, covered_by) in groups {
            if covered_by.iter().any(|k| has(causes, *k)) {
                continue;
            }
            let found: Vec<&EventMark> = readings
                .events
                .iter()
                .filter(in_span)
                .filter(|e| e.kind == event)
                .collect();
            // The biggest one stands for all (the first among equals).
            let Some(top) = found.iter().copied().reduce(|best, e| {
                if e.percent.unwrap_or(0.0) > best.percent.unwrap_or(0.0) {
                    e
                } else {
                    best
                }
            }) else {
                continue;
            };
            let culprit = top.process.as_ref().map(|name| Culprit {
                pid: top.pid.unwrap_or(0),
                name: name.clone(),
                value: 0.0,
                background: apps.background_of(name),
            });
            let mut cause = Cause::new(kind, level, f64::from(top.percent.unwrap_or(0.0)), culprit);
            cause.count = u32::try_from(found.len()).unwrap_or(u32::MAX);
            cause.at_ms = Some(top.timestamp_ms);
            cause.drive = top.drive.clone();
            causes.push(cause);
        }
    }

    // Background work not already named as a culprit: a note, the latest
    // of each kind.
    let named: Vec<EventKind> = causes
        .iter()
        .filter_map(|c| c.culprit.as_ref()?.background)
        .collect();
    let mut notes: Vec<&EventMark> = Vec::new();
    // Live, also older events: work like a scan runs on after its event.
    for e in readings
        .events
        .iter()
        .filter(|e| readings.live || in_span(e))
    {
        if !e.kind.is_background() || named.contains(&e.kind) {
            continue;
        }
        // Live, background work counts only while it is busy, and that
        // shows in the processes (its event is at its start).
        if readings.live && !e.process.as_ref().is_some_and(|n| apps.is_busy(n)) {
            continue;
        }
        match notes.iter_mut().find(|n| n.kind == e.kind) {
            Some(n) if n.timestamp_ms < e.timestamp_ms => *n = e,
            Some(_) => {}
            None => notes.push(e),
        }
    }
    for e in notes {
        let mut cause = Cause::new(
            CauseKind::Background,
            Level::Calm,
            0.0,
            e.process.as_ref().map(|name| Culprit {
                pid: e.pid.unwrap_or(0),
                name: name.clone(),
                value: 0.0,
                background: Some(e.kind),
            }),
        );
        cause.background = Some(e.kind);
        cause.at_ms = Some(e.timestamp_ms);
        causes.push(cause);
    }

    // The latest crash: live only while it is recent.
    let crashes: Vec<&EventMark> = readings
        .events
        .iter()
        .filter(|e| e.kind == EventKind::CrashReport)
        .filter(|e| {
            if readings.live {
                e.timestamp_ms >= readings.to_ms - CRASH_NOTE_MS && e.timestamp_ms <= readings.to_ms
            } else {
                in_span(e)
            }
        })
        .collect();
    if let Some(last) = crashes.iter().max_by_key(|e| e.timestamp_ms) {
        let mut cause = Cause::new(CauseKind::Crash, Level::Calm, 0.0, None);
        cause.count = u32::try_from(crashes.len()).unwrap_or(u32::MAX);
        cause.at_ms = Some(last.timestamp_ms);
        causes.push(cause);
    }
}

/// Which program names are background work, from the events.
fn background_by_name(events: &[EventMark]) -> HashMap<String, EventKind> {
    events
        .iter()
        .filter(|e| e.kind.is_background())
        .filter_map(|e| Some((e.process.as_ref()?.to_lowercase(), e.kind)))
        .collect()
}

/// The processes grouped into programs by name.
struct Apps<'a> {
    processes: &'a [ProcessLoad],
    background: &'a HashMap<String, EventKind>,
}

/// A process counts as busy (for background notes) from this CPU share or
/// disk rate on.
const BUSY_CPU: f32 = 5.0;
const BUSY_DISK: u64 = 1 << 20;

impl<'a> Apps<'a> {
    fn of(processes: &'a [ProcessLoad], background: &'a HashMap<String, EventKind>) -> Self {
        Self {
            processes,
            background,
        }
    }

    fn background_of(&self, name: &str) -> Option<EventKind> {
        self.background.get(&name.to_lowercase()).copied()
    }

    fn is_busy(&self, name: &str) -> bool {
        self.processes.iter().any(|p| {
            p.name.eq_ignore_ascii_case(name)
                && (p.cpu_percent >= BUSY_CPU || p.disk_bytes_per_sec >= BUSY_DISK)
        })
    }

    /// Each program's total and its busiest process, in order of first
    /// appearance.
    fn totals(&self, value: impl Fn(&ProcessLoad) -> f64) -> Vec<(f64, &'a ProcessLoad)> {
        let mut index: HashMap<&str, usize> = HashMap::new();
        let mut out: Vec<(f64, &ProcessLoad, f64)> = Vec::new();
        for p in self.processes {
            let v = value(p);
            if v <= 0.0 {
                continue;
            }
            match index.get(p.name.as_str()) {
                Some(&i) => {
                    let entry = &mut out[i];
                    entry.0 += v;
                    if v > entry.2 {
                        entry.1 = p;
                        entry.2 = v;
                    }
                }
                None => {
                    index.insert(&p.name, out.len());
                    out.push((v, p, v));
                }
            }
        }
        out.into_iter().map(|(sum, p, _)| (sum, p)).collect()
    }

    /// The program with the most of `value`, whatever its share.
    fn top(
        &self,
        value: impl Fn(&ProcessLoad) -> f64,
        previous: Option<&Cause>,
    ) -> Option<Culprit> {
        self.pick(self.totals(value), None, previous)
    }

    /// The program behind a load: the one with the most of `value`, if it
    /// explains at least [`CULPRIT_SHARE`] of `total` (or of all processes
    /// together, without a total).
    fn culprit(
        &self,
        value: impl Fn(&ProcessLoad) -> f64,
        total: Option<f64>,
        previous: Option<&Cause>,
    ) -> Option<Culprit> {
        let totals = self.totals(value);
        let all = total.unwrap_or_else(|| totals.iter().map(|t| t.0).sum());
        self.pick(totals, Some(all * CULPRIT_SHARE), previous)
    }

    fn pick(
        &self,
        totals: Vec<(f64, &ProcessLoad)>,
        min: Option<f64>,
        previous: Option<&Cause>,
    ) -> Option<Culprit> {
        let best = totals
            .iter()
            .copied()
            .reduce(|a, b| if b.0 > a.0 { b } else { a })?;
        // The one named before, while it is about as busy.
        let kept = previous
            .and_then(|c| c.culprit.as_ref())
            .and_then(|c| totals.iter().find(|t| t.1.name == c.name))
            .filter(|t| t.0 >= best.0 * CULPRIT_STICKY_SHARE)
            .copied();
        let (value, p) = kept.unwrap_or(best);
        if min.is_some_and(|m| value < m) {
            return None;
        }
        Some(Culprit {
            pid: p.pid,
            name: p.name.clone(),
            value,
            background: self.background_of(&p.name),
        })
    }
}

#[cfg(test)]
mod tests;
