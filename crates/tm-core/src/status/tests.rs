use super::*;

fn process(pid: u32, name: &str) -> ProcessLoad {
    ProcessLoad {
        pid,
        name: name.into(),
        ..Default::default()
    }
}

fn cpu(pid: u32, name: &str, percent: f32) -> ProcessLoad {
    ProcessLoad {
        cpu_percent: percent,
        ..process(pid, name)
    }
}

fn live() -> Readings {
    Readings {
        live: true,
        from_ms: 8_000,
        to_ms: 10_000,
        ..Default::default()
    }
}

fn past(from_ms: i64, to_ms: i64) -> Readings {
    Readings {
        live: false,
        from_ms,
        to_ms,
        ..Default::default()
    }
}

fn event(ms: i64, kind: EventKind, process: Option<&str>) -> EventMark {
    EventMark {
        timestamp_ms: ms,
        kind,
        process: process.map(Into::into),
        pid: process.map(|_| 7),
        percent: None,
        drive: None,
    }
}

fn kinds(s: &Summary) -> Vec<CauseKind> {
    s.causes.iter().map(|c| c.kind).collect()
}

fn culprit(c: &Cause) -> Option<&str> {
    c.culprit.as_ref().map(|c| c.name.as_str())
}

#[test]
fn nothing_measured_is_calm() {
    let s = summarize(&live(), None);
    assert_eq!(s.level, Level::Calm);
    assert!(s.causes.is_empty());
}

#[test]
fn cpu_thresholds() {
    let at = |v: f32| {
        summarize(
            &Readings {
                cpu_percent: Some(v),
                ..live()
            },
            None,
        )
        .level
    };
    assert_eq!(at(CPU_BUSY - 0.1), Level::Calm);
    assert_eq!(at(CPU_BUSY), Level::Busy);
    assert_eq!(at(CPU_STRAINED - 0.1), Level::Busy);
    assert_eq!(at(CPU_STRAINED), Level::Strained);
}

#[test]
fn names_the_program_behind_the_cpu_load_with_its_processes_added_up() {
    let r = Readings {
        cpu_percent: Some(90.0),
        processes: vec![
            cpu(1, "idle", 1.0),
            cpu(2, "compiler", 30.0),
            cpu(3, "compiler", 50.0),
            cpu(4, "browser", 40.0),
        ],
        ..live()
    };
    let s = summarize(&r, None);
    let c = &s.causes[0];
    assert_eq!(c.kind, CauseKind::Cpu);
    assert_eq!(c.value, 90.0);
    let who = c.culprit.as_ref().unwrap();
    assert_eq!(who.name, "compiler");
    assert_eq!(who.value, 80.0);
    // Its busiest process stands for it.
    assert_eq!(who.pid, 3);
}

#[test]
fn names_no_program_when_none_explains_enough() {
    let r = Readings {
        cpu_percent: Some(90.0),
        processes: (0..10).map(|i| cpu(i, &format!("p{i}"), 8.0)).collect(),
        ..live()
    };
    let s = summarize(&r, None);
    assert_eq!(s.causes[0].kind, CauseKind::Cpu);
    assert_eq!(s.causes[0].culprit, None);
}

#[test]
fn hysteresis_keeps_a_load_named_until_clearly_lower() {
    let at = |v: f32, prev: Option<&Summary>| {
        summarize(
            &Readings {
                cpu_percent: Some(v),
                ..live()
            },
            prev,
        )
    };
    let busy = at(85.0, None);
    assert_eq!(busy.level, Level::Busy);
    // Just below the limit: still said.
    let still = at(CPU_BUSY - 5.0, Some(&busy));
    assert_eq!(still.level, Level::Busy);
    // Clearly lower: quiet.
    let quiet = at(CPU_BUSY - HYSTERESIS_POINTS - 0.1, Some(&still));
    assert_eq!(quiet.level, Level::Calm);
    // Below the limit from quiet: not said.
    assert_eq!(at(CPU_BUSY - 5.0, Some(&quiet)).level, Level::Calm);

    // Red the same way, and from red down to yellow.
    let red = at(97.0, Some(&busy));
    assert_eq!(red.level, Level::Strained);
    assert_eq!(at(CPU_STRAINED - 5.0, Some(&red)).level, Level::Strained);
    assert_eq!(at(CPU_STRAINED - 5.0, Some(&busy)).level, Level::Busy);
    assert_eq!(at(84.0, Some(&red)).level, Level::Busy);
}

#[test]
fn the_named_program_stays_while_about_as_busy() {
    let r = |a: f32, b: f32| Readings {
        cpu_percent: Some(90.0),
        processes: vec![cpu(1, "a", a), cpu(2, "b", b)],
        ..live()
    };
    let first = summarize(&r(50.0, 40.0), None);
    assert_eq!(culprit(&first.causes[0]), Some("a"));
    // "b" is a little busier now: "a" stays.
    let second = summarize(&r(42.0, 48.0), Some(&first));
    assert_eq!(culprit(&second.causes[0]), Some("a"));
    // "b" is clearly busier: it is named.
    let third = summarize(&r(30.0, 60.0), Some(&second));
    assert_eq!(culprit(&third.causes[0]), Some("b"));
    // Without a previous summary, the top one.
    assert_eq!(
        culprit(&summarize(&r(42.0, 48.0), None).causes[0]),
        Some("b")
    );
}

#[test]
fn a_drive_at_its_limit_is_red_and_names_the_busiest_program() {
    let r = Readings {
        drives: vec![
            DriveLoad {
                name: "1 D:".into(),
                active_percent: 20.0,
            },
            DriveLoad {
                name: "0 C:".into(),
                active_percent: 100.0,
            },
        ],
        processes: vec![
            ProcessLoad {
                disk_bytes_per_sec: 40 << 20,
                ..process(1, "backup")
            },
            ProcessLoad {
                disk_bytes_per_sec: 1 << 20,
                ..process(2, "browser")
            },
        ],
        ..live()
    };
    let s = summarize(&r, None);
    assert_eq!(s.level, Level::Strained);
    let c = &s.causes[0];
    assert_eq!(c.kind, CauseKind::Disk);
    assert_eq!(c.drive.as_deref(), Some("0 C:"));
    assert_eq!(c.value, 100.0);
    assert_eq!(culprit(c), Some("backup"));
    assert_eq!(c.culprit.as_ref().unwrap().value, (40 << 20) as f64);
}

#[test]
fn disk_thresholds() {
    let at = |v: f32| {
        summarize(
            &Readings {
                drives: vec![DriveLoad {
                    name: "0 C:".into(),
                    active_percent: v,
                }],
                ..live()
            },
            None,
        )
        .level
    };
    assert_eq!(at(DISK_BUSY - 1.0), Level::Calm);
    assert_eq!(at(DISK_BUSY), Level::Busy);
    assert_eq!(at(DISK_STRAINED), Level::Strained);
}

#[test]
fn memory_pressure_names_the_program_with_the_most_memory() {
    let r = |memory| Readings {
        memory,
        processes: vec![
            ProcessLoad {
                memory_bytes: 1 << 30,
                ..process(1, "small")
            },
            ProcessLoad {
                memory_bytes: 3 << 30,
                ..process(2, "big")
            },
        ],
        ..live()
    };
    let swapping = summarize(&r(MemoryPressure::Swapping), None);
    assert_eq!(swapping.level, Level::Strained);
    assert_eq!(kinds(&swapping), [CauseKind::MemorySwapping]);
    assert_eq!(culprit(&swapping.causes[0]), Some("big"));
    let tight = summarize(&r(MemoryPressure::Tight), None);
    assert_eq!(tight.level, Level::Busy);
    assert_eq!(kinds(&tight), [CauseKind::MemoryTight]);
    assert_eq!(
        summarize(&r(MemoryPressure::Relaxed), None).level,
        Level::Calm
    );
}

#[test]
fn a_full_gpu_is_only_yellow() {
    let s = summarize(
        &Readings {
            gpu_percent: Some(100.0),
            processes: vec![ProcessLoad {
                gpu_percent: 95.0,
                ..process(1, "game")
            }],
            ..live()
        },
        None,
    );
    assert_eq!(s.level, Level::Busy);
    assert_eq!(culprit(&s.causes[0]), Some("game"));
    let below = summarize(
        &Readings {
            gpu_percent: Some(GPU_BUSY - 1.0),
            ..live()
        },
        None,
    );
    assert_eq!(below.level, Level::Calm);
}

#[test]
fn network_traffic_is_a_note_that_never_raises_the_level() {
    let at = |bytes: u64, prev: Option<&Summary>| {
        summarize(
            &Readings {
                network_bytes_per_sec: Some(bytes),
                ..live()
            },
            prev,
        )
    };
    let s = at(NETWORK_NOTE_BYTES_PER_SEC, None);
    assert_eq!(s.level, Level::Calm);
    assert_eq!(kinds(&s), [CauseKind::Network]);
    assert!(at(NETWORK_NOTE_BYTES_PER_SEC - 1, None).causes.is_empty());
    // Kept while somewhat lower.
    let lower = at(NETWORK_NOTE_BYTES_PER_SEC * 3 / 4, Some(&s));
    assert_eq!(kinds(&lower), [CauseKind::Network]);
    assert!(at(NETWORK_NOTE_BYTES_PER_SEC / 2, Some(&lower))
        .causes
        .is_empty());
}

#[test]
fn several_causes_worst_first_at_most_three() {
    let r = Readings {
        cpu_percent: Some(85.0),
        memory: MemoryPressure::Swapping,
        drives: vec![DriveLoad {
            name: "0 C:".into(),
            active_percent: 100.0,
        }],
        gpu_percent: Some(95.0),
        network_bytes_per_sec: Some(100 << 20),
        ..live()
    };
    let s = summarize(&r, None);
    assert_eq!(s.level, Level::Strained);
    assert_eq!(
        kinds(&s),
        [CauseKind::MemorySwapping, CauseKind::Disk, CauseKind::Cpu]
    );
}

#[test]
fn a_busy_background_program_is_recognised_from_its_event() {
    let r = Readings {
        cpu_percent: Some(90.0),
        processes: vec![cpu(7, "MsMpEng.exe", 70.0)],
        // The scan's event was minutes ago, at its start.
        events: vec![event(
            -300_000,
            EventKind::AntivirusScan,
            Some("MsMpEng.exe"),
        )],
        ..live()
    };
    let s = summarize(&r, None);
    assert_eq!(kinds(&s), [CauseKind::Cpu]);
    assert_eq!(
        s.causes[0].culprit.as_ref().unwrap().background,
        Some(EventKind::AntivirusScan)
    );
}

#[test]
fn live_background_work_is_a_note_while_it_is_busy() {
    let r = |cpu_percent| Readings {
        cpu_percent: Some(20.0),
        processes: vec![cpu(7, "TiWorker.exe", cpu_percent)],
        events: vec![event(
            -60_000,
            EventKind::SystemUpdate,
            Some("TiWorker.exe"),
        )],
        ..live()
    };
    let busy = summarize(&r(10.0), None);
    assert_eq!(busy.level, Level::Calm);
    assert_eq!(kinds(&busy), [CauseKind::Background]);
    assert_eq!(busy.causes[0].background, Some(EventKind::SystemUpdate));
    assert!(summarize(&r(0.0), None).causes.is_empty());
}

#[test]
fn live_spikes_do_not_count_measured_load_does() {
    let r = Readings {
        cpu_percent: Some(10.0),
        events: vec![event(9_000, EventKind::CpuSpike, Some("game"))],
        ..live()
    };
    assert_eq!(summarize(&r, None).level, Level::Calm);
}

#[test]
fn past_spans_are_described_by_their_events() {
    let mut spike = event(2_000, EventKind::CpuSpike, Some("compiler"));
    spike.percent = Some(99.0);
    let mut small = event(3_000, EventKind::CpuSpike, Some("browser"));
    small.percent = Some(91.0);
    let mut busy = event(4_000, EventKind::DiskBusy, None);
    busy.drive = Some("0 C:".into());
    busy.percent = Some(100.0);
    let r = Readings {
        cpu_percent: Some(30.0),
        events: vec![
            event(500, EventKind::CpuSpike, Some("before")),
            small,
            spike,
            busy,
            event(5_000, EventKind::CrashReport, Some("WerFault.exe")),
            event(6_000, EventKind::Swapping, None),
        ],
        ..past(1_000, 10_000)
    };
    let s = summarize(&r, None);
    assert_eq!(s.level, Level::Strained);
    assert_eq!(
        kinds(&s),
        [
            CauseKind::Swapping,
            CauseKind::CpuSpikes,
            CauseKind::DiskBusySpells
        ]
    );
    let spikes = &s.causes[1];
    // The one before the span doesn't count; the biggest stands for all.
    assert_eq!(spikes.count, 2);
    assert_eq!(spikes.at_ms, Some(2_000));
    assert_eq!(spikes.value, 99.0);
    assert_eq!(culprit(spikes), Some("compiler"));
    assert_eq!(s.causes[2].drive.as_deref(), Some("0 C:"));
}

#[test]
fn past_events_do_not_repeat_a_measured_load() {
    let r = Readings {
        cpu_percent: Some(97.0),
        processes: vec![cpu(1, "compiler", 90.0)],
        events: vec![event(2_000, EventKind::CpuSpike, Some("compiler"))],
        ..past(1_000, 3_000)
    };
    assert_eq!(kinds(&summarize(&r, None)), [CauseKind::Cpu]);
}

#[test]
fn notes_background_work_and_crashes_in_the_past() {
    let r = Readings {
        events: vec![
            event(2_000, EventKind::SystemUpdate, Some("TiWorker.exe")),
            event(4_000, EventKind::SystemUpdate, Some("TrustedInstaller.exe")),
            event(3_000, EventKind::CrashReport, Some("WerFault.exe")),
        ],
        ..past(1_000, 10_000)
    };
    let s = summarize(&r, None);
    assert_eq!(s.level, Level::Calm);
    assert_eq!(kinds(&s), [CauseKind::Background, CauseKind::Crash]);
    assert_eq!(s.causes[0].at_ms, Some(4_000));
    assert_eq!(culprit(&s.causes[0]), Some("TrustedInstaller.exe"));
    assert_eq!(s.causes[1].count, 1);
}

#[test]
fn a_crash_is_noted_live_for_a_minute() {
    let r = |ms| Readings {
        events: vec![event(ms, EventKind::CrashReport, Some("WerFault.exe"))],
        ..live()
    };
    assert_eq!(kinds(&summarize(&r(9_000), None)), [CauseKind::Crash]);
    assert!(summarize(&r(10_000 - CRASH_NOTE_MS - 1), None)
        .causes
        .is_empty());
}

#[test]
fn notes_come_after_loads() {
    let r = Readings {
        network_bytes_per_sec: Some(100 << 20),
        cpu_percent: Some(90.0),
        ..live()
    };
    assert_eq!(
        kinds(&summarize(&r, None)),
        [CauseKind::Cpu, CauseKind::Network]
    );
}
