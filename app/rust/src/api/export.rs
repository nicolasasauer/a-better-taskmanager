//! Export of the process list and the history as CSV or JSON (see
//! `tm_core::export` and `docs/EXPORT.md`). Always available: the data
//! belongs to the user.

use std::fs::File;
use std::io::{BufWriter, Write};

use tm_core::export::{ExportFormat, Table};
use tm_core::ProcessSnapshot;

use super::monitor::ProcessSample;

/// The file format of an export (mirrors `tm_core::export::ExportFormat`).
pub enum ExportFileFormat {
    Csv,
    Json,
}

impl From<ExportFileFormat> for ExportFormat {
    fn from(f: ExportFileFormat) -> Self {
        match f {
            ExportFileFormat::Csv => Self::Csv,
            ExportFileFormat::Json => Self::Json,
        }
    }
}

/// What a history export contains.
pub enum HistoryExport {
    /// System totals (CPU, memory, swap, paging, disk, network, GPU).
    System,
    /// The stored processes of each moment.
    Processes,
}

/// History spans exported at most: one per second over a day, coarser
/// beyond that.
const MAX_POINTS: u64 = 86_400;

/// Writes `processes` (in the given order) to `path`; returns the number of
/// rows.
pub fn export_processes(
    path: String,
    format: ExportFileFormat,
    processes: Vec<ProcessSample>,
) -> anyhow::Result<u32> {
    let snapshots: Vec<ProcessSnapshot> = processes.into_iter().map(snapshot_of).collect();
    write(&path, format, &Table::processes(now_ms(), &snapshots))
}

/// Writes the history between `from_ms` and `to_ms` to `path`; returns the
/// number of rows.
pub fn export_history(
    path: String,
    format: ExportFileFormat,
    what: HistoryExport,
    from_ms: i64,
    to_ms: i64,
) -> anyhow::Result<u32> {
    let from = u64::try_from(from_ms).unwrap_or(0);
    let to = u64::try_from(to_ms).unwrap_or(0).max(from);
    let table = match what {
        HistoryExport::System => {
            // One span per stored sample where possible (at least a second).
            let spans = ((to - from) / 1000).clamp(1, MAX_POINTS) as u32;
            let points = super::history::stored_points(from, to, spans)?;
            Table::system_history(now_ms(), (from, to), &points)
        }
        HistoryExport::Processes => {
            let moments = super::history::stored_processes_between(from, to)?;
            Table::process_history(now_ms(), (from, to), &moments)
        }
    };
    write(&path, format, &table)
}

fn write(path: &str, format: ExportFileFormat, table: &Table) -> anyhow::Result<u32> {
    let mut out = BufWriter::new(File::create(path)?);
    table.write(format.into(), &mut out)?;
    out.flush()?;
    Ok(u32::try_from(table.rows.len()).unwrap_or(u32::MAX))
}

fn snapshot_of(p: ProcessSample) -> ProcessSnapshot {
    let u = |v: i64| u64::try_from(v).unwrap_or(0);
    ProcessSnapshot {
        pid: p.pid,
        parent_pid: p.parent_pid,
        name: p.name,
        exe_path: p.exe_path,
        cpu_percent: p.cpu_percent,
        memory_bytes: u(p.memory_bytes),
        disk_read_bytes_per_sec: u(p.disk_read_bytes_per_sec),
        disk_write_bytes_per_sec: u(p.disk_write_bytes_per_sec),
        gpu_percent: p.gpu_percent,
        start_time_s: u(p.start_time_s),
        swap_bytes: p.swap_bytes.map(u),
        net_received_bytes_per_sec: p.net_received_bytes_per_sec.map(u),
        net_sent_bytes_per_sec: p.net_sent_bytes_per_sec.map(u),
    }
}

fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(pid: u32, name: &str) -> ProcessSample {
        ProcessSample {
            pid,
            parent_pid: None,
            name: name.into(),
            exe_path: None,
            cpu_percent: 1.5,
            memory_bytes: 2048,
            disk_read_bytes_per_sec: 0,
            disk_write_bytes_per_sec: -1, // never negative in practice
            gpu_percent: None,
            start_time_s: 0,
            swap_bytes: None,
            net_received_bytes_per_sec: None,
            net_sent_bytes_per_sec: None,
        }
    }

    #[test]
    fn writes_the_process_list_to_a_file() {
        let path =
            std::env::temp_dir().join(format!("glasstask-export-{}.csv", std::process::id()));
        let path_text = path.to_string_lossy().into_owned();
        let rows = export_processes(
            path_text.clone(),
            ExportFileFormat::Csv,
            vec![sample(2, "b"), sample(1, "a")],
        )
        .unwrap();
        assert_eq!(rows, 2);
        let csv = std::fs::read_to_string(&path).unwrap();
        std::fs::remove_file(&path).unwrap();
        let lines: Vec<&str> = csv.lines().collect();
        assert!(lines[0].starts_with("pid,parent_pid,name,"));
        // In the order given; unknown values empty.
        assert_eq!(lines[1], "2,,b,1.5,2048,0,0,,,,");
        assert_eq!(lines[2], "1,,a,1.5,2048,0,0,,,,");
    }

    #[test]
    fn a_path_that_cannot_be_written_is_an_error() {
        let dir = std::env::temp_dir().to_string_lossy().into_owned();
        assert!(export_processes(dir, ExportFileFormat::Json, vec![]).is_err());
    }
}
