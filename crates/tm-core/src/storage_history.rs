//! Storage history: what grew since the last analysis of a folder.
//!
//! After each complete [`scan`](crate::storage::scan) a compact summary is
//! kept – the sizes of the larger folders, not the whole tree – in a small
//! SQLite database next to the metrics history. Comparing the newest summary
//! of a folder with an earlier one shows where space was added or freed.
//! Only folder paths and sizes are stored, never file names or contents.

use std::path::Path;
use std::time::Duration;

use rusqlite::{params, Connection, OptionalExtension};

use crate::storage::StorageScan;

/// File name of the database, next to the metrics history.
pub const DATABASE_FILE: &str = "storage.sqlite3";

/// Folders smaller than this are not kept in a summary.
pub const MIN_FOLDER_BYTES: u64 = 16 << 20;

/// At most this many folders per summary, the largest first.
pub const MAX_FOLDERS: usize = 4000;

/// Summaries kept per scanned folder; older ones are dropped.
pub const KEEP_SCANS: usize = 30;

/// A stored analysis of one folder.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ScanSummary {
    pub id: i64,
    pub root: String,
    pub at_ms: u64,
    pub total_bytes: u64,
    pub files: u64,
}

/// How a folder changed between two analyses.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FolderChange {
    pub path: String,
    /// Size in the earlier analysis; `None` if it was too small to be kept
    /// or didn't exist (a new folder).
    pub before: Option<u64>,
    /// Size now; `None` if it is gone or too small to be kept.
    pub after: Option<u64>,
}

impl FolderChange {
    /// Bytes added (negative: freed).
    pub fn delta(&self) -> i64 {
        self.after.unwrap_or(0) as i64 - self.before.unwrap_or(0) as i64
    }

    /// Looks like a cache or temporary folder, which programs refill on
    /// their own and which can usually be cleaned.
    pub fn is_cache(&self) -> bool {
        is_cache_path(&self.path)
    }
}

/// Whether a path has a cache or temporary folder in it.
pub fn is_cache_path(path: &str) -> bool {
    path.split(['/', '\\']).any(|part| {
        let p = part.to_ascii_lowercase();
        p.contains("cache") || p == "temp" || p == "tmp" || p == ".tmp"
    })
}

/// The comparison of the newest analysis of a folder with an earlier one.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StorageChanges {
    pub before: ScanSummary,
    pub after: ScanSummary,
    /// The folders that explain the change, the largest growth first, then
    /// the largest decrease.
    pub changes: Vec<FolderChange>,
}

pub struct StorageHistory {
    conn: Connection,
}

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS scans (
    id INTEGER PRIMARY KEY,
    root TEXT NOT NULL,
    at_ms INTEGER NOT NULL,
    total INTEGER NOT NULL,
    files INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS scans_root ON scans (root, at_ms);
CREATE TABLE IF NOT EXISTS folders (
    scan INTEGER NOT NULL REFERENCES scans (id) ON DELETE CASCADE,
    path TEXT NOT NULL,
    bytes INTEGER NOT NULL,
    PRIMARY KEY (scan, path)
) WITHOUT ROWID;
";

fn i64_of(v: u64) -> i64 {
    i64::try_from(v).unwrap_or(i64::MAX)
}

fn u64_of(v: i64) -> u64 {
    u64::try_from(v).unwrap_or(0)
}

/// Paths are compared as the scan wrote them; on Windows without regard to
/// case, as the file system does.
fn key(path: &str) -> String {
    if cfg!(windows) {
        path.to_lowercase()
    } else {
        path.to_owned()
    }
}

impl StorageHistory {
    /// Opens (or creates) the database in `dir`.
    pub fn open(dir: &Path) -> rusqlite::Result<Self> {
        Self::init(Connection::open(dir.join(DATABASE_FILE))?)
    }

    /// A database that lives only in memory (tests).
    pub fn open_in_memory() -> rusqlite::Result<Self> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> rusqlite::Result<Self> {
        conn.busy_timeout(Duration::from_secs(2))?;
        conn.execute_batch("PRAGMA auto_vacuum = INCREMENTAL; PRAGMA foreign_keys = ON;")?;
        conn.execute_batch(SCHEMA)?;
        Ok(Self { conn })
    }

    /// Keeps the summary of a complete `scan`, finished at `at_ms`, and
    /// drops the oldest summaries of that folder beyond [`KEEP_SCANS`].
    /// Returns the new summary's id. A cancelled scan is not kept: its sizes
    /// are too small.
    pub fn save(&mut self, scan: &StorageScan, at_ms: u64) -> rusqlite::Result<Option<i64>> {
        if scan.cancelled || scan.nodes.is_empty() {
            return Ok(None);
        }
        let mut big: Vec<usize> = (0..scan.nodes.len())
            .filter(|&i| i == 0 || scan.nodes[i].size >= MIN_FOLDER_BYTES)
            .collect();
        big.sort_by_key(|&i| std::cmp::Reverse(scan.nodes[i].size));
        big.truncate(MAX_FOLDERS);

        let root = &scan.nodes[0];
        let tx = self.conn.transaction()?;
        tx.execute(
            "INSERT INTO scans (root, at_ms, total, files) VALUES (?1, ?2, ?3, ?4)",
            params![
                scan.root_path,
                i64_of(at_ms),
                i64_of(root.size),
                i64_of(root.files)
            ],
        )?;
        let id = tx.last_insert_rowid();
        {
            let mut insert = tx
                .prepare("INSERT OR IGNORE INTO folders (scan, path, bytes) VALUES (?1, ?2, ?3)")?;
            for i in big {
                let path = scan.path_of(i).to_string_lossy().into_owned();
                insert.execute(params![id, path, i64_of(scan.nodes[i].size)])?;
            }
        }
        tx.execute(
            "DELETE FROM scans WHERE root = ?1 AND id NOT IN
               (SELECT id FROM scans WHERE root = ?1 ORDER BY at_ms DESC LIMIT ?2)",
            params![scan.root_path, KEEP_SCANS as i64],
        )?;
        tx.commit()?;
        let _ = self.conn.execute_batch("PRAGMA incremental_vacuum;");
        Ok(Some(id))
    }

    /// The stored analyses of `root`, the newest first.
    pub fn scans(&self, root: &str) -> rusqlite::Result<Vec<ScanSummary>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, root, at_ms, total, files FROM scans WHERE root = ?1
             ORDER BY at_ms DESC, id DESC",
        )?;
        let rows = stmt.query_map([root], |r| {
            Ok(ScanSummary {
                id: r.get(0)?,
                root: r.get(1)?,
                at_ms: u64_of(r.get(2)?),
                total_bytes: u64_of(r.get(3)?),
                files: u64_of(r.get(4)?),
            })
        })?;
        rows.collect()
    }

    fn summary(&self, id: i64) -> rusqlite::Result<Option<ScanSummary>> {
        self.conn
            .query_row(
                "SELECT id, root, at_ms, total, files FROM scans WHERE id = ?1",
                [id],
                |r| {
                    Ok(ScanSummary {
                        id: r.get(0)?,
                        root: r.get(1)?,
                        at_ms: u64_of(r.get(2)?),
                        total_bytes: u64_of(r.get(3)?),
                        files: u64_of(r.get(4)?),
                    })
                },
            )
            .optional()
    }

    fn folders(&self, id: i64) -> rusqlite::Result<Vec<(String, u64)>> {
        let mut stmt = self
            .conn
            .prepare("SELECT path, bytes FROM folders WHERE scan = ?1")?;
        let rows = stmt.query_map([id], |r| Ok((r.get(0)?, u64_of(r.get(1)?))))?;
        rows.collect()
    }

    /// What changed in `root` between its analysis `before` (default: the
    /// one before the newest) and the newest one; `None` with fewer than
    /// two analyses. Changes smaller than `min_change` bytes are left out,
    /// and so is a folder whose change is explained by a sub-folder listed
    /// (at least three quarters of it). At most `limit` folders.
    pub fn changes(
        &self,
        root: &str,
        before: Option<i64>,
        min_change: u64,
        limit: usize,
    ) -> rusqlite::Result<Option<StorageChanges>> {
        let scans = self.scans(root)?;
        let Some(after) = scans.first().cloned() else {
            return Ok(None);
        };
        let before = match before {
            Some(id) if id != after.id => match self.summary(id)? {
                Some(s) if s.root == root => s,
                _ => return Ok(None),
            },
            Some(_) => return Ok(None),
            None => match scans.get(1) {
                Some(s) => s.clone(),
                None => return Ok(None),
            },
        };
        let old = self.folders(before.id)?;
        let new = self.folders(after.id)?;
        Ok(Some(StorageChanges {
            changes: compare(&old, &new, min_change, limit),
            before,
            after,
        }))
    }

    /// The size of `path` in each analysis of `root` that kept it, oldest
    /// first, as (time, bytes).
    pub fn folder_series(&self, root: &str, path: &str) -> rusqlite::Result<Vec<(u64, u64)>> {
        let mut stmt = self.conn.prepare(
            "SELECT s.at_ms, f.bytes FROM scans s JOIN folders f ON f.scan = s.id
             WHERE s.root = ?1 AND f.path = ?2 ORDER BY s.at_ms",
        )?;
        let rows = stmt.query_map([root, path], |r| Ok((u64_of(r.get(0)?), u64_of(r.get(1)?))))?;
        rows.collect()
    }

    /// Deletes every stored analysis.
    pub fn clear(&mut self) -> rusqlite::Result<()> {
        self.conn
            .execute_batch("DELETE FROM folders; DELETE FROM scans; PRAGMA incremental_vacuum;")
    }
}

/// Whether `child` lies inside `parent`.
fn is_inside(child: &str, parent: &str) -> bool {
    child.len() > parent.len()
        && child.starts_with(parent)
        && (parent.ends_with(['/', '\\']) || child[parent.len()..].starts_with(['/', '\\']))
}

/// The folders that explain the difference between two summaries.
pub fn compare(
    old: &[(String, u64)],
    new: &[(String, u64)],
    min_change: u64,
    limit: usize,
) -> Vec<FolderChange> {
    use std::collections::HashMap;
    let mut by_key: HashMap<String, FolderChange> = HashMap::new();
    for (path, bytes) in old {
        by_key.insert(
            key(path),
            FolderChange {
                path: path.clone(),
                before: Some(*bytes),
                after: None,
            },
        );
    }
    for (path, bytes) in new {
        let entry = by_key.entry(key(path)).or_insert_with(|| FolderChange {
            path: path.clone(),
            before: None,
            after: None,
        });
        entry.path = path.clone();
        entry.after = Some(*bytes);
    }
    let mut changed: Vec<FolderChange> = by_key
        .into_values()
        .filter(|c| c.delta().unsigned_abs() >= min_change)
        .collect();
    // Deepest first, so a parent can see the sub-folders that explain it.
    changed.sort_by_key(|c| std::cmp::Reverse(c.path.len()));
    let mut kept: Vec<FolderChange> = Vec::new();
    for c in changed {
        let d = c.delta();
        let k = key(&c.path);
        let explained: i64 = kept
            .iter()
            .filter(|s| s.delta().signum() == d.signum() && is_inside(&key(&s.path), &k))
            // Only the outermost listed sub-folders, so nothing counts twice.
            .filter(|s| {
                !kept.iter().any(|o| {
                    o.delta().signum() == d.signum()
                        && is_inside(&key(&s.path), &key(&o.path))
                        && is_inside(&key(&o.path), &k)
                })
            })
            .map(|s| s.delta())
            .sum();
        if explained.unsigned_abs() * 4 >= d.unsigned_abs() * 3 {
            continue;
        }
        kept.push(c);
    }
    kept.sort_by_key(|c| (c.delta() < 0, std::cmp::Reverse(c.delta().unsigned_abs())));
    kept.truncate(limit);
    kept
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::DirNode;

    const MB: u64 = 1 << 20;

    fn node(name: &str, parent: Option<usize>, size: u64, children: Vec<usize>) -> DirNode {
        DirNode {
            name: name.into(),
            parent,
            size,
            own_size: 0,
            files: 1,
            own_files: 0,
            children,
            unreadable: 0,
        }
    }

    fn scan(root: &str, nodes: Vec<DirNode>) -> StorageScan {
        StorageScan {
            root_path: root.into(),
            nodes,
            ..Default::default()
        }
    }

    fn sep() -> &'static str {
        std::path::MAIN_SEPARATOR_STR
    }

    #[test]
    fn keeps_large_folders_and_compares() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let first = scan(
            "/home",
            vec![
                node("home", None, 500 * MB, vec![1, 2]),
                node("cache", Some(0), 100 * MB, vec![]),
                node("docs", Some(0), 300 * MB, vec![]),
            ],
        );
        assert!(h.save(&first, 1_000).unwrap().is_some());
        assert!(h.changes("/home", None, MB, 50).unwrap().is_none());

        let second = scan(
            "/home",
            vec![
                node("home", None, 1400 * MB, vec![1, 2, 3]),
                node("cache", Some(0), 900 * MB, vec![]),
                node("docs", Some(0), 300 * MB, vec![]),
                node("videos", Some(0), 200 * MB, vec![]),
            ],
        );
        h.save(&second, 2_000).unwrap();
        let c = h.changes("/home", None, 10 * MB, 50).unwrap().unwrap();
        assert_eq!(c.before.at_ms, 1_000);
        assert_eq!(c.after.total_bytes, 1400 * MB);
        let paths: Vec<_> = c.changes.iter().map(|c| c.path.clone()).collect();
        // The root's growth is explained by its sub-folders; docs didn't change.
        assert_eq!(
            paths,
            vec![
                format!("/home{}cache", sep()),
                format!("/home{}videos", sep())
            ]
        );
        assert!(c.changes[0].is_cache());
        assert_eq!(c.changes[1].before, None, "a new folder");
        assert_eq!(c.changes[0].delta(), 800 * MB as i64);

        assert_eq!(
            h.folder_series("/home", &format!("/home{}cache", sep()))
                .unwrap(),
            vec![(1_000, 100 * MB), (2_000, 900 * MB)]
        );
    }

    #[test]
    fn small_folders_and_cancelled_scans_are_not_kept() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let mut s = scan(
            "/x",
            vec![
                node("x", None, 40 * MB, vec![1]),
                node("tiny", Some(0), MB, vec![]),
            ],
        );
        h.save(&s, 1).unwrap();
        assert!(h
            .folder_series("/x", &format!("/x{}tiny", sep()))
            .unwrap()
            .is_empty());
        assert_eq!(h.folder_series("/x", "/x").unwrap(), vec![(1, 40 * MB)]);
        s.cancelled = true;
        assert_eq!(h.save(&s, 2).unwrap(), None);
        assert_eq!(h.scans("/x").unwrap().len(), 1);
    }

    #[test]
    fn keeps_only_the_newest_scans() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let s = scan("/r", vec![node("r", None, 10 * MB, vec![])]);
        for t in 0..(KEEP_SCANS as u64 + 5) {
            h.save(&s, t).unwrap();
        }
        let scans = h.scans("/r").unwrap();
        assert_eq!(scans.len(), KEEP_SCANS);
        assert_eq!(scans[0].at_ms, KEEP_SCANS as u64 + 4);
        h.clear().unwrap();
        assert!(h.scans("/r").unwrap().is_empty());
    }

    #[test]
    fn a_parent_stays_when_its_sub_folders_explain_little() {
        let old = vec![("/a".to_string(), 100 * MB), ("/a/b".to_string(), 10 * MB)];
        let new = vec![("/a".to_string(), 300 * MB), ("/a/b".to_string(), 60 * MB)];
        let c = compare(&old, &new, MB, 10);
        let paths: Vec<_> = c.iter().map(|c| c.path.as_str()).collect();
        assert_eq!(paths, vec!["/a", "/a/b"]);
    }

    #[test]
    fn freed_space_comes_after_growth() {
        let old = vec![("/a".to_string(), 100 * MB), ("/b".to_string(), 500 * MB)];
        let new = vec![("/a".to_string(), 150 * MB)];
        let c = compare(&old, &new, MB, 10);
        assert_eq!(c[0].path, "/a");
        assert_eq!(c[1].path, "/b");
        assert_eq!(c[1].after, None);
        assert_eq!(c[1].delta(), -(500 * MB as i64));
    }

    #[test]
    fn recognises_caches() {
        assert!(is_cache_path(
            r"C:\Users\me\AppData\Local\Google\Chrome\User Data\Default\Cache"
        ));
        assert!(is_cache_path("/home/me/.cache/pip"));
        assert!(is_cache_path(r"C:\Windows\Temp"));
        assert!(!is_cache_path("/home/me/Documents"));
    }

    #[test]
    fn is_inside_needs_a_separator() {
        assert!(is_inside("/a/b", "/a"));
        assert!(!is_inside("/ab", "/a"));
        assert!(is_inside("C:\\x", "C:\\"));
    }
}
