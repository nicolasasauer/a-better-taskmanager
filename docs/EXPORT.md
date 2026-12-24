# Export

GlassTask exports your data as **CSV** or **JSON** – always, without Pro (see the business model principles in
[CONCEPT.md](CONCEPT.md), section 6.2: *the data belongs to the user*). Open the export with the download button in
the process list.

Three tables can be exported:

| Content | What it is | Default file name |
|---|---|---|
| **Process list (now)** | Every running process at the moment of the export, in the list's sort order. Optionally only the processes the current search shows. | `glasstask-processes-2026-12-10_1432.csv` |
| **System history** | System totals over a time range (last 15 minutes … 7 days, or everything recorded): CPU, memory, swap, paging, disk, network, GPU – each as the average and the peak of a span. | `glasstask-system-history-2026-12-10_1332-1432.csv` |
| **Process history** | The processes stored for every recorded moment of a time range. | `glasstask-process-history-2026-12-03_1432-2026-12-10_1432.json` |

File names use local time; the times *inside* the files are UTC.

## Formats

- **CSV** ([RFC 4180](https://www.rfc-editor.org/rfc/rfc4180)): UTF-8, comma-separated, one header row, CRLF line
  ends, `.` as the decimal separator (whatever the language of the app), empty cells for unknown values. Text that
  contains a comma, a quote or a line break is quoted; text starting with `=`, `+`, `-` or `@` is quoted as well.
  Every column name carries its unit (`memory_bytes`, `cpu_percent`, `disk_read_bytes_per_sec`).
  Spreadsheets set to a German locale may expect `;` – use the import dialog ("Text/CSV", delimiter: comma).
- **JSON**: one object:

  ```json
  {
    "format": "glasstask-export",
    "version": 1,
    "kind": "system_history",
    "exported_at_utc": "2026-12-10T14:32:05Z",
    "from_utc": "2026-12-10T13:32:05Z", "to_utc": "2026-12-10T14:32:05Z",
    "from_ms": 1796909525000, "to_ms": 1796913125000,
    "columns": [{"name": "time_utc", "description": "Start of the span, ISO 8601 in UTC"}, …],
    "rows": [{"time_utc": "2026-12-10T13:32:05Z", "timestamp_ms": 1796909525000, "cpu_avg_percent": 12.5, …}, …]
  }
  ```

  `kind` is `processes`, `system_history` or `process_history`; the range fields exist for the histories only.
  Files written before the rename to GlassTask say `afterlag-export`; the layout is the same.
  Unknown values are `null`. `columns` repeats the descriptions below, so a file explains itself.

Fractions (percentages) have at most two decimals; byte counts and rates are whole numbers.

## Columns

### Process list (`processes`)

| Column | Meaning |
|---|---|
| `pid` | Process ID |
| `parent_pid` | Process ID of the parent process; empty if none |
| `name` | Process name |
| `cpu_percent` | Share of the **whole machine's** CPU capacity, 0–100 (not percent of one core, unlike `top`) |
| `memory_bytes` | Memory in RAM: the private working set on Windows (as Task Manager shows it; shared pages are not counted), the resident memory on Linux |
| `disk_read_bytes_per_sec` | Bytes read per second (on Windows all I/O of the process: files, network, devices) |
| `disk_write_bytes_per_sec` | Bytes written per second (same caveat) |
| `gpu_percent` | GPU usage, 0–100; empty where the system doesn't report it per process |
| `not_in_ram_bytes` | Memory not in RAM: in swap (Linux, exact), or private memory outside the working set (Windows, an upper bound: paged out, compressed, or never touched); empty if unknown |
| `started_utc` | When the process started, ISO 8601 in UTC |
| `executable` | Full path of the program file; empty if it can't be read (other users' processes) |

### System history (`system_history`)

One row per span. Where the full-resolution history is still kept, a span is one second (longer ranges are split
into at most 86,400 spans); before that, the history only holds one-minute summaries, so spans are at least a
minute. Averages and peaks are over the samples of the span.

| Column | Meaning |
|---|---|
| `time_utc` | Start of the span, ISO 8601 in UTC |
| `timestamp_ms` | Start of the span, milliseconds since 1970-01-01 UTC |
| `cpu_avg_percent`, `cpu_max_percent` | CPU usage of the whole machine, 0–100 |
| `memory_used_avg_bytes`, `memory_used_max_bytes` | Memory in use |
| `memory_total_bytes` | Installed memory |
| `swap_used_max_bytes` | Most swap / page file in use |
| `page_out_avg_bytes_per_sec`, `page_out_max_bytes_per_sec` | Memory written to swap / the page file (the "swapping right now" signal) |
| `disk_active_avg_percent`, `disk_active_max_percent` | Active time of the busiest drive, 0–100 |
| `disk_avg_bytes_per_sec`, `disk_max_bytes_per_sec` | Read + write over all drives |
| `network_avg_bytes_per_sec`, `network_max_bytes_per_sec` | Received + sent over all physical network adapters (traffic through a virtual one, such as WSL's, passes a physical one too) |
| `gpu_avg_percent`, `gpu_max_percent` | Usage of the busiest GPU, 0–100 |

Values the computer doesn't provide (e.g. paging on some systems, GPU without a supported driver) are empty.

### Process history (`process_history`)

One row per process and recorded moment. To keep the history small, GlassTask stores only the **busiest processes**
of each moment (the top ones by CPU, memory, disk, GPU and memory not in RAM), not every process.

| Column | Meaning |
|---|---|
| `time_utc` | The moment (or the start of the minute), ISO 8601 in UTC |
| `timestamp_ms` | The same, milliseconds since 1970-01-01 UTC |
| `minute_summary` | `true`: a one-minute summary from the downsampled history (average CPU and disk; highest memory, GPU and not-in-RAM); `false`: one moment |
| `pid` | Process ID |
| `name` | Process name |
| `cpu_percent` | Share of the whole machine's CPU capacity, 0–100 |
| `memory_bytes` | Memory in RAM |
| `disk_bytes_per_sec` | Bytes read + written per second |
| `gpu_percent` | GPU usage, 0–100; empty where not reported |
| `not_in_ram_bytes` | Memory not in RAM; empty if unknown |

With the background service installed, the history it recorded while the app was closed is included.

## Chart data

Every chart on the overview has a download button at the right of its title. It saves what the chart shows for the
span in view – the selected time range, or the part zoomed into or paused at – as a `chart` table:

- one row per moment any line of the chart has a value at, oldest first;
- `time_utc` (ISO 8601 in UTC, with milliseconds where samples come several times a second) and `timestamp_ms`;
- then one column per line, the unit in its name: the chart's total (`cpu_percent`, `disk_bytes_per_sec`, …), each
  device of a chart with a line per device (`drive_active_percent [C:]`, `adapter_received_bytes_per_sec [Ethernet]`,
  `gpu_engine_percent [<GPU> compute]`, `temperature_celsius [k10temp]`, …) and each app of a stacked chart
  (`app_cpu_percent [chrome]`, `app_memory_bytes [Code]`, … and `[other apps]` for the rest).

A cell is empty where that line has no value at that moment: process lists come about once a second, the system
totals several times a second. In a stored span (1 h, 24 h, 7 days) each line has an average and a peak column
(`cpu_avg_percent`, `cpu_max_percent`), read again from the history at full resolution rather than the chart's
roughly one point per pixel. The JSON file says which chart in `"chart"`. Default file name:
`glasstask-chart-disk-active-2026-12-10_1427-1432.csv`.

## Everything stored

*Settings → History → Export all stored data…* writes everything the history holds, from the oldest recorded moment
until now, into a folder: the system history and the process history (as above, range "everything recorded"), and two
more tables.

### Device history (`device_history`)

One row per device and span, oldest first.

| Column | Meaning |
|---|---|
| `time_utc`, `timestamp_ms` | Start of the span |
| `kind` | `drive_active`, `network` (older history: received + sent), `network_received`, `network_sent`, `gpu_engine`, `temperature`, `fan`, `cpu_clock`, `battery_charge` or `battery_power` |
| `device` | The drive, adapter, GPU and engine, sensor chip, fan or battery |
| `label` | A drive's model or a GPU's name; empty if unknown |
| `avg`, `max` | Average and highest value in the span, in `unit` |
| `unit` | `percent`, `bytes_per_sec`, `celsius`, `rpm`, `mhz` or `watts` |

### Events (`events`)

One row per event of the timeline: `time_utc`, `timestamp_ms`, `kind` (e.g. `cpuSpike`, `diskBusy`, `swapGrew`,
`bigFile`), `process`, `pid`, `percent` (CPU of a spike, active time of a busy drive), `drive`, `bytes` (swap growth,
file or folder size), `process_bytes` (the process's share of a swap growth) and `path`.

## Implementation

The tables and both formats are written by the Rust core (`crates/tm-core/src/export.rs`, with unit tests); the
column descriptions above and in the JSON `columns` come from the same place. The Flutter side
(`app/lib/src/ui/export_dialog.dart`) only asks what to export and where to save it.

The chart tables, the device history and the events are written by the app (`app/lib/src/model/table_export.dart`)
in exactly the core's layout: same CSV rules, same JSON fields, same number format.
