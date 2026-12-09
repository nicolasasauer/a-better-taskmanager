//! Recorded events as the `events` tool gives them: structured fields
//! instead of the stored detail text, duplicates removed, and runs of file
//! events in one folder folded into one entry.

use serde_json::{json, Map, Value};
use tm_core::history_store::StoredEvent;

/// Events this close together with the same content are one.
const SAME_MS: u64 = 10_000;

/// File events in one folder this close together are folded.
const RUN_MS: u64 = 10 * 60_000;

/// At least this many file events make a run worth folding.
const RUN_MIN: usize = 3;

/// What to give back.
pub struct Options {
    /// Only these kinds (snake case, e.g. `cpu_spike`); all when empty.
    pub kinds: Vec<String>,
    /// File events smaller than this are left out.
    pub min_size_bytes: u64,
    /// Fold runs of file events in one folder.
    pub group: bool,
}

/// The process writing the most at a moment, if any: (pid, name, bytes/s).
pub type BusiestDisk<'a> = &'a dyn Fn(u64) -> Option<(u32, String, u64)>;

pub fn snake(name: &str) -> String {
    let mut out = String::new();
    for (i, c) in name.chars().enumerate() {
        if c.is_ascii_uppercase() {
            if i > 0 {
                out.push('_');
            }
            out.push(c.to_ascii_lowercase());
        } else {
            out.push(c);
        }
    }
    out
}

fn mib(bytes: u64) -> f64 {
    (bytes as f64 / (1u64 << 20) as f64 * 10.0).round() / 10.0
}

fn is_file_kind(kind: &str) -> bool {
    kind == "bigFile" || kind == "cacheGrew"
}

/// `<bytes> <path>` of a file event.
fn file_of(e: &StoredEvent) -> Option<(u64, &str)> {
    let (bytes, path) = e.detail.as_deref()?.split_once(' ')?;
    Some((bytes.parse().ok()?, path))
}

/// The folder a path is in.
fn folder_of(path: &str) -> &str {
    match path.rfind(['/', '\\']) {
        Some(0) => &path[..1],
        Some(i) => &path[..i],
        None => "",
    }
}

/// A drive as Windows' disk counters name it (`0 C:` – disk 0, drive C:)
/// or as Linux does (`nvme0n1`).
fn drive_fields(m: &mut Map<String, Value>, name: &str) {
    match name.split_once(' ') {
        Some((index, drives)) if index.parse::<u32>().is_ok() => {
            m.insert("drive".into(), json!(drives));
            m.insert("disk_index".into(), json!(index.parse::<u32>().ok()));
        }
        _ => {
            m.insert("drive".into(), json!(name));
        }
    }
}

/// Newest first, as the tool lists them.
pub fn shape(
    mut list: Vec<StoredEvent>,
    options: &Options,
    now_ms: u64,
    iso: &dyn Fn(u64) -> String,
    busiest_disk: BusiestDisk,
) -> Vec<Value> {
    list.sort_by_key(|e| e.timestamp_ms);
    // The same event twice (the app and the background service both saw
    // it, or it was noted twice) is one.
    let mut unique: Vec<StoredEvent> = Vec::with_capacity(list.len());
    for e in list {
        let duplicate = unique
            .iter()
            .rev()
            .take_while(|u| e.timestamp_ms - u.timestamp_ms <= SAME_MS)
            .any(|u| {
                u.kind == e.kind && u.process == e.process && u.pid == e.pid && u.detail == e.detail
            });
        if !duplicate {
            unique.push(e);
        }
    }
    let wanted =
        |kind: &str| options.kinds.is_empty() || options.kinds.iter().any(|k| *k == snake(kind));
    let unique: Vec<StoredEvent> = unique
        .into_iter()
        .filter(|e| wanted(&e.kind))
        .filter(|e| {
            !is_file_kind(&e.kind) || file_of(e).is_some_and(|(b, _)| b >= options.min_size_bytes)
        })
        .collect();

    let writer = |m: &mut Map<String, Value>, at: u64| {
        if let Some((pid, name, rate)) = busiest_disk(at) {
            m.insert(
                "busiest_disk_process".into(),
                json!({"pid": pid, "name": name, "kib_per_s": rate / 1024}),
            );
        }
    };
    let base = |at: u64, kind: &str| {
        let mut m = Map::new();
        m.insert("time".into(), json!(iso(at)));
        m.insert(
            "seconds_ago".into(),
            json!(now_ms.saturating_sub(at) / 1000),
        );
        m.insert("kind".into(), json!(snake(kind)));
        m
    };

    let mut out: Vec<(u64, Value)> = Vec::new();
    let mut used = vec![false; unique.len()];
    for i in 0..unique.len() {
        if used[i] {
            continue;
        }
        let e = &unique[i];
        if options.group && is_file_kind(&e.kind) {
            let (_, path) = file_of(e).expect("filtered above");
            let folder = folder_of(path);
            // The run: same kind and folder, each within RUN_MS of the last.
            let mut run = vec![i];
            let mut last = e.timestamp_ms;
            for (j, f) in unique.iter().enumerate().skip(i + 1) {
                if f.timestamp_ms - last > RUN_MS {
                    break;
                }
                if !used[j]
                    && f.kind == e.kind
                    && file_of(f).is_some_and(|(_, p)| folder_of(p) == folder)
                {
                    run.push(j);
                    last = f.timestamp_ms;
                }
            }
            if run.len() >= RUN_MIN {
                for &j in &run {
                    used[j] = true;
                }
                let files: Vec<(u64, &str)> =
                    run.iter().filter_map(|&j| file_of(&unique[j])).collect();
                let mut largest = files.clone();
                largest.sort_by_key(|f| std::cmp::Reverse(f.0));
                let mut m = base(
                    e.timestamp_ms,
                    if e.kind == "bigFile" {
                        "bigFiles"
                    } else {
                        "cachesGrew"
                    },
                );
                m.insert("folder".into(), json!(folder));
                m.insert("count".into(), json!(files.len()));
                m.insert(
                    "total_mib".into(),
                    json!(mib(files.iter().map(|f| f.0).sum())),
                );
                m.insert("until".into(), json!(iso(last)));
                m.insert(
                    "largest".into(),
                    json!(largest
                        .iter()
                        .take(3)
                        .map(|(b, p)| json!({"path": p, "size_mib": mib(*b)}))
                        .collect::<Vec<_>>()),
                );
                writer(&mut m, e.timestamp_ms);
                out.push((e.timestamp_ms, Value::Object(m)));
                continue;
            }
        }
        used[i] = true;
        let mut m = base(e.timestamp_ms, &e.kind);
        if let Some(p) = &e.process {
            m.insert("process".into(), json!(p));
        }
        if let Some(pid) = e.pid {
            m.insert("pid".into(), json!(pid));
        }
        match e.kind.as_str() {
            "cpuSpike" => {
                if let Some(p) = e.percent {
                    m.insert("percent".into(), json!((p * 10.0).round() / 10.0));
                }
                if e.process.is_none() {
                    m.insert(
                        "cause".into(),
                        json!("no single visible program: protected system processes or many small ones"),
                    );
                }
            }
            "diskBusy" => {
                if let Some(d) = &e.detail {
                    drive_fields(&mut m, d);
                }
                if let Some(p) = e.percent {
                    m.insert("active_percent".into(), json!((p * 10.0).round() / 10.0));
                }
                writer(&mut m, e.timestamp_ms);
            }
            "swapGrew" => {
                let parts: Vec<u64> = e
                    .detail
                    .as_deref()
                    .unwrap_or_default()
                    .split(' ')
                    .filter_map(|v| v.parse().ok())
                    .collect();
                if let Some(&grew) = parts.first() {
                    m.insert("grew_mib".into(), json!(mib(grew)));
                }
                if let Some(&share) = parts.get(1).filter(|v| **v > 0) {
                    m.insert("process_share_mib".into(), json!(mib(share)));
                }
            }
            k if is_file_kind(k) => {
                let (bytes, path) = file_of(e).expect("filtered above");
                m.insert("path".into(), json!(path));
                m.insert("size_mib".into(), json!(mib(bytes)));
                writer(&mut m, e.timestamp_ms);
            }
            _ => {
                if let Some(p) = e.percent {
                    m.insert("percent".into(), json!((p * 10.0).round() / 10.0));
                }
                if let Some(d) = &e.detail {
                    m.insert("detail".into(), json!(d));
                }
            }
        }
        out.push((e.timestamp_ms, Value::Object(m)));
    }
    out.sort_by_key(|(at, _)| std::cmp::Reverse(*at));
    out.into_iter().map(|(_, v)| v).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ev(at: u64, kind: &str, detail: &str) -> StoredEvent {
        StoredEvent {
            timestamp_ms: at,
            kind: kind.into(),
            process: None,
            pid: None,
            percent: None,
            detail: (!detail.is_empty()).then(|| detail.into()),
        }
    }

    fn iso(ms: u64) -> String {
        format!("t{ms}")
    }

    const MB: u64 = 1 << 20;
    const MIN: u64 = 60_000;

    fn opts() -> Options {
        Options {
            kinds: vec![],
            min_size_bytes: 0,
            group: true,
        }
    }

    #[test]
    fn details_become_fields() {
        let mut spike = ev(1000, "cpuSpike", "");
        spike.percent = Some(100.0);
        let mut busy = ev(2000, "diskBusy", "0 C:");
        busy.percent = Some(100.0);
        let mut swap = ev(3000, "swapGrew", &format!("{} {}", 1077 * MB, 181 * MB));
        swap.process = Some("llama-server.exe".into());
        let file = ev(
            4000,
            "bigFile",
            &format!("{} C:\\Downloads\\a.iso", 707 * MB),
        );
        let writer = |at: u64| (at == 2000).then(|| (9, "robocopy.exe".to_string(), 80 * MB));
        let out = shape(
            vec![spike, busy, swap, file],
            &opts(),
            10_000,
            &iso,
            &writer,
        );
        assert_eq!(out[0]["kind"], "big_file");
        assert_eq!(out[0]["size_mib"], 707.0);
        assert_eq!(out[0]["path"], "C:\\Downloads\\a.iso");
        assert_eq!(out[1]["grew_mib"], 1077.0);
        assert_eq!(out[1]["process_share_mib"], 181.0);
        assert_eq!(out[2]["drive"], "C:");
        assert_eq!(out[2]["disk_index"], 0);
        assert_eq!(out[2]["busiest_disk_process"]["name"], "robocopy.exe");
        assert_eq!(out[3]["kind"], "cpu_spike");
        assert!(out[3]["cause"].as_str().unwrap().contains("protected"));
        assert!(out.iter().all(|e| e.get("detail").is_none()));
    }

    #[test]
    fn duplicates_are_dropped_and_runs_folded() {
        let f = |at: u64, name: &str, mb: u64| {
            ev(
                at,
                "bigFile",
                &format!("{} C:\\Windows\\CbsTemp\\{name}", mb * MB),
            )
        };
        let list = vec![
            f(0, "a", 128),
            f(0, "a", 128),
            f(MIN, "b", 128),
            f(2 * MIN, "c", 300),
            f(3 * MIN, "d", 128),
            // Elsewhere: on its own.
            ev(
                3 * MIN,
                "bigFile",
                &format!("{} C:\\Users\\me\\x.zip", 50 * MB),
            ),
            // Much later: a new run would need three.
            f(60 * MIN, "e", 128),
        ];
        let out = shape(list.clone(), &opts(), 0, &iso, &|_| None);
        assert_eq!(out.len(), 3);
        let run = out.iter().find(|e| e["kind"] == "big_files").unwrap();
        assert_eq!(run["count"], 4, "the duplicate counts once");
        assert_eq!(run["folder"], "C:\\Windows\\CbsTemp");
        assert_eq!(run["total_mib"], 684.0);
        assert_eq!(run["largest"][0]["size_mib"], 300.0);
        assert_eq!(run["until"], iso(3 * MIN));

        // Ungrouped: each one, the duplicate still dropped.
        let raw = Options {
            group: false,
            ..opts()
        };
        assert_eq!(shape(list.clone(), &raw, 0, &iso, &|_| None).len(), 6);

        // Filtered by kind and size.
        let big = Options {
            min_size_bytes: 200 * MB,
            group: false,
            ..opts()
        };
        assert_eq!(shape(list.clone(), &big, 0, &iso, &|_| None).len(), 1);
        let spikes = Options {
            kinds: vec!["cpu_spike".into()],
            ..opts()
        };
        assert!(shape(list, &spikes, 0, &iso, &|_| None).is_empty());
    }
}
