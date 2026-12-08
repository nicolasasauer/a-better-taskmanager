//! Activity per physical drive: how busy it is ("active time") and how
//! fast it reads and writes. Answers "the SSD was at 100 %" independently of
//! which process caused it.

/// One physical drive, averaged since the previous reading.
#[derive(Debug, Clone, PartialEq)]
pub struct DriveSnapshot {
    /// Stable identifier: the device name on Linux (`nvme0n1`), the PDH
    /// instance on Windows (`0 C: D:`: disk number, then drive letters).
    pub name: String,
    /// Product name if the platform reports it (Linux sysfs).
    pub model: Option<String>,
    /// Share of the time the drive was busy, 0–100.
    pub active_percent: f32,
    pub read_bytes_per_sec: u64,
    pub write_bytes_per_sec: u64,
}

/// Reads [`DriveSnapshot`]s; rates are averages since the previous reading
/// (or since construction, for the first one).
pub struct DriveReader {
    inner: imp::Reader,
}

impl DriveReader {
    pub fn new() -> Self {
        Self {
            inner: imp::Reader::new(),
        }
    }

    pub fn read(&mut self) -> Vec<DriveSnapshot> {
        self.inner.read()
    }
}

impl Default for DriveReader {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use super::DriveSnapshot;
    use std::collections::HashMap;
    use std::path::Path;
    use std::time::Instant;

    /// Cumulative counters of one drive from `/proc/diskstats`.
    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub struct Counters {
        pub sectors_read: u64,
        pub sectors_written: u64,
        /// Milliseconds spent doing I/O.
        pub io_ms: u64,
    }

    /// Bytes per sector in `/proc/diskstats`, independent of the hardware.
    const SECTOR: u64 = 512;

    pub struct Reader {
        previous: Option<(Instant, HashMap<String, Counters>)>,
        models: HashMap<String, Option<String>>,
    }

    impl Reader {
        pub fn new() -> Self {
            let mut reader = Self {
                previous: None,
                models: HashMap::new(),
            };
            let _ = reader.read(); // baseline
            reader
        }

        pub fn read(&mut self) -> Vec<DriveSnapshot> {
            let Ok(text) = std::fs::read_to_string("/proc/diskstats") else {
                return Vec::new();
            };
            let now = Instant::now();
            let current: HashMap<String, Counters> = parse_diskstats(&text)
                .into_iter()
                .filter(|(name, _)| is_physical(name))
                .collect();
            let Some((then, previous)) = self.previous.replace((now, current.clone())) else {
                return Vec::new();
            };
            let secs = now.duration_since(then).as_secs_f64();
            if secs <= 0.0 {
                return Vec::new();
            }
            let mut drives: Vec<DriveSnapshot> = current
                .iter()
                .filter_map(|(name, c)| {
                    let p = previous.get(name)?;
                    let per_sec =
                        |a: u64, b: u64| (a.saturating_sub(b) as f64 / secs).round() as u64;
                    let active = c.io_ms.saturating_sub(p.io_ms) as f64 / (secs * 1000.0) * 100.0;
                    Some(DriveSnapshot {
                        name: name.clone(),
                        model: self
                            .models
                            .entry(name.clone())
                            .or_insert_with(|| model_of(name))
                            .clone(),
                        active_percent: active.clamp(0.0, 100.0) as f32,
                        read_bytes_per_sec: per_sec(c.sectors_read, p.sectors_read) * SECTOR,
                        write_bytes_per_sec: per_sec(c.sectors_written, p.sectors_written) * SECTOR,
                    })
                })
                .collect();
            drives.sort_by(|a, b| a.name.cmp(&b.name));
            drives
        }
    }

    pub fn parse_diskstats(text: &str) -> Vec<(String, Counters)> {
        text.lines()
            .filter_map(|line| {
                let f: Vec<&str> = line.split_whitespace().collect();
                let num = |i: usize| f.get(i)?.parse::<u64>().ok();
                Some((
                    (*f.get(2)?).to_owned(),
                    Counters {
                        sectors_read: num(5)?,
                        sectors_written: num(9)?,
                        io_ms: num(12)?,
                    },
                ))
            })
            .collect()
    }

    /// Whole physical disks have a `device` link in sysfs; partitions,
    /// loop devices, RAM disks and device-mapper/RAID volumes (which would
    /// count the same I/O twice) do not.
    fn is_physical(name: &str) -> bool {
        Path::new("/sys/block").join(name).join("device").exists()
    }

    fn model_of(name: &str) -> Option<String> {
        let path = Path::new("/sys/block").join(name).join("device/model");
        let model = std::fs::read_to_string(path).ok()?;
        let model = model.trim();
        (!model.is_empty()).then(|| model.to_owned())
    }
}

#[cfg(windows)]
mod imp {
    use super::DriveSnapshot;
    use crate::pdh::{Counter, Query};
    use std::collections::BTreeMap;

    pub struct Reader {
        query: Option<(Query, Counter, Counter, Counter)>,
    }

    impl Reader {
        pub fn new() -> Self {
            let query = Query::open().and_then(|q| {
                let idle = q.add("\\PhysicalDisk(*)\\% Idle Time")?;
                let read = q.add("\\PhysicalDisk(*)\\Disk Read Bytes/sec")?;
                let write = q.add("\\PhysicalDisk(*)\\Disk Write Bytes/sec")?;
                q.collect(); // baseline
                Some((q, idle, read, write))
            });
            Self { query }
        }

        pub fn read(&mut self) -> Vec<DriveSnapshot> {
            let Some((q, idle, read, write)) = &self.query else {
                return Vec::new();
            };
            if !q.collect() {
                return Vec::new();
            }
            let mut drives: BTreeMap<String, DriveSnapshot> = BTreeMap::new();
            let rate = |v: f64| v.max(0.0).round() as u64;
            for (name, v) in q.array(*idle) {
                // % Idle Time can exceed 100 on some drivers.
                entry(&mut drives, name).active_percent = (100.0 - v).clamp(0.0, 100.0) as f32;
            }
            for (name, v) in q.array(*read) {
                entry(&mut drives, name).read_bytes_per_sec = rate(v);
            }
            for (name, v) in q.array(*write) {
                entry(&mut drives, name).write_bytes_per_sec = rate(v);
            }
            drives.remove("_Total");
            drives.into_values().collect()
        }
    }

    fn entry(drives: &mut BTreeMap<String, DriveSnapshot>, name: String) -> &mut DriveSnapshot {
        drives.entry(name.clone()).or_insert_with(|| DriveSnapshot {
            name,
            model: None,
            active_percent: 0.0,
            read_bytes_per_sec: 0,
            write_bytes_per_sec: 0,
        })
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::DriveSnapshot;

    pub struct Reader;

    impl Reader {
        pub fn new() -> Self {
            Self
        }

        pub fn read(&mut self) -> Vec<DriveSnapshot> {
            Vec::new()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reader_returns_plausible_values() {
        let mut r = DriveReader::new();
        std::thread::sleep(std::time::Duration::from_millis(50));
        for d in r.read() {
            assert!(!d.name.is_empty());
            assert!((0.0..=100.0).contains(&d.active_percent));
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn parses_diskstats() {
        let text = " 259       0 nvme0n1 100 0 2048 50 200 0 4096 80 0 1500 130 0 0 0 0\n   7       0 loop0 1 2\n";
        let parsed = imp::parse_diskstats(text);
        assert_eq!(parsed.len(), 1, "short lines are skipped");
        assert_eq!(parsed[0].0, "nvme0n1");
        assert_eq!(
            parsed[0].1,
            imp::Counters {
                sectors_read: 2048,
                sectors_written: 4096,
                io_ms: 1500,
            }
        );
    }
}
