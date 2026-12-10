//! "What's going on?" for the overview's first line: the traffic light and
//! its causes, decided by `tm_core::status`; the app words them.

use tm_core::status::{
    self, Cause, CauseKind, Culprit, DriveLoad, EventKind, EventMark, Level, MemoryPressure,
    ProcessLoad, Readings, Summary,
};

/// The traffic light; a higher one is worse.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum StatusLevel {
    /// Green: nothing is putting much load on the computer.
    Calm,
    /// Yellow: a resource is busy.
    Busy,
    /// Red: a resource is at its limit.
    Strained,
}

pub enum StatusMemoryPressure {
    Relaxed,
    Tight,
    Swapping,
}

/// The app's event kinds.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum StatusEventKind {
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

/// One process in the span described.
pub struct StatusProcess {
    pub pid: u32,
    pub name: String,
    pub cpu_percent: f32,
    pub memory_bytes: i64,
    /// Read + write.
    pub disk_bytes_per_sec: i64,
    pub gpu_percent: f32,
}

pub struct StatusDrive {
    pub name: String,
    pub active_percent: f32,
}

pub struct StatusEvent {
    pub timestamp_ms: i64,
    pub kind: StatusEventKind,
    pub process: Option<String>,
    pub pid: Option<u32>,
    pub percent: Option<f32>,
    pub drive: Option<String>,
}

/// What was measured over the span described (see `tm_core::status`).
pub struct StatusReadings {
    /// The last moments, or a moment or range in the past.
    pub live: bool,
    pub from_ms: i64,
    pub to_ms: i64,
    pub cpu_percent: Option<f32>,
    pub memory: StatusMemoryPressure,
    pub drives: Vec<StatusDrive>,
    pub gpu_percent: Option<f32>,
    pub network_bytes_per_sec: Option<i64>,
    pub processes: Vec<StatusProcess>,
    pub events: Vec<StatusEvent>,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum StatusCauseKind {
    Cpu,
    Disk,
    MemorySwapping,
    MemoryTight,
    Gpu,
    Network,
    CpuSpikes,
    DiskBusySpells,
    Swapping,
    SwapGrowth,
    Background,
    Crash,
}

/// The program behind a cause.
#[derive(Clone)]
pub struct StatusCulprit {
    pub pid: u32,
    pub name: String,
    /// Percent, bytes or bytes per second, as the cause's resource.
    pub value: f64,
    pub background: Option<StatusEventKind>,
}

#[derive(Clone)]
pub struct StatusCause {
    pub kind: StatusCauseKind,
    /// `Calm` for a mere note.
    pub level: StatusLevel,
    pub value: f64,
    pub drive: Option<String>,
    pub culprit: Option<StatusCulprit>,
    pub count: u32,
    pub at_ms: Option<i64>,
    pub background: Option<StatusEventKind>,
}

/// The answer: the traffic light and its causes, worst first.
#[derive(Clone)]
pub struct StatusSummary {
    pub level: StatusLevel,
    pub causes: Vec<StatusCause>,
}

/// Decides the traffic light and its causes. Pass the previous live
/// summary for hysteresis, `None` for a moment or range in the past.
#[flutter_rust_bridge::frb(sync)]
pub fn summarize_status(
    readings: StatusReadings,
    previous: Option<StatusSummary>,
) -> StatusSummary {
    let previous = previous.map(core_summary);
    status::summarize(&core_readings(readings), previous.as_ref()).into()
}

fn core_readings(r: StatusReadings) -> Readings {
    Readings {
        live: r.live,
        from_ms: r.from_ms,
        to_ms: r.to_ms,
        cpu_percent: r.cpu_percent,
        memory: match r.memory {
            StatusMemoryPressure::Relaxed => MemoryPressure::Relaxed,
            StatusMemoryPressure::Tight => MemoryPressure::Tight,
            StatusMemoryPressure::Swapping => MemoryPressure::Swapping,
        },
        drives: r
            .drives
            .into_iter()
            .map(|d| DriveLoad {
                name: d.name,
                active_percent: d.active_percent,
            })
            .collect(),
        gpu_percent: r.gpu_percent,
        network_bytes_per_sec: r.network_bytes_per_sec.map(to_u64),
        processes: r
            .processes
            .into_iter()
            .map(|p| ProcessLoad {
                pid: p.pid,
                name: p.name,
                cpu_percent: p.cpu_percent,
                memory_bytes: to_u64(p.memory_bytes),
                disk_bytes_per_sec: to_u64(p.disk_bytes_per_sec),
                gpu_percent: p.gpu_percent,
            })
            .collect(),
        events: r
            .events
            .into_iter()
            .map(|e| EventMark {
                timestamp_ms: e.timestamp_ms,
                kind: e.kind.into(),
                process: e.process,
                pid: e.pid,
                percent: e.percent,
                drive: e.drive,
            })
            .collect(),
    }
}

fn to_u64(v: i64) -> u64 {
    u64::try_from(v).unwrap_or(0)
}

fn core_summary(s: StatusSummary) -> Summary {
    Summary {
        level: s.level.into(),
        causes: s
            .causes
            .into_iter()
            .map(|c| Cause {
                kind: c.kind.into(),
                level: c.level.into(),
                value: c.value,
                drive: c.drive,
                culprit: c.culprit.map(|w| Culprit {
                    pid: w.pid,
                    name: w.name,
                    value: w.value,
                    background: w.background.map(Into::into),
                }),
                count: c.count,
                at_ms: c.at_ms,
                background: c.background.map(Into::into),
            })
            .collect(),
    }
}

impl From<Summary> for StatusSummary {
    fn from(s: Summary) -> Self {
        Self {
            level: s.level.into(),
            causes: s
                .causes
                .into_iter()
                .map(|c| StatusCause {
                    kind: c.kind.into(),
                    level: c.level.into(),
                    value: c.value,
                    drive: c.drive,
                    culprit: c.culprit.map(|w| StatusCulprit {
                        pid: w.pid,
                        name: w.name,
                        value: w.value,
                        background: w.background.map(Into::into),
                    }),
                    count: c.count,
                    at_ms: c.at_ms,
                    background: c.background.map(Into::into),
                })
                .collect(),
        }
    }
}

/// Both directions of a one-to-one enum mapping.
macro_rules! same_enum {
    ($bridge:ident, $core:ident, [$($v:ident),* $(,)?]) => {
        impl From<$bridge> for $core {
            fn from(v: $bridge) -> Self {
                match v {
                    $($bridge::$v => $core::$v,)*
                }
            }
        }
        impl From<$core> for $bridge {
            fn from(v: $core) -> Self {
                match v {
                    $($core::$v => $bridge::$v,)*
                }
            }
        }
    };
}

same_enum!(StatusLevel, Level, [Calm, Busy, Strained]);
same_enum!(
    StatusEventKind,
    EventKind,
    [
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
    ]
);
same_enum!(
    StatusCauseKind,
    CauseKind,
    [
        Cpu,
        Disk,
        MemorySwapping,
        MemoryTight,
        Gpu,
        Network,
        CpuSpikes,
        DiskBusySpells,
        Swapping,
        SwapGrowth,
        Background,
        Crash,
    ]
);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_summary_survives_the_round_trip_for_hysteresis() {
        let readings = || StatusReadings {
            live: true,
            from_ms: 0,
            to_ms: 2000,
            cpu_percent: Some(85.0),
            memory: StatusMemoryPressure::Relaxed,
            drives: vec![],
            gpu_percent: None,
            network_bytes_per_sec: None,
            processes: vec![StatusProcess {
                pid: 1,
                name: "compiler".into(),
                cpu_percent: 80.0,
                memory_bytes: 0,
                disk_bytes_per_sec: 0,
                gpu_percent: 0.0,
            }],
            events: vec![],
        };
        let first = summarize_status(readings(), None);
        assert!(first.level == StatusLevel::Busy);
        assert_eq!(first.causes[0].culprit.as_ref().unwrap().name, "compiler");
        // 75 % is below the threshold, but it was named: still busy.
        let mut lower = readings();
        lower.cpu_percent = Some(75.0);
        assert!(summarize_status(lower, Some(first)).level == StatusLevel::Busy);
    }
}
