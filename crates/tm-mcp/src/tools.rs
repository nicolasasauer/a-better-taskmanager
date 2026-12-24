//! The tools: what each one reads and how it answers. All of them only read.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use serde_json::{json, Map, Value};
use tm_core::actions::ProcessRef;
use tm_core::history_store::HistoryStore;
use tm_core::mcp::McpSettings;
use tm_core::{Collector, SystemSnapshot};

const MIB: f64 = 1024.0 * 1024.0;
const KIB: f64 = 1024.0;

/// What the tools keep between calls: the collector, so CPU usage (a
/// difference between two readings) is ready without waiting each time.
pub struct Context {
    collector: Option<Collector>,
    last: Option<(Instant, SystemSnapshot)>,
    agent_history: Option<PathBuf>,
}

impl Context {
    pub fn new(agent_history: Option<PathBuf>) -> Self {
        Self {
            collector: None,
            last: None,
            agent_history,
        }
    }

    /// A reading of the system with CPU usage over at least half a second.
    fn snapshot(&mut self) -> Result<SystemSnapshot, String> {
        if let Some((at, snap)) = &self.last {
            if at.elapsed() < Duration::from_millis(500) {
                return Ok(snap.clone());
            }
        }
        if self.collector.is_none() {
            let mut c = Collector::new().map_err(|e| format!("cannot read the system: {e}"))?;
            c.set_process_interval(Duration::ZERO);
            c.use_service_network(Some(tm_core::agent::data_dir()));
            self.collector = Some(c);
        }
        let collector = self.collector.as_mut().expect("just created");
        // A long pause (or none before) makes the next difference meaningless.
        if self
            .last
            .as_ref()
            .is_none_or(|(at, _)| at.elapsed() > Duration::from_secs(10))
        {
            collector.sample();
            std::thread::sleep(Duration::from_millis(700));
        }
        let snap = collector.sample();
        self.last = Some((Instant::now(), snap.clone()));
        Ok(snap)
    }

    /// The histories to read, the app's first: it samples more often.
    fn histories(&self, settings: &McpSettings) -> Vec<(&'static str, HistoryStore)> {
        let mut found = Vec::new();
        if let Some(dir) = &settings.history_dir {
            if let Ok(store) = HistoryStore::open_read_only(dir) {
                found.push(("app", store));
            }
        }
        if let Some(dir) = &self.agent_history {
            if let Ok(store) = HistoryStore::open_read_only(dir) {
                found.push(("background service", store));
            }
        }
        found
    }

    /// The storage analyses to read, the app's first.
    fn storage(&self, settings: &McpSettings) -> crate::storage::Stores {
        use tm_core::storage_history::StorageHistory;
        let mut found = Vec::new();
        for (source, dir) in [
            ("app", settings.history_dir.as_ref()),
            ("background service", self.agent_history.as_ref()),
        ] {
            if let Some(h) = dir.and_then(|d| StorageHistory::open_read_only(d).ok()) {
                found.push((source, h));
            }
        }
        found
    }
}

/// The tool definitions, in the order of [`tm_core::mcp::READ_TOOLS`].
pub fn definitions() -> Vec<Value> {
    let none = json!({"type": "object", "properties": {}});
    let minutes = |default: u32, what: &str| {
        json!({"type": "number", "minimum": 1, "default": default,
               "description": format!("How many minutes back {what}.")})
    };
    let limit = |default: u32, max: u32| json!({"type": "integer", "minimum": 1, "maximum": max, "default": default});
    let defs = [
        (
            "system_overview",
            "System overview",
            "What the computer is doing right now: CPU (total and per core), memory and swap, \
             paging, each drive's activity, network traffic per adapter, GPU usage and video memory, \
             the number of processes and the five busiest (this app's own marked self). \
             A virtual adapter's traffic (WSL, a VPN) also passes a physical one or stays on \
             the computer: don't add it to the total. \
             cpu.unattributed_percent is the CPU no process explains.",
            none.clone(),
        ),
        (
            "list_processes",
            "List processes",
            "The running processes with CPU (share of the whole machine, 0–100), memory, disk \
             and GPU use, sorted by what is asked. Optionally filtered by name or grouped by \
             program (one entry for all browser processes, for example). \
             cpu_unattributed_percent is the CPU no listed process explains (the kernel, \
             processes that came and went between readings). This app's own processes are \
             marked self. GPU use is a process's busiest engine (3D, compute, copy, video). \
             On Windows, not_in_ram_mib is private memory outside RAM – paged out, compressed \
             or reserved but never touched – an upper bound, not page-file use; on Linux, \
             swapped_mib is the memory in swap.",
            json!({"type": "object", "properties": {
                "sort_by": {"type": "string", "enum": ["cpu", "memory", "disk", "gpu"], "default": "cpu"},
                "name": {"type": "string", "description": "Only processes whose name contains this (any case)."},
                "group_by_program": {"type": "boolean", "default": false},
                "limit": limit(15, 200),
            }}),
        ),
        (
            "process_details",
            "Process details",
            "Everything known about one process: program file, command line, working folder, \
             user, start time, state, threads, and who published and signed the program \
             (Windows). Command lines can contain private data such as file names.",
            json!({"type": "object", "required": ["pid"], "properties": {
                "pid": {"type": "integer", "minimum": 0},
            }}),
        ),
        (
            "network_connections",
            "Network connections",
            "TCP and UDP connections and listening ports, with the owning process. \
             Optionally for one process or one state; matching_total counts all that match, \
             even beyond limit.",
            json!({"type": "object", "properties": {
                "pid": {"type": "integer", "minimum": 0},
                "state": {"type": "string", "enum": ["listen", "established", "other"]},
                "limit": limit(100, 1000),
            }}),
        ),
        (
            "history",
            "System history",
            "CPU, memory, swap, disk, network and GPU over the last minutes, hours or days, \
             from the local history (average and maximum per interval, so short spikes stay \
             visible). Use it to find out when the computer was busy.",
            json!({"type": "object", "properties": {
                "minutes": minutes(60, "to look"),
                "points": limit(30, 240),
            }}),
        ),
        (
            "processes_at",
            "Processes at a moment",
            "Which processes were busiest at a moment in the past, from the local history: \
             the answer to 'what was slowing my computer down then?'.",
            json!({"type": "object", "required": ["minutes_ago"], "properties": {
                "minutes_ago": {"type": "number", "minimum": 0,
                                "description": "How many minutes ago the moment was."},
                "sort_by": {"type": "string", "enum": ["cpu", "memory", "disk", "gpu", "network"], "default": "cpu"},
                "limit": limit(10, 100),
            }}),
        ),
        (
            "events",
            "Notable events",
            "Notable moments the app recorded: CPU spikes, busy drives, swapping, programs \
             that started or ended or crashed, and background work such as virus scans, \
             updates and indexing – each with the process involved where known. A CPU spike \
             names a program only when it explains a real share of it; otherwise it says \
             the cause is not visible. Busy drives and new files carry the process that \
             was writing the most then (busiest_disk_process – the likely, not a proven, \
             cause). Duplicates are removed.",
            json!({"type": "object", "properties": {
                "minutes": minutes(60, "to look"),
                "limit": limit(50, 500),
                "kinds": {"type": "array", "items": {"type": "string"},
                          "description": "Only these kinds, e.g. [\"cpu_spike\", \"crash_report\", \"big_file\"]."},
                "min_size_mib": {"type": "number", "minimum": 0,
                                 "description": "Leave out file events smaller than this."},
                "group": {"type": "boolean", "default": true,
                          "description": "Fold runs of file events in one folder into one entry (big_files, caches_grew)."},
            }}),
        ),
        (
            "file_users",
            "Who uses a file",
            "Which processes have a file or folder open (and so may keep it from being \
             deleted, moved or renamed).",
            json!({"type": "object", "required": ["path"], "properties": {
                "path": {"type": "string", "description": "Full path of the file or folder."},
            }}),
        ),
        (
            "startup_programs",
            "Startup programs",
            "Programs that start with the computer or at sign-in, with their command and \
             whether they are turned on.",
            none.clone(),
        ),
        (
            "services",
            "Services",
            "System services (Windows services, systemd units) with their state and start \
             mode. Optionally filtered by state or name. failed: units that failed (Linux), \
             or services set to start automatically that are stopped (Windows). \
             Descriptions only with details, or when one service matches.",
            json!({"type": "object", "properties": {
                "state": {"type": "string", "enum": ["running", "stopped", "failed", "other"]},
                "details": {"type": "boolean", "description": "Include each service's description."},
                "name": {"type": "string", "description": "Only services whose name contains this (any case)."},
                "limit": limit(50, 1000),
            }}),
        ),
        (
            "storage_overview",
            "Storage overview",
            "How full each drive is (total, used, free) and how its used space changed over \
             the last day, week, month and year; and every drive or folder with a stored \
             storage analysis, when it was last analysed and how large it was. Start here \
             to find out what fills a drive.",
            none.clone(),
        ),
        (
            "storage_folders",
            "Storage: folders by size",
            "What takes the space, from the last storage analysis: a folder and its largest \
             sub-folders, opened a few levels deep like a tree (size, files, share of the \
             parent), what the rest adds up to, and the largest files inside. Call again with \
             a sub-folder's path to go deeper. Without path: the drive or folder analysed last.",
            json!({"type": "object", "properties": {
                "path": {"type": "string", "description": "Folder to open, e.g. C:\\Users. Default: the root of the newest analysis."},
                "depth": {"type": "integer", "minimum": 1, "maximum": 4, "default": 2,
                          "description": "How many levels of sub-folders to open."},
                "limit": {"type": "integer", "minimum": 1, "maximum": 50, "default": 10,
                          "description": "Sub-folders listed per folder, the largest."},
                "files": {"type": "integer", "minimum": 0, "maximum": 100, "default": 10,
                          "description": "How many of the largest files inside to list."},
                "days_ago": {"type": "number", "minimum": 0,
                             "description": "Look at the newest analysis at least this many days old instead of the newest."},
            }}),
        ),
        (
            "storage_changes",
            "Storage: what grew",
            "What changed between two storage analyses of a drive or folder: the folders \
             that grew or shrank the most (caches and temporary folders marked), the size \
             over all stored analyses, and the larger files added or changed lately.",
            json!({"type": "object", "properties": {
                "path": {"type": "string", "description": "Drive or folder to look at; only changes inside it. Default: the root of the newest analysis."},
                "days": {"type": "number", "minimum": 0,
                         "description": "Compare the newest analysis with one at least this many days older. Default: the one before it."},
                "min_change_mib": {"type": "number", "minimum": 16, "default": 64,
                                   "description": "Leave out folders that changed by less."},
                "limit": limit(20, 200),
                "files": {"type": "integer", "minimum": 0, "maximum": 200, "default": 20,
                          "description": "How many recently added or changed files to list."},
            }}),
        ),
    ];
    defs.into_iter()
        .map(|(name, title, description, schema)| {
            json!({
                "name": name,
                "title": title,
                "description": description,
                "inputSchema": schema,
                "annotations": {
                    "title": title,
                    "readOnlyHint": true,
                    "destructiveHint": false,
                    "idempotentHint": true,
                    "openWorldHint": false,
                },
            })
        })
        .collect()
}

/// Runs `name`; an `Err` is shown to the assistant as the tool's answer.
pub fn call(
    name: &str,
    args: &Value,
    ctx: &mut Context,
    settings: &McpSettings,
) -> Result<Value, String> {
    match name {
        "system_overview" => system_overview(ctx),
        "list_processes" => list_processes(args, ctx),
        "process_details" => process_details(args, ctx),
        "network_connections" => network_connections(args, ctx),
        "history" => history(args, ctx, settings),
        "processes_at" => processes_at(args, ctx, settings),
        "events" => events(args, ctx, settings),
        "file_users" => file_users(args),
        "startup_programs" => Ok(startup_programs()),
        "services" => services(args),
        "storage_overview" => Ok(crate::storage::overview(&ctx.storage(settings))),
        "storage_folders" => crate::storage::folders(args, &ctx.storage(settings)),
        "storage_changes" => crate::storage::changes(args, &ctx.storage(settings)),
        _ => Err(format!("unknown tool: {name}")),
    }
}

fn system_overview(ctx: &mut Context) -> Result<Value, String> {
    let s = ctx.snapshot()?;
    let mut busiest = s.processes.clone().unwrap_or_default();
    busiest.sort_by(|a, b| b.cpu_percent.total_cmp(&a.cpu_percent));
    let mut out = json!({
        "time": iso(s.timestamp_ms),
        "cpu": {
            "percent": r1(s.cpu.total),
            "logical_cores": s.cpu.per_core.len(),
            "per_core_percent": s.cpu.per_core.iter().map(|&c| r0(c)).collect::<Vec<_>>(),
        },
        "memory": {
            "used_mib": mib(s.memory.used),
            "total_mib": mib(s.memory.total),
            "percent": r1(s.memory.used_percent()),
            "swap_used_mib": mib(s.memory.swap_used),
            "swap_total_mib": mib(s.memory.swap_total),
        },
        "process_count": s.process_count,
        "busiest_processes": busiest.iter().filter(|p| p.cpu_percent >= 0.1).take(5).map(|p| {
            let mut m = Map::new();
            m.insert("pid".into(), json!(p.pid));
            m.insert("name".into(), json!(p.name));
            m.insert("cpu_percent".into(), json!(r1(p.cpu_percent)));
            m.insert("memory_mib".into(), json!(mib(p.memory_bytes)));
            mark_own(&mut m, &p.name);
            Value::Object(m)
        }).collect::<Vec<_>>(),
    });
    if s.processes.is_some() {
        out["cpu"]["unattributed_percent"] = json!(r1(unattributed_cpu(s.cpu.total, &busiest)));
    }
    let o = out.as_object_mut().expect("object");
    if let Some(p) = &s.paging {
        let mut paging = Map::new();
        put(
            &mut paging,
            "page_in_kib_per_s",
            p.page_in_bytes_per_sec.map(kib),
        );
        put(
            &mut paging,
            "page_out_kib_per_s",
            p.page_out_bytes_per_sec.map(kib),
        );
        put(&mut paging, "commit_used_mib", p.commit_used.map(mib));
        put(&mut paging, "commit_limit_mib", p.commit_limit.map(mib));
        put(
            &mut paging,
            "page_file_percent",
            p.page_file_usage_percent.map(r1),
        );
        if !paging.is_empty() {
            o.insert("paging".into(), Value::Object(paging));
        }
    }
    if let Some(drives) = &s.drives {
        o.insert(
            "drives".into(),
            drives
                .iter()
                .map(|d| {
                    json!({"name": d.name, "model": d.model, "active_percent": r1(d.active_percent),
                       "read_kib_per_s": kib(d.read_bytes_per_sec),
                       "write_kib_per_s": kib(d.write_bytes_per_sec)})
                })
                .collect(),
        );
    }
    if let Some(nets) = &s.networks {
        o.insert(
            "network".into(),
            nets.iter()
                .filter(|n| n.received_bytes_per_sec + n.sent_bytes_per_sec > 0)
                .map(|n| {
                    json!({"adapter": n.name, "virtual": n.is_virtual,
                       "received_kib_per_s": kib(n.received_bytes_per_sec),
                       "sent_kib_per_s": kib(n.sent_bytes_per_sec)})
                })
                .collect(),
        );
    }
    if let Some(gpus) = &s.gpus {
        o.insert(
            "gpus".into(),
            gpus.iter()
                .map(|g| {
                    let mut m = Map::new();
                    m.insert("name".into(), json!(g.name));
                    put(&mut m, "usage_percent", g.usage().map(r1));
                    put(&mut m, "video_memory_used_mib", g.dedicated_used.map(mib));
                    put(&mut m, "video_memory_total_mib", g.dedicated_total.map(mib));
                    Value::Object(m)
                })
                .collect(),
        );
    }
    Ok(out)
}

fn list_processes(args: &Value, ctx: &mut Context) -> Result<Value, String> {
    let s = ctx.snapshot()?;
    let sort = str_arg(args, "sort_by").unwrap_or("cpu");
    let limit = int_arg(args, "limit", 15, 200);
    let filter = str_arg(args, "name").map(str::to_lowercase);
    let mut list: Vec<_> = s
        .processes
        .unwrap_or_default()
        .into_iter()
        .filter(|p| {
            filter
                .as_ref()
                .is_none_or(|f| p.name.to_lowercase().contains(f))
        })
        .collect();

    let key = |cpu: f32, mem: u64, disk: u64, gpu: Option<f32>| match sort {
        "memory" => mem as f64,
        "disk" => disk as f64,
        "gpu" => f64::from(gpu.unwrap_or(0.0)),
        _ => f64::from(cpu),
    };
    if args
        .get("group_by_program")
        .and_then(Value::as_bool)
        .unwrap_or(false)
    {
        struct Group {
            name: String,
            pids: Vec<u32>,
            cpu: f32,
            mem: u64,
            disk: u64,
            gpu: Option<f32>,
        }
        let mut groups: HashMap<String, Group> = HashMap::new();
        for p in &list {
            let g = groups.entry(program_key(&p.name)).or_insert_with(|| Group {
                name: p.name.clone(),
                pids: Vec::new(),
                cpu: 0.0,
                mem: 0,
                disk: 0,
                gpu: None,
            });
            g.pids.push(p.pid);
            g.cpu += p.cpu_percent;
            g.mem += p.memory_bytes;
            g.disk += p.disk_read_bytes_per_sec + p.disk_write_bytes_per_sec;
            if let Some(v) = p.gpu_percent {
                g.gpu = Some(g.gpu.unwrap_or(0.0) + v);
            }
        }
        let mut groups: Vec<Group> = groups.into_values().collect();
        groups.sort_by(|a, b| {
            key(b.cpu, b.mem, b.disk, b.gpu).total_cmp(&key(a.cpu, a.mem, a.disk, a.gpu))
        });
        let total = groups.len();
        return Ok(json!({
            "time": iso(s.timestamp_ms),
            "programs_total": total,
            "programs": groups.into_iter().take(limit).map(|g| {
                let mut m = Map::new();
                m.insert("program".into(), json!(g.name));
                m.insert("processes".into(), json!(g.pids.len()));
                m.insert("pids".into(), json!(g.pids.iter().take(20).collect::<Vec<_>>()));
                m.insert("cpu_percent".into(), json!(r1(g.cpu)));
                m.insert("memory_mib".into(), json!(mib(g.mem)));
                m.insert("disk_kib_per_s".into(), json!(kib(g.disk)));
                put(&mut m, "gpu_percent", g.gpu.map(r1));
                mark_own(&mut m, &g.name);
                Value::Object(m)
            }).collect::<Vec<_>>(),
            "cpu_unattributed_percent": filter.is_none().then(|| r1(unattributed_cpu(s.cpu.total, &list))),
        }));
    }

    list.sort_by(|a, b| {
        key(
            b.cpu_percent,
            b.memory_bytes,
            b.disk_read_bytes_per_sec + b.disk_write_bytes_per_sec,
            b.gpu_percent,
        )
        .total_cmp(&key(
            a.cpu_percent,
            a.memory_bytes,
            a.disk_read_bytes_per_sec + a.disk_write_bytes_per_sec,
            a.gpu_percent,
        ))
    });
    let total = list.len();
    let mut out = json!({
        "time": iso(s.timestamp_ms),
        "processes_total": total,
        "processes": list.iter().take(limit).map(|p| {
            let mut m = Map::new();
            m.insert("pid".into(), json!(p.pid));
            m.insert("name".into(), json!(p.name));
            m.insert("cpu_percent".into(), json!(r1(p.cpu_percent)));
            m.insert("memory_mib".into(), json!(mib(p.memory_bytes)));
            m.insert("disk_read_kib_per_s".into(), json!(kib(p.disk_read_bytes_per_sec)));
            m.insert("disk_write_kib_per_s".into(), json!(kib(p.disk_write_bytes_per_sec)));
            put(&mut m, "gpu_percent", p.gpu_percent.map(r1));
            put(&mut m, NOT_IN_RAM, p.swap_bytes.map(mib));
            put(&mut m, "network_received_kib_per_s", p.net_received_bytes_per_sec.map(kib));
            put(&mut m, "network_sent_kib_per_s", p.net_sent_bytes_per_sec.map(kib));
            put(&mut m, "parent_pid", p.parent_pid);
            put(&mut m, "program", p.exe_path.clone());
            put(&mut m, "started", started(p.start_time_s));
            mark_own(&mut m, &p.name);
            Value::Object(m)
        }).collect::<Vec<_>>(),
    });
    if filter.is_none() {
        out["cpu_unattributed_percent"] = json!(r1(unattributed_cpu(s.cpu.total, &list)));
    }
    Ok(out)
}

fn process_details(args: &Value, ctx: &mut Context) -> Result<Value, String> {
    let pid = args
        .get("pid")
        .and_then(Value::as_u64)
        .and_then(|p| u32::try_from(p).ok())
        .ok_or("pid is required")?;
    let s = ctx.snapshot()?;
    let p = s
        .processes
        .unwrap_or_default()
        .into_iter()
        .find(|p| p.pid == pid)
        .ok_or_else(|| format!("no process with pid {pid}"))?;
    let d = tm_core::process_details::details(ProcessRef {
        pid,
        start_time_s: p.start_time_s,
    })
    .map_err(|e| format!("cannot read process {pid}: {e:?}"))?;
    let mut m = Map::new();
    m.insert("pid".into(), json!(d.pid));
    m.insert("name".into(), json!(d.name));
    put(&mut m, "parent_pid", d.parent_pid);
    put(&mut m, "program", d.exe_path);
    if !d.command_line.is_empty() {
        m.insert("command_line".into(), json!(d.command_line));
    }
    put(&mut m, "working_folder", d.working_dir);
    put(&mut m, "user", d.user);
    let start = if d.start_time_s > 0 {
        d.start_time_s
    } else {
        p.start_time_s
    };
    put(&mut m, "started", started(start));
    mark_own(&mut m, &d.name);
    m.insert("state".into(), json!(snake(&format!("{:?}", d.state))));
    put(&mut m, "threads", d.threads);
    put(&mut m, "handles", d.handles);
    m.insert("cpu_percent".into(), json!(r1(p.cpu_percent)));
    m.insert("memory_mib".into(), json!(mib(p.memory_bytes)));
    let f = d.file;
    let mut file = Map::new();
    put(&mut file, "company", f.company);
    put(&mut file, "description", f.description);
    put(&mut file, "version", f.version);
    if f.signature != tm_core::file_info::SignatureState::Unknown {
        file.insert(
            "signature".into(),
            json!(snake(&format!("{:?}", f.signature))),
        );
    }
    put(&mut file, "signed_by", f.signer);
    if !file.is_empty() {
        m.insert("program_file".into(), Value::Object(file));
    }
    Ok(Value::Object(m))
}

fn network_connections(args: &Value, ctx: &mut Context) -> Result<Value, String> {
    let names: HashMap<u32, String> = ctx
        .snapshot()?
        .processes
        .unwrap_or_default()
        .into_iter()
        .map(|p| (p.pid, p.name))
        .collect();
    let pid = args
        .get("pid")
        .and_then(Value::as_u64)
        .and_then(|p| u32::try_from(p).ok());
    let state = str_arg(args, "state");
    let limit = int_arg(args, "limit", 100, 1000);
    let all = tm_core::connections();
    if all.is_empty() && !cfg!(any(target_os = "linux", windows)) {
        return Err("Network connections are not supported on this system yet.".into());
    }
    let list: Vec<_> = all
        .into_iter()
        .filter(|c| pid.is_none_or(|p| c.pid == Some(p)))
        .filter(|c| match state {
            Some("listen") => c.state == tm_core::ConnectionState::Listen,
            Some("established") => c.state == tm_core::ConnectionState::Established,
            Some("other") => !matches!(
                c.state,
                tm_core::ConnectionState::Listen | tm_core::ConnectionState::Established
            ),
            _ => true,
        })
        .collect();
    let total = list.len();
    Ok(json!({
        "matching_total": total,
        "connections": list.into_iter().take(limit).map(|c| {
            let mut m = Map::new();
            m.insert("protocol".into(), json!(snake(&format!("{:?}", c.protocol))));
            m.insert("local".into(), json!(c.local.to_string()));
            put(&mut m, "remote", c.remote.map(|r| r.to_string()));
            m.insert("state".into(), json!(snake(&format!("{:?}", c.state))));
            put(&mut m, "pid", c.pid);
            put(&mut m, "process", c.pid.and_then(|p| names.get(&p).cloned()));
            Value::Object(m)
        }).collect::<Vec<_>>(),
    }))
}

fn history(args: &Value, ctx: &Context, settings: &McpSettings) -> Result<Value, String> {
    let minutes = num_arg(args, "minutes", 60.0).clamp(1.0, 60.0 * 24.0 * 90.0);
    let points = int_arg(args, "points", 30, 240) as u32;
    let to = now_ms();
    let from = to.saturating_sub((minutes * 60_000.0) as u64);
    let stores = ctx.histories(settings);
    if stores.is_empty() {
        return Err(no_history());
    }
    for (source, store) in &stores {
        let list = store.points(from, to, points).map_err(|e| e.to_string())?;
        if list.is_empty() {
            continue;
        }
        let span = ((to - from) / u64::from(points.max(1))).max(1);
        return Ok(json!({
            "source": source,
            "from": iso(from),
            "to": iso(to),
            "interval_seconds": (span / 1000).max(1),
            "points": list.iter().enumerate().map(|(i, p)| {
                let mut m = Map::new();
                // Each point is one interval, named by its start.
                let (start, partial) = interval_of(p.timestamp_ms, from, span);
                m.insert("time".into(), json!(iso(start)));
                if i == 0 && partial {
                    // The history begins inside it.
                    m.insert("partial".into(), json!(true));
                }
                m.insert("cpu_avg_percent".into(), json!(r1(p.cpu_avg)));
                m.insert("cpu_max_percent".into(), json!(r1(p.cpu_max)));
                m.insert("memory_used_avg_mib".into(), json!(mib(p.memory_used_avg)));
                m.insert("memory_used_max_mib".into(), json!(mib(p.memory_used_max)));
                m.insert("memory_total_mib".into(), json!(mib(p.memory_total)));
                m.insert("swap_used_max_mib".into(), json!(mib(p.swap_used_max)));
                put(&mut m, "page_out_max_kib_per_s", p.page_out_max.map(kib));
                put(&mut m, "disk_active_max_percent", p.disk_active_max.map(r1));
                put(&mut m, "disk_avg_kib_per_s", p.disk_avg.map(kib));
                put(&mut m, "network_avg_kib_per_s", p.net_avg.map(kib));
                put(&mut m, "gpu_max_percent", p.gpu_max.map(r1));
                Value::Object(m)
            }).collect::<Vec<_>>(),
        }));
    }
    Err(format!(
        "The history has nothing for the last {minutes} minutes{}.",
        oldest_note(&stores)
    ))
}

fn processes_at(args: &Value, ctx: &Context, settings: &McpSettings) -> Result<Value, String> {
    let ago = args
        .get("minutes_ago")
        .and_then(Value::as_f64)
        .ok_or("minutes_ago is required")?
        .max(0.0);
    let sort = str_arg(args, "sort_by").unwrap_or("cpu");
    let limit = int_arg(args, "limit", 10, 100);
    let at = now_ms().saturating_sub((ago * 60_000.0) as u64);
    let stores = ctx.histories(settings);
    if stores.is_empty() {
        return Err(no_history());
    }
    for (source, store) in &stores {
        let mut list = store
            .processes_at(at, Duration::from_secs(90))
            .map_err(|e| e.to_string())?;
        if list.is_empty() {
            continue;
        }
        let key = |p: &tm_core::history_store::StoredProcess| match sort {
            "memory" => p.memory as f64,
            "disk" => p.disk as f64,
            "gpu" => f64::from(p.gpu.unwrap_or(0.0)),
            "network" => (p.net_rx.unwrap_or(0) + p.net_tx.unwrap_or(0)) as f64,
            _ => f64::from(p.cpu),
        };
        list.sort_by(|a, b| key(b).total_cmp(&key(a)));
        return Ok(json!({
            "source": source,
            "time": iso(at),
            "processes": list.into_iter().take(limit).map(|p| {
                let mut m = Map::new();
                m.insert("pid".into(), json!(p.pid));
                m.insert("name".into(), json!(p.name));
                m.insert("cpu_percent".into(), json!(r1(p.cpu)));
                m.insert("memory_mib".into(), json!(mib(p.memory)));
                m.insert("disk_kib_per_s".into(), json!(kib(p.disk)));
                put(&mut m, "gpu_percent", p.gpu.map(r1));
                put(&mut m, NOT_IN_RAM, p.swap.map(mib));
                put(&mut m, "network_received_kib_per_s", p.net_rx.map(kib));
                put(&mut m, "network_sent_kib_per_s", p.net_tx.map(kib));
                mark_own(&mut m, &p.name);
                Value::Object(m)
            }).collect::<Vec<_>>(),
        }));
    }
    Err(format!(
        "The history has no processes around {}{}.",
        iso(at),
        oldest_note(&stores)
    ))
}

fn events(args: &Value, ctx: &Context, settings: &McpSettings) -> Result<Value, String> {
    let minutes = num_arg(args, "minutes", 60.0).clamp(1.0, 60.0 * 24.0 * 90.0);
    let limit = int_arg(args, "limit", 50, 500);
    let to = now_ms();
    let from = to.saturating_sub((minutes * 60_000.0) as u64);
    let stores = ctx.histories(settings);
    if stores.is_empty() {
        return Err(no_history());
    }
    // Events are recorded by the app only.
    let mut list = Vec::new();
    for (_, store) in &stores {
        list.extend(store.events(from, to).map_err(|e| e.to_string())?);
    }
    let options = crate::events::Options {
        kinds: match args.get("kinds") {
            Some(Value::Array(a)) => a
                .iter()
                .filter_map(Value::as_str)
                .map(str::to_owned)
                .collect(),
            Some(Value::String(s)) => s.split(',').map(|k| k.trim().to_owned()).collect(),
            _ => Vec::new(),
        },
        min_size_bytes: (num_arg(args, "min_size_mib", 0.0).max(0.0) * 1_048_576.0) as u64,
        group: args.get("group").and_then(Value::as_bool).unwrap_or(true),
    };
    // The process writing the most at a moment, from the stored lists.
    let busiest_disk = |at: u64| {
        stores.iter().find_map(|(_, store)| {
            let list = store.processes_at(at, Duration::from_secs(5)).ok()?;
            let top = list.into_iter().max_by_key(|p| p.disk)?;
            (top.disk >= 1 << 20).then_some((top.pid, top.name, top.disk))
        })
    };
    let shaped = crate::events::shape(list, &options, to, &iso, &busiest_disk);
    let total = shaped.len();
    Ok(json!({
        "from": iso(from),
        "to": iso(to),
        "events_total": total,
        "events": shaped.into_iter().take(limit).collect::<Vec<_>>(),
    }))
}

/// Network shares and device paths (`\\host\share`, `//host/share`,
/// `\\?\`, `\\.\`): on Windows even looking at one authenticates to that
/// host with the user's credentials. Windows takes `/` and `\` alike, in
/// any mix (`\/host\share`, `/\host/share`), so two separators of either
/// kind at the start make such a path.
fn is_network_or_device_path(path: &str) -> bool {
    let mut start = path.chars();
    let is_separator = |c: Option<char>| matches!(c, Some('/' | '\\'));
    is_separator(start.next()) && is_separator(start.next())
}

fn file_users(args: &Value) -> Result<Value, String> {
    let path = str_arg(args, "path").ok_or("path is required")?;
    if is_network_or_device_path(path) {
        return Err(
            "Only files and folders on this computer's local drives can be checked.".into(),
        );
    }
    let report = tm_core::file_users(Path::new(path)).map_err(|e| e.to_string())?;
    let mut out = json!({
        "path": path,
        "users": report.users.iter().map(|u| {
            let mut m = Map::new();
            m.insert("pid".into(), json!(u.pid));
            m.insert("process".into(), json!(u.name));
            m.insert("uses".into(), json!(u.uses.iter().map(|x| snake(&format!("{x:?}"))).collect::<Vec<_>>()));
            m.insert("path".into(), json!(u.path));
            put(&mut m, "description", u.description.clone());
            put(&mut m, "service", u.service.clone());
            Value::Object(m)
        }).collect::<Vec<_>>(),
    });
    let o = out.as_object_mut().expect("object");
    if report.truncated {
        o.insert("truncated".into(), json!(true));
    }
    if report.unchecked_processes > 0 {
        o.insert(
            "processes_not_checked".into(),
            json!(report.unchecked_processes),
        );
        o.insert(
            "note".into(),
            json!("Some processes could not be checked without administrator rights."),
        );
    }
    Ok(out)
}

fn startup_programs() -> Value {
    json!({
        "programs": tm_core::startup_items().into_iter().map(|i| {
            let mut m = Map::new();
            m.insert("name".into(), json!(i.name));
            m.insert("command".into(), json!(i.command));
            m.insert("enabled".into(), json!(i.enabled));
            m.insert("where".into(), json!(i.location));
            m.insert("for".into(), json!(match i.scope {
                tm_core::StartupScope::User => "this user",
                tm_core::StartupScope::AllUsers => "all users",
            }));
            Value::Object(m)
        }).collect::<Vec<_>>(),
    })
}

fn services(args: &Value) -> Result<Value, String> {
    use tm_core::ServiceState as S;
    let state = str_arg(args, "state");
    let filter = str_arg(args, "name").map(str::to_lowercase);
    let limit = int_arg(args, "limit", 50, 1000);
    let list: Vec<_> = tm_core::services()
        .map_err(|e| e.to_string())?
        .into_iter()
        .filter(|s| match state {
            Some("running") => s.state == S::Running,
            Some("stopped") => s.state == S::Stopped,
            // Windows has no failed state: a service that should run
            // with the computer but is stopped is the case that matters.
            Some("failed") => {
                s.state == S::Failed
                    || (cfg!(windows)
                        && s.state == S::Stopped
                        && matches!(
                            s.start_mode,
                            tm_core::ServiceStartMode::Automatic
                                | tm_core::ServiceStartMode::AutomaticDelayed
                        ))
            }
            Some("other") => !matches!(s.state, S::Running | S::Stopped | S::Failed),
            _ => true,
        })
        .filter(|s| {
            filter.as_ref().is_none_or(|f| {
                s.name.to_lowercase().contains(f) || s.display_name.to_lowercase().contains(f)
            })
        })
        .collect();
    let total = list.len();
    let details = args
        .get("details")
        .and_then(Value::as_bool)
        .unwrap_or(total == 1);
    Ok(json!({
        "services_total": total,
        "services": list.into_iter().take(limit).map(|s| {
            let mut m = Map::new();
            m.insert("name".into(), json!(s.name));
            if s.display_name != s.name {
                m.insert("display_name".into(), json!(s.display_name));
            }
            m.insert("state".into(), json!(snake(&format!("{:?}", s.state))));
            m.insert("start".into(), json!(snake(&format!("{:?}", s.start_mode))));
            put(&mut m, "pid", s.pid);
            if s.user_service {
                m.insert("user_service".into(), json!(true));
            }
            if details {
                put(&mut m, "description", s.description);
            }
            Value::Object(m)
        }).collect::<Vec<_>>(),
    }))
}

// --- helpers ---------------------------------------------------------------

fn no_history() -> String {
    "There is no history yet. It is recorded while the app GlassTask runs \
     (or by its optional background service); open the app once and try again later."
        .into()
}

fn oldest_note(stores: &[(&str, HistoryStore)]) -> String {
    let oldest = stores
        .iter()
        .filter_map(|(_, s)| s.oldest_ms().ok().flatten())
        .min();
    match oldest {
        Some(ms) => format!("; it starts at {}", iso(ms)),
        None => String::new(),
    }
}

/// Groups `chrome.exe`, `Chrome` and `chrome` together.
fn program_key(name: &str) -> String {
    let lower = name.to_lowercase();
    lower.strip_suffix(".exe").unwrap_or(&lower).to_string()
}

/// The start of the interval of `span` ms (counted from `from`) that holds
/// a point whose earliest sample is at `first_ms`, and whether that sample
/// is well after the start – the data begins inside the interval.
fn interval_of(first_ms: u64, from: u64, span: u64) -> (u64, bool) {
    let start = from + first_ms.saturating_sub(from) / span * span;
    let late = first_ms - start;
    (start, late > (span / 4).max(61_000))
}

/// This app's own programs (window, background service, MCP server), so
/// they can be told apart from the programs being looked at.
fn is_own(name: &str) -> bool {
    let n = name.to_ascii_lowercase();
    let n = n.strip_suffix(".exe").unwrap_or(&n);
    matches!(
        n,
        "glasstask" | "afterlag" | "a_better_taskmanager" | "tm-agent" | "tm-mcp"
    )
}

/// Marks this app's own processes.
fn mark_own(m: &mut Map<String, Value>, name: &str) {
    if is_own(name) {
        m.insert("self".into(), json!(true));
    }
}

/// A start time, or nothing where the system doesn't say (never 1970).
fn started(start_time_s: u64) -> Option<String> {
    (start_time_s > 0).then(|| iso(start_time_s * 1000))
}

/// The key of a process's memory outside RAM: real swap on Linux; on
/// Windows only an upper bound (see the tool descriptions).
const NOT_IN_RAM: &str = if cfg!(windows) {
    "not_in_ram_mib"
} else {
    "swapped_mib"
};

/// CPU the visible processes don't explain (protected or short-lived
/// processes, the kernel), in percent of the machine.
fn unattributed_cpu(total: f32, processes: &[tm_core::ProcessSnapshot]) -> f32 {
    (total - processes.iter().map(|p| p.cpu_percent).sum::<f32>()).max(0.0)
}

fn put<T: Into<Value>>(m: &mut Map<String, Value>, key: &str, value: Option<T>) {
    if let Some(v) = value {
        m.insert(key.into(), v.into());
    }
}

pub(crate) fn str_arg<'a>(args: &'a Value, key: &str) -> Option<&'a str> {
    args.get(key)
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
}

pub(crate) fn int_arg(args: &Value, key: &str, default: usize, max: usize) -> usize {
    args.get(key)
        .and_then(Value::as_u64)
        .map_or(default, |v| v as usize)
        .clamp(1, max)
}

pub(crate) fn num_arg(args: &Value, key: &str, default: f64) -> f64 {
    args.get(key)
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite())
        .unwrap_or(default)
}

fn r0(v: f32) -> f64 {
    f64::from(v).round()
}

fn r1(v: f32) -> f64 {
    (f64::from(v) * 10.0).round() / 10.0
}

fn mib(bytes: u64) -> f64 {
    (bytes as f64 / MIB * 10.0).round() / 10.0
}

fn kib(bytes: u64) -> f64 {
    (bytes as f64 / KIB * 10.0).round() / 10.0
}

/// `CpuSpike` and `cpuSpike` → `cpu_spike`.
use crate::events::snake;

pub(crate) fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

/// Milliseconds since the epoch as `2026-12-08T16:30:05Z`.
pub(crate) fn iso(ms: u64) -> String {
    let secs = ms / 1000;
    let (days, rest) = (secs / 86_400, secs % 86_400);
    // Civil date from days since 1970-01-01 (Howard Hinnant's algorithm).
    let z = days as i64 + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}Z",
        rest / 3600,
        rest % 3600 / 60,
        rest % 60
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use tm_core::history_store::{Retention, StoredEvent};

    /// An assistant (maybe steered by a web page it read) must not make
    /// this computer contact another one: on Windows, touching a network
    /// path authenticates to that host and hands it the user's NTLM hash.
    #[test]
    fn file_users_refuses_network_and_device_paths() {
        for path in [
            r"\\attacker.example\share\x",
            "//attacker.example/share/x",
            r"\\?\UNC\attacker.example\share",
            r"\\.\pipe\x",
            // Windows reads mixed separators as the same thing.
            r"\/attacker.example\share\x",
            r"/\attacker.example/share/x",
            r"\/?/UNC/attacker.example/share",
        ] {
            let e = file_users(&json!({ "path": path })).unwrap_err();
            assert!(e.contains("local"), "{path}: {e}");
        }
    }

    #[test]
    fn local_paths_are_not_taken_for_network_paths() {
        for path in [
            r"C:\Users\me\file.txt",
            "C:/Users/me/file.txt",
            "/home/me/file.txt",
            r"\Windows\notepad.exe",
            "relative/file.txt",
            "",
            "/",
        ] {
            assert!(!is_network_or_device_path(path), "{path}");
        }
    }

    #[test]
    fn history_points_are_named_by_their_interval() {
        const MIN: u64 = 60_000;
        // Five-minute intervals from 0; data from 7:52 on.
        assert_eq!(interval_of(7 * MIN + 52_000, 0, 5 * MIN), (5 * MIN, true));
        assert_eq!(interval_of(10 * MIN + 1000, 0, 5 * MIN), (10 * MIN, false));
    }

    #[test]
    fn own_processes_and_unknown_start_times() {
        assert!(is_own("a_better_taskmanager.exe"));
        assert!(is_own("Afterlag.exe"));
        assert!(is_own("glasstask.exe"));
        assert!(is_own("tm-mcp"));
        assert!(!is_own("tm-mcpx.exe"));
        assert_eq!(started(0), None);
        assert!(started(1_700_000_000).is_some());
    }

    #[test]
    fn unattributed_cpu_is_what_no_process_explains() {
        let p = |cpu: f32| tm_core::ProcessSnapshot {
            pid: 1,
            parent_pid: None,
            name: "x".into(),
            exe_path: None,
            cpu_percent: cpu,
            memory_bytes: 0,
            disk_read_bytes_per_sec: 0,
            disk_write_bytes_per_sec: 0,
            gpu_percent: None,
            start_time_s: 0,
            swap_bytes: None,
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        };
        assert!((unattributed_cpu(62.9, &[p(0.2), p(0.1)]) - 62.6).abs() < 1e-3);
        assert_eq!(unattributed_cpu(5.0, &[p(4.0), p(3.0)]), 0.0);
    }

    #[test]
    fn formats_times_as_utc() {
        assert_eq!(iso(0), "1970-01-01T00:00:00Z");
        assert_eq!(iso(951_782_400_000), "2000-02-29T00:00:00Z");
        assert_eq!(iso(1_796_747_405_000), "2026-12-08T16:30:05Z");
    }

    #[test]
    fn names_are_snake_case() {
        assert_eq!(snake("cpuSpike"), "cpu_spike");
        assert_eq!(snake("Established"), "established");
        assert_eq!(snake("AutomaticDelayed"), "automatic_delayed");
    }

    #[test]
    fn groups_program_names_regardless_of_case_and_extension() {
        assert_eq!(program_key("Chrome.exe"), program_key("chrome"));
    }

    #[test]
    fn every_tool_has_a_definition_in_the_shared_order() {
        let names: Vec<String> = definitions()
            .iter()
            .map(|d| d["name"].as_str().unwrap().to_string())
            .collect();
        assert_eq!(names, tm_core::mcp::READ_TOOLS);
    }

    #[test]
    fn lists_this_process() {
        let mut ctx = Context::new(None);
        let me = std::process::id();
        let r = list_processes(&json!({"sort_by": "memory", "limit": 200}), &mut ctx).unwrap();
        let all = r["processes"].as_array().unwrap();
        assert!(!all.is_empty());
        let mem: Vec<f64> = all
            .iter()
            .map(|p| p["memory_mib"].as_f64().unwrap())
            .collect();
        assert!(mem.windows(2).all(|w| w[0] >= w[1]), "sorted by memory");

        let name = all
            .iter()
            .find(|p| p["pid"] == me)
            .map(|p| p["name"].as_str().unwrap().to_string());
        if let Some(name) = name {
            let r = list_processes(&json!({"name": name}), &mut ctx).unwrap();
            assert!(r["processes"]
                .as_array()
                .unwrap()
                .iter()
                .any(|p| p["pid"] == me));
            let r =
                list_processes(&json!({"name": name, "group_by_program": true}), &mut ctx).unwrap();
            assert!(r["programs"][0]["processes"].as_u64().unwrap() >= 1);
        }
    }

    #[test]
    fn describes_this_process_and_refuses_a_missing_one() {
        let mut ctx = Context::new(None);
        let me = std::process::id();
        let r = process_details(&json!({"pid": me}), &mut ctx).unwrap();
        assert_eq!(r["pid"], me);
        assert!(r["started"].as_str().unwrap().ends_with('Z'));
        assert!(process_details(&json!({}), &mut ctx).is_err());
        assert!(process_details(&json!({"pid": u32::MAX - 1}), &mut ctx).is_err());
    }

    #[test]
    fn without_a_history_the_history_tools_explain_why() {
        let ctx = Context::new(None);
        let settings = McpSettings::default();
        for f in [history, processes_at, events] {
            let e = f(&json!({"minutes_ago": 1}), &ctx, &settings).unwrap_err();
            assert!(e.contains("no history"), "{e}");
        }
    }

    #[test]
    fn reads_events_from_the_apps_history() {
        let dir = tempfile::tempdir().unwrap();
        {
            let mut store = HistoryStore::open(dir.path(), Retention::default()).unwrap();
            store
                .record_events(&[StoredEvent {
                    timestamp_ms: now_ms() - 120_000,
                    kind: "cpuSpike".into(),
                    process: Some("build.exe".into()),
                    pid: Some(42),
                    percent: Some(97.5),
                    detail: None,
                }])
                .unwrap();
        }
        let ctx = Context::new(None);
        let settings = McpSettings {
            history_dir: Some(dir.path().to_path_buf()),
            ..Default::default()
        };
        let r = events(&json!({"minutes": 5}), &ctx, &settings).unwrap();
        assert_eq!(r["events_total"], 1);
        let e = &r["events"][0];
        assert_eq!(e["kind"], "cpu_spike");
        assert_eq!(e["process"], "build.exe");
        assert!((115..=125).contains(&e["seconds_ago"].as_u64().unwrap()));
        let r = events(&json!({"minutes": 1}), &ctx, &settings).unwrap();
        assert_eq!(r["events_total"], 0);
    }
}
