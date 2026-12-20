//! The daily storage analysis in the background: which drive is due, and
//! whether now is a good moment (plugged in, the computer idle).
//!
//! The scan itself is [`crate::storage::scan`] at background priority; its
//! summary goes into the [`crate::storage_history`], so "what grew" works
//! without the user starting an analysis.

use std::time::Duration;

use crate::storage::Volume;

/// A drive is analysed this much before its interval is over, so a scan
/// at the same time each day isn't pushed back by minutes.
pub const EARLY: Duration = Duration::from_secs(10 * 60);

/// The computer counts as idle below this average CPU usage (percent)…
pub const IDLE_CPU: f32 = 20.0;

/// …and a running scan stops when other work pushes it above this.
pub const BUSY_CPU: f32 = 60.0;

/// The fixed drive analysed next: the one analysed longest ago (or never),
/// if that is at least `every` (less [`EARLY`]) ago. Removable drives are
/// left alone.
pub fn next_root(
    volumes: &[Volume],
    last_scan_ms: impl Fn(&str) -> Option<u64>,
    now_ms: u64,
    every: Duration,
) -> Option<String> {
    let due = every.saturating_sub(EARLY).as_millis() as u64;
    volumes
        .iter()
        .filter(|v| !v.removable)
        .map(|v| (last_scan_ms(&v.mount_point), &v.mount_point))
        .filter(|(last, _)| last.is_none_or(|t| now_ms.saturating_sub(t) >= due))
        .min_by_key(|(last, _)| last.unwrap_or(0))
        .map(|(_, root)| root.clone())
}

/// Whether the computer runs on battery; `None` where that can't be told.
pub fn on_battery() -> Option<bool> {
    imp::on_battery()
}

/// Whether the computer has a battery of its own at all (a laptop, not a
/// desktop); `None` where that can't be told. Without one, "not on
/// battery" is always true and needn't be said.
pub fn has_battery() -> Option<bool> {
    imp::has_battery()
}

/// Whether the drive holding `root` is spun down (a sleeping hard disk);
/// `None` where that can't be told. A sleeping drive is not woken for an
/// analysis: it is read once it runs anyway.
pub fn drive_asleep(root: &str) -> Option<bool> {
    imp::drive_asleep(root)
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};

    pub(super) fn drive_asleep(root: &str) -> Option<bool> {
        use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
        use windows_sys::Win32::Storage::FileSystem::{
            CreateFileW, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
        };
        use windows_sys::Win32::System::Power::GetDevicePowerState;
        // "C:\" → "\\.\C:": the volume, opened without any access right
        // (which needs no administrator rights and touches no data).
        let letter = root.trim_end_matches(['\\', '/']);
        if letter.len() != 2 || !letter.ends_with(':') {
            return None;
        }
        let path: Vec<u16> = format!("\\\\.\\{letter}")
            .encode_utf16()
            .chain(Some(0))
            .collect();
        // SAFETY: a NUL-terminated path; the handle is closed below.
        unsafe {
            let handle = CreateFileW(
                path.as_ptr(),
                0,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                std::ptr::null(),
                OPEN_EXISTING,
                0,
                std::ptr::null_mut(),
            );
            if handle == INVALID_HANDLE_VALUE {
                return None;
            }
            let mut on = 0;
            let ok = GetDevicePowerState(handle, &mut on) != 0;
            CloseHandle(handle);
            ok.then_some(on == 0)
        }
    }

    pub(super) fn on_battery() -> Option<bool> {
        // SAFETY: fills a plain struct we own.
        let mut status: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
        if unsafe { GetSystemPowerStatus(&mut status) } == 0 {
            return None;
        }
        match status.ACLineStatus {
            0 => Some(true),
            1 => Some(false),
            _ => None,
        }
    }

    pub(super) fn has_battery() -> Option<bool> {
        // SAFETY: fills a plain struct we own.
        let mut status: SYSTEM_POWER_STATUS = unsafe { std::mem::zeroed() };
        if unsafe { GetSystemPowerStatus(&mut status) } == 0 {
            return None;
        }
        // 128: "no system battery"; 255: unknown.
        match status.BatteryFlag {
            255 => None,
            flag => Some(flag & 128 == 0),
        }
    }
}

#[cfg(target_os = "linux")]
mod imp {
    pub(super) fn drive_asleep(_root: &str) -> Option<bool> {
        None
    }

    use std::path::Path;

    pub(super) fn on_battery() -> Option<bool> {
        super::on_battery_in(Path::new("/sys/class/power_supply"))
    }

    pub(super) fn has_battery() -> Option<bool> {
        super::has_battery_in(Path::new("/sys/class/power_supply"))
    }
}

#[cfg(target_os = "macos")]
mod imp {
    pub(super) fn drive_asleep(_root: &str) -> Option<bool> {
        None
    }

    pub(super) fn on_battery() -> Option<bool> {
        // "Now drawing from 'AC Power'" or "'Battery Power'".
        let out = std::process::Command::new("pmset")
            .args(["-g", "ps"])
            .output()
            .ok()?;
        let text = String::from_utf8_lossy(&out.stdout);
        if text.contains("'AC Power'") {
            Some(false)
        } else if text.contains("'Battery Power'") {
            Some(true)
        } else {
            None
        }
    }

    pub(super) fn has_battery() -> Option<bool> {
        // A Mac with a battery lists "InternalBattery" in `pmset -g ps`.
        let out = std::process::Command::new("pmset")
            .args(["-g", "ps"])
            .output()
            .ok()?;
        Some(String::from_utf8_lossy(&out.stdout).contains("InternalBattery"))
    }
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
mod imp {
    pub(super) fn drive_asleep(_root: &str) -> Option<bool> {
        None
    }

    pub(super) fn on_battery() -> Option<bool> {
        None
    }

    pub(super) fn has_battery() -> Option<bool> {
        None
    }
}

/// Linux: whether `dir` (`/sys/class/power_supply`) lists a battery of
/// the computer itself; one of a mouse or headset doesn't count.
#[cfg(any(target_os = "linux", test))]
fn has_battery_in(dir: &std::path::Path) -> Option<bool> {
    let read = |p: std::path::PathBuf| {
        std::fs::read_to_string(p)
            .map(|s| s.trim().to_owned())
            .unwrap_or_default()
    };
    let entries = std::fs::read_dir(dir).ok()?;
    Some(entries.flatten().any(|entry| {
        let path = entry.path();
        read(path.join("type")) == "Battery" && read(path.join("scope")) != "Device"
    }))
}

/// Linux: plugged in when a mains (or USB) supply is online; on battery
/// when none is and a system battery discharges. No supplies: a desktop.
#[cfg(any(target_os = "linux", test))]
fn on_battery_in(dir: &std::path::Path) -> Option<bool> {
    let read = |p: std::path::PathBuf| {
        std::fs::read_to_string(p)
            .map(|s| s.trim().to_owned())
            .unwrap_or_default()
    };
    let Ok(entries) = std::fs::read_dir(dir) else {
        return Some(false);
    };
    let mut discharging = false;
    for entry in entries.flatten() {
        let path = entry.path();
        match read(path.join("type")).as_str() {
            "Mains" | "USB" if read(path.join("online")) == "1" => return Some(false),
            // A mouse's or headset's battery says nothing about the computer.
            "Battery" if read(path.join("scope")) != "Device" => {
                discharging |= read(path.join("status")) == "Discharging";
            }
            _ => {}
        }
    }
    Some(discharging)
}

#[cfg(test)]
mod tests {
    use super::*;

    const HOUR: u64 = 3_600_000;

    fn volume(mount: &str, removable: bool) -> Volume {
        Volume {
            mount_point: mount.into(),
            name: String::new(),
            total_bytes: 1 << 40,
            available_bytes: 1 << 39,
            removable,
        }
    }

    #[test]
    fn picks_the_drive_analysed_longest_ago() {
        let volumes = [volume("C:", false), volume("D:", false), volume("E:", true)];
        let now = 100 * HOUR;
        let day = Duration::from_secs(24 * 3600);
        let last = |c: Option<u64>, d: Option<u64>| {
            move |root: &str| match root {
                "C:" => c,
                "D:" => d,
                _ => None,
            }
        };
        // Never analysed comes first; removable drives never.
        assert_eq!(
            next_root(&volumes, last(Some(50 * HOUR), None), now, day).as_deref(),
            Some("D:")
        );
        assert_eq!(
            next_root(&volumes, last(Some(50 * HOUR), Some(70 * HOUR)), now, day).as_deref(),
            Some("C:")
        );
        // Both analysed within the day: nothing to do.
        assert_eq!(
            next_root(&volumes, last(Some(90 * HOUR), Some(80 * HOUR)), now, day),
            None
        );
        // Hourly: C: (analysed 10 hours ago) is due.
        assert_eq!(
            next_root(
                &volumes,
                last(Some(90 * HOUR), Some(99 * HOUR)),
                now,
                day / 24
            )
            .as_deref(),
            Some("C:")
        );
    }

    #[test]
    fn tells_battery_from_mains_and_laptop_from_desktop_on_linux() {
        let dir = std::env::temp_dir().join(format!("tm-power-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let supply = |name: &str, files: &[(&str, &str)]| {
            let d = dir.join(name);
            std::fs::create_dir_all(&d).unwrap();
            for (f, v) in files {
                std::fs::write(d.join(f), format!("{v}\n")).unwrap();
            }
        };
        // A desktop without supplies.
        std::fs::create_dir_all(&dir).unwrap();
        assert_eq!(on_battery_in(&dir), Some(false));
        assert_eq!(has_battery_in(&dir), Some(false));
        // A wireless mouse's battery doesn't make a laptop.
        supply(
            "hidpp_battery_0",
            &[
                ("type", "Battery"),
                ("scope", "Device"),
                ("status", "Charging"),
            ],
        );
        assert_eq!(has_battery_in(&dir), Some(false));
        supply("BAT0", &[("type", "Battery"), ("status", "Discharging")]);
        assert_eq!(has_battery_in(&dir), Some(true));
        supply("AC", &[("type", "Mains"), ("online", "0")]);
        assert_eq!(on_battery_in(&dir), Some(true));
        supply("AC", &[("type", "Mains"), ("online", "1")]);
        assert_eq!(on_battery_in(&dir), Some(false));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
