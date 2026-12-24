//! Export of the process list and the history as CSV or JSON.
//!
//! The data belongs to the user: every export is a plain table in an open
//! format, with the unit in each column name. The columns are documented in
//! `docs/EXPORT.md`; the JSON files carry the same descriptions.
//!
//! - **CSV** (RFC 4180): UTF-8, comma-separated, a header row, CRLF line
//!   ends, `.` as the decimal separator, empty cells for unknown values.
//! - **JSON**: one object with `format`, `version`, `kind`, the export time,
//!   the time range (history), `columns` (name and description) and `rows`
//!   (one object per row, keyed by column name, `null` for unknown values).

use std::io::{self, Write};

use crate::history_store::{HistoryPoint, ProcessesAt};
use crate::ProcessSnapshot;

/// The file format of an export.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportFormat {
    Csv,
    Json,
}

impl ExportFormat {
    /// The usual file extension, without the dot.
    pub fn extension(self) -> &'static str {
        match self {
            Self::Csv => "csv",
            Self::Json => "json",
        }
    }
}

/// One cell of an exported table.
#[derive(Debug, Clone, PartialEq)]
pub enum Value {
    Int(i64),
    /// Written with at most [`DECIMALS`] decimals, trailing zeros dropped.
    Float(f64),
    Text(String),
    Bool(bool),
    /// Unknown or not available.
    Null,
}

/// Decimals kept for fractional values (percentages).
pub const DECIMALS: usize = 2;

impl From<u64> for Value {
    fn from(v: u64) -> Self {
        Self::Int(i64::try_from(v).unwrap_or(i64::MAX))
    }
}

impl From<u32> for Value {
    fn from(v: u32) -> Self {
        Self::Int(v.into())
    }
}

impl From<f32> for Value {
    fn from(v: f32) -> Self {
        Self::Float(v.into())
    }
}

impl From<&str> for Value {
    fn from(v: &str) -> Self {
        Self::Text(v.into())
    }
}

impl<T: Into<Value>> From<Option<T>> for Value {
    fn from(v: Option<T>) -> Self {
        v.map_or(Self::Null, Into::into)
    }
}

/// A column: its name (with the unit) and what it means.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Column {
    pub name: &'static str,
    pub description: &'static str,
}

const fn col(name: &'static str, description: &'static str) -> Column {
    Column { name, description }
}

/// What an export contains.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportKind {
    /// The process list at one moment.
    Processes,
    /// System totals over a time range.
    SystemHistory,
    /// The stored processes over a time range.
    ProcessHistory,
}

impl ExportKind {
    /// Stable name, used in the JSON `kind` field.
    pub fn name(self) -> &'static str {
        match self {
            Self::Processes => "processes",
            Self::SystemHistory => "system_history",
            Self::ProcessHistory => "process_history",
        }
    }

    /// The columns of this kind of export.
    pub fn columns(self) -> &'static [Column] {
        match self {
            Self::Processes => PROCESS_COLUMNS,
            Self::SystemHistory => SYSTEM_HISTORY_COLUMNS,
            Self::ProcessHistory => PROCESS_HISTORY_COLUMNS,
        }
    }
}

/// Columns of the process list (see `docs/EXPORT.md`).
pub const PROCESS_COLUMNS: &[Column] = &[
    col("pid", "Process ID"),
    col("parent_pid", "Process ID of the parent process; empty if none"),
    col("name", "Process name"),
    col(
        "cpu_percent",
        "Share of the whole machine's CPU capacity, 0-100 (not percent of one core)",
    ),
    col(
        "memory_bytes",
        "Memory in RAM (working set on Windows, resident memory on Linux), in bytes",
    ),
    col("disk_read_bytes_per_sec", "Bytes read per second"),
    col("disk_write_bytes_per_sec", "Bytes written per second"),
    col(
        "gpu_percent",
        "GPU usage, 0-100; empty where the system doesn't report it per process",
    ),
    col(
        "not_in_ram_bytes",
        "Memory not in RAM: in swap (Linux), or private memory outside the working set (Windows, an upper bound); empty if unknown",
    ),
    col("started_utc", "When the process started, ISO 8601 in UTC"),
    col("executable", "Full path of the program file; empty if it can't be read"),
];

/// Columns of the system history (see `docs/EXPORT.md`).
pub const SYSTEM_HISTORY_COLUMNS: &[Column] = &[
    col("time_utc", "Start of the span, ISO 8601 in UTC"),
    col(
        "timestamp_ms",
        "Start of the span, milliseconds since 1970-01-01 UTC",
    ),
    col(
        "cpu_avg_percent",
        "Average CPU usage of the whole machine, 0-100",
    ),
    col("cpu_max_percent", "Highest CPU usage in the span, 0-100"),
    col("memory_used_avg_bytes", "Average memory in use, in bytes"),
    col(
        "memory_used_max_bytes",
        "Most memory in use in the span, in bytes",
    ),
    col("memory_total_bytes", "Installed memory, in bytes"),
    col(
        "swap_used_max_bytes",
        "Most swap / page file in use in the span, in bytes",
    ),
    col(
        "page_out_avg_bytes_per_sec",
        "Average rate at which memory was written to swap / the page file",
    ),
    col(
        "page_out_max_bytes_per_sec",
        "Highest paging-out rate in the span",
    ),
    col(
        "disk_active_avg_percent",
        "Average active time of the busiest drive, 0-100",
    ),
    col(
        "disk_active_max_percent",
        "Highest active time of a drive, 0-100",
    ),
    col(
        "disk_avg_bytes_per_sec",
        "Average read + write rate over all drives",
    ),
    col(
        "disk_max_bytes_per_sec",
        "Highest read + write rate over all drives",
    ),
    col(
        "network_avg_bytes_per_sec",
        "Average received + sent rate over all physical network adapters",
    ),
    col(
        "network_max_bytes_per_sec",
        "Highest received + sent rate over all physical network adapters",
    ),
    col("gpu_avg_percent", "Average usage of the busiest GPU, 0-100"),
    col("gpu_max_percent", "Highest usage of the busiest GPU, 0-100"),
];

/// Columns of the process history (see `docs/EXPORT.md`).
pub const PROCESS_HISTORY_COLUMNS: &[Column] = &[
    col("time_utc", "The moment (or the minute), ISO 8601 in UTC"),
    col("timestamp_ms", "The moment, milliseconds since 1970-01-01 UTC"),
    col(
        "minute_summary",
        "true: a one-minute summary (average CPU and disk; highest memory, GPU and not-in-RAM); false: one moment",
    ),
    col("pid", "Process ID"),
    col("name", "Process name"),
    col("cpu_percent", "Share of the whole machine's CPU capacity, 0-100"),
    col("memory_bytes", "Memory in RAM, in bytes (Windows: private working set)"),
    col("disk_bytes_per_sec", "Bytes read + written per second"),
    col("gpu_percent", "GPU usage, 0-100; empty where not reported"),
    col("not_in_ram_bytes", "Memory not in RAM, in bytes; empty if unknown"),
];

/// A whole export: what it is, when it was made, the range it covers and
/// its rows (one value per column of the kind, in order).
#[derive(Debug, Clone, PartialEq)]
pub struct Table {
    pub kind: ExportKind,
    pub exported_at_ms: u64,
    /// The time range of a history export.
    pub range_ms: Option<(u64, u64)>,
    pub rows: Vec<Vec<Value>>,
}

impl Table {
    /// The process list `processes`, taken at `exported_at_ms`, in the given
    /// order.
    pub fn processes(exported_at_ms: u64, processes: &[ProcessSnapshot]) -> Self {
        let rows = processes
            .iter()
            .map(|p| {
                vec![
                    p.pid.into(),
                    p.parent_pid.into(),
                    p.name.as_str().into(),
                    p.cpu_percent.into(),
                    p.memory_bytes.into(),
                    p.disk_read_bytes_per_sec.into(),
                    p.disk_write_bytes_per_sec.into(),
                    p.gpu_percent.into(),
                    p.swap_bytes.into(),
                    if p.start_time_s == 0 {
                        Value::Null
                    } else {
                        Value::Text(iso_utc(p.start_time_s.saturating_mul(1000)))
                    },
                    p.exe_path.as_deref().into(),
                ]
            })
            .collect();
        Self {
            kind: ExportKind::Processes,
            exported_at_ms,
            range_ms: None,
            rows,
        }
    }

    /// System totals between `from_ms` and `to_ms`.
    pub fn system_history(
        exported_at_ms: u64,
        (from_ms, to_ms): (u64, u64),
        points: &[HistoryPoint],
    ) -> Self {
        let rows = points
            .iter()
            .map(|p| {
                vec![
                    Value::Text(iso_utc(p.timestamp_ms)),
                    p.timestamp_ms.into(),
                    p.cpu_avg.into(),
                    p.cpu_max.into(),
                    p.memory_used_avg.into(),
                    p.memory_used_max.into(),
                    p.memory_total.into(),
                    p.swap_used_max.into(),
                    p.page_out_avg.into(),
                    p.page_out_max.into(),
                    p.disk_active_avg.into(),
                    p.disk_active_max.into(),
                    p.disk_avg.into(),
                    p.disk_max.into(),
                    p.net_avg.into(),
                    p.net_max.into(),
                    p.gpu_avg.into(),
                    p.gpu_max.into(),
                ]
            })
            .collect();
        Self {
            kind: ExportKind::SystemHistory,
            exported_at_ms,
            range_ms: Some((from_ms, to_ms)),
            rows,
        }
    }

    /// The stored processes between `from_ms` and `to_ms`, one row per
    /// process and moment.
    pub fn process_history(
        exported_at_ms: u64,
        (from_ms, to_ms): (u64, u64),
        moments: &[ProcessesAt],
    ) -> Self {
        let rows = moments
            .iter()
            .flat_map(|m| {
                m.processes.iter().map(move |p| {
                    vec![
                        Value::Text(iso_utc(m.timestamp_ms)),
                        m.timestamp_ms.into(),
                        Value::Bool(m.minute),
                        p.pid.into(),
                        p.name.as_str().into(),
                        p.cpu.into(),
                        p.memory.into(),
                        p.disk.into(),
                        p.gpu.into(),
                        p.swap.into(),
                    ]
                })
            })
            .collect();
        Self {
            kind: ExportKind::ProcessHistory,
            exported_at_ms,
            range_ms: Some((from_ms, to_ms)),
            rows,
        }
    }

    /// Writes the table in `format`.
    pub fn write(&self, format: ExportFormat, out: &mut impl Write) -> io::Result<()> {
        match format {
            ExportFormat::Csv => self.write_csv(out),
            ExportFormat::Json => self.write_json(out),
        }
    }

    fn write_csv(&self, out: &mut impl Write) -> io::Result<()> {
        let columns = self.kind.columns();
        let header: Vec<String> = columns.iter().map(|c| csv_field(c.name)).collect();
        write!(out, "{}\r\n", header.join(","))?;
        for row in &self.rows {
            let cells: Vec<String> = row
                .iter()
                .map(|v| match v {
                    Value::Text(s) => csv_field(s),
                    other => plain(other),
                })
                .collect();
            write!(out, "{}\r\n", cells.join(","))?;
        }
        Ok(())
    }

    fn write_json(&self, out: &mut impl Write) -> io::Result<()> {
        let columns = self.kind.columns();
        writeln!(out, "{{")?;
        writeln!(out, "  \"format\": \"glasstask-export\",")?;
        writeln!(out, "  \"version\": 1,")?;
        writeln!(out, "  \"kind\": {},", json_string(self.kind.name()))?;
        writeln!(
            out,
            "  \"exported_at_utc\": {},",
            json_string(&iso_utc(self.exported_at_ms))
        )?;
        if let Some((from, to)) = self.range_ms {
            writeln!(
                out,
                "  \"from_utc\": {}, \"to_utc\": {},",
                json_string(&iso_utc(from)),
                json_string(&iso_utc(to))
            )?;
            writeln!(out, "  \"from_ms\": {from}, \"to_ms\": {to},")?;
        }
        writeln!(out, "  \"columns\": [")?;
        for (i, c) in columns.iter().enumerate() {
            let comma = if i + 1 < columns.len() { "," } else { "" };
            writeln!(
                out,
                "    {{\"name\": {}, \"description\": {}}}{comma}",
                json_string(c.name),
                json_string(c.description)
            )?;
        }
        writeln!(out, "  ],")?;
        write!(out, "  \"rows\": [")?;
        for (i, row) in self.rows.iter().enumerate() {
            let fields: Vec<String> = columns
                .iter()
                .zip(row)
                .map(|(c, v)| {
                    let value = match v {
                        Value::Text(s) => json_string(s),
                        Value::Null => "null".into(),
                        other => plain(other),
                    };
                    format!("{}: {value}", json_string(c.name))
                })
                .collect();
            let comma = if i + 1 < self.rows.len() { "," } else { "" };
            write!(out, "\n    {{{}}}{comma}", fields.join(", "))?;
        }
        if !self.rows.is_empty() {
            write!(out, "\n  ")?;
        }
        writeln!(out, "]")?;
        writeln!(out, "}}")
    }
}

/// A number, boolean or nothing as text (CSV and JSON alike).
fn plain(v: &Value) -> String {
    match v {
        Value::Int(i) => i.to_string(),
        Value::Float(f) if f.is_finite() => {
            let s = format!("{f:.DECIMALS$}");
            let s = s.trim_end_matches('0').trim_end_matches('.');
            if s == "-0" {
                "0".into()
            } else {
                s.into()
            }
        }
        Value::Float(_) | Value::Null => String::new(),
        Value::Bool(b) => b.to_string(),
        Value::Text(s) => s.clone(),
    }
}

/// A CSV field, quoted where needed (RFC 4180). Text starting with `=`,
/// `+`, `-`, `@`, a tab or a carriage return gets a leading `'`, so a
/// spreadsheet shows it as text instead of evaluating it (OWASP: CSV
/// injection; quotes alone don't help, they are gone after the import).
fn csv_field(s: &str) -> String {
    let s: std::borrow::Cow<str> = if s.starts_with(['=', '+', '-', '@', '\t', '\r']) {
        format!("'{s}").into()
    } else {
        s.into()
    };
    let needs_quotes = s.chars().any(|c| matches!(c, ',' | '"' | '\r' | '\n'))
        || s.starts_with(' ')
        || s.ends_with(' ');
    if needs_quotes {
        format!("\"{}\"", s.replace('"', "\"\""))
    } else {
        s.to_string()
    }
}

/// A JSON string literal.
fn json_string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// `ms` since the Unix epoch as ISO 8601 in UTC, to the second:
/// `2026-12-10T14:32:05Z`.
pub fn iso_utc(ms: u64) -> String {
    let secs = ms / 1000;
    let days = i64::try_from(secs / 86_400).unwrap_or(i64::MAX);
    let rem = secs % 86_400;
    let (y, m, d) = civil_from_days(days);
    format!(
        "{y:04}-{m:02}-{d:02}T{:02}:{:02}:{:02}Z",
        rem / 3600,
        rem % 3600 / 60,
        rem % 60
    )
}

/// Year, month and day of a day count since 1970-01-01 (Howard Hinnant's
/// `civil_from_days`).
fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    let y = yoe + era * 400 + i64::from(m <= 2);
    (y, m, d)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::history_store::StoredProcess;

    fn snapshot(pid: u32, name: &str) -> ProcessSnapshot {
        ProcessSnapshot {
            pid,
            parent_pid: Some(1),
            name: name.into(),
            exe_path: Some(format!("/usr/bin/{name}")),
            cpu_percent: 12.345,
            memory_bytes: 1 << 20,
            disk_read_bytes_per_sec: 10,
            disk_write_bytes_per_sec: 0,
            gpu_percent: None,
            start_time_s: 1_765_000_000,
            swap_bytes: Some(4096),
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        }
    }

    fn written(table: &Table, format: ExportFormat) -> String {
        let mut out = Vec::new();
        table.write(format, &mut out).unwrap();
        String::from_utf8(out).unwrap()
    }

    #[test]
    fn every_row_has_a_value_per_column() {
        let point = HistoryPoint {
            timestamp_ms: 0,
            cpu_avg: 1.0,
            cpu_max: 2.0,
            memory_used_avg: 3,
            memory_used_max: 4,
            memory_total: 5,
            swap_used_max: 6,
            page_out_avg: None,
            page_out_max: None,
            disk_active_avg: None,
            disk_active_max: None,
            disk_avg: None,
            disk_max: None,
            net_avg: None,
            net_max: None,
            gpu_avg: None,
            gpu_max: None,
        };
        let moments = [ProcessesAt {
            timestamp_ms: 0,
            minute: false,
            processes: vec![StoredProcess {
                pid: 1,
                name: "a".into(),
                cpu: 1.0,
                memory: 2,
                disk: 3,
                gpu: None,
                swap: None,
                net_rx: None,
                net_tx: None,
            }],
        }];
        let tables = [
            Table::processes(0, &[snapshot(1, "a")]),
            Table::system_history(0, (0, 1), &[point]),
            Table::process_history(0, (0, 1), &moments),
        ];
        for t in tables {
            assert_eq!(t.rows.len(), 1);
            assert_eq!(t.rows[0].len(), t.kind.columns().len(), "{:?}", t.kind);
        }
    }

    #[test]
    fn csv_has_a_header_and_quotes_where_needed() {
        let mut odd = snapshot(7, "say \"hi\", then go");
        odd.exe_path = None;
        odd.gpu_percent = Some(3.5);
        let table = Table::processes(0, &[snapshot(42, "bash"), odd]);
        let csv = written(&table, ExportFormat::Csv);
        let lines: Vec<&str> = csv.split("\r\n").collect();
        assert_eq!(
            lines[0],
            "pid,parent_pid,name,cpu_percent,memory_bytes,disk_read_bytes_per_sec,\
             disk_write_bytes_per_sec,gpu_percent,not_in_ram_bytes,started_utc,executable"
        );
        assert_eq!(
            lines[1],
            "42,1,bash,12.35,1048576,10,0,,4096,2025-12-06T05:46:40Z,/usr/bin/bash"
        );
        assert_eq!(
            lines[2],
            "7,1,\"say \"\"hi\"\", then go\",12.35,1048576,10,0,3.5,4096,2025-12-06T05:46:40Z,"
        );
        // Ends with a line break, nothing after it.
        assert_eq!(lines.len(), 4);
        assert_eq!(lines[3], "");
    }

    #[test]
    fn csv_keeps_formulas_from_being_evaluated() {
        // Quotes are CSV syntax and gone after the import: a spreadsheet
        // still evaluates a quoted "=…". A leading ' makes it text (OWASP,
        // CSV injection); a process can give itself any name.
        assert_eq!(csv_field("=cmd|' /C calc'!A0"), "'=cmd|' /C calc'!A0");
        assert_eq!(csv_field("=HYPERLINK(\"x\")"), "\"'=HYPERLINK(\"\"x\"\")\"");
        assert_eq!(csv_field("-x"), "'-x");
        assert_eq!(csv_field("+1"), "'+1");
        assert_eq!(csv_field("@SUM(A1)"), "'@SUM(A1)");
        assert_eq!(csv_field("\tx"), "'\tx");
        assert_eq!(csv_field("\rx"), "\"'\rx\"");
        assert_eq!(csv_field("plain"), "plain");
        assert_eq!(csv_field("a-b"), "a-b");
    }

    #[test]
    fn json_is_self_describing() {
        let mut odd = snapshot(7, "tab\there \\ \"quoted\"\u{1}");
        odd.exe_path = None;
        let table = Table::processes(1_765_000_000_000, &[odd]);
        let json = written(&table, ExportFormat::Json);
        assert!(json.contains("\"format\": \"glasstask-export\""));
        assert!(json.contains("\"kind\": \"processes\""));
        assert!(json.contains("\"exported_at_utc\": \"2025-12-06T05:46:40Z\""));
        assert!(json.contains("{\"name\": \"pid\", \"description\": \"Process ID\"}"));
        assert!(json.contains(
            "\"name\": \"tab\\there \\\\ \\\"quoted\\\"\\u0001\", \"cpu_percent\": 12.35"
        ));
        assert!(json.contains("\"gpu_percent\": null"));
        assert!(json.contains("\"executable\": null"));
        assert!(!json.contains("from_ms"));
    }

    #[test]
    fn json_of_an_empty_history_names_its_range() {
        let table = Table::system_history(0, (60_000, 120_000), &[]);
        let json = written(&table, ExportFormat::Json);
        assert!(json.contains("\"from_utc\": \"1970-01-01T00:01:00Z\""));
        assert!(json.contains("\"from_ms\": 60000, \"to_ms\": 120000,"));
        assert!(json.contains("\"rows\": []"));
    }

    #[test]
    fn numbers_are_short_and_locale_independent() {
        assert_eq!(plain(&Value::Float(12.0)), "12");
        assert_eq!(plain(&Value::Float(0.5)), "0.5");
        assert_eq!(plain(&Value::Float(99.999)), "100");
        assert_eq!(plain(&Value::Float(-0.001)), "0");
        assert_eq!(plain(&Value::Float(f64::NAN)), "");
        assert_eq!(plain(&Value::Int(-3)), "-3");
        assert_eq!(plain(&Value::Bool(true)), "true");
    }

    #[test]
    fn process_history_has_one_row_per_process_and_moment() {
        let p = |pid: u32| StoredProcess {
            pid,
            name: format!("p{pid}"),
            cpu: 1.0,
            memory: 2,
            disk: 3,
            gpu: Some(0.25),
            swap: None,
            net_rx: None,
            net_tx: None,
        };
        let moments = [
            ProcessesAt {
                timestamp_ms: 60_000,
                minute: true,
                processes: vec![p(1), p(2)],
            },
            ProcessesAt {
                timestamp_ms: 61_000,
                minute: false,
                processes: vec![p(3)],
            },
        ];
        let csv = written(
            &Table::process_history(0, (0, 120_000), &moments),
            ExportFormat::Csv,
        );
        let lines: Vec<&str> = csv.lines().collect();
        assert_eq!(lines.len(), 4);
        assert_eq!(lines[1], "1970-01-01T00:01:00Z,60000,true,1,p1,1,2,3,0.25,");
        assert_eq!(
            lines[3],
            "1970-01-01T00:01:01Z,61000,false,3,p3,1,2,3,0.25,"
        );
    }

    #[test]
    fn iso_dates_cover_leap_years() {
        assert_eq!(iso_utc(0), "1970-01-01T00:00:00Z");
        assert_eq!(iso_utc(951_782_400_000), "2000-02-29T00:00:00Z");
        assert_eq!(iso_utc(1_796_913_125_999), "2026-12-10T14:32:05Z");
    }
}
