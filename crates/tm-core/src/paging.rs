//! Memory pressure signals: how much memory is being moved between RAM and
//! the disk (paging/swapping), and how close the system is to running out
//! of committable memory.
//!
//! Swap *usage* alone stays high long after the pressure is gone; the
//! paging *rate* is what shows "the system is swapping right now".

use std::time::Instant;

/// Paging activity and commit charge, averaged since the previous reading.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct PagingSnapshot {
    /// Bytes per second read back from the disk into memory (page file /
    /// swap; on Windows also memory-mapped files). `None` if unknown.
    pub page_in_bytes_per_sec: Option<u64>,
    /// Bytes per second written from memory to the disk. `None` if unknown.
    pub page_out_bytes_per_sec: Option<u64>,
    /// Committed memory in bytes (Windows commit charge). `None` where the
    /// platform has no hard commit limit (Linux with overcommit).
    pub commit_used: Option<u64>,
    /// Maximum committable memory in bytes (RAM + page file).
    pub commit_limit: Option<u64>,
    /// Share of the page files in use, 0–100 (Windows). `None` where the
    /// swap usage of the system totals is exact already (Linux).
    pub page_file_usage_percent: Option<f32>,
}

/// Reads [`PagingSnapshot`]s. Rates are averages since the previous reading
/// (or since construction, for the first one).
pub struct PagingReader {
    inner: imp::Reader,
}

impl PagingReader {
    pub fn new() -> Self {
        Self {
            inner: imp::Reader::new(),
        }
    }

    pub fn read(&mut self) -> PagingSnapshot {
        self.inner.read()
    }
}

impl Default for PagingReader {
    fn default() -> Self {
        Self::new()
    }
}

/// Bytes per second from a counter delta in pages.
#[allow(dead_code)] // unused on Windows, where PDH computes rates itself
fn rate(previous: Option<(Instant, u64)>, now: (Instant, u64), page_size: u64) -> Option<u64> {
    let (t0, v0) = previous?;
    let secs = now.0.duration_since(t0).as_secs_f64();
    if secs <= 0.0 {
        return None;
    }
    // A counter that went backwards was reset: report nothing for this tick.
    let pages = now.1.checked_sub(v0)?;
    Some((pages as f64 * page_size as f64 / secs).round() as u64)
}

#[cfg(target_os = "linux")]
mod imp {
    use super::{rate, PagingSnapshot};
    use std::time::Instant;

    pub struct Reader {
        page_size: u64,
        previous: Option<(Instant, u64, u64)>,
    }

    impl Reader {
        pub fn new() -> Self {
            // SAFETY: sysconf has no preconditions.
            let size = unsafe { libc::sysconf(libc::_SC_PAGESIZE) };
            let mut reader = Self {
                page_size: u64::try_from(size).unwrap_or(4096),
                previous: None,
            };
            // Baseline, so the first real reading already has rates.
            let _ = reader.read();
            reader
        }

        pub fn read(&mut self) -> PagingSnapshot {
            let Some((pages_in, pages_out)) = std::fs::read_to_string("/proc/vmstat")
                .ok()
                .and_then(|s| parse_vmstat(&s))
            else {
                return PagingSnapshot::default();
            };
            let now = Instant::now();
            let prev = self.previous.replace((now, pages_in, pages_out));
            PagingSnapshot {
                page_in_bytes_per_sec: rate(
                    prev.map(|(t, i, _)| (t, i)),
                    (now, pages_in),
                    self.page_size,
                ),
                page_out_bytes_per_sec: rate(
                    prev.map(|(t, _, o)| (t, o)),
                    (now, pages_out),
                    self.page_size,
                ),
                commit_used: None,
                commit_limit: None,
                page_file_usage_percent: None,
            }
        }
    }

    /// Swapped-in and swapped-out page counts from `/proc/vmstat`.
    pub fn parse_vmstat(text: &str) -> Option<(u64, u64)> {
        let mut pages_in = None;
        let mut pages_out = None;
        for line in text.lines() {
            let mut parts = line.split_whitespace();
            match (parts.next(), parts.next().and_then(|v| v.parse().ok())) {
                (Some("pswpin"), Some(v)) => pages_in = Some(v),
                (Some("pswpout"), Some(v)) => pages_out = Some(v),
                _ => {}
            }
        }
        Some((pages_in?, pages_out?))
    }
}

#[cfg(windows)]
mod imp {
    use super::PagingSnapshot;
    use crate::pdh::{Counter, Query};
    use windows_sys::Win32::System::ProcessStatus::{
        K32GetPerformanceInfo, PERFORMANCE_INFORMATION,
    };

    pub struct Reader {
        /// Paging rate counters (PDH computes the rates between
        /// collections) and the page file usage.
        query: Option<(Query, Counter, Counter, Option<Counter>)>,
    }

    impl Reader {
        pub fn new() -> Self {
            let query = Query::open().and_then(|q| {
                let pages_in = q.add("\\Memory\\Pages Input/sec")?;
                let pages_out = q.add("\\Memory\\Pages Output/sec")?;
                let usage = q.add("\\Paging File(_Total)\\% Usage");
                // Baseline, so the first reading already has rates.
                q.collect();
                Some((q, pages_in, pages_out, usage))
            });
            Self { query }
        }

        pub fn read(&mut self) -> PagingSnapshot {
            // SAFETY: zeroed is valid; cb is set before the call.
            let mut info: PERFORMANCE_INFORMATION = unsafe { std::mem::zeroed() };
            info.cb = std::mem::size_of::<PERFORMANCE_INFORMATION>() as u32;
            // SAFETY: valid pointer to a struct of the given size.
            let ok = unsafe { K32GetPerformanceInfo(&mut info, info.cb) } != 0;
            let page_size = if ok && info.PageSize > 0 {
                info.PageSize as u64
            } else {
                4096
            };
            let pages = |v: usize| ok.then_some(v as u64 * page_size);

            let (page_in, page_out, usage) = match &self.query {
                Some((q, pages_in, pages_out, usage)) if q.collect() => (
                    q.value(*pages_in),
                    q.value(*pages_out),
                    usage.and_then(|u| q.value(u)),
                ),
                _ => (None, None, None),
            };
            let bytes = |pages_per_sec: Option<f64>| {
                pages_per_sec.map(|p| (p.max(0.0) * page_size as f64).round() as u64)
            };
            PagingSnapshot {
                page_in_bytes_per_sec: bytes(page_in),
                page_out_bytes_per_sec: bytes(page_out),
                commit_used: pages(info.CommitTotal),
                commit_limit: pages(info.CommitLimit),
                page_file_usage_percent: usage.map(|u| u.clamp(0.0, 100.0) as f32),
            }
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    use super::PagingSnapshot;

    pub struct Reader;

    impl Reader {
        pub fn new() -> Self {
            Self
        }

        pub fn read(&mut self) -> PagingSnapshot {
            PagingSnapshot::default()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn rate_converts_pages_to_bytes_per_second() {
        let t0 = Instant::now();
        let t1 = t0 + Duration::from_millis(500);
        assert_eq!(rate(Some((t0, 100)), (t1, 110), 4096), Some(81920));
        assert_eq!(rate(None, (t1, 110), 4096), None);
        assert_eq!(
            rate(Some((t0, 200)), (t1, 110), 4096),
            None,
            "counter reset"
        );
    }

    #[test]
    fn reader_reports_rates_from_the_first_reading() {
        let mut r = PagingReader::new();
        std::thread::sleep(Duration::from_millis(50));
        let s = r.read();
        if cfg!(windows) {
            assert!(s.commit_limit.unwrap() >= s.commit_used.unwrap());
        }
        if cfg!(any(target_os = "linux", windows)) {
            assert!(s.page_out_bytes_per_sec.is_some());
        }
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn parses_vmstat() {
        let text = "nr_free_pages 12\npswpin 34\npswpout 56\npgfault 7\n";
        assert_eq!(imp::parse_vmstat(text), Some((34, 56)));
        assert_eq!(imp::parse_vmstat("pswpin 1\n"), None);
    }
}
