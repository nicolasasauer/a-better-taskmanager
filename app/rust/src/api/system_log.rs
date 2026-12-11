//! The system log (Windows event log, systemd journal) of a time span, for
//! the log panel beside the charts.

use tm_core::system_log::{self, LogAccess, LogEntry, LogLevel, LogQuery};

/// How serious an entry is, most serious first.
pub enum SystemLogLevel {
    Critical,
    Error,
    Warning,
    Info,
}

/// What of the system log could be read.
pub enum SystemLogAccess {
    Full,
    /// Only the user's own entries (Linux: not in `systemd-journal`/`adm`).
    UserOnly,
    Unavailable,
}

/// One entry, as sent to Dart.
pub struct SystemLogEntry {
    pub timestamp_ms: i64,
    pub level: SystemLogLevel,
    pub source: String,
    pub event_id: Option<u32>,
    pub channel: String,
    pub message: String,
}

/// The entries of a span, newest first.
pub struct SystemLogResult {
    pub entries: Vec<SystemLogEntry>,
    /// More entries matched than asked for; the oldest were left out.
    pub truncated: bool,
    pub access: SystemLogAccess,
}

fn level_to(level: SystemLogLevel) -> LogLevel {
    match level {
        SystemLogLevel::Critical => LogLevel::Critical,
        SystemLogLevel::Error => LogLevel::Error,
        SystemLogLevel::Warning => LogLevel::Warning,
        SystemLogLevel::Info => LogLevel::Info,
    }
}

fn level_of(level: LogLevel) -> SystemLogLevel {
    match level {
        LogLevel::Critical => SystemLogLevel::Critical,
        LogLevel::Error => SystemLogLevel::Error,
        LogLevel::Warning => SystemLogLevel::Warning,
        LogLevel::Info => SystemLogLevel::Info,
    }
}

impl From<LogEntry> for SystemLogEntry {
    fn from(e: LogEntry) -> Self {
        Self {
            timestamp_ms: i64::try_from(e.timestamp_ms).unwrap_or(i64::MAX),
            level: level_of(e.level),
            source: e.source,
            event_id: e.event_id,
            channel: e.channel,
            message: e.message,
        }
    }
}

/// The system log's entries between `from_ms` and `to_ms` of at least
/// `min_level`, the newest `limit` of them. Runs on a worker thread.
pub fn read_system_log(
    from_ms: i64,
    to_ms: i64,
    min_level: SystemLogLevel,
    limit: u32,
) -> SystemLogResult {
    let result = system_log::read(LogQuery {
        from_ms: u64::try_from(from_ms).unwrap_or(0),
        to_ms: u64::try_from(to_ms).unwrap_or(0),
        min_level: level_to(min_level),
        limit: limit as usize,
    });
    SystemLogResult {
        entries: result.entries.into_iter().map(Into::into).collect(),
        truncated: result.truncated,
        access: match result.access {
            LogAccess::Full => SystemLogAccess::Full,
            LogAccess::UserOnly => SystemLogAccess::UserOnly,
            LogAccess::Unavailable => SystemLogAccess::Unavailable,
        },
    }
}
