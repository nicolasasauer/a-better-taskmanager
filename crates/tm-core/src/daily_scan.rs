//! The daily storage analysis in the background: which drive is due, and
//! whether now is a good moment (plugged in, the computer idle).
//!
//! The scan itself is [`crate::storage::scan`] at background priority; its
//! summary goes into the [`crate::storage_history`], so "what grew" works
//! without the user starting an analysis.

use std::time::Duration;

use crate::storage::Volume;

/// A drive is analysed again after this long (a little under a day, so a
/// scan at the same time each day isn't pushed back by minutes).
pub const EVERY: Duration = Duration::from_secs(23 * 3600);

/// The computer counts as idle below this average CPU usage (percent)…
pub const IDLE_CPU: f32 = 20.0;

/// …and a running scan stops when other work pushes it above this.
pub const BUSY_CPU: f32 = 60.0;

/// The fixed drive analysed next: the one analysed longest ago (or never),
/// if that is at least [`EVERY`] ago. Removable drives are left alone.
pub fn next_root(
    volumes: &[Volume],
    last_scan_ms: impl Fn(&str) -> Option<u64>,
    now_ms: u64,
) -> Option<String> {
    volumes
        .iter()
        .filter(|v| !v.removable)
        .map(|v| (last_scan_ms(&v.mount_point), &v.mount_point))
        .filter(|(last, _)| {
            last.is_none_or(|t| now_ms.saturating_sub(t) >= EVERY.as_millis() as u64)
        })
        .min_by_key(|(last, _)| last.unwrap_or(0))
        .map(|(_, root)| root.clone())
}

/// Whether the computer runs on battery; `None` where that can't be told.
pub fn on_battery() -> Option<bool> {
    imp::on_battery()
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::System::Power::{GetSystemPowerStatus, SYSTEM_POWER_STATUS};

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
}

#[cfg(target_os = "linux")]
mod imp {
    use std::path::Path;

    pub(super) fn on_battery() -> Option<bool> {
        super::on_battery_in(Path::new("/sys/class/power_supply"))
    }
}

#[cfg(target_os = "macos")]
mod imp {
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
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
mod imp {
    pub(super) fn on_battery() -> Option<bool> {
        None
    }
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
        let last = |c: Option<u64>, d: Option<u64>| {
            move |root: &str| match root {
                "C:" => c,
                "D:" => d,
                _ => None,
            }
        };
        // Never analysed comes first; removable drives never.
        assert_eq!(
            next_root(&volumes, last(Some(50 * HOUR), None), now).as_deref(),
            Some("D:")
        );
        assert_eq!(
            next_root(&volumes, last(Some(50 * HOUR), Some(70 * HOUR)), now).as_deref(),
            Some("C:")
        );
        // Both analysed within the day: nothing to do.
        assert_eq!(
            next_root(&volumes, last(Some(90 * HOUR), Some(80 * HOUR)), now),
            None
        );
    }

    #[test]
    fn tells_battery_from_mains_on_linux() {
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
        supply("BAT0", &[("type", "Battery"), ("status", "Discharging")]);
        supply(
            "hidpp_battery_0",
            &[
                ("type", "Battery"),
                ("scope", "Device"),
                ("status", "Charging"),
            ],
        );
        supply("AC", &[("type", "Mains"), ("online", "0")]);
        assert_eq!(on_battery_in(&dir), Some(true));
        supply("AC", &[("type", "Mains"), ("online", "1")]);
        assert_eq!(on_battery_in(&dir), Some(false));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
