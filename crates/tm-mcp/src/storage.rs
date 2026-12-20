//! The storage tools: how full the drives are, what the last analyses
//! found (as a folder tree to open level by level, like the app's storage
//! page) and what grew between analyses.
//!
//! They read the summaries the app and the background service keep
//! ([`tm_core::storage_history`]); they never start an analysis.

use std::collections::HashMap;
use std::path::Path;

use serde_json::{json, Map, Value};
use tm_core::storage::StorageScan;
use tm_core::storage_history::{
    compare, is_cache_path, ScanSummary, StorageHistory, MAX_FOLDERS, MIN_FOLDER_BYTES,
};

use crate::tools::{int_arg, iso, now_ms, num_arg, str_arg};

const DAY_MS: u64 = 24 * 3600 * 1000;

/// What every answer says about how much of a drive an analysis keeps.
fn kept_note() -> String {
    format!(
        "Stored analyses keep folders of at least {} MiB (at most {MAX_FOLDERS}, the \
         largest); smaller folders count towards their parent's files_and_smaller_folders.",
        MIN_FOLDER_BYTES >> 20
    )
}

/// The storage histories to read: the app's and the background service's.
pub type Stores = Vec<(&'static str, StorageHistory)>;

/// One stored analysis, and which history holds it.
#[derive(Debug, Clone)]
struct Stored {
    store: usize,
    summary: ScanSummary,
}

/// `path` as compared: on Windows without regard to case and with either
/// slash, as the file system does; without a trailing separator (except a
/// drive's or the file system's root).
fn norm(path: &str) -> String {
    let mut p = if cfg!(windows) {
        path.replace('/', "\\").to_lowercase()
    } else {
        path.to_owned()
    };
    while p.len() > 1 && p.ends_with(['/', '\\']) && !p.ends_with(":\\") {
        p.pop();
    }
    p
}

/// Whether the normalised `child` is `parent` or lies inside it.
fn within(child: &str, parent: &str) -> bool {
    child == parent
        || (child.len() > parent.len()
            && child.starts_with(parent)
            && (parent.ends_with(['/', '\\']) || child[parent.len()..].starts_with(['/', '\\'])))
}

/// Every stored analysis, the newest first.
fn all_scans(stores: &Stores) -> Vec<Stored> {
    let mut out = Vec::new();
    for (i, (_, h)) in stores.iter().enumerate() {
        for root in h.roots().unwrap_or_default() {
            for summary in h.scans(&root).unwrap_or_default() {
                out.push(Stored { store: i, summary });
            }
        }
    }
    out.sort_by_key(|s| std::cmp::Reverse(s.summary.at_ms));
    out
}

/// The analysed folder that holds `path` (the innermost), or the one
/// analysed last without a path; with its analyses, the newest first.
fn analyses_for(stores: &Stores, path: Option<&str>) -> Result<(String, Vec<Stored>), String> {
    let scans = all_scans(stores);
    if scans.is_empty() {
        return Err(
            "No storage analysis is stored yet. Analyse a drive or folder on the \
                    app's Storage page (or let the background service's daily analysis run); \
                    these tools read the results, they don't start an analysis."
                .into(),
        );
    }
    let root = match path {
        None => scans[0].summary.root.clone(),
        Some(p) => {
            let p = norm(p);
            scans
                .iter()
                .map(|s| &s.summary.root)
                .filter(|r| within(&p, &norm(r)))
                .max_by_key(|r| norm(r).len())
                .cloned()
                .ok_or_else(|| {
                    let mut roots: Vec<&str> =
                        scans.iter().map(|s| s.summary.root.as_str()).collect();
                    roots.sort_unstable();
                    roots.dedup();
                    format!(
                        "No stored analysis covers {p}. Analysed: {}.",
                        roots.join(", ")
                    )
                })?
        }
    };
    let key = norm(&root);
    let list = scans
        .into_iter()
        .filter(|s| norm(&s.summary.root) == key)
        .collect();
    Ok((root, list))
}

fn gib(bytes: u64) -> f64 {
    (bytes as f64 / (1u64 << 30) as f64 * 100.0).round() / 100.0
}

/// A size as a person reads it: `512 MiB`, `12.3 GiB`, `1.85 TiB`.
fn human(bytes: u64) -> String {
    const UNITS: [&str; 5] = ["B", "KiB", "MiB", "GiB", "TiB"];
    let mut v = bytes as f64;
    let mut unit = 0;
    while v >= 1024.0 && unit < UNITS.len() - 1 {
        v /= 1024.0;
        unit += 1;
    }
    match unit {
        0 => format!("{bytes} B"),
        _ if v >= 100.0 => format!("{v:.0} {}", UNITS[unit]),
        _ if v >= 10.0 => format!("{v:.1} {}", UNITS[unit]),
        _ => format!("{v:.2} {}", UNITS[unit]),
    }
}

/// A change in size: `+1.20 GiB`, `-512 MiB`.
fn signed(delta: i64) -> String {
    let sign = if delta < 0 { '-' } else { '+' };
    format!("{sign}{}", human(delta.unsigned_abs()))
}

fn percent(part: u64, whole: u64) -> f64 {
    if whole == 0 {
        0.0
    } else {
        (part as f64 / whole as f64 * 1000.0).round() / 10.0
    }
}

fn size_into(m: &mut Map<String, Value>, bytes: u64) {
    m.insert("size".into(), json!(human(bytes)));
    m.insert("bytes".into(), json!(bytes));
}

fn analysis_json(stores: &Stores, s: &Stored, count: usize) -> Value {
    let mut m = Map::new();
    m.insert("path".into(), json!(s.summary.root));
    m.insert("time".into(), json!(iso(s.summary.at_ms)));
    m.insert(
        "hours_ago".into(),
        json!(
            (now_ms().saturating_sub(s.summary.at_ms) as f64 / 3_600_000.0 * 10.0).round() / 10.0
        ),
    );
    size_into(&mut m, s.summary.total_bytes);
    m.insert("files".into(), json!(s.summary.files));
    m.insert("stored_analyses".into(), json!(count));
    m.insert("source".into(), json!(stores[s.store].0));
    Value::Object(m)
}

// ---------------------------------------------------------------- overview

/// Drives with their fill level and its trend, and every analysed folder.
pub fn overview(stores: &Stores) -> Value {
    let scans = all_scans(stores);
    let mut newest: Vec<(&Stored, usize)> = Vec::new();
    for s in &scans {
        let k = norm(&s.summary.root);
        match newest.iter_mut().find(|(n, _)| norm(&n.summary.root) == k) {
            Some((_, count)) => *count += 1,
            None => newest.push((s, 1)),
        }
    }
    let now = now_ms();
    let drives: Vec<Value> = tm_core::storage::volumes()
        .into_iter()
        .map(|v| {
            let used = v.total_bytes.saturating_sub(v.available_bytes);
            let mut m = Map::new();
            m.insert("mount_point".into(), json!(v.mount_point));
            if !v.name.is_empty() {
                m.insert("name".into(), json!(v.name));
            }
            m.insert("total".into(), json!(human(v.total_bytes)));
            m.insert("used".into(), json!(human(used)));
            m.insert("free".into(), json!(human(v.available_bytes)));
            m.insert("used_percent".into(), json!(percent(used, v.total_bytes)));
            m.insert("total_gib".into(), json!(gib(v.total_bytes)));
            m.insert("used_gib".into(), json!(gib(used)));
            m.insert("free_gib".into(), json!(gib(v.available_bytes)));
            if v.removable {
                m.insert("removable".into(), json!(true));
            }
            let mut trend = Map::new();
            for (label, days) in [
                ("1_day", 1),
                ("7_days", 7),
                ("30_days", 30),
                ("365_days", 365),
            ] {
                if let Some(before) = used_at(stores, &v.mount_point, now - days * DAY_MS) {
                    trend.insert(label.into(), json!(signed(used as i64 - before as i64)));
                }
            }
            if !trend.is_empty() {
                m.insert("used_change".into(), Value::Object(trend));
            }
            let key = norm(&v.mount_point);
            if let Some((s, _)) = newest.iter().find(|(s, _)| norm(&s.summary.root) == key) {
                m.insert("last_analysis".into(), json!(iso(s.summary.at_ms)));
            }
            Value::Object(m)
        })
        .collect();
    let analyses: Vec<Value> = newest
        .iter()
        .map(|(s, count)| analysis_json(stores, s, *count))
        .collect();
    let mut out = json!({
        "drives": drives,
        "analyses": analyses,
        "note": format!(
            "used_change: how much more (or less) is used than that long ago, from the \
             stored fill levels. analyses: the newest analysis of each drive or folder. \
             Open one with storage_folders, compare with storage_changes. {}",
            kept_note()
        ),
    });
    if analyses.is_empty() {
        out["analyses_note"] =
            json!("No storage analysis is stored yet: analyse a drive on the app's Storage page.");
    }
    out
}

/// The used space of `volume` at `at_ms`: the last fill level stored at
/// or before it, in either history; `None` when they begin later.
fn used_at(stores: &Stores, volume: &str, at_ms: u64) -> Option<u64> {
    stores
        .iter()
        .filter_map(|(_, h)| {
            h.space_series(volume, at_ms, at_ms + 1, 1)
                .ok()?
                .into_iter()
                .filter(|p| p.at_ms <= at_ms)
                .max_by_key(|p| p.at_ms)
        })
        .max_by_key(|p| p.at_ms)
        .map(|p| p.used_bytes())
}

// ----------------------------------------------------------------- folders

/// The index of the folder `path` in `scan`, or of its innermost kept
/// parent (`false`: not kept itself).
fn find_node(scan: &StorageScan, path: &str) -> (usize, bool) {
    let want = norm(path);
    let mut best = (0, 0usize);
    for i in 0..scan.nodes.len() {
        let p = norm(&scan.path_of(i).to_string_lossy());
        if p == want {
            return (i, true);
        }
        if within(&want, &p) && p.len() > best.1 {
            best = (i, p.len());
        }
    }
    (best.0, false)
}

struct Shape {
    depth: usize,
    limit: usize,
}

/// A folder and, `depth` levels down, its largest sub-folders.
fn folder_json(
    scan: &StorageScan,
    i: usize,
    parent_bytes: Option<u64>,
    shape: &Shape,
    depth: usize,
) -> Value {
    let n = &scan.nodes[i];
    let mut m = Map::new();
    m.insert("name".into(), json!(n.name));
    size_into(&mut m, n.size);
    if n.files > 0 {
        m.insert("files".into(), json!(n.files));
    }
    if let Some(p) = parent_bytes {
        m.insert("percent_of_parent".into(), json!(percent(n.size, p)));
    }
    let children = scan.children(i);
    if children.is_empty() {
        return Value::Object(m);
    }
    if depth >= shape.depth {
        m.insert("subfolders".into(), json!(children.len()));
        return Value::Object(m);
    }
    let shown: Vec<Value> = children
        .iter()
        .take(shape.limit)
        .map(|&c| folder_json(scan, c, Some(n.size), shape, depth + 1))
        .collect();
    m.insert("folders".into(), json!(shown));
    if children.len() > shape.limit {
        let rest: u64 = children[shape.limit..]
            .iter()
            .map(|&c| scan.nodes[c].size)
            .sum();
        m.insert(
            "more_folders".into(),
            json!({"count": children.len() - shape.limit, "size": human(rest), "bytes": rest}),
        );
    }
    if n.own_size > 0 {
        m.insert(
            "files_and_smaller_folders".into(),
            json!({"size": human(n.own_size), "bytes": n.own_size}),
        );
    }
    Value::Object(m)
}

/// A folder of a stored analysis as a tree, opened `depth` levels.
pub fn folders(args: &Value, stores: &Stores) -> Result<Value, String> {
    let path = str_arg(args, "path");
    let shape = Shape {
        depth: int_arg(args, "depth", 2, 4),
        limit: int_arg(args, "limit", 10, 50),
    };
    let files = args
        .get("files")
        .and_then(Value::as_u64)
        .map_or(10, |v| v as usize)
        .min(100);
    let (_, list) = analyses_for(stores, path)?;
    let days_ago = num_arg(args, "days_ago", 0.0).max(0.0);
    let cutoff = now_ms().saturating_sub((days_ago * DAY_MS as f64) as u64);
    let chosen = list
        .iter()
        .find(|s| s.summary.at_ms <= cutoff)
        .or(list.last())
        .ok_or("no analysis")?;
    let (_, scan) = stores[chosen.store]
        .1
        .stored_scan(chosen.summary.id)
        .map_err(|e| e.to_string())?
        .ok_or("The analysis was just removed; try again.")?;
    let wanted = path.unwrap_or(&chosen.summary.root);
    let (i, exact) = find_node(&scan, wanted);
    let folder_path = scan.path_of(i).to_string_lossy().into_owned();

    let mut folder = folder_json(&scan, i, None, &shape, 0);
    if let Value::Object(m) = &mut folder {
        m.insert("path".into(), json!(folder_path));
        if i != 0 {
            m.insert(
                "percent_of_analysis".into(),
                json!(percent(scan.nodes[i].size, scan.nodes[0].size)),
            );
        }
    }
    let key = norm(&folder_path);
    let largest: Vec<Value> = scan
        .largest_files
        .iter()
        .filter(|f| within(&norm(&f.path), &key))
        .take(files)
        .map(|f| json!({"path": f.path, "size": human(f.size), "bytes": f.size}))
        .collect();

    let mut out = json!({
        "analysis": analysis_json(stores, chosen, list.len()),
        "folder": folder,
        "note": format!(
            "Folders are sorted by size, the largest first. Open a deeper folder by \
             calling again with its path. {}",
            kept_note()
        ),
    });
    if files > 0 {
        out["largest_files"] = json!(largest);
        out["largest_files_note"] = json!(format!(
            "From the {} largest files of the whole analysis.",
            tm_core::storage::LARGEST_FILES
        ));
    }
    if !exact {
        out["not_kept"] = json!(format!(
            "{wanted} is not in this analysis as a folder of its own (smaller than {} MiB, \
             or it didn't exist then): shown is the innermost folder kept that holds it.",
            MIN_FOLDER_BYTES >> 20
        ));
    }
    if chosen.summary.at_ms > cutoff {
        out["older_note"] = json!("No analysis is that old: shown is the oldest one stored.");
    }
    Ok(out)
}

// ----------------------------------------------------------------- changes

/// What grew or shrank between two analyses, the size over all analyses
/// and the larger files added or changed lately.
pub fn changes(args: &Value, stores: &Stores) -> Result<Value, String> {
    let path = str_arg(args, "path");
    let limit = int_arg(args, "limit", 20, 200);
    let files = args
        .get("files")
        .and_then(Value::as_u64)
        .map_or(20, |v| v as usize)
        .min(200);
    let min_change = (num_arg(args, "min_change_mib", 64.0).max(16.0) * (1 << 20) as f64) as u64;
    let (root, list) = analyses_for(stores, path)?;
    let after = &list[0];
    let key = path.map(norm).unwrap_or_else(|| norm(&root));

    let mut out = Map::new();
    out.insert("analysed_folder".into(), json!(root));
    out.insert("path".into(), json!(path.unwrap_or(&root)));

    // Size over the analyses, oldest first (at most 60).
    let sizes: Vec<(u64, Option<u64>)> = list
        .iter()
        .take(60)
        .rev()
        .map(|s| {
            let bytes = if key == norm(&root) {
                Some(s.summary.total_bytes)
            } else {
                stores[s.store]
                    .1
                    .folders(s.summary.id)
                    .ok()
                    .and_then(|f| f.into_iter().find(|(p, _)| norm(p) == key))
                    .map(|(_, b)| b)
            };
            (s.summary.at_ms, bytes)
        })
        .collect();
    out.insert(
        "size_over_time".into(),
        json!(sizes
            .iter()
            .map(|(at, b)| match b {
                Some(b) => json!({"time": iso(*at), "size": human(*b), "bytes": b}),
                None => json!({"time": iso(*at), "size": format!("under {} MiB", MIN_FOLDER_BYTES >> 20)}),
            })
            .collect::<Vec<_>>()),
    );

    if list.len() < 2 {
        out.insert(
            "comparison".into(),
            json!(
                "Only one analysis is stored: nothing to compare yet. The next analysis \
                   (by the app or the background service's daily one) makes it possible."
            ),
        );
    } else {
        let days = num_arg(args, "days", 0.0).max(0.0);
        let before = if days > 0.0 {
            let cutoff = after
                .summary
                .at_ms
                .saturating_sub((days * DAY_MS as f64) as u64);
            list[1..]
                .iter()
                .find(|s| s.summary.at_ms <= cutoff)
                .unwrap_or(list.last().expect("two or more"))
        } else {
            &list[1]
        };
        let old = stores[before.store]
            .1
            .folders(before.summary.id)
            .map_err(|e| e.to_string())?;
        let new = stores[after.store]
            .1
            .folders(after.summary.id)
            .map_err(|e| e.to_string())?;
        let size_in = |folders: &[(String, u64)], s: &Stored| {
            if key == norm(&root) {
                Some(s.summary.total_bytes)
            } else {
                folders
                    .iter()
                    .find(|(p, _)| norm(p) == key)
                    .map(|(_, b)| *b)
            }
        };
        let (b, a) = (size_in(&old, before), size_in(&new, after));
        let mut cmp_note = None;
        let changed: Vec<Value> = compare(&old, &new, min_change, usize::MAX)
            .into_iter()
            .filter(|c| within(&norm(&c.path), &key) && norm(&c.path) != key)
            .take(limit)
            .map(|c| {
                let mut m = Map::new();
                m.insert("path".into(), json!(c.path));
                m.insert("change".into(), json!(signed(c.delta())));
                m.insert("change_bytes".into(), json!(c.delta()));
                m.insert(
                    "before".into(),
                    json!(c.before.map_or_else(|| "new or small".into(), human)),
                );
                m.insert(
                    "after".into(),
                    json!(c.after.map_or_else(|| "gone or small".into(), human)),
                );
                if c.is_cache() {
                    m.insert("cache_or_temp".into(), json!(true));
                }
                Value::Object(m)
            })
            .collect();
        if changed.is_empty() {
            cmp_note = Some(format!(
                "No folder changed by {} MiB or more.",
                min_change >> 20
            ));
        }
        let mut cmp = Map::new();
        cmp.insert("before".into(), json!(iso(before.summary.at_ms)));
        cmp.insert("after".into(), json!(iso(after.summary.at_ms)));
        if let (Some(b), Some(a)) = (b, a) {
            cmp.insert("total_change".into(), json!(signed(a as i64 - b as i64)));
            cmp.insert("total_change_bytes".into(), json!(a as i64 - b as i64));
        }
        cmp.insert("folders".into(), json!(changed));
        if let Some(n) = cmp_note {
            cmp.insert("folders_note".into(), json!(n));
        }
        cmp.insert(
            "note".into(),
            json!(
                "Folders that explain the change, the largest growth first, then what \
                   shrank. A folder is left out when a sub-folder listed explains most of \
                   its change. cache_or_temp: a cache or temporary folder, which programs \
                   refill on their own and which can usually be cleaned."
            ),
        );
        out.insert("comparison".into(), Value::Object(cmp));
    }

    if files > 0 {
        let mut recent: HashMap<String, tm_core::storage::RecentFile> = HashMap::new();
        for (_, h) in stores {
            for root_kept in h.roots().unwrap_or_default() {
                if norm(&root_kept) != norm(&root) {
                    continue;
                }
                for f in h.recent_files(&root_kept, 5000).unwrap_or_default() {
                    if !within(&norm(&f.path), &key) {
                        continue;
                    }
                    let k = norm(&f.path);
                    if recent.get(&k).is_none_or(|o| o.changed_ms < f.changed_ms) {
                        recent.insert(k, f);
                    }
                }
            }
        }
        let mut recent: Vec<_> = recent.into_values().collect();
        recent.sort_by(|a, b| b.changed_ms.cmp(&a.changed_ms).then(a.path.cmp(&b.path)));
        let list: Vec<Value> = recent
            .into_iter()
            .take(files)
            .map(|f| {
                let mut m = Map::new();
                m.insert("path".into(), json!(f.path));
                size_into(&mut m, f.size);
                m.insert("changed".into(), json!(iso(f.changed_ms)));
                if !Path::new(&f.path).exists() {
                    m.insert("deleted_since".into(), json!(true));
                }
                if is_cache_path(&f.path) {
                    m.insert("cache_or_temp".into(), json!(true));
                }
                Value::Object(m)
            })
            .collect();
        out.insert("recent_files".into(), json!(list));
        out.insert(
            "recent_files_note".into(),
            json!(format!(
                "Files of at least {} MiB added or changed lately, the newest first, as the \
                 analyses and the app's file watch saw them (kept 90 days).",
                tm_core::storage::RECENT_MIN_BYTES >> 20
            )),
        );
    }
    Ok(Value::Object(out))
}

#[cfg(test)]
mod tests {
    use super::*;
    use tm_core::storage::{DirNode, LargeFile, RecentFile};

    const MB: u64 = 1 << 20;

    fn sep() -> char {
        std::path::MAIN_SEPARATOR
    }

    fn node(name: &str, parent: Option<usize>, size: u64, children: Vec<usize>) -> DirNode {
        DirNode {
            name: name.into(),
            parent,
            size,
            own_size: 0,
            files: 3,
            own_files: 0,
            children,
            unreadable: 0,
        }
    }

    /// root (a: x, y; b), sizes in MB.
    fn tree(root: &str, x: u64, y: u64, b: u64) -> StorageScan {
        let s = sep();
        StorageScan {
            root_path: root.into(),
            nodes: vec![
                node(root, None, (x + y + b + 20) * MB, vec![1, 4]),
                node("a", Some(0), (x + y) * MB, vec![2, 3]),
                node("x", Some(1), x * MB, vec![]),
                node("y", Some(1), y * MB, vec![]),
                node("b", Some(0), b * MB, vec![]),
            ],
            largest_files: vec![LargeFile {
                size: 90 * MB,
                path: format!("{root}{s}a{s}x{s}big.iso"),
            }],
            recent_files: vec![RecentFile {
                changed_ms: now_ms() - 1000,
                size: 90 * MB,
                path: format!("{root}{s}a{s}x{s}big.iso"),
            }],
            ..Default::default()
        }
    }

    fn stores(root: &str) -> Stores {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let now = now_ms();
        h.save(&tree(root, 100, 50, 200), now - 10 * DAY_MS)
            .unwrap();
        h.save(&tree(root, 900, 50, 40), now - 3_600_000).unwrap();
        vec![("app", h)]
    }

    fn root() -> String {
        if cfg!(windows) {
            "C:\\data".into()
        } else {
            "/data".into()
        }
    }

    #[test]
    fn paths_match_inside_their_folder_only() {
        assert!(within(&norm("/data/a/"), &norm("/data")));
        assert!(within("/data", "/data"));
        assert!(!within("/database", "/data"));
        assert!(within("/x", "/"));
        if cfg!(windows) {
            assert!(within(&norm("c:/Users/Me"), &norm("C:\\")));
            assert_eq!(norm("C:\\"), "c:\\");
        }
    }

    #[test]
    fn sizes_read_like_a_person_writes_them() {
        assert_eq!(human(512), "512 B");
        assert_eq!(human(512 * MB), "512 MiB");
        assert_eq!(human(1288 * MB), "1.26 GiB");
        assert_eq!(human(40 << 30), "40.0 GiB");
        assert_eq!(signed(-(64 * MB as i64)), "-64.0 MiB");
    }

    #[test]
    fn opens_the_newest_analysis_as_a_tree() {
        let r = root();
        let st = stores(&r);
        let out = folders(&json!({}), &st).unwrap();
        assert_eq!(out["analysis"]["path"], r.as_str());
        assert_eq!(out["analysis"]["stored_analyses"], 2);
        let f = &out["folder"];
        assert_eq!(f["bytes"], 1010 * MB);
        // a (950) before b (40); a opened one level more.
        assert_eq!(f["folders"][0]["name"], "a");
        assert_eq!(f["folders"][0]["folders"][0]["name"], "x");
        assert_eq!(f["folders"][1]["name"], "b");
        assert_eq!(f["files_and_smaller_folders"]["bytes"], 20 * MB);
        assert_eq!(out["largest_files"][0]["bytes"], 90 * MB);

        // One level, one folder: the rest is summed up.
        let out = folders(&json!({"depth": 1, "limit": 1}), &st).unwrap();
        assert_eq!(out["folder"]["folders"][0]["subfolders"], 2);
        assert_eq!(out["folder"]["more_folders"]["count"], 1);
    }

    #[test]
    fn opens_a_sub_folder_and_an_older_analysis() {
        let r = root();
        let st = stores(&r);
        let a = format!("{r}{}a", sep());
        let out = folders(&json!({"path": a, "days_ago": 5}), &st).unwrap();
        assert_eq!(out["folder"]["bytes"], 150 * MB);
        assert_eq!(out["folder"]["folders"][0]["name"], "x");
        assert_eq!(out["folder"]["percent_of_analysis"], 40.5);
        // A folder too small to be kept: its parent, said so.
        let small = format!("{r}{s}a{s}x{s}tiny", s = sep());
        let out = folders(&json!({"path": small}), &st).unwrap();
        assert_eq!(out["folder"]["name"], "x");
        assert!(out["not_kept"].is_string());
        // Not analysed at all.
        let e = folders(&json!({"path": "/elsewhere"}), &st).unwrap_err();
        assert!(e.contains("Analysed:"), "{e}");
    }

    #[test]
    fn changes_name_the_folder_that_grew() {
        let r = root();
        let st = stores(&r);
        let out = changes(&json!({}), &st).unwrap();
        let cmp = &out["comparison"];
        assert_eq!(cmp["total_change_bytes"], 640 * MB as i64);
        let first = &cmp["folders"][0];
        assert!(first["path"].as_str().unwrap().ends_with('x'), "{first}");
        assert_eq!(first["change_bytes"], 800 * MB as i64);
        // b shrank by 160 MB, last.
        let last = cmp["folders"].as_array().unwrap().last().unwrap();
        assert_eq!(last["change_bytes"], -(160 * MB as i64));
        assert_eq!(out["size_over_time"].as_array().unwrap().len(), 2);
        assert_eq!(out["recent_files"][0]["bytes"], 90 * MB);
        assert_eq!(out["recent_files"][0]["deleted_since"], true);

        // Only inside b.
        let b = format!("{r}{}b", sep());
        let out = changes(&json!({"path": b}), &st).unwrap();
        assert_eq!(out["comparison"]["total_change_bytes"], -(160 * MB as i64));
        assert_eq!(out["size_over_time"][1]["bytes"], 40 * MB);
        assert_eq!(out["recent_files"].as_array().unwrap().len(), 0);
    }

    #[test]
    fn without_analyses_the_tools_say_how_to_get_one() {
        let st: Stores = vec![("app", StorageHistory::open_in_memory().unwrap())];
        assert!(folders(&json!({}), &st)
            .unwrap_err()
            .contains("Storage page"));
        assert!(changes(&json!({}), &st)
            .unwrap_err()
            .contains("Storage page"));
        let out = overview(&st);
        assert!(out["analyses_note"].is_string());
        assert!(out["drives"].is_array());
    }

    #[test]
    fn the_overview_lists_each_analysed_folder_once() {
        let r = root();
        let st = stores(&r);
        let out = overview(&st);
        let list = out["analyses"].as_array().unwrap();
        assert_eq!(list.len(), 1);
        assert_eq!(list[0]["stored_analyses"], 2);
        assert_eq!(list[0]["bytes"], 1010 * MB);
    }
}
