//! GPU activity per adapter: how busy each kind of engine is (3D, copy,
//! video …) and how much graphics memory is in use. Answers "is the game
//! limited by the GPU?" and "is the video decoded in hardware?".
//!
//! - Windows: performance counters (`GPU Engine`, `GPU Adapter Memory`), the
//!   same source as the Windows Task Manager; adapter names and memory sizes
//!   from the graphics kernel (D3DKMT).
//! - Linux: the DRM client statistics in `/proc/<pid>/fdinfo` (amdgpu, i915,
//!   xe), which also give GPU usage per process, and VRAM from sysfs
//!   (amdgpu). Drivers without these statistics (e.g. NVIDIA's) are listed
//!   without engine data.

use std::collections::{BTreeMap, HashMap};

/// What an engine is for. Platforms and drivers name their engines
/// differently ("3D", "gfx", "render", "rcs"); this is the common meaning.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum GpuEngineKind {
    /// 3D rendering and general graphics work.
    Graphics,
    Compute,
    /// Copying data (e.g. between system and graphics memory).
    Copy,
    /// Video decoding and encoding on a shared engine.
    Video,
    VideoDecode,
    VideoEncode,
    /// Video post-processing (scaling, colour conversion).
    VideoProcessing,
    Other,
}

impl GpuEngineKind {
    /// From a Windows `engtype` (`3D`, `VideoDecode`, `Compute_0`, …).
    pub fn from_windows(engtype: &str) -> Self {
        let t: String = engtype
            .chars()
            .filter(|c| !c.is_whitespace())
            .collect::<String>()
            .to_ascii_lowercase();
        match t.as_str() {
            "3d" | "graphics" => Self::Graphics,
            "copy" => Self::Copy,
            "videodecode" => Self::VideoDecode,
            "videoencode" => Self::VideoEncode,
            "videoprocessing" => Self::VideoProcessing,
            _ if t.starts_with("compute") || t.starts_with("cuda") => Self::Compute,
            _ => Self::Other,
        }
    }

    /// From a Linux DRM engine name (`gfx`, `render`, `rcs`, `dec`, …).
    pub fn from_drm(name: &str) -> Self {
        match name {
            "gfx" | "render" | "rcs" => Self::Graphics,
            "compute" | "ccs" => Self::Compute,
            "dma" | "sdma" | "copy" | "bcs" => Self::Copy,
            "video" | "vcs" | "vcn" | "vcn_unified" => Self::Video,
            "dec" | "jpeg" | "vcn_dec" => Self::VideoDecode,
            "video-enhance" | "vecs" => Self::VideoProcessing,
            _ if name.starts_with("enc") || name == "vcn_enc" => Self::VideoEncode,
            _ => Self::Other,
        }
    }
}

/// Utilization of one kind of engine: the busiest engine of that kind,
/// 0–100.
#[derive(Debug, Clone, PartialEq)]
pub struct GpuEngine {
    pub kind: GpuEngineKind,
    pub percent: f32,
}

/// One graphics adapter, averaged since the previous reading.
#[derive(Debug, Clone, PartialEq)]
pub struct GpuSnapshot {
    /// Stable identifier: the adapter LUID on Windows, the PCI slot on
    /// Linux.
    pub id: String,
    pub name: String,
    /// One entry per kind of engine, in a fixed order. Empty when the
    /// driver doesn't report engine usage.
    pub engines: Vec<GpuEngine>,
    /// Graphics memory on the card ("VRAM"), in bytes.
    pub dedicated_used: Option<u64>,
    pub dedicated_total: Option<u64>,
    /// System memory the GPU uses, in bytes.
    pub shared_used: Option<u64>,
    pub shared_total: Option<u64>,
}

impl GpuSnapshot {
    /// Overall usage as the Windows Task Manager shows it: the busiest
    /// engine. `None` when engines aren't reported.
    pub fn usage(&self) -> Option<f32> {
        self.engines.iter().map(|e| e.percent).reduce(f32::max)
    }
}

/// Everything one [`GpuReader::read`] returns.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct GpuReading {
    pub gpus: Vec<GpuSnapshot>,
    /// GPU usage per process (0–100), where it is not already available
    /// from the process list (Linux).
    pub per_process: HashMap<u32, f32>,
}

/// Reads [`GpuReading`]s; usage is averaged since the previous reading (or
/// since construction, for the first one).
pub struct GpuReader {
    inner: imp::Reader,
}

impl GpuReader {
    pub fn new() -> Self {
        Self {
            inner: imp::Reader::new(),
        }
    }

    pub fn read(&mut self) -> GpuReading {
        self.inner.read()
    }
}

impl Default for GpuReader {
    fn default() -> Self {
        Self::new()
    }
}

/// One entry per kind, the busiest engine of each, in a fixed order; kinds
/// in `known` are listed (at 0 %) even when no value was seen, so the list
/// doesn't change between readings.
#[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
fn by_kind(
    values: impl IntoIterator<Item = (GpuEngineKind, f64)>,
    known: &std::collections::BTreeSet<GpuEngineKind>,
) -> Vec<GpuEngine> {
    let mut max: BTreeMap<GpuEngineKind, f64> = known.iter().map(|k| (*k, 0.0)).collect();
    for (kind, v) in values {
        let e = max.entry(kind).or_insert(0.0);
        *e = e.max(v);
    }
    max.into_iter()
        .map(|(kind, v)| GpuEngine {
            kind,
            percent: v.clamp(0.0, 100.0) as f32,
        })
        .collect()
}

/// Parts of a Windows `GPU Engine` instance name such as
/// `pid_1234_luid_0x00000000_0x0000C3B7_phys_0_eng_3_engtype_VideoDecode`:
/// (adapter LUID, engine id, engine type).
#[cfg_attr(not(windows), allow(dead_code))]
fn parse_engine_instance(name: &str) -> Option<(String, String, String)> {
    let rest = &name[name.find("luid_")? + 5..];
    let phys = rest.find("_phys_")?;
    let luid = rest[..phys].to_ascii_lowercase();
    let rest = &rest[phys + 1..];
    let engtype = rest.find("_engtype_")?;
    Some((
        luid,
        rest[..engtype].to_owned(),
        rest[engtype + 9..].to_owned(),
    ))
}

/// The process of a Windows `GPU Engine` instance (`pid_1234_luid_…`).
#[cfg_attr(not(windows), allow(dead_code))]
fn engine_pid(name: &str) -> Option<u32> {
    name.strip_prefix("pid_")?.split('_').next()?.parse().ok()
}

/// The adapter LUID of a Windows `GPU Adapter Memory` instance such as
/// `luid_0x00000000_0x0000C3B7_phys_0`.
#[cfg_attr(not(windows), allow(dead_code))]
fn parse_adapter_instance(name: &str) -> Option<String> {
    let rest = &name[name.find("luid_")? + 5..];
    let end = rest.find("_phys").unwrap_or(rest.len());
    Some(rest[..end].to_ascii_lowercase())
}

/// Per-engine counters of one DRM client, from its fdinfo.
#[derive(Debug, Clone, Default, PartialEq)]
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
struct DrmClient {
    pdev: String,
    id: u64,
    /// Busy time per engine, in nanoseconds.
    busy_ns: HashMap<String, u64>,
    /// Number of engines of each class (busy time adds up over them).
    capacity: HashMap<String, u32>,
    /// (busy cycles, total cycles) per engine class (xe driver).
    cycles: HashMap<String, (u64, u64)>,
}

#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn parse_fdinfo(text: &str) -> Option<DrmClient> {
    let mut c = DrmClient::default();
    let mut id = None;
    let mut total_cycles: HashMap<String, u64> = HashMap::new();
    for line in text.lines() {
        let Some((key, value)) = line.split_once(':') else {
            continue;
        };
        let value = value.trim();
        let number = || value.split_whitespace().next()?.parse::<u64>().ok();
        if key == "drm-pdev" {
            c.pdev = value.to_owned();
        } else if key == "drm-client-id" {
            id = number();
        } else if let Some(engine) = key.strip_prefix("drm-engine-capacity-") {
            if let Some(n) = number() {
                c.capacity.insert(engine.to_owned(), n.max(1) as u32);
            }
        } else if let Some(engine) = key.strip_prefix("drm-engine-") {
            if let Some(n) = number() {
                c.busy_ns.insert(engine.to_owned(), n);
            }
        } else if let Some(engine) = key.strip_prefix("drm-total-cycles-") {
            if let Some(n) = number() {
                total_cycles.insert(engine.to_owned(), n);
            }
        } else if let Some(engine) = key.strip_prefix("drm-cycles-") {
            if let Some(n) = number() {
                c.cycles.insert(engine.to_owned(), (n, 0));
            }
        }
    }
    for (engine, total) in total_cycles {
        if let Some(e) = c.cycles.get_mut(&engine) {
            e.1 = total;
        }
    }
    c.id = id?;
    (!c.pdev.is_empty()).then_some(c)
}

/// Share of time each engine of `now` was busy since `before`, 0–1.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn client_usage(before: &DrmClient, now: &DrmClient, secs: f64) -> Vec<(String, f64)> {
    let mut usage = Vec::new();
    if secs > 0.0 {
        for (engine, ns) in &now.busy_ns {
            let Some(old) = before.busy_ns.get(engine) else {
                continue;
            };
            let capacity = f64::from(*now.capacity.get(engine).unwrap_or(&1));
            let share = ns.saturating_sub(*old) as f64 / (secs * 1e9 * capacity);
            usage.push((engine.clone(), share));
        }
    }
    for (engine, (busy, total)) in &now.cycles {
        let Some((old_busy, old_total)) = before.cycles.get(engine) else {
            continue;
        };
        let total = total.saturating_sub(*old_total);
        if total > 0 {
            usage.push((
                engine.clone(),
                busy.saturating_sub(*old_busy) as f64 / total as f64,
            ));
        }
    }
    usage
}

/// What the graphics driver reports about one card's temperature and fan
/// (Windows: the adapter performance data), in its own units.
#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Debug, Clone, Copy, Default)]
pub(crate) struct RawGpuPerf {
    /// Tenths of a degree Celsius; 0 where the driver doesn't say.
    pub deci_celsius: u32,
    pub fan_rpm: u32,
    /// 0 where the card has no fan the driver reports.
    pub max_fan_rpm: u32,
    /// The limits from the capabilities. Drivers report these in whole
    /// degrees (a card gave 110 next to a reading of 370 for 37.0 °C),
    /// though the documentation says tenths; see [`limit_celsius`].
    pub max_limit: u32,
    pub warning_limit: u32,
}

/// One graphics card's sensors, ready for the sensors snapshot.
#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct GpuSensors {
    pub name: String,
    pub celsius: Option<f32>,
    pub high_celsius: Option<f32>,
    pub critical_celsius: Option<f32>,
    /// `None` where the card reports no fan; `Some(0)` for a fan that
    /// stands still (most cards stop their fans when idle).
    pub fan_rpm: Option<u32>,
}

/// Turns the driver's numbers into readings: an implausible temperature
/// (0 means "not reported") is dropped, a fan counts where the card names
/// a top speed or turns. `None` when nothing is left.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn gpu_sensors_of(name: &str, raw: RawGpuPerf) -> Option<GpuSensors> {
    let deg = |v: u32| {
        (v > 0)
            .then_some(v as f32 / 10.0)
            .filter(|c| (1.0..=150.0).contains(c))
    };
    let celsius = deg(raw.deci_celsius);
    let limit = |v: u32| limit_celsius(v).filter(|l| celsius.is_none_or(|c| *l > c));
    let fan_rpm = (raw.max_fan_rpm > 0 || raw.fan_rpm > 0).then_some(raw.fan_rpm);
    (celsius.is_some() || fan_rpm.is_some()).then(|| GpuSensors {
        name: name.to_owned(),
        celsius,
        high_celsius: limit(raw.warning_limit),
        critical_celsius: limit(raw.max_limit),
        fan_rpm,
    })
}

/// A temperature limit from the adapter capabilities in °C: whole degrees
/// as drivers send them, tenths where the value can only be that (above
/// 200). 0 means "not reported". A limit at or below the current reading
/// is dropped by the caller: it would mark a cool card as hot.
#[cfg_attr(not(windows), allow(dead_code))]
fn limit_celsius(v: u32) -> Option<f32> {
    let c = if v > 200 { v as f32 / 10.0 } else { v as f32 };
    (v > 0 && (30.0..=150.0).contains(&c)).then_some(c)
}

#[cfg(windows)]
pub(crate) use imp::sensors as gpu_sensors;

#[cfg(target_os = "linux")]
mod imp {
    use super::{by_kind, client_usage, parse_fdinfo, DrmClient, GpuEngineKind, GpuReading};
    use super::{GpuEngineKind as K, GpuSnapshot};
    use std::collections::{BTreeSet, HashMap};
    use std::path::{Path, PathBuf};
    use std::time::Instant;

    struct Device {
        slot: String,
        name: String,
        sysfs: PathBuf,
        /// Kinds shown for this device (expected ones plus any seen).
        kinds: BTreeSet<GpuEngineKind>,
        /// Whether the driver reports engine usage at all.
        engines: bool,
    }

    type Clients = HashMap<(String, u64), (u32, DrmClient)>;

    pub struct Reader {
        devices: Vec<Device>,
        previous: Option<(Instant, Clients)>,
    }

    impl Reader {
        pub fn new() -> Self {
            let devices = devices();
            let mut reader = Self {
                devices,
                previous: None,
            };
            if !reader.devices.is_empty() {
                let _ = reader.read(); // baseline
            }
            reader
        }

        pub fn read(&mut self) -> GpuReading {
            if self.devices.is_empty() {
                return GpuReading::default();
            }
            let now = Instant::now();
            let current = if self.devices.iter().any(|d| d.engines) {
                clients()
            } else {
                Clients::new()
            };
            let previous = self.previous.replace((now, current));
            let current = &self.previous.as_ref().expect("just set").1;

            // Share per (device, engine) and per (process, device, engine).
            let mut device_usage: HashMap<(String, String), f64> = HashMap::new();
            let mut process_usage: HashMap<(u32, String, String), f64> = HashMap::new();
            if let Some((then, before)) = &previous {
                let secs = now.duration_since(*then).as_secs_f64();
                for (key, (pid, client)) in current {
                    let Some((_, old)) = before.get(key) else {
                        continue;
                    };
                    for (engine, share) in client_usage(old, client, secs) {
                        *device_usage
                            .entry((client.pdev.clone(), engine.clone()))
                            .or_default() += share;
                        *process_usage
                            .entry((*pid, client.pdev.clone(), engine))
                            .or_default() += share;
                    }
                }
            }

            let mut per_process: HashMap<u32, f32> = HashMap::new();
            for ((pid, _, _), share) in process_usage {
                let p = per_process.entry(pid).or_default();
                *p = p.max((share * 100.0).clamp(0.0, 100.0) as f32);
            }

            let gpus = self
                .devices
                .iter_mut()
                .map(|d| {
                    let values: Vec<(K, f64)> = device_usage
                        .iter()
                        .filter(|((slot, _), _)| *slot == d.slot)
                        .map(|((_, engine), share)| (K::from_drm(engine), share * 100.0))
                        .collect();
                    d.kinds.extend(values.iter().map(|(k, _)| *k));
                    let read = |file: &str| -> Option<u64> {
                        std::fs::read_to_string(d.sysfs.join(file))
                            .ok()?
                            .trim()
                            .parse()
                            .ok()
                    };
                    GpuSnapshot {
                        id: d.slot.clone(),
                        name: d.name.clone(),
                        engines: if d.engines {
                            by_kind(values, &d.kinds)
                        } else {
                            Vec::new()
                        },
                        dedicated_used: read("mem_info_vram_used"),
                        dedicated_total: read("mem_info_vram_total"),
                        shared_used: read("mem_info_gtt_used"),
                        shared_total: read("mem_info_gtt_total"),
                    }
                })
                .collect();
            GpuReading { gpus, per_process }
        }
    }

    /// Graphics adapters with a driver we know. Virtual adapters of
    /// virtual machines have no engines to show and are left out.
    fn devices() -> Vec<Device> {
        let Ok(dir) = std::fs::read_dir("/sys/class/drm") else {
            return Vec::new();
        };
        let mut devices: Vec<Device> = dir
            .flatten()
            .filter_map(|e| {
                let card = e.file_name().to_string_lossy().into_owned();
                let n = card.strip_prefix("card")?;
                if n.is_empty() || !n.bytes().all(|b| b.is_ascii_digit()) {
                    return None;
                }
                let sysfs = std::fs::canonicalize(e.path().join("device")).ok()?;
                let slot = sysfs.file_name()?.to_string_lossy().into_owned();
                let driver = std::fs::read_link(sysfs.join("driver"))
                    .ok()?
                    .file_name()?
                    .to_string_lossy()
                    .into_owned();
                let kinds: BTreeSet<K> = match driver.as_str() {
                    "amdgpu" => [
                        K::Graphics,
                        K::Compute,
                        K::Copy,
                        K::VideoDecode,
                        K::VideoEncode,
                    ]
                    .into(),
                    "i915" | "xe" => [K::Graphics, K::Copy, K::Video, K::VideoProcessing].into(),
                    "nvidia" | "nouveau" | "radeon" => BTreeSet::new(),
                    _ => return None,
                };
                Some(Device {
                    name: name_of(&sysfs, &driver),
                    engines: !kinds.is_empty(),
                    slot,
                    sysfs,
                    kinds,
                })
            })
            .collect();
        devices.sort_by(|a, b| a.slot.cmp(&b.slot));
        devices.dedup_by(|a, b| a.slot == b.slot);
        devices
    }

    fn name_of(sysfs: &Path, driver: &str) -> String {
        let read = |file: &str| {
            std::fs::read_to_string(sysfs.join(file))
                .ok()
                .map(|s| s.trim().to_owned())
                .filter(|s| !s.is_empty())
        };
        if let Some(product) = read("product_name") {
            return product;
        }
        let vendor = match read("vendor").as_deref() {
            Some("0x1002") => "AMD",
            Some("0x10de") => "NVIDIA",
            Some("0x8086") => "Intel",
            _ => return driver.to_owned(),
        };
        format!("{vendor} GPU ({driver})")
    }

    /// All DRM clients of all processes we may look at, by (PCI slot,
    /// client id). A client shared by several processes counts once.
    fn clients() -> Clients {
        let mut clients = Clients::new();
        let Ok(proc_dir) = std::fs::read_dir("/proc") else {
            return clients;
        };
        for entry in proc_dir.flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|s| s.parse::<u32>().ok())
            else {
                continue;
            };
            let Ok(fds) = std::fs::read_dir(entry.path().join("fd")) else {
                continue;
            };
            for fd in fds.flatten() {
                let is_dri = std::fs::read_link(fd.path())
                    .is_ok_and(|target| target.starts_with("/dev/dri/"));
                if !is_dri {
                    continue;
                }
                let info = entry.path().join("fdinfo").join(fd.file_name());
                let Some(client) = std::fs::read_to_string(info)
                    .ok()
                    .and_then(|text| parse_fdinfo(&text))
                else {
                    continue;
                };
                clients
                    .entry((client.pdev.clone(), client.id))
                    .or_insert((pid, client));
            }
        }
        clients
    }
}

#[cfg(windows)]
mod imp {
    use super::{
        by_kind, engine_pid, parse_adapter_instance, parse_engine_instance, GpuEngineKind,
    };
    use super::{GpuReading, GpuSnapshot};
    use crate::pdh::{Counter, Query};
    use std::collections::{BTreeSet, HashMap};

    struct Adapter {
        luid: String,
        name: String,
        dedicated_total: Option<u64>,
        shared_total: Option<u64>,
        kinds: BTreeSet<GpuEngineKind>,
    }

    pub struct Reader {
        adapters: Vec<Adapter>,
        query: Option<(Query, Counter, Counter, Counter)>,
    }

    impl Reader {
        pub fn new() -> Self {
            let query = Query::open().and_then(|q| {
                let engines = q.add("\\GPU Engine(*)\\Utilization Percentage")?;
                let dedicated = q.add("\\GPU Adapter Memory(*)\\Dedicated Usage")?;
                let shared = q.add("\\GPU Adapter Memory(*)\\Shared Usage")?;
                q.collect(); // baseline
                Some((q, engines, dedicated, shared))
            });
            Self {
                adapters: adapters(),
                query,
            }
        }

        pub fn read(&mut self) -> GpuReading {
            let Some((q, engines, dedicated, shared)) = &self.query else {
                return GpuReading::default();
            };
            if !q.collect() {
                return GpuReading::default();
            }
            // Each engine's usage is reported per process: add them up.
            let mut per_engine: HashMap<(String, String), (GpuEngineKind, f64)> = HashMap::new();
            // Per process and engine: a process's usage is its busiest
            // engine (3D, compute, copy, video …), as the Windows Task
            // Manager shows it – compute-only work such as an AI model
            // counts too.
            let mut process_engine: HashMap<(u32, String, String), f64> = HashMap::new();
            for (instance, v) in q.array(*engines) {
                if let Some((luid, engine, engtype)) = parse_engine_instance(&instance) {
                    if let Some(pid) = engine_pid(&instance) {
                        *process_engine
                            .entry((pid, luid.clone(), engine.clone()))
                            .or_default() += v;
                    }
                    let e = per_engine
                        .entry((luid, engine))
                        .or_insert((GpuEngineKind::from_windows(&engtype), 0.0));
                    e.1 += v;
                }
            }
            let mut per_process: HashMap<u32, f32> = HashMap::new();
            for ((pid, _, _), v) in process_engine {
                let p = per_process.entry(pid).or_default();
                *p = p.max(v.clamp(0.0, 100.0) as f32);
            }
            let memory = |counter: Counter| -> HashMap<String, u64> {
                let mut by_luid = HashMap::new();
                for (instance, v) in q.array(counter) {
                    if let Some(luid) = parse_adapter_instance(&instance) {
                        *by_luid.entry(luid).or_insert(0) += v.max(0.0) as u64;
                    }
                }
                by_luid
            };
            let dedicated = memory(*dedicated);
            let shared = memory(*shared);

            // Counters of adapters the kernel doesn't list as hardware
            // (software renderers, remote display adapters) are left out:
            // they have no name or memory to show. Their processes still
            // count above.

            let gpus = self
                .adapters
                .iter_mut()
                .map(|a| {
                    let values: Vec<(GpuEngineKind, f64)> = per_engine
                        .iter()
                        .filter(|((luid, _), _)| *luid == a.luid)
                        .map(|(_, v)| *v)
                        .collect();
                    a.kinds.extend(values.iter().map(|(k, _)| *k));
                    GpuSnapshot {
                        id: a.luid.clone(),
                        name: a.name.clone(),
                        engines: by_kind(values, &a.kinds),
                        dedicated_used: dedicated.get(&a.luid).copied(),
                        dedicated_total: a.dedicated_total,
                        shared_used: shared.get(&a.luid).copied(),
                        shared_total: a.shared_total,
                    }
                })
                .collect();
            GpuReading { gpus, per_process }
        }
    }

    use windows_sys::Wdk::Graphics::Direct3D::{
        D3DKMTCloseAdapter, D3DKMTEnumAdapters2, D3DKMTQueryAdapterInfo, D3DKMT_ADAPTERINFO,
        D3DKMT_ADAPTERREGISTRYINFO, D3DKMT_ADAPTER_PERFDATA, D3DKMT_ADAPTER_PERFDATACAPS,
        D3DKMT_CLOSEADAPTER, D3DKMT_ENUMADAPTERS2, D3DKMT_QUERYADAPTERINFO, D3DKMT_SEGMENTSIZEINFO,
        KMTQAITYPE_ADAPTERPERFDATA, KMTQAITYPE_ADAPTERPERFDATA_CAPS,
        KMTQAITYPE_ADAPTERREGISTRYINFO, KMTQAITYPE_GETSEGMENTSIZE, KMTQUERYADAPTERINFOTYPE,
    };

    /// One hardware adapter, open while [`for_each_adapter`] runs its
    /// closure on it.
    struct OpenAdapter {
        handle: u32,
        luid: String,
        name: String,
    }

    impl OpenAdapter {
        /// Asks the kernel about this adapter; a zeroed `T` goes in, so
        /// index fields (e.g. the physical adapter) ask for the first.
        ///
        /// # Safety
        /// `T` must be the struct the kernel expects for `kind`.
        unsafe fn query<T>(&self, kind: KMTQUERYADAPTERINFOTYPE) -> Option<T> {
            // SAFETY: plain C struct, zeroed is valid.
            let mut out: T = unsafe { std::mem::zeroed() };
            let mut q = D3DKMT_QUERYADAPTERINFO {
                hAdapter: self.handle,
                Type: kind,
                pPrivateDriverData: (&mut out as *mut T).cast(),
                PrivateDriverDataSize: std::mem::size_of::<T>() as u32,
            };
            // SAFETY: `out` matches `kind` (caller) and outlives the call.
            (unsafe { D3DKMTQueryAdapterInfo(&mut q) } >= 0).then_some(out)
        }
    }

    /// Opens each hardware graphics adapter once (the software renderer
    /// and duplicates left out) and runs `f` on it.
    fn for_each_adapter(mut f: impl FnMut(&OpenAdapter)) {
        let mut e = D3DKMT_ENUMADAPTERS2 {
            NumAdapters: 0,
            pAdapters: std::ptr::null_mut(),
        };
        // SAFETY: a null array asks for the number of adapters.
        if unsafe { D3DKMTEnumAdapters2(&mut e) } < 0 || e.NumAdapters == 0 {
            return;
        }
        // SAFETY: zeroed is a valid bit pattern for this plain C struct.
        let mut infos: Vec<D3DKMT_ADAPTERINFO> =
            vec![unsafe { std::mem::zeroed() }; e.NumAdapters as usize];
        e.pAdapters = infos.as_mut_ptr();
        // SAFETY: the array holds `NumAdapters` elements.
        if unsafe { D3DKMTEnumAdapters2(&mut e) } < 0 {
            return;
        }
        infos.truncate(e.NumAdapters as usize);

        let mut seen: Vec<String> = Vec::new();
        for (i, info) in infos.iter().enumerate() {
            let mut adapter = OpenAdapter {
                handle: info.hAdapter,
                luid: format!(
                    "0x{:08x}_0x{:08x}",
                    info.AdapterLuid.HighPart as u32, info.AdapterLuid.LowPart
                ),
                name: String::new(),
            };
            // SAFETY: the type matches its query kind.
            let registry: Option<D3DKMT_ADAPTERREGISTRYINFO> =
                unsafe { adapter.query(KMTQAITYPE_ADAPTERREGISTRYINFO) };
            adapter.name = registry
                .map(|r| wide(&r.AdapterString))
                .filter(|n| !n.is_empty())
                .unwrap_or_else(|| format!("GPU {i}"));
            // The software renderer is no hardware; the Task Manager hides it too.
            if !adapter.name.starts_with("Microsoft Basic") && !seen.contains(&adapter.luid) {
                seen.push(adapter.luid.clone());
                f(&adapter);
            }
            // SAFETY: the handle came from D3DKMTEnumAdapters2.
            unsafe {
                D3DKMTCloseAdapter(&D3DKMT_CLOSEADAPTER {
                    hAdapter: info.hAdapter,
                })
            };
        }
    }

    /// Hardware graphics adapters with name and memory sizes.
    fn adapters() -> Vec<Adapter> {
        let mut adapters: Vec<Adapter> = Vec::new();
        for_each_adapter(|a| {
            // SAFETY: the type matches its query kind.
            let sizes: Option<D3DKMT_SEGMENTSIZEINFO> =
                unsafe { a.query(KMTQAITYPE_GETSEGMENTSIZE) };
            adapters.push(Adapter {
                luid: a.luid.clone(),
                name: a.name.clone(),
                dedicated_total: sizes.map(|s| s.DedicatedVideoMemorySize).filter(|s| *s > 0),
                shared_total: sizes.map(|s| s.SharedSystemMemorySize).filter(|s| *s > 0),
                kinds: BTreeSet::new(),
            });
        });
        adapters
    }

    /// Temperature and fan of each graphics card, as the driver reports
    /// them to Windows (what the Task Manager shows): readable by any user,
    /// for drivers of WDDM 2.4 and newer. Adapters that report neither are
    /// left out.
    pub(crate) fn sensors() -> Vec<super::GpuSensors> {
        let mut out = Vec::new();
        for_each_adapter(|a| {
            // SAFETY: the types match their query kinds; physical adapter 0
            // (the zeroed index) is the card itself.
            let perf: Option<D3DKMT_ADAPTER_PERFDATA> =
                unsafe { a.query(KMTQAITYPE_ADAPTERPERFDATA) };
            let caps: Option<D3DKMT_ADAPTER_PERFDATACAPS> =
                unsafe { a.query(KMTQAITYPE_ADAPTERPERFDATA_CAPS) };
            let Some(perf) = perf else { return };
            let reading = super::gpu_sensors_of(
                &a.name,
                super::RawGpuPerf {
                    deci_celsius: perf.Temperature,
                    fan_rpm: perf.FanRPM,
                    max_fan_rpm: caps.map_or(0, |c| c.MaxFanRPM),
                    max_limit: caps.map_or(0, |c| c.TemperatureMax),
                    warning_limit: caps.map_or(0, |c| c.TemperatureWarning),
                },
            );
            if let Some(r) = reading {
                out.push(r);
            }
        });
        out
    }

    fn wide(s: &[u16]) -> String {
        let end = s.iter().position(|c| *c == 0).unwrap_or(s.len());
        String::from_utf16_lossy(&s[..end]).trim().to_owned()
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::GpuReading;

    pub struct Reader;

    impl Reader {
        pub fn new() -> Self {
            Self
        }

        pub fn read(&mut self) -> GpuReading {
            GpuReading::default()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    #[test]
    fn reader_returns_plausible_values() {
        let mut r = GpuReader::new();
        std::thread::sleep(std::time::Duration::from_millis(50));
        let reading = r.read();
        for g in &reading.gpus {
            assert!(!g.name.is_empty());
            assert!(g.engines.iter().all(|e| (0.0..=100.0).contains(&e.percent)));
        }
        assert!(reading
            .per_process
            .values()
            .all(|v| (0.0..=100.0).contains(v)));
    }

    #[test]
    fn maps_engine_names() {
        use GpuEngineKind as K;
        assert_eq!(K::from_windows("3D"), K::Graphics);
        assert_eq!(K::from_windows("VideoDecode"), K::VideoDecode);
        assert_eq!(K::from_windows("Video Encode"), K::VideoEncode);
        assert_eq!(K::from_windows("Compute_1"), K::Compute);
        assert_eq!(K::from_windows("Security"), K::Other);
        assert_eq!(K::from_drm("gfx"), K::Graphics);
        assert_eq!(K::from_drm("render"), K::Graphics);
        assert_eq!(K::from_drm("enc_1"), K::VideoEncode);
        assert_eq!(K::from_drm("video-enhance"), K::VideoProcessing);
        assert_eq!(K::from_drm("bcs"), K::Copy);
    }

    #[test]
    fn groups_by_kind_with_the_busiest_engine() {
        use GpuEngineKind as K;
        let known: BTreeSet<K> = [K::Graphics, K::Copy].into();
        let engines = by_kind(
            [
                (K::VideoDecode, 30.0),
                (K::Graphics, 20.0),
                (K::Graphics, 140.0),
            ],
            &known,
        );
        assert_eq!(
            engines,
            vec![
                GpuEngine {
                    kind: K::Graphics,
                    percent: 100.0
                },
                GpuEngine {
                    kind: K::Copy,
                    percent: 0.0
                },
                GpuEngine {
                    kind: K::VideoDecode,
                    percent: 30.0
                },
            ]
        );
        let gpu = GpuSnapshot {
            id: String::new(),
            name: String::new(),
            engines,
            dedicated_used: None,
            dedicated_total: None,
            shared_used: None,
            shared_total: None,
        };
        assert_eq!(gpu.usage(), Some(100.0));
    }

    #[test]
    fn parses_windows_instances() {
        assert_eq!(
            parse_engine_instance(
                "pid_1234_luid_0x00000000_0x0000C3B7_phys_0_eng_3_engtype_VideoDecode"
            ),
            Some((
                "0x00000000_0x0000c3b7".into(),
                "phys_0_eng_3".into(),
                "VideoDecode".into()
            ))
        );
        assert_eq!(
            parse_adapter_instance("luid_0x00000000_0x0000C3B7_phys_0"),
            Some("0x00000000_0x0000c3b7".into())
        );
        assert_eq!(parse_engine_instance("_Total"), None);
        assert_eq!(
            engine_pid("pid_1234_luid_0x00000000_0x0000C3B7_phys_0_eng_3_engtype_3D"),
            Some(1234)
        );
        assert_eq!(engine_pid("_Total"), None);
    }

    #[test]
    fn parses_fdinfo_and_computes_usage() {
        let before = parse_fdinfo(
            "pos:\t0\nflags:\t02100002\ndrm-driver:\ti915\ndrm-client-id:\t7\n\
             drm-pdev:\t0000:00:02.0\ndrm-engine-render:\t1000000000 ns\n\
             drm-engine-capacity-video:\t2\ndrm-engine-video:\t0 ns\n",
        )
        .expect("a DRM client");
        assert_eq!(before.id, 7);
        assert_eq!(before.pdev, "0000:00:02.0");
        assert_eq!(before.capacity.get("video"), Some(&2));

        let mut after = before.clone();
        after.busy_ns.insert("render".into(), 1_500_000_000);
        after.busy_ns.insert("video".into(), 1_000_000_000);
        let mut usage = client_usage(&before, &after, 2.0);
        usage.sort_by(|a, b| a.0.cmp(&b.0));
        assert_eq!(usage, vec![("render".into(), 0.25), ("video".into(), 0.25)]);

        assert_eq!(
            parse_fdinfo("pos:\t0\nflags:\t0\n"),
            None,
            "not a DRM client"
        );
    }

    #[test]
    fn computes_usage_from_cycles() {
        let parse = |busy: u64, total: u64| {
            parse_fdinfo(&format!(
                "drm-client-id: 3\ndrm-pdev: 0000:03:00.0\n\
                 drm-cycles-rcs: {busy}\ndrm-total-cycles-rcs: {total}\n"
            ))
            .expect("a DRM client")
        };
        let usage = client_usage(&parse(100, 1000), &parse(400, 2000), 1.0);
        assert_eq!(usage, vec![("rcs".into(), 0.3)]);
    }
}
