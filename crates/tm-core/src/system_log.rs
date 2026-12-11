//! The operating system's own log – the Windows event log (`System` and
//! `Application`), the systemd journal on Linux – read for a time span, so
//! its entries can be shown next to the charts of the same moments.
//!
//! Read only: nothing is written, cleared or copied wholesale. Both sources
//! are read without admin rights; what the user may not read is left out,
//! and [`LogAccess`] says so.

/// How serious an entry is, most serious first.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum LogLevel {
    /// Windows "Critical"; journal priorities emerg, alert and crit.
    Critical,
    Error,
    Warning,
    /// Windows "Information"; journal priorities notice and info. Debug
    /// messages are never read.
    Info,
}

/// One entry of the system log.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LogEntry {
    /// When it was written, in milliseconds since the Unix epoch.
    pub timestamp_ms: u64,
    pub level: LogLevel,
    /// Who wrote it: the event provider (Windows), the program or unit
    /// (Linux).
    pub source: String,
    /// The event ID (Windows); `None` on Linux.
    pub event_id: Option<u32>,
    /// The log it is in: `System` or `Application` (Windows), `journal`
    /// (Linux).
    pub channel: String,
    pub message: String,
}

/// What of the system log could be read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LogAccess {
    /// Everything this source offers.
    Full,
    /// Only the user's own entries: the system journal needs the
    /// `systemd-journal` or `adm` group (Linux).
    UserOnly,
    /// No system log here (no journal, an unsupported platform).
    Unavailable,
}

/// What to read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct LogQuery {
    pub from_ms: u64,
    pub to_ms: u64,
    /// The least serious level to read: `Warning` reads warnings, errors
    /// and critical entries.
    pub min_level: LogLevel,
    /// Most entries to return (the newest).
    pub limit: usize,
}

/// The entries of a [`LogQuery`], newest first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LogResult {
    pub entries: Vec<LogEntry>,
    /// More entries matched than [`LogQuery::limit`]; the oldest were left
    /// out.
    pub truncated: bool,
    pub access: LogAccess,
}

impl LogResult {
    fn unavailable() -> Self {
        Self {
            entries: Vec::new(),
            truncated: false,
            access: LogAccess::Unavailable,
        }
    }
}

/// Most entries one query returns, whatever it asks for: a flood of
/// entries is summed up by the caller, not listed.
pub const MAX_ENTRIES: usize = 2000;

/// Longest message kept per entry, in characters; longer ones are cut.
const MAX_MESSAGE_CHARS: usize = 4000;

/// Reads the system log's entries of `query`, newest first. Blocks while
/// reading (usually well under a second): call it off the UI thread.
pub fn read(query: LogQuery) -> LogResult {
    if query.to_ms < query.from_ms || query.limit == 0 {
        return LogResult {
            entries: Vec::new(),
            truncated: false,
            access: LogAccess::Full,
        };
    }
    let query = LogQuery {
        limit: query.limit.min(MAX_ENTRIES),
        ..query
    };
    platform::read(query)
}

/// Sorts newest first, keeps `limit` and says whether entries were left out.
#[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
fn finish(mut entries: Vec<LogEntry>, limit: usize, access: LogAccess) -> LogResult {
    entries.sort_by_key(|e| std::cmp::Reverse(e.timestamp_ms));
    let truncated = entries.len() > limit;
    entries.truncate(limit);
    LogResult {
        entries,
        truncated,
        access,
    }
}

/// [`s`] cut to [`MAX_MESSAGE_CHARS`] and without trailing whitespace.
#[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
fn clean_message(s: &str) -> String {
    let s = s.trim_end();
    match s.char_indices().nth(MAX_MESSAGE_CHARS) {
        Some((i, _)) => format!("{}…", &s[..i]),
        None => s.to_owned(),
    }
}

// ---------------------------------------------------------------- Linux

/// The journal's syslog priority (0 = emerg … 7 = debug) as a level;
/// `None` for debug.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn level_of_priority(priority: u8) -> Option<LogLevel> {
    match priority {
        0..=2 => Some(LogLevel::Critical),
        3 => Some(LogLevel::Error),
        4 => Some(LogLevel::Warning),
        5 | 6 => Some(LogLevel::Info),
        _ => None,
    }
}

/// The highest journal priority that `level` includes.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn max_priority(level: LogLevel) -> u8 {
    match level {
        LogLevel::Critical => 2,
        LogLevel::Error => 3,
        LogLevel::Warning => 4,
        LogLevel::Info => 6,
    }
}

/// `journalctl`'s arguments for `query`: newest first, one more than the
/// limit (to know whether entries were left out).
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn journal_args(query: &LogQuery) -> Vec<String> {
    vec![
        "--no-pager".into(),
        "--quiet".into(),
        "--output=json".into(),
        "--reverse".into(),
        format!("--since=@{}", query.from_ms / 1000),
        // The end second in full.
        format!("--until=@{}", query.to_ms.div_ceil(1000)),
        format!("--priority=0..{}", max_priority(query.min_level)),
        format!("--lines={}", query.limit + 1),
    ]
}

/// One line of `journalctl --output=json` as an entry; `None` for lines
/// that aren't an entry or are outside `query`.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn parse_journal_line(line: &str, query: &LogQuery) -> Option<LogEntry> {
    let v: serde_json::Value = serde_json::from_str(line).ok()?;
    let text = |key: &str| -> Option<String> {
        match v.get(key)? {
            serde_json::Value::String(s) => Some(s.clone()),
            // Fields that aren't valid UTF-8 come as an array of bytes.
            serde_json::Value::Array(bytes) => {
                let bytes: Vec<u8> = bytes
                    .iter()
                    .filter_map(|b| b.as_u64().and_then(|b| u8::try_from(b).ok()))
                    .collect();
                Some(String::from_utf8_lossy(&bytes).into_owned())
            }
            _ => None,
        }
    };
    let micros: u64 = text("__REALTIME_TIMESTAMP")?.parse().ok()?;
    let timestamp_ms = micros / 1000;
    if timestamp_ms < query.from_ms || timestamp_ms > query.to_ms {
        return None;
    }
    // Entries without a priority are informational (syslog's default).
    let priority = text("PRIORITY").and_then(|p| p.parse().ok()).unwrap_or(6);
    let level = level_of_priority(priority)?;
    if level > query.min_level {
        return None;
    }
    let source = text("SYSLOG_IDENTIFIER")
        .or_else(|| text("_SYSTEMD_UNIT"))
        .or_else(|| text("_COMM"))
        .or_else(|| (text("_TRANSPORT").as_deref() == Some("kernel")).then(|| "kernel".into()))
        .unwrap_or_default();
    Some(LogEntry {
        timestamp_ms,
        level,
        source,
        event_id: None,
        channel: "journal".into(),
        message: clean_message(&text("MESSAGE").unwrap_or_default()),
    })
}

/// Whether `journalctl`'s notes on stderr say that only the user's own
/// entries were readable.
#[cfg_attr(not(target_os = "linux"), allow(dead_code))]
fn journal_is_user_only(stderr: &str) -> bool {
    stderr.contains("not seeing messages from other users and the system")
        || stderr.contains("No journal files were opened due to insufficient permissions")
}

#[cfg(target_os = "linux")]
mod platform {
    use super::*;
    use std::process::{Command, Stdio};

    pub(super) fn read(query: LogQuery) -> LogResult {
        let Ok(out) = Command::new("journalctl")
            .args(journal_args(&query))
            // Stable messages, whatever the user's language.
            .env("LC_ALL", "C")
            .env("SYSTEMD_COLORS", "0")
            .stdin(Stdio::null())
            .output()
        else {
            // No journalctl: no systemd journal on this system.
            return LogResult::unavailable();
        };
        let stderr = String::from_utf8_lossy(&out.stderr);
        let stdout = String::from_utf8_lossy(&out.stdout);
        let entries: Vec<LogEntry> = stdout
            .lines()
            .filter_map(|l| parse_journal_line(l, &query))
            .collect();
        let access = if journal_is_user_only(&stderr) {
            LogAccess::UserOnly
        } else if !out.status.success() && entries.is_empty() {
            LogAccess::Unavailable
        } else {
            LogAccess::Full
        };
        finish(entries, query.limit, access)
    }
}

// ---------------------------------------------------------------- Windows

/// Milliseconds since the Unix epoch as an ISO 8601 UTC time with
/// milliseconds, as the event log's XPath queries compare them.
#[cfg_attr(not(windows), allow(dead_code))]
fn iso_utc(ms: u64) -> String {
    let secs = ms / 1000;
    let days = (secs / 86_400) as i64;
    let rest = secs % 86_400;
    // Days since 1970-01-01 to a civil date (Howard Hinnant's algorithm).
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + i64::from(month <= 2);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{:03}Z",
        rest / 3600,
        rest % 3600 / 60,
        rest % 60,
        ms % 1000
    )
}

/// The event log's levels (1 critical, 2 error, 3 warning, 4 information;
/// 0 "log always" counts as information) as a level.
#[cfg_attr(not(windows), allow(dead_code))]
fn level_of_event(level: u8) -> Option<LogLevel> {
    match level {
        1 => Some(LogLevel::Critical),
        2 => Some(LogLevel::Error),
        3 => Some(LogLevel::Warning),
        0 | 4 => Some(LogLevel::Info),
        _ => None,
    }
}

/// The XPath query selecting the entries of `query` in a channel.
#[cfg_attr(not(windows), allow(dead_code))]
fn event_xpath(query: &LogQuery) -> String {
    let levels = match query.min_level {
        LogLevel::Critical => "Level=1",
        LogLevel::Error => "Level=1 or Level=2",
        LogLevel::Warning => "Level=1 or Level=2 or Level=3",
        LogLevel::Info => "Level=0 or Level=1 or Level=2 or Level=3 or Level=4",
    };
    format!(
        "*[System[({levels}) and TimeCreated[@SystemTime>='{}' and @SystemTime<='{}']]]",
        iso_utc(query.from_ms),
        iso_utc(query.to_ms + 999)
    )
}

/// A FILETIME (100 ns since 1601) as milliseconds since the Unix epoch.
#[cfg_attr(not(windows), allow(dead_code))]
fn filetime_to_unix_ms(filetime: u64) -> u64 {
    (filetime / 10_000).saturating_sub(11_644_473_600_000)
}

#[cfg(windows)]
mod platform {
    use super::*;
    use std::collections::HashMap;
    use windows_sys::Win32::System::EventLog::*;

    /// The channels read: readable by every user.
    const CHANNELS: [&str; 2] = ["System", "Application"];

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(Some(0)).collect()
    }

    /// Closes an event log handle when dropped.
    struct Handle(EVT_HANDLE);

    impl Drop for Handle {
        fn drop(&mut self) {
            if self.0 != 0 {
                // SAFETY: a handle returned by the event log API, closed once.
                unsafe { EvtClose(self.0) };
            }
        }
    }

    /// Text of a NUL-terminated UTF-16 string.
    unsafe fn text_of(p: *const u16) -> String {
        if p.is_null() {
            return String::new();
        }
        let mut len = 0;
        while *p.add(len) != 0 {
            len += 1;
        }
        String::from_utf16_lossy(std::slice::from_raw_parts(p, len))
    }

    pub(super) fn read(query: LogQuery) -> LogResult {
        // SAFETY: plain calls into wevtapi; every handle is closed by
        // `Handle`, every buffer is sized as the API asks.
        unsafe {
            let context = Handle(EvtCreateRenderContext(
                0,
                std::ptr::null(),
                EvtRenderContextSystem,
            ));
            if context.0 == 0 {
                return LogResult::unavailable();
            }
            let xpath = wide(&event_xpath(&query));
            let mut publishers: HashMap<String, Handle> = HashMap::new();
            let mut entries = Vec::new();
            let mut any_channel = false;
            for channel in CHANNELS {
                let path = wide(channel);
                let results = Handle(EvtQuery(
                    0,
                    path.as_ptr(),
                    xpath.as_ptr(),
                    EvtQueryChannelPath | EvtQueryReverseDirection,
                ));
                if results.0 == 0 {
                    continue;
                }
                any_channel = true;
                let mut read = 0;
                // One more than the limit: to know whether some were left out.
                'batches: while read <= query.limit {
                    let mut events = [0isize; 64];
                    let mut returned = 0u32;
                    if EvtNext(
                        results.0,
                        events.len() as u32,
                        events.as_mut_ptr(),
                        1000,
                        0,
                        &mut returned,
                    ) == 0
                    {
                        break;
                    }
                    let events: Vec<Handle> = events[..returned as usize]
                        .iter()
                        .map(|&e| Handle(e))
                        .collect();
                    for event in &events {
                        if read > query.limit {
                            break 'batches;
                        }
                        if let Some(entry) =
                            render(context.0, event.0, channel, &mut publishers, &query)
                        {
                            entries.push(entry);
                            read += 1;
                        }
                    }
                }
            }
            if !any_channel {
                return LogResult::unavailable();
            }
            finish(entries, query.limit, LogAccess::Full)
        }
    }

    /// The entry of `event`, with its message in the user's language.
    unsafe fn render(
        context: EVT_HANDLE,
        event: EVT_HANDLE,
        channel: &str,
        publishers: &mut HashMap<String, Handle>,
        query: &LogQuery,
    ) -> Option<LogEntry> {
        // The system properties, as an array of EVT_VARIANT.
        let mut used = 0u32;
        let mut count = 0u32;
        EvtRender(
            context,
            event,
            EvtRenderEventValues,
            0,
            std::ptr::null_mut(),
            &mut used,
            &mut count,
        );
        if used == 0 {
            return None;
        }
        // u64 elements: EVT_VARIANT needs 8-byte alignment.
        let mut buffer = vec![0u64; (used as usize).div_ceil(8)];
        if EvtRender(
            context,
            event,
            EvtRenderEventValues,
            (buffer.len() * 8) as u32,
            buffer.as_mut_ptr().cast(),
            &mut used,
            &mut count,
        ) == 0
        {
            return None;
        }
        let values =
            std::slice::from_raw_parts(buffer.as_ptr().cast::<EVT_VARIANT>(), count as usize);
        let value = |id: i32| values.get(id as usize);
        let provider = match value(EvtSystemProviderName) {
            Some(v) if v.Type == EvtVarTypeString as u32 => text_of(v.Anonymous.StringVal),
            _ => String::new(),
        };
        let event_id = match value(EvtSystemEventID) {
            Some(v) if v.Type == EvtVarTypeUInt16 as u32 => Some(u32::from(v.Anonymous.UInt16Val)),
            _ => None,
        };
        let level = match value(EvtSystemLevel) {
            Some(v) if v.Type == EvtVarTypeByte as u32 => v.Anonymous.ByteVal,
            _ => 4,
        };
        let level = level_of_event(level)?;
        if level > query.min_level {
            return None;
        }
        let timestamp_ms = match value(EvtSystemTimeCreated) {
            Some(v) if v.Type == EvtVarTypeFileTime as u32 => {
                filetime_to_unix_ms(v.Anonymous.FileTimeVal)
            }
            _ => return None,
        };
        let message = message_of(event, &provider, publishers).unwrap_or_default();
        Some(LogEntry {
            timestamp_ms,
            level,
            source: provider,
            event_id,
            channel: channel.into(),
            message: clean_message(&message),
        })
    }

    /// The event's message from its provider's message table; `None` where
    /// the provider has none (e.g. uninstalled).
    unsafe fn message_of(
        event: EVT_HANDLE,
        provider: &str,
        publishers: &mut HashMap<String, Handle>,
    ) -> Option<String> {
        let publisher = publishers
            .entry(provider.to_owned())
            .or_insert_with(|| {
                let name = wide(provider);
                Handle(EvtOpenPublisherMetadata(
                    0,
                    name.as_ptr(),
                    std::ptr::null(),
                    0,
                    0,
                ))
            })
            .0;
        if publisher == 0 {
            return None;
        }
        let mut used = 0u32;
        EvtFormatMessage(
            publisher,
            event,
            0,
            0,
            std::ptr::null(),
            EvtFormatMessageEvent,
            0,
            std::ptr::null_mut(),
            &mut used,
        );
        if used == 0 {
            return None;
        }
        let mut buffer = vec![0u16; used as usize];
        if EvtFormatMessage(
            publisher,
            event,
            0,
            0,
            std::ptr::null(),
            EvtFormatMessageEvent,
            used,
            buffer.as_mut_ptr(),
            &mut used,
        ) == 0
        {
            return None;
        }
        Some(text_of(buffer.as_ptr()))
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod platform {
    use super::*;

    pub(super) fn read(_query: LogQuery) -> LogResult {
        LogResult::unavailable()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn query(min_level: LogLevel) -> LogQuery {
        LogQuery {
            from_ms: 1_000_000,
            to_ms: 2_000_000,
            min_level,
            limit: 10,
        }
    }

    #[test]
    fn reads_a_journal_entry() {
        let line = r#"{"__REALTIME_TIMESTAMP":"1500000123","PRIORITY":"3","SYSLOG_IDENTIFIER":"NetworkManager","_SYSTEMD_UNIT":"NetworkManager.service","MESSAGE":"device (wlp2s0): link disconnected\n"}"#;
        let entry = parse_journal_line(line, &query(LogLevel::Warning)).unwrap();
        assert_eq!(
            entry,
            LogEntry {
                timestamp_ms: 1_500_000,
                level: LogLevel::Error,
                source: "NetworkManager".into(),
                event_id: None,
                channel: "journal".into(),
                message: "device (wlp2s0): link disconnected".into(),
            }
        );
    }

    #[test]
    fn journal_fields_that_are_bytes_and_missing_sources() {
        // "héllo" with an invalid byte, as journalctl writes non-UTF-8.
        let line = r#"{"__REALTIME_TIMESTAMP":"1500000000","PRIORITY":"4","_TRANSPORT":"kernel","MESSAGE":[104,195,169,108,108,111,255]}"#;
        let entry = parse_journal_line(line, &query(LogLevel::Warning)).unwrap();
        assert_eq!(entry.source, "kernel");
        assert_eq!(entry.message, "héllo\u{FFFD}");
        assert_eq!(entry.level, LogLevel::Warning);
    }

    #[test]
    fn journal_entries_outside_the_query_are_left_out() {
        let at = |ts: u64, prio: u8| {
            format!(
                r#"{{"__REALTIME_TIMESTAMP":"{}","PRIORITY":"{prio}","MESSAGE":"x"}}"#,
                ts * 1000
            )
        };
        let q = query(LogLevel::Warning);
        assert!(
            parse_journal_line(&at(999_999, 3), &q).is_none(),
            "too early"
        );
        assert!(
            parse_journal_line(&at(2_000_001, 3), &q).is_none(),
            "too late"
        );
        assert!(parse_journal_line(&at(1_500_000, 6), &q).is_none(), "info");
        assert!(
            parse_journal_line(&at(1_500_000, 7), &query(LogLevel::Info)).is_none(),
            "debug"
        );
        assert!(parse_journal_line(&at(1_500_000, 6), &query(LogLevel::Info)).is_some());
        assert!(parse_journal_line("not json", &q).is_none());
        assert!(parse_journal_line("{}", &q).is_none());
    }

    #[test]
    fn journal_arguments() {
        let args = journal_args(&LogQuery {
            from_ms: 1_700_000_000_500,
            to_ms: 1_700_000_060_001,
            min_level: LogLevel::Error,
            limit: 100,
        });
        assert!(args.contains(&"--since=@1700000000".to_string()));
        assert!(args.contains(&"--until=@1700000061".to_string()));
        assert!(args.contains(&"--priority=0..3".to_string()));
        assert!(args.contains(&"--lines=101".to_string()));
        assert!(args.contains(&"--reverse".to_string()));
    }

    #[test]
    fn notices_a_journal_limited_to_the_user() {
        assert!(journal_is_user_only(
            "Hint: You are currently not seeing messages from other users and the system.\n      Users in groups 'adm', 'systemd-journal' can see all messages."
        ));
        assert!(!journal_is_user_only(""));
    }

    #[test]
    fn newest_first_within_the_limit() {
        let entry = |ts| LogEntry {
            timestamp_ms: ts,
            level: LogLevel::Error,
            source: String::new(),
            event_id: None,
            channel: "System".into(),
            message: String::new(),
        };
        let result = finish(vec![entry(1), entry(3), entry(2)], 2, LogAccess::Full);
        assert_eq!(
            result
                .entries
                .iter()
                .map(|e| e.timestamp_ms)
                .collect::<Vec<_>>(),
            [3, 2]
        );
        assert!(result.truncated);
    }

    #[test]
    fn long_messages_are_cut() {
        let long = "a".repeat(MAX_MESSAGE_CHARS + 10);
        let cut = clean_message(&long);
        assert_eq!(cut.chars().count(), MAX_MESSAGE_CHARS + 1);
        assert!(cut.ends_with('…'));
        assert_eq!(clean_message("short \r\n"), "short");
    }

    #[test]
    fn event_log_times_and_levels() {
        assert_eq!(iso_utc(0), "1970-01-01T00:00:00.000Z");
        assert_eq!(iso_utc(1_700_000_000_123), "2023-11-14T22:13:20.123Z");
        assert_eq!(iso_utc(951_782_400_000), "2000-02-29T00:00:00.000Z");
        assert_eq!(filetime_to_unix_ms(116_444_736_000_000_000), 0);
        assert_eq!(
            filetime_to_unix_ms(116_444_736_000_000_000 + 12_345 * 10_000),
            12_345
        );
        assert_eq!(level_of_event(2), Some(LogLevel::Error));
        assert_eq!(level_of_event(0), Some(LogLevel::Info));
        assert_eq!(level_of_event(5), None, "verbose");
        let xpath = event_xpath(&LogQuery {
            from_ms: 0,
            to_ms: 1000,
            min_level: LogLevel::Warning,
            limit: 1,
        });
        assert_eq!(
            xpath,
            "*[System[(Level=1 or Level=2 or Level=3) and TimeCreated[@SystemTime>='1970-01-01T00:00:00.000Z' and @SystemTime<='1970-01-01T00:00:01.999Z']]]"
        );
    }

    #[test]
    fn an_empty_span_reads_nothing() {
        let result = read(LogQuery {
            from_ms: 10,
            to_ms: 5,
            min_level: LogLevel::Info,
            limit: 10,
        });
        assert!(result.entries.is_empty());
    }

    /// Reads this machine's own log; prints what it found.
    #[test]
    #[ignore = "reads the real system log"]
    fn reads_this_machines_log() {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_millis() as u64;
        let result = read(LogQuery {
            from_ms: now - 24 * 3600 * 1000,
            to_ms: now,
            min_level: LogLevel::Info,
            limit: 20,
        });
        println!("{:?}, truncated: {}", result.access, result.truncated);
        for e in &result.entries {
            println!(
                "{} {:?} {} {}",
                e.timestamp_ms, e.level, e.source, e.message
            );
        }
    }
}
