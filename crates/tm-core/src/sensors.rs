//! Temperatures, fans, CPU clock and battery – what the computer reports
//! without a driver of our own and without administrator rights.
//!
//! - Linux: hwmon and thermal zones (`/sys/class/hwmon`, `/sys/class/thermal`),
//!   cpufreq for the clock of each core, `/sys/class/power_supply` for the
//!   battery.
//! - Windows: ACPI thermal zones and the processor performance through
//!   performance counters, the battery through the battery driver's
//!   documented requests. Fans and most CPU/board temperatures need a
//!   kernel driver there, which Glasstask doesn't install (see the concept,
//!   section 3.1).
//!
//! A sensor the computer doesn't have is simply missing from the snapshot;
//! the UI then hides it or says it is not available.

/// Where a temperature is measured.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum SensorKind {
    Cpu,
    Gpu,
    Drive,
    Battery,
    /// Mainboard, chipset or an ACPI thermal zone.
    System,
    Wireless,
    Other,
}

impl SensorKind {
    /// Stable camelCase name (as the app's enum names it), used in history keys.
    pub fn name(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::Gpu => "gpu",
            Self::Drive => "drive",
            Self::Battery => "battery",
            Self::System => "system",
            Self::Wireless => "wireless",
            Self::Other => "other",
        }
    }
}

/// One temperature sensor.
#[derive(Debug, Clone, PartialEq)]
pub struct TemperatureReading {
    /// Stable id of the chip (or thermal zone) the sensor belongs to, e.g.
    /// `coretemp` or `nvme@nvme0`. Several sensors can share a chip.
    pub chip: String,
    /// The device's product name where known (a drive's model).
    pub model: Option<String>,
    pub kind: SensorKind,
    /// The sensor's own label, e.g. `Package id 0`, `Core 3`, `Composite`;
    /// empty when the chip doesn't name it.
    pub label: String,
    pub celsius: f32,
    /// Where the hardware starts to count the temperature as high.
    pub high_celsius: Option<f32>,
    /// Where the hardware shuts down or throttles hard.
    pub critical_celsius: Option<f32>,
}

/// One fan.
#[derive(Debug, Clone, PartialEq)]
pub struct FanReading {
    /// Stable id: the chip and the fan's number, e.g. `nct6798@nct6775.656:2`.
    pub id: String,
    /// The fan's own label, empty where the chip doesn't name it.
    pub label: String,
    pub rpm: u32,
}

/// The current clock of each logical core.
#[derive(Debug, Clone, PartialEq)]
pub struct CpuClock {
    pub per_core_mhz: Vec<u32>,
    /// The highest clock the CPU is rated for, where known.
    pub max_mhz: Option<u32>,
}

impl CpuClock {
    /// Average over all cores, in MHz.
    pub fn average_mhz(&self) -> Option<u32> {
        let n = self.per_core_mhz.len() as u64;
        (n > 0).then(|| (self.per_core_mhz.iter().map(|&v| u64::from(v)).sum::<u64>() / n) as u32)
    }

    /// The fastest core, in MHz.
    pub fn fastest_mhz(&self) -> Option<u32> {
        self.per_core_mhz.iter().copied().max()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BatteryState {
    Charging,
    Discharging,
    Full,
    /// Plugged in, but not charging (e.g. held below 100 % to protect it).
    NotCharging,
    Unknown,
}

/// One battery of the computer (not of a mouse or headset).
#[derive(Debug, Clone, PartialEq)]
pub struct BatteryReading {
    /// Stable id, e.g. `BAT0`.
    pub id: String,
    pub model: Option<String>,
    /// 0–100.
    pub charge_percent: f32,
    pub state: BatteryState,
    /// Power flowing into (charging) or out of (discharging) the battery,
    /// in watts, always positive. `None` where the battery doesn't say.
    pub power_watts: Option<f32>,
    /// Capacity when full now, against when new, in percent (wear).
    pub health_percent: Option<f32>,
}

/// Everything the sensors said at one moment. Empty lists and `None` mean
/// the computer doesn't report that sensor (or not without rights).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct SensorsSnapshot {
    pub temperatures: Vec<TemperatureReading>,
    pub fans: Vec<FanReading>,
    pub cpu_clock: Option<CpuClock>,
    pub batteries: Vec<BatteryReading>,
    /// Running on mains power; `None` where the computer doesn't say (a
    /// desktop without a power supply class).
    pub on_ac_power: Option<bool>,
}

impl SensorsSnapshot {
    /// The hottest sensor of each chip, as `(chip, model, kind, °C)`, in
    /// a stable order: one value per chip is what the history keeps and the
    /// chart draws (a CPU can have a sensor per core).
    pub fn hottest_per_chip(&self) -> Vec<(&str, Option<&str>, SensorKind, f32)> {
        let mut out: Vec<(&str, Option<&str>, SensorKind, f32)> = Vec::new();
        for t in &self.temperatures {
            match out.iter_mut().find(|c| c.0 == t.chip) {
                Some(c) => c.3 = c.3.max(t.celsius),
                None => out.push((&t.chip, t.model.as_deref(), t.kind, t.celsius)),
            }
        }
        out.sort_by(|a, b| (a.2, a.0).cmp(&(b.2, b.0)));
        out
    }
}

/// Reads [`SensorsSnapshot`]s. Keeps what it needs between readings (fans
/// that have turned once, Windows counter queries).
pub struct SensorReader {
    inner: imp::Reader,
}

impl SensorReader {
    pub fn new() -> Self {
        Self {
            inner: imp::Reader::new(),
        }
    }

    pub fn read(&mut self) -> SensorsSnapshot {
        self.inner.read()
    }
}

impl Default for SensorReader {
    fn default() -> Self {
        Self::new()
    }
}

/// Keeps the fans worth showing: those that turned at least once since
/// the start (`seen`). Many boards report every fan header, also the
/// unconnected ones at 0 RPM; a fan that stops later (e.g. a GPU's fan
/// stop) stays, so its line doesn't vanish.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) fn fans_worth_showing(
    fans: Vec<FanReading>,
    seen: &mut std::collections::HashSet<String>,
) -> Vec<FanReading> {
    for f in &fans {
        if f.rpm > 0 {
            seen.insert(f.id.clone());
        }
    }
    fans.into_iter().filter(|f| seen.contains(&f.id)).collect()
}

/// Parsing of the Linux sysfs trees. Compiled everywhere, so its tests
/// (on fixture trees) run on every platform.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
pub(crate) mod sysfs {
    use super::*;
    use std::path::Path;

    /// A temperature outside this range is a placeholder (disabled zones
    /// report 0, -273 or 255 °C), not a reading.
    const PLAUSIBLE_CELSIUS: std::ops::RangeInclusive<f32> = 1.0..=150.0;

    fn read_trimmed(path: &Path) -> Option<String> {
        let text = std::fs::read_to_string(path).ok()?;
        let text = text.trim();
        (!text.is_empty()).then(|| text.to_owned())
    }

    fn read_i64(path: &Path) -> Option<i64> {
        read_trimmed(path)?.parse().ok()
    }

    /// Directory entries sorted naturally (`hwmon2` before `hwmon10`).
    fn sorted_entries(dir: &Path) -> Vec<(String, std::path::PathBuf)> {
        let Ok(entries) = std::fs::read_dir(dir) else {
            return Vec::new();
        };
        let mut list: Vec<(String, std::path::PathBuf)> = entries
            .flatten()
            .map(|e| (e.file_name().to_string_lossy().into_owned(), e.path()))
            .collect();
        list.sort_by_key(|e| natural_key(&e.0));
        list
    }

    fn natural_key(name: &str) -> (String, u64) {
        let digits = name.len() - name.trim_end_matches(|c: char| c.is_ascii_digit()).len();
        let (prefix, number) = name.split_at(name.len() - digits);
        (prefix.to_owned(), number.parse().unwrap_or(0))
    }

    /// What a hwmon chip (by its `name`) or a thermal zone (by its `type`)
    /// measures.
    pub fn kind_of(name: &str) -> SensorKind {
        let n = name.to_ascii_lowercase();
        let starts = |prefixes: &[&str]| prefixes.iter().any(|p| n.starts_with(p));
        if starts(&[
            "coretemp",
            "k10temp",
            "k8temp",
            "zenpower",
            "cpu",
            "x86_pkg_temp",
            "tcpu",
            "b0d4",
            "soc_thermal",
            "via_cputemp",
        ]) {
            SensorKind::Cpu
        } else if starts(&["amdgpu", "radeon", "nouveau", "i915", "xe", "gpu"]) {
            SensorKind::Gpu
        } else if starts(&["nvme", "drivetemp"]) {
            SensorKind::Drive
        } else if starts(&["bat", "battery", "sbs"]) {
            SensorKind::Battery
        } else if starts(&["iwlwifi", "ath1", "mt79", "wifi", "wlan"]) {
            SensorKind::Wireless
        } else if starts(&[
            "acpitz", "pch_", "nct", "it87", "it86", "f718", "w83", "asus", "dell", "thinkpad",
            "hp", "int340", "sen", "tz", "tskn", "board",
        ]) {
            SensorKind::System
        } else {
            SensorKind::Other
        }
    }

    /// Temperatures and fans of all hwmon chips under `root/class/hwmon`,
    /// plus the thermal zones that have no hwmon twin.
    pub fn temperatures_and_fans(root: &Path) -> (Vec<TemperatureReading>, Vec<FanReading>) {
        let mut temps = Vec::new();
        let mut fans = Vec::new();
        let mut chips_seen: Vec<String> = Vec::new();
        let chips = sorted_entries(&root.join("class/hwmon"));
        // Chips with the same name (two NVMe drives) are told apart by
        // their device.
        let names: Vec<Option<String>> = chips
            .iter()
            .map(|(_, dir)| read_trimmed(&dir.join("name")))
            .collect();
        for ((hwmon, dir), name) in chips.iter().zip(&names) {
            let Some(name) = name else { continue };
            chips_seen.push(name.clone());
            let shared = names.iter().flatten().filter(|n| *n == name).count() > 1;
            let chip = if shared {
                // The device the chip sits on (`nvme0`) stays the same
                // across restarts, unlike the hwmon number.
                let device = std::fs::read_link(dir.join("device"))
                    .ok()
                    .and_then(|p| p.file_name().map(|n| n.to_string_lossy().into_owned()))
                    .unwrap_or_else(|| hwmon.clone());
                format!("{name}@{device}")
            } else {
                name.clone()
            };
            let model = read_trimmed(&dir.join("device/model"));
            let kind = kind_of(name);
            for (file, path) in sorted_entries(dir) {
                if let Some(n) = file
                    .strip_prefix("temp")
                    .and_then(|r| r.strip_suffix("_input"))
                {
                    let Some(milli) = read_i64(&path) else {
                        continue;
                    };
                    let celsius = milli as f32 / 1000.0;
                    if !PLAUSIBLE_CELSIUS.contains(&celsius) {
                        continue;
                    }
                    let limit = |suffix: &str| {
                        read_i64(&dir.join(format!("temp{n}_{suffix}")))
                            .map(|v| v as f32 / 1000.0)
                            .filter(|v| PLAUSIBLE_CELSIUS.contains(v))
                    };
                    temps.push(TemperatureReading {
                        chip: chip.clone(),
                        model: model.clone(),
                        kind,
                        label: read_trimmed(&dir.join(format!("temp{n}_label")))
                            .unwrap_or_default(),
                        celsius,
                        high_celsius: limit("max"),
                        critical_celsius: limit("crit"),
                    });
                } else if let Some(n) = file
                    .strip_prefix("fan")
                    .and_then(|r| r.strip_suffix("_input"))
                {
                    let Some(rpm) = read_i64(&path) else { continue };
                    // Some chips report 65535 or negative values for a
                    // missing fan.
                    if !(0..60_000).contains(&rpm) {
                        continue;
                    }
                    fans.push(FanReading {
                        id: format!("{chip}:{n}"),
                        label: read_trimmed(&dir.join(format!("fan{n}_label"))).unwrap_or_default(),
                        rpm: rpm as u32,
                    });
                }
            }
        }
        temps.extend(thermal_zones(root, &chips_seen));
        (temps, fans)
    }

    /// Thermal zones not already read through hwmon: the kernel gives a
    /// zone a hwmon twin named after its type (with `-` as `_`), and the
    /// CPU package zone repeats what `coretemp` says.
    fn thermal_zones(root: &Path, hwmon_names: &[String]) -> Vec<TemperatureReading> {
        let has = |n: &str| hwmon_names.iter().any(|h| h == n);
        let mut out = Vec::new();
        for (file, dir) in sorted_entries(&root.join("class/thermal")) {
            if !file.starts_with("thermal_zone") {
                continue;
            }
            let Some(kind_name) = read_trimmed(&dir.join("type")) else {
                continue;
            };
            if read_trimmed(&dir.join("mode")).as_deref() == Some("disabled") {
                continue;
            }
            let twin = kind_name.replace('-', "_");
            if has(&twin) || (kind_name == "x86_pkg_temp" && has("coretemp")) {
                continue;
            }
            let Some(milli) = read_i64(&dir.join("temp")) else {
                continue;
            };
            let celsius = milli as f32 / 1000.0;
            if !PLAUSIBLE_CELSIUS.contains(&celsius) {
                continue;
            }
            out.push(TemperatureReading {
                chip: format!("{kind_name}@{file}"),
                model: None,
                kind: kind_of(&kind_name),
                label: kind_name,
                celsius,
                high_celsius: None,
                critical_celsius: None,
            });
        }
        out
    }

    /// The current clock of each core from cpufreq, else from
    /// `/proc/cpuinfo` (`proc` is the path of that file).
    pub fn cpu_clock(root: &Path, cpuinfo: &Path) -> Option<CpuClock> {
        let mut per_core = Vec::new();
        let mut max_khz: Option<i64> = None;
        for (name, dir) in sorted_entries(&root.join("devices/system/cpu")) {
            let Some(n) = name.strip_prefix("cpu") else {
                continue;
            };
            if n.is_empty() || !n.bytes().all(|b| b.is_ascii_digit()) {
                continue;
            }
            let freq = dir.join("cpufreq");
            if let Some(khz) = read_i64(&freq.join("scaling_cur_freq")) {
                if khz > 0 {
                    per_core.push((khz / 1000) as u32);
                }
            }
            if let Some(khz) = read_i64(&freq.join("cpuinfo_max_freq")) {
                max_khz = Some(max_khz.map_or(khz, |m| m.max(khz)));
            }
        }
        if per_core.is_empty() {
            let text = std::fs::read_to_string(cpuinfo).ok()?;
            per_core = text
                .lines()
                .filter(|l| l.starts_with("cpu MHz"))
                .filter_map(|l| l.split(':').nth(1)?.trim().parse::<f64>().ok())
                .filter(|v| *v > 0.0)
                .map(|v| v.round() as u32)
                .collect();
        }
        (!per_core.is_empty()).then(|| CpuClock {
            per_core_mhz: per_core,
            max_mhz: max_khz.filter(|k| *k > 0).map(|k| (k / 1000) as u32),
        })
    }

    /// The computer's batteries (not those of a mouse or headset, whose
    /// `scope` is `Device`) and whether it runs on mains power.
    pub fn power(root: &Path) -> (Vec<BatteryReading>, Option<bool>) {
        let mut batteries = Vec::new();
        let mut on_ac: Option<bool> = None;
        for (name, dir) in sorted_entries(&root.join("class/power_supply")) {
            let kind = read_trimmed(&dir.join("type")).unwrap_or_default();
            let scope = read_trimmed(&dir.join("scope"));
            if scope.as_deref() == Some("Device") {
                continue;
            }
            match kind.as_str() {
                "Mains" | "USB" | "USB_C" | "USB_PD" => {
                    if let Some(online) = read_i64(&dir.join("online")) {
                        on_ac = Some(on_ac.unwrap_or(false) || online == 1);
                    }
                }
                "Battery" => {
                    if read_i64(&dir.join("present")) == Some(0) {
                        continue;
                    }
                    if let Some(b) = battery(&name, &dir) {
                        batteries.push(b);
                    }
                }
                _ => {}
            }
        }
        (batteries, on_ac)
    }

    fn battery(id: &str, dir: &Path) -> Option<BatteryReading> {
        let get = |file: &str| read_i64(&dir.join(file));
        // Energy (µWh) where the battery reports it, else charge (µAh).
        let (now, full, design) = match get("energy_full") {
            Some(full) => (get("energy_now"), Some(full), get("energy_full_design")),
            None => (
                get("charge_now"),
                get("charge_full"),
                get("charge_full_design"),
            ),
        };
        let charge = match get("capacity") {
            Some(c) => c as f32,
            None => match (now, full) {
                (Some(n), Some(f)) if f > 0 => n as f32 / f as f32 * 100.0,
                _ => return None,
            },
        }
        .clamp(0.0, 100.0);
        let state = match read_trimmed(&dir.join("status")).as_deref() {
            Some("Charging") => BatteryState::Charging,
            Some("Discharging") => BatteryState::Discharging,
            Some("Full") => BatteryState::Full,
            Some("Not charging") => BatteryState::NotCharging,
            _ => BatteryState::Unknown,
        };
        // µW, or µA × µV. Some drivers give a negative current when
        // discharging.
        let power = match get("power_now") {
            Some(p) if p != 0 => Some(p.unsigned_abs() as f64 / 1e6),
            _ => match (get("current_now"), get("voltage_now")) {
                (Some(i), Some(u)) => {
                    Some(i.unsigned_abs() as f64 * u.unsigned_abs() as f64 / 1e12)
                }
                _ => None,
            },
        }
        // A battery that is full or held doesn't move power; some report
        // a stale value then.
        .map(|w| match state {
            BatteryState::Full | BatteryState::NotCharging => 0.0,
            _ => w as f32,
        })
        .filter(|w| (0.0..1000.0).contains(w));
        let health = match (full, design) {
            (Some(f), Some(d)) if f > 0 && d > 0 => {
                Some((f as f64 / d as f64 * 100.0) as f32).filter(|h| *h <= 150.0)
            }
            _ => None,
        };
        Some(BatteryReading {
            id: id.to_owned(),
            model: read_trimmed(&dir.join("model_name")),
            charge_percent: charge,
            state,
            power_watts: power,
            health_percent: health,
        })
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use super::*;
    use std::collections::HashSet;
    use std::path::Path;

    pub struct Reader {
        fans_seen: HashSet<String>,
    }

    impl Reader {
        pub fn new() -> Self {
            Self {
                fans_seen: HashSet::new(),
            }
        }

        pub fn read(&mut self) -> SensorsSnapshot {
            let sys = Path::new("/sys");
            let (temperatures, fans) = sysfs::temperatures_and_fans(sys);
            let (batteries, on_ac_power) = sysfs::power(sys);
            SensorsSnapshot {
                temperatures,
                fans: fans_worth_showing(fans, &mut self.fans_seen),
                cpu_clock: sysfs::cpu_clock(sys, Path::new("/proc/cpuinfo")),
                batteries,
                on_ac_power,
            }
        }
    }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use crate::pdh::{Counter, Query};

    pub struct Reader {
        thermal: Option<(Query, Counter)>,
        /// `% Processor Performance` per core and the nominal frequency.
        clock: Option<(Query, Counter, Counter)>,
    }

    impl Reader {
        pub fn new() -> Self {
            // Thermal zones are what ACPI reports to Windows; readable by
            // any user. "High Precision Temperature" (tenths of a kelvin)
            // where Windows has it.
            let thermal = Query::open().and_then(|q| {
                let c = q
                    .add("\\Thermal Zone Information(*)\\High Precision Temperature")
                    .or_else(|| q.add("\\Thermal Zone Information(*)\\Temperature"))?;
                q.collect();
                Some((q, c))
            });
            let clock = Query::open().and_then(|q| {
                let perf = q.add("\\Processor Information(*)\\% Processor Performance")?;
                let base = q.add("\\Processor Information(_Total)\\Processor Frequency")?;
                q.collect(); // baseline: performance is a rate
                Some((q, perf, base))
            });
            Self { thermal, clock }
        }

        pub fn read(&mut self) -> SensorsSnapshot {
            let (batteries, on_ac_power) = battery::read();
            SensorsSnapshot {
                temperatures: self.temperatures(),
                // Fan speeds need a kernel driver on Windows.
                fans: Vec::new(),
                cpu_clock: self.cpu_clock(),
                batteries,
                on_ac_power,
            }
        }

        fn temperatures(&self) -> Vec<TemperatureReading> {
            let Some((q, c)) = &self.thermal else {
                return Vec::new();
            };
            if !q.collect() {
                return Vec::new();
            }
            let mut list: Vec<TemperatureReading> = q
                .array(*c)
                .into_iter()
                .filter_map(|(zone, v)| {
                    // Tenths of a kelvin (high precision) or kelvin.
                    let kelvin = if v > 1000.0 { v / 10.0 } else { v };
                    let celsius = (kelvin - 273.15) as f32;
                    (1.0..=150.0)
                        .contains(&celsius)
                        .then(|| TemperatureReading {
                            chip: format!("acpi@{zone}"),
                            model: None,
                            kind: SensorKind::System,
                            label: zone,
                            celsius,
                            high_celsius: None,
                            critical_celsius: None,
                        })
                })
                .collect();
            list.sort_by(|a, b| a.chip.cmp(&b.chip));
            list
        }

        fn cpu_clock(&self) -> Option<CpuClock> {
            let (q, perf, base) = self.clock.as_ref()?;
            if !q.collect() {
                return None;
            }
            let base = q.value(*base)?;
            if base <= 0.0 {
                return None;
            }
            // Instances are "<group>,<core>" plus totals ("_Total",
            // "0,_Total"), sorted by group and core.
            let mut cores: Vec<((u32, u32), u32)> = q
                .array(*perf)
                .into_iter()
                .filter_map(|(name, pct)| {
                    let (g, c) = name.split_once(',')?;
                    let key = (g.parse().ok()?, c.parse().ok()?);
                    Some((key, (base * pct / 100.0).round().max(0.0) as u32))
                })
                .collect();
            cores.sort_by_key(|c| c.0);
            (!cores.is_empty()).then(|| CpuClock {
                per_core_mhz: cores.into_iter().map(|c| c.1).collect(),
                max_mhz: None,
            })
        }
    }

    /// The battery driver's documented requests (`IOCTL_BATTERY_*`),
    /// readable by any user.
    mod battery {
        use super::super::{BatteryReading, BatteryState};
        use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
            SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInterfaces, SetupDiGetClassDevsW,
            SetupDiGetDeviceInterfaceDetailW, DIGCF_DEVICEINTERFACE, DIGCF_PRESENT,
            GUID_DEVCLASS_BATTERY, SP_DEVICE_INTERFACE_DATA, SP_DEVICE_INTERFACE_DETAIL_DATA_W,
        };
        use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
        use windows_sys::Win32::Storage::FileSystem::{
            CreateFileW, FILE_ATTRIBUTE_NORMAL, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
        };
        use windows_sys::Win32::System::Power::{
            BatteryInformation, GetSystemPowerStatus, BATTERY_CHARGING, BATTERY_DISCHARGING,
            BATTERY_INFORMATION, BATTERY_POWER_ON_LINE, BATTERY_QUERY_INFORMATION, BATTERY_STATUS,
            BATTERY_SYSTEM_BATTERY, BATTERY_UNKNOWN_CAPACITY, BATTERY_UNKNOWN_RATE,
            BATTERY_WAIT_STATUS, IOCTL_BATTERY_QUERY_INFORMATION, IOCTL_BATTERY_QUERY_STATUS,
            IOCTL_BATTERY_QUERY_TAG, SYSTEM_POWER_STATUS,
        };
        use windows_sys::Win32::System::IO::DeviceIoControl;

        /// `GENERIC_READ | GENERIC_WRITE`, as the battery requests need.
        const ACCESS: u32 = 0x8000_0000 | 0x4000_0000;

        pub fn read() -> (Vec<BatteryReading>, Option<bool>) {
            // SAFETY: zeroed is a valid bit pattern; the call fills it.
            let mut status: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
            // SAFETY: valid out pointer.
            let ok = unsafe { GetSystemPowerStatus(&mut status) } != 0;
            let on_ac = (ok && status.ACLineStatus != 255).then_some(status.ACLineStatus == 1);
            // 128: no system battery.
            if ok && status.BatteryFlag & 128 != 0 {
                return (Vec::new(), on_ac);
            }
            let mut list = batteries();
            if list.is_empty() && ok && status.BatteryLifePercent <= 100 {
                // The driver didn't answer; what Windows sums up.
                list.push(BatteryReading {
                    id: "battery".into(),
                    model: None,
                    charge_percent: f32::from(status.BatteryLifePercent),
                    state: if status.BatteryFlag & 8 != 0 {
                        BatteryState::Charging
                    } else if on_ac == Some(true) {
                        BatteryState::NotCharging
                    } else {
                        BatteryState::Discharging
                    },
                    power_watts: None,
                    health_percent: None,
                });
            }
            (list, on_ac)
        }

        fn batteries() -> Vec<BatteryReading> {
            let mut out = Vec::new();
            // SAFETY: a valid class GUID; the list is destroyed below.
            let set = unsafe {
                SetupDiGetClassDevsW(
                    &GUID_DEVCLASS_BATTERY,
                    std::ptr::null(),
                    std::ptr::null_mut(),
                    DIGCF_PRESENT | DIGCF_DEVICEINTERFACE,
                )
            };
            if set as isize == -1 {
                return out;
            }
            for index in 0..8 {
                // SAFETY: zeroed is valid; cbSize set as required.
                let mut data: SP_DEVICE_INTERFACE_DATA = unsafe { std::mem::zeroed() };
                data.cbSize = std::mem::size_of::<SP_DEVICE_INTERFACE_DATA>() as u32;
                // SAFETY: valid set and out pointer.
                if unsafe {
                    SetupDiEnumDeviceInterfaces(
                        set,
                        std::ptr::null(),
                        &GUID_DEVCLASS_BATTERY,
                        index,
                        &mut data,
                    )
                } == 0
                {
                    break;
                }
                if let Some(path) = interface_path(set, &data) {
                    if let Some(b) = query(&path, index) {
                        out.push(b);
                    }
                }
            }
            // SAFETY: created above, destroyed once.
            unsafe { SetupDiDestroyDeviceInfoList(set) };
            out
        }

        fn interface_path(set: isize, data: &SP_DEVICE_INTERFACE_DATA) -> Option<Vec<u16>> {
            let mut size = 0u32;
            // SAFETY: asks for the size only.
            unsafe {
                SetupDiGetDeviceInterfaceDetailW(
                    set,
                    data,
                    std::ptr::null_mut(),
                    0,
                    &mut size,
                    std::ptr::null_mut(),
                )
            };
            if size == 0 {
                return None;
            }
            // u64 elements keep the buffer aligned for the struct.
            let mut buffer = vec![0u64; (size as usize).div_ceil(8)];
            let detail = buffer
                .as_mut_ptr()
                .cast::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>();
            // SAFETY: the buffer holds `size` bytes; cbSize is the struct's
            // fixed part, as the API requires.
            unsafe {
                (*detail).cbSize = std::mem::size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>() as u32;
                if SetupDiGetDeviceInterfaceDetailW(
                    set,
                    data,
                    detail,
                    size,
                    &mut size,
                    std::ptr::null_mut(),
                ) == 0
                {
                    return None;
                }
            }
            // SAFETY: DevicePath is a NUL-terminated string within the buffer.
            let start = unsafe { std::ptr::addr_of!((*detail).DevicePath) }.cast::<u16>();
            let mut path = Vec::new();
            for i in 0.. {
                // SAFETY: stays within the NUL-terminated string.
                let c = unsafe { *start.add(i) };
                path.push(c);
                if c == 0 {
                    break;
                }
            }
            Some(path)
        }

        fn ioctl<I, O>(handle: isize, code: u32, input: &I) -> Option<O> {
            // SAFETY: O is a plain C struct; zeroed is a valid bit pattern.
            let mut out: O = unsafe { std::mem::zeroed() };
            let mut returned = 0u32;
            // SAFETY: buffers are valid for their sizes during the call.
            let ok = unsafe {
                DeviceIoControl(
                    handle as _,
                    code,
                    (input as *const I).cast(),
                    std::mem::size_of::<I>() as u32,
                    (&mut out as *mut O).cast(),
                    std::mem::size_of::<O>() as u32,
                    &mut returned,
                    std::ptr::null_mut(),
                )
            } != 0;
            ok.then_some(out)
        }

        fn query(path: &[u16], index: u32) -> Option<BatteryReading> {
            // SAFETY: `path` is NUL-terminated; the handle is closed below.
            let handle = unsafe {
                CreateFileW(
                    path.as_ptr(),
                    ACCESS,
                    FILE_SHARE_READ | FILE_SHARE_WRITE,
                    std::ptr::null(),
                    OPEN_EXISTING,
                    FILE_ATTRIBUTE_NORMAL,
                    std::ptr::null_mut(),
                )
            };
            if handle == INVALID_HANDLE_VALUE {
                return None;
            }
            let reading = read_battery(handle as isize, index);
            // SAFETY: opened above, closed once.
            unsafe { CloseHandle(handle) };
            reading
        }

        fn read_battery(handle: isize, index: u32) -> Option<BatteryReading> {
            let tag: u32 = ioctl(handle, IOCTL_BATTERY_QUERY_TAG, &0u32)?;
            if tag == 0 {
                return None;
            }
            let info: BATTERY_INFORMATION = ioctl(
                handle,
                IOCTL_BATTERY_QUERY_INFORMATION,
                &BATTERY_QUERY_INFORMATION {
                    BatteryTag: tag,
                    InformationLevel: BatteryInformation,
                    AtRate: 0,
                },
            )?;
            if info.Capabilities & BATTERY_SYSTEM_BATTERY == 0 {
                return None; // a UPS or a peripheral's battery
            }
            let status: BATTERY_STATUS = ioctl(
                handle,
                IOCTL_BATTERY_QUERY_STATUS,
                &BATTERY_WAIT_STATUS {
                    BatteryTag: tag,
                    Timeout: 0,
                    PowerState: 0,
                    LowCapacity: 0,
                    HighCapacity: 0,
                },
            )?;
            Some(super::super::windows_battery(
                index,
                &info_of(&info),
                &status_of(&status),
            ))
        }

        fn info_of(i: &BATTERY_INFORMATION) -> super::super::WinBatteryInfo {
            super::super::WinBatteryInfo {
                designed_mwh: i.DesignedCapacity,
                full_mwh: i.FullChargedCapacity,
            }
        }

        fn status_of(s: &BATTERY_STATUS) -> super::super::WinBatteryStatus {
            super::super::WinBatteryStatus {
                charging: s.PowerState & BATTERY_CHARGING != 0,
                discharging: s.PowerState & BATTERY_DISCHARGING != 0,
                on_line: s.PowerState & BATTERY_POWER_ON_LINE != 0,
                capacity_mwh: (s.Capacity != BATTERY_UNKNOWN_CAPACITY).then_some(s.Capacity),
                rate_mw: (s.Rate as u32 != BATTERY_UNKNOWN_RATE).then_some(s.Rate),
            }
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::*;

    pub struct Reader;

    impl Reader {
        pub fn new() -> Self {
            Self
        }

        pub fn read(&mut self) -> SensorsSnapshot {
            SensorsSnapshot::default()
        }
    }
}

/// What the Windows battery driver reports about its capacity, in mWh.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) struct WinBatteryInfo {
    pub designed_mwh: u32,
    pub full_mwh: u32,
}

/// The Windows battery driver's current status.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) struct WinBatteryStatus {
    pub charging: bool,
    pub discharging: bool,
    pub on_line: bool,
    pub capacity_mwh: Option<u32>,
    /// Negative while discharging, in mW.
    pub rate_mw: Option<i32>,
}

/// A [`BatteryReading`] from the Windows battery driver's answers; kept
/// apart from the calls so it is tested on every platform.
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) fn windows_battery(
    index: u32,
    info: &WinBatteryInfo,
    status: &WinBatteryStatus,
) -> BatteryReading {
    let state = if status.charging {
        BatteryState::Charging
    } else if status.discharging {
        BatteryState::Discharging
    } else if status.on_line {
        match (status.capacity_mwh, info.full_mwh) {
            (Some(c), f) if f > 0 && c >= f => BatteryState::Full,
            _ => BatteryState::NotCharging,
        }
    } else {
        BatteryState::Unknown
    };
    let charge = match status.capacity_mwh {
        Some(c) if info.full_mwh > 0 => (c as f32 / info.full_mwh as f32 * 100.0).clamp(0.0, 100.0),
        _ => 0.0,
    };
    BatteryReading {
        id: format!("battery{index}"),
        model: None,
        charge_percent: charge,
        state,
        power_watts: status
            .rate_mw
            .map(|mw| mw.unsigned_abs() as f32 / 1000.0)
            .filter(|w| *w < 1000.0),
        health_percent: (info.designed_mwh > 0 && info.full_mwh > 0)
            .then(|| info.full_mwh as f32 / info.designed_mwh as f32 * 100.0)
            .filter(|h| *h <= 150.0),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::{Path, PathBuf};

    fn fixture(name: &str) -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("tests/fixtures/sensors")
            .join(name)
    }

    #[test]
    fn reads_a_desktop_with_hwmon_chips() {
        let sys = fixture("desktop/sys");
        let (temps, fans) = sysfs::temperatures_and_fans(&sys);
        let summary: Vec<_> = temps
            .iter()
            .map(|t| (t.chip.as_str(), t.kind, t.label.as_str(), t.celsius))
            .collect();
        assert_eq!(
            summary,
            [
                ("acpitz", SensorKind::System, "", 27.8),
                ("coretemp", SensorKind::Cpu, "Package id 0", 54.0),
                ("coretemp", SensorKind::Cpu, "Core 0", 52.0),
                ("coretemp", SensorKind::Cpu, "Core 1", 61.0),
                ("nvme@hwmon2", SensorKind::Drive, "Composite", 41.85),
                ("nvme@hwmon3", SensorKind::Drive, "Composite", 38.85),
                ("nct6798", SensorKind::System, "SYSTIN", 33.0),
                // thermal_zone0 (acpitz) and x86_pkg_temp repeat hwmon
                // chips; the Wi-Fi zone has no twin.
                (
                    "iwlwifi_1@thermal_zone2",
                    SensorKind::Wireless,
                    "iwlwifi_1",
                    45.0
                ),
            ]
        );
        let coretemp = &temps[1];
        assert_eq!(coretemp.high_celsius, Some(80.0));
        assert_eq!(coretemp.critical_celsius, Some(100.0));
        assert_eq!(temps[4].model.as_deref(), Some("Samsung SSD 980 PRO 1TB"));

        let fans: Vec<_> = fans.iter().map(|f| (f.id.as_str(), f.rpm)).collect();
        // fan3 reports 65535 (no fan): left out.
        assert_eq!(fans, [("nct6798:1", 812), ("nct6798:2", 0)]);
    }

    #[test]
    fn keeps_the_hottest_sensor_per_chip() {
        let (temperatures, _) = sysfs::temperatures_and_fans(&fixture("desktop/sys"));
        let s = SensorsSnapshot {
            temperatures,
            ..Default::default()
        };
        let chips: Vec<_> = s
            .hottest_per_chip()
            .into_iter()
            .map(|(chip, _, kind, c)| (chip, kind, c))
            .collect();
        assert_eq!(
            chips,
            [
                ("coretemp", SensorKind::Cpu, 61.0),
                ("nvme@hwmon2", SensorKind::Drive, 41.85),
                ("nvme@hwmon3", SensorKind::Drive, 38.85),
                ("acpitz", SensorKind::System, 27.8),
                ("nct6798", SensorKind::System, 33.0),
                ("iwlwifi_1@thermal_zone2", SensorKind::Wireless, 45.0),
            ]
        );
    }

    #[test]
    fn shows_fans_once_they_have_turned() {
        let fan = |id: &str, rpm| FanReading {
            id: id.into(),
            label: String::new(),
            rpm,
        };
        let mut seen = Default::default();
        let first = fans_worth_showing(vec![fan("a", 900), fan("b", 0)], &mut seen);
        assert_eq!(
            first,
            [fan("a", 900)],
            "a header without a fan stays hidden"
        );
        // The fan stops (fan stop at low load): its line stays.
        let later = fans_worth_showing(vec![fan("a", 0), fan("b", 0)], &mut seen);
        assert_eq!(later, [fan("a", 0)]);
    }

    #[test]
    fn reads_the_clock_per_core_from_cpufreq() {
        let sys = fixture("desktop/sys");
        let clock = sysfs::cpu_clock(&sys, &fixture("desktop/cpuinfo")).unwrap();
        assert_eq!(clock.per_core_mhz, [800, 4700, 3200, 2400]);
        assert_eq!(clock.max_mhz, Some(4900));
        assert_eq!(clock.average_mhz(), Some(2775));
        assert_eq!(clock.fastest_mhz(), Some(4700));
    }

    #[test]
    fn falls_back_to_cpuinfo_without_cpufreq() {
        // A virtual machine: no cpufreq, the host's clock in cpuinfo.
        let clock = sysfs::cpu_clock(&fixture("vm/sys"), &fixture("vm/cpuinfo")).unwrap();
        assert_eq!(clock.per_core_mhz, [2995, 2995]);
        assert_eq!(clock.max_mhz, None);
    }

    #[test]
    fn a_machine_without_sensors_reports_nothing() {
        let sys = fixture("vm/sys");
        assert_eq!(sysfs::temperatures_and_fans(&sys), (vec![], vec![]));
        assert_eq!(sysfs::power(&sys), (vec![], None));
        assert_eq!(
            sysfs::cpu_clock(&sys, &fixture("does-not-exist")),
            None,
            "no cpufreq and no cpuinfo"
        );
    }

    #[test]
    fn reads_a_laptop_battery_in_energy_units() {
        let (batteries, on_ac) = sysfs::power(&fixture("laptop/sys"));
        assert_eq!(on_ac, Some(false));
        // The mouse's battery (scope Device) is left out.
        assert_eq!(batteries.len(), 1);
        let b = &batteries[0];
        assert_eq!(b.id, "BAT0");
        assert_eq!(b.model.as_deref(), Some("5B10W51867"));
        assert_eq!(b.charge_percent, 84.0);
        assert_eq!(b.state, BatteryState::Discharging);
        assert!((b.power_watts.unwrap() - 7.25).abs() < 0.001);
        // 45.6 Wh full of 57 Wh when new.
        assert!((b.health_percent.unwrap() - 80.0).abs() < 0.01);
    }

    #[test]
    fn reads_a_battery_in_charge_units() {
        // Charge (µAh) and current × voltage instead of energy and power;
        // no capacity file, so the charge comes from now / full.
        let (batteries, on_ac) = sysfs::power(&fixture("laptop-charge/sys"));
        assert_eq!(on_ac, Some(true));
        let b = &batteries[0];
        assert_eq!(b.state, BatteryState::Charging);
        assert!((b.charge_percent - 50.0).abs() < 0.01);
        // 1.5 A × 12 V, reported as a negative current.
        assert!((b.power_watts.unwrap() - 18.0).abs() < 0.001);
        assert!((b.health_percent.unwrap() - 95.0).abs() < 0.01);
        assert_eq!(b.model, None);
    }

    #[test]
    fn names_what_a_chip_measures() {
        for (name, kind) in [
            ("k10temp", SensorKind::Cpu),
            ("cpu_thermal", SensorKind::Cpu),
            ("amdgpu", SensorKind::Gpu),
            ("drivetemp", SensorKind::Drive),
            ("BAT0", SensorKind::Battery),
            ("pch_cannonlake", SensorKind::System),
            ("iwlwifi_1", SensorKind::Wireless),
            ("spd5118", SensorKind::Other),
        ] {
            assert_eq!(sysfs::kind_of(name), kind, "{name}");
        }
    }

    #[test]
    fn reads_the_windows_battery_driver() {
        let info = WinBatteryInfo {
            designed_mwh: 60_000,
            full_mwh: 51_000,
        };
        let discharging = WinBatteryStatus {
            charging: false,
            discharging: true,
            on_line: false,
            capacity_mwh: Some(25_500),
            rate_mw: Some(-9_500),
        };
        let b = windows_battery(0, &info, &discharging);
        assert_eq!(b.state, BatteryState::Discharging);
        assert_eq!(b.charge_percent, 50.0);
        assert_eq!(b.power_watts, Some(9.5));
        assert_eq!(b.health_percent, Some(85.0));

        let full = WinBatteryStatus {
            charging: false,
            discharging: false,
            on_line: true,
            capacity_mwh: Some(51_000),
            rate_mw: None,
        };
        let b = windows_battery(0, &info, &full);
        assert_eq!(b.state, BatteryState::Full);
        assert_eq!(b.power_watts, None);
    }

    #[test]
    fn reads_this_computer_without_failing() {
        let s = SensorReader::new().read();
        for t in &s.temperatures {
            assert!((1.0..=150.0).contains(&t.celsius), "{t:?}");
        }
        for b in &s.batteries {
            assert!((0.0..=100.0).contains(&b.charge_percent), "{b:?}");
        }
    }
}
