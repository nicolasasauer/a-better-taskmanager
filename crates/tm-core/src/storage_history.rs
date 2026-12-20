//! Storage history: what grew since the last analysis of a folder.
//!
//! After each complete [`scan`](crate::storage::scan) a compact summary is
//! kept – the sizes of the larger folders, not the whole tree – in a small
//! SQLite database next to the metrics history. Comparing the newest summary
//! of a folder with an earlier one shows where space was added or freed.
//! Besides folder paths and sizes it keeps the paths, sizes and times of
//! the most recently added or changed larger files ([`RecentFile`]), so the
//! app can show what came in when; never file contents. It all stays on
//! this computer.
//!
//! It also keeps how full each drive was over time ([`SpacePoint`]): a row
//! whenever the free space changed by [`SPACE_CHANGE`], at least every
//! [`SPACE_EVERY`]; after a day thinned to one per minute, after
//! [`SPACE_FINE`] to one per [`SPACE_EVERY`], after [`SPACE_COARSE`] to one
//! per hour, kept for [`KEEP_SPACE`] – years, so a drive's fill level can
//! be followed over a long time (about 9,000 rows per drive and year).

use std::path::Path;
use std::time::Duration;

use rusqlite::{params, Connection, OpenFlags, OptionalExtension};

use crate::storage::{DirNode, LargeFile, RecentFile, StorageScan};

/// File name of the database, next to the metrics history.
pub const DATABASE_FILE: &str = "storage.sqlite3";

/// Folders smaller than this are not kept in a summary.
pub const MIN_FOLDER_BYTES: u64 = 16 << 20;

/// At most this many folders per summary, the largest first.
pub const MAX_FOLDERS: usize = 4000;

/// Every summary of a folder from this long before its newest is kept…
pub const KEEP_ALL_SCANS: Duration = Duration::from_secs(2 * 24 * 3600);

/// …of older ones, the last of each day, up to this age…
pub const KEEP_DAILY_SCANS: Duration = Duration::from_secs(90 * 24 * 3600);

/// …and never more than this many per folder.
pub const KEEP_SCANS: usize = 200;

/// Recently changed files are kept this long after they changed…
pub const KEEP_FILES: Duration = Duration::from_secs(90 * 24 * 3600);

/// …and at most this many per analysed folder, the newest.
pub const KEEP_FILES_COUNT: usize = 5000;

/// A drive's used space is written at least this often…
pub const SPACE_EVERY: Duration = Duration::from_secs(10 * 60);

/// …and sooner when its free space changed by this many bytes.
pub const SPACE_CHANGE: u64 = 16 << 20;

/// Fill levels newer than this keep their full resolution…
pub const SPACE_FULL: Duration = Duration::from_secs(24 * 3600);

/// …up to this age one per minute, then one per [`SPACE_EVERY`]…
pub const SPACE_FINE: Duration = Duration::from_secs(30 * 24 * 3600);

/// …up to this age, then one per hour.
pub const SPACE_COARSE: Duration = Duration::from_secs(366 * 24 * 3600);

/// How long a drive's used space is kept: ten years.
pub const KEEP_SPACE: Duration = Duration::from_secs(10 * 366 * 24 * 3600);

/// How full a drive was at a moment.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SpacePoint {
    pub at_ms: u64,
    pub total_bytes: u64,
    pub free_bytes: u64,
}

impl SpacePoint {
    pub fn used_bytes(&self) -> u64 {
        self.total_bytes.saturating_sub(self.free_bytes)
    }
}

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
    /// The hour the fill levels were last thinned in.
    thinned_hour: u64,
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
CREATE TABLE IF NOT EXISTS space (
    volume TEXT NOT NULL,
    at_ms INTEGER NOT NULL,
    total INTEGER NOT NULL,
    free INTEGER NOT NULL,
    PRIMARY KEY (volume, at_ms)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS largest (
    scan INTEGER NOT NULL REFERENCES scans (id) ON DELETE CASCADE,
    path TEXT NOT NULL,
    bytes INTEGER NOT NULL,
    PRIMARY KEY (scan, path)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS files (
    root TEXT NOT NULL,
    path TEXT NOT NULL,
    bytes INTEGER NOT NULL,
    changed_ms INTEGER NOT NULL,
    PRIMARY KEY (root, path)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS files_changed ON files (root, changed_ms);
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

    /// Opens the database in `dir` for reading only (another process's, e.g.
    /// the background service's). Fails when it is missing or has no drive
    /// fill levels yet.
    pub fn open_read_only(dir: &Path) -> rusqlite::Result<Self> {
        let conn = Connection::open_with_flags(
            dir.join(DATABASE_FILE),
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )?;
        conn.busy_timeout(Duration::from_secs(2))?;
        conn.query_row("SELECT COUNT(*) FROM space", [], |_| Ok(()))?;
        Ok(Self {
            conn,
            thinned_hour: 0,
        })
    }

    /// A database that lives only in memory (tests).
    pub fn open_in_memory() -> rusqlite::Result<Self> {
        Self::init(Connection::open_in_memory()?)
    }

    fn init(conn: Connection) -> rusqlite::Result<Self> {
        conn.busy_timeout(Duration::from_secs(2))?;
        conn.execute_batch("PRAGMA auto_vacuum = INCREMENTAL; PRAGMA foreign_keys = ON;")?;
        conn.execute_batch(SCHEMA)?;
        // Older databases kept no file counts per folder.
        let has_files: bool = conn.query_row(
            "SELECT COUNT(*) FROM pragma_table_info('folders') WHERE name = 'files'",
            [],
            |r| r.get::<_, i64>(0).map(|n| n > 0),
        )?;
        if !has_files {
            conn.execute_batch("ALTER TABLE folders ADD COLUMN files INTEGER;")?;
        }
        Ok(Self {
            conn,
            thinned_hour: 0,
        })
    }

    /// Keeps the summary of a complete `scan`, finished at `at_ms`, and
    /// thins the older summaries of that folder (see [`KEEP_ALL_SCANS`]).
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
            let mut insert = tx.prepare(
                "INSERT OR IGNORE INTO folders (scan, path, bytes, files) VALUES (?1, ?2, ?3, ?4)",
            )?;
            for i in big {
                let path = scan.path_of(i).to_string_lossy().into_owned();
                let n = &scan.nodes[i];
                insert.execute(params![id, path, i64_of(n.size), i64_of(n.files)])?;
            }
            let mut largest = tx
                .prepare("INSERT OR IGNORE INTO largest (scan, path, bytes) VALUES (?1, ?2, ?3)")?;
            for f in &scan.largest_files {
                largest.execute(params![id, f.path, i64_of(f.size)])?;
            }
        }
        let stored: Vec<(i64, u64)> = {
            let mut stmt =
                tx.prepare("SELECT id, at_ms FROM scans WHERE root = ?1 ORDER BY at_ms DESC")?;
            let rows = stmt.query_map([&scan.root_path], |r| Ok((r.get(0)?, u64_of(r.get(1)?))))?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        {
            upsert_files(&tx, &scan.root_path, &scan.recent_files)?;
            let oldest = at_ms.saturating_sub(KEEP_FILES.as_millis() as u64);
            tx.execute(
                "DELETE FROM files WHERE root = ?1 AND (changed_ms < ?2 OR path NOT IN
                 (SELECT path FROM files WHERE root = ?1 ORDER BY changed_ms DESC LIMIT ?3))",
                params![scan.root_path, i64_of(oldest), KEEP_FILES_COUNT as i64],
            )?;
        }
        {
            let mut delete = tx.prepare("DELETE FROM scans WHERE id = ?1")?;
            for id in scans_to_drop(&stored) {
                delete.execute([id])?;
            }
        }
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

    /// Every folder (drive or folder) with at least one stored analysis.
    pub fn roots(&self) -> rusqlite::Result<Vec<String>> {
        let mut stmt = self
            .conn
            .prepare("SELECT DISTINCT root FROM scans ORDER BY root")?;
        let rows = stmt.query_map([], |r| r.get(0))?;
        rows.collect()
    }

    /// The kept folders of the stored analysis `id` (see
    /// [`MIN_FOLDER_BYTES`]) as (path, bytes), in no particular order.
    pub fn folders(&self, id: i64) -> rusqlite::Result<Vec<(String, u64)>> {
        let mut stmt = self
            .conn
            .prepare("SELECT path, bytes FROM folders WHERE scan = ?1")?;
        let rows = stmt.query_map([id], |r| Ok((r.get(0)?, u64_of(r.get(1)?))))?;
        rows.collect()
    }

    /// A stored analysis as a folder tree, to look at again without
    /// reading the drive: the kept folders (see [`MIN_FOLDER_BYTES`]) with
    /// their sizes; what smaller folders hold is part of their parent's own
    /// size. File counts are 0 where an older analysis kept none.
    pub fn stored_scan(&self, id: i64) -> rusqlite::Result<Option<(ScanSummary, StorageScan)>> {
        let Some(summary) = self.summary(id)? else {
            return Ok(None);
        };
        let mut rows: Vec<(String, u64, u64)> = {
            let mut stmt = self
                .conn
                .prepare("SELECT path, bytes, files FROM folders WHERE scan = ?1")?;
            let rows = stmt.query_map([id], |r| {
                Ok((
                    r.get(0)?,
                    u64_of(r.get(1)?),
                    r.get::<_, Option<i64>>(2)?.map_or(0, u64_of),
                ))
            })?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        // Parents before their children.
        rows.sort_by_key(|(path, ..)| Path::new(path).components().count());
        let root = Path::new(&summary.root);
        let empty = |name: String, parent: Option<usize>| DirNode {
            name,
            parent,
            size: 0,
            own_size: 0,
            files: 0,
            own_files: 0,
            children: Vec::new(),
            unreadable: 0,
        };
        let mut nodes = vec![DirNode {
            size: summary.total_bytes,
            files: summary.files,
            ..empty(summary.root.clone(), None)
        }];
        let mut index: std::collections::HashMap<std::path::PathBuf, usize> = Default::default();
        for (path, bytes, files) in rows {
            let Ok(rel) = Path::new(&path).strip_prefix(root) else {
                continue;
            };
            let parts: Vec<_> = rel.components().collect();
            let (mut parent, mut at) = (0, std::path::PathBuf::new());
            for part in &parts {
                at.push(part);
                parent = match index.get(&at) {
                    Some(&i) => i,
                    None => {
                        let i = nodes.len();
                        let name = part.as_os_str().to_string_lossy().into_owned();
                        nodes.push(empty(name, Some(parent)));
                        nodes[parent].children.push(i);
                        index.insert(at.clone(), i);
                        i
                    }
                };
            }
            if parent != 0 {
                nodes[parent].size = bytes;
                nodes[parent].files = files;
            }
        }
        // Children come after their parent: sum up from the leaves where a
        // folder in between wasn't kept, then what is left is the folder's own.
        for i in (0..nodes.len()).rev() {
            let (size, files) = nodes[i].children.iter().fold((0u64, 0u64), |(s, f), &c| {
                (s + nodes[c].size, f + nodes[c].files)
            });
            let n = &mut nodes[i];
            if n.size == 0 {
                n.size = size;
                n.files = files;
            }
            n.own_size = n.size.saturating_sub(size);
            n.own_files = n.files.saturating_sub(files);
        }
        let largest_files = {
            let mut stmt = self
                .conn
                .prepare("SELECT path, bytes FROM largest WHERE scan = ?1 ORDER BY bytes DESC")?;
            let rows = stmt.query_map([id], |r| {
                Ok(LargeFile {
                    path: r.get(0)?,
                    size: u64_of(r.get(1)?),
                })
            })?;
            rows.collect::<rusqlite::Result<_>>()?
        };
        let scan = StorageScan {
            root_path: summary.root.clone(),
            nodes,
            largest_files,
            ..Default::default()
        };
        Ok(Some((summary, scan)))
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

    /// Notes larger files that were seen to come or grow outside of an
    /// analysis (by the live file watch), under the analysed folder `root`
    /// they are in.
    pub fn note_files(&mut self, root: &str, files: &[RecentFile]) -> rusqlite::Result<()> {
        let tx = self.conn.transaction()?;
        upsert_files(&tx, root, files)?;
        tx.commit()
    }

    /// The most recently added or changed larger files found by the
    /// analyses of `root`, the newest first, at most `limit`. A file that
    /// was deleted since may still be listed.
    pub fn recent_files(&self, root: &str, limit: usize) -> rusqlite::Result<Vec<RecentFile>> {
        let mut stmt = self.conn.prepare(
            "SELECT path, bytes, changed_ms FROM files WHERE root = ?1
             ORDER BY changed_ms DESC, path LIMIT ?2",
        )?;
        let rows = stmt.query_map(params![root, limit as i64], |r| {
            Ok(RecentFile {
                path: r.get(0)?,
                size: u64_of(r.get(1)?),
                changed_ms: u64_of(r.get(2)?),
            })
        })?;
        rows.collect()
    }

    /// Notes how full each drive (mount point, total, free) is at `at_ms`;
    /// only what changed noticeably or is due (see [`SPACE_EVERY`]) is
    /// written. Drops what is older than [`KEEP_SPACE`]. Returns the rows
    /// written.
    pub fn record_space(
        &mut self,
        at_ms: u64,
        volumes: &[(String, u64, u64)],
    ) -> rusqlite::Result<usize> {
        let tx = self.conn.transaction()?;
        let mut written = 0;
        {
            let mut last = tx.prepare_cached(
                // The newest row up to now: one from the future (the clock
                // was ahead) must not make every check due.
                "SELECT at_ms, total, free FROM space WHERE volume = ?1 AND at_ms <= ?2
                 ORDER BY at_ms DESC LIMIT 1",
            )?;
            let mut insert =
                tx.prepare_cached("INSERT OR REPLACE INTO space VALUES (?1, ?2, ?3, ?4)")?;
            for (volume, total, free) in volumes {
                let previous = last
                    .query_row(params![volume, i64_of(at_ms)], |r| {
                        Ok((u64_of(r.get(0)?), u64_of(r.get(1)?), u64_of(r.get(2)?)))
                    })
                    .optional()?;
                let due = match previous {
                    None => true,
                    Some((when, t, f)) => {
                        at_ms.saturating_sub(when) >= SPACE_EVERY.as_millis() as u64
                            || t != *total
                            || f.abs_diff(*free) >= SPACE_CHANGE
                    }
                };
                if due {
                    insert.execute(params![
                        volume,
                        i64_of(at_ms),
                        i64_of(*total),
                        i64_of(*free)
                    ])?;
                    written += 1;
                }
            }
            let cutoff = at_ms.saturating_sub(KEEP_SPACE.as_millis() as u64);
            tx.execute("DELETE FROM space WHERE at_ms < ?1", [i64_of(cutoff)])?;
            // Thin once an hour: the newest row of each minute after a day,
            // of each SPACE_EVERY after SPACE_FINE, of each hour after
            // SPACE_COARSE.
            if at_ms / 3_600_000 != self.thinned_hour {
                self.thinned_hour = at_ms / 3_600_000;
                let full = i64_of(at_ms.saturating_sub(SPACE_FULL.as_millis() as u64));
                let fine = i64_of(at_ms.saturating_sub(SPACE_FINE.as_millis() as u64));
                let coarse = i64_of(at_ms.saturating_sub(SPACE_COARSE.as_millis() as u64));
                let thin = "DELETE FROM space WHERE at_ms >= ?1 AND at_ms < ?2
                    AND (volume, at_ms) NOT IN (
                        SELECT volume, MAX(at_ms) FROM space WHERE at_ms >= ?1 AND at_ms < ?2
                        GROUP BY volume, at_ms / ?3)";
                tx.execute(thin, params![fine, full, 60_000])?;
                tx.execute(thin, params![coarse, fine, SPACE_EVERY.as_millis() as i64])?;
                tx.execute(thin, params![0, coarse, 3_600_000])?;
            }
        }
        tx.commit()?;
        Ok(written)
    }

    /// How full `volume` was from `from_ms` to `to_ms`, oldest first, at
    /// most about `max_points` (the last value of each span); with the last
    /// value before `from_ms`, so a line can start at the left edge. A
    /// `from_ms` before the first value counts from that value.
    pub fn space_series(
        &self,
        volume: &str,
        from_ms: u64,
        to_ms: u64,
        max_points: u32,
    ) -> rusqlite::Result<Vec<SpacePoint>> {
        // Asked from before the first value (say from 0, for "everything"):
        // the points spread over what there is, not over the empty years.
        let first: Option<i64> = self.conn.query_row(
            "SELECT MIN(at_ms) FROM space WHERE volume = ?1",
            [volume],
            |r| r.get(0),
        )?;
        // Just after it, so the first value is the one "before the span".
        let from_ms = match first.map(u64_of) {
            Some(first) if first > from_ms && first < to_ms => first + 1,
            _ => from_ms,
        };
        let span = (to_ms.saturating_sub(from_ms) / u64::from(max_points.max(1))).max(1);
        let mut stmt = self.conn.prepare_cached(
            "SELECT at_ms, total, free FROM (
                 SELECT * FROM (SELECT * FROM space WHERE volume = ?1 AND at_ms < ?2
                                ORDER BY at_ms DESC LIMIT 1)
                 UNION ALL
                 SELECT * FROM space WHERE volume = ?1 AND at_ms >= ?2 AND at_ms <= ?3
                   AND at_ms IN (SELECT MAX(at_ms) FROM space
                                 WHERE volume = ?1 AND at_ms >= ?2 AND at_ms <= ?3
                                 GROUP BY (at_ms - ?2) / ?4)
             ) ORDER BY at_ms",
        )?;
        let rows = stmt.query_map(
            params![volume, i64_of(from_ms), i64_of(to_ms), i64_of(span)],
            |r| {
                Ok(SpacePoint {
                    at_ms: u64_of(r.get(0)?),
                    total_bytes: u64_of(r.get(1)?),
                    free_bytes: u64_of(r.get(2)?),
                })
            },
        )?;
        rows.collect()
    }

    /// Deletes every stored analysis, recently changed file and drive fill
    /// level.
    pub fn clear(&mut self) -> rusqlite::Result<()> {
        self.conn.execute_batch(
            "DELETE FROM folders; DELETE FROM largest; DELETE FROM scans; DELETE FROM space;
             DELETE FROM files;
             PRAGMA incremental_vacuum;",
        )
    }
}

fn upsert_files(conn: &Connection, root: &str, files: &[RecentFile]) -> rusqlite::Result<()> {
    let mut upsert = conn.prepare(
        "INSERT INTO files (root, path, bytes, changed_ms) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (root, path) DO UPDATE
         SET bytes = excluded.bytes, changed_ms = MAX(changed_ms, excluded.changed_ms)",
    )?;
    for f in files {
        upsert.execute(params![root, f.path, i64_of(f.size), i64_of(f.changed_ms)])?;
    }
    Ok(())
}

/// Which of a folder's summaries (id, time; the newest first) to drop: all
/// are kept from [`KEEP_ALL_SCANS`] before the newest, older ones only as
/// the last of their day up to [`KEEP_DAILY_SCANS`], and at most
/// [`KEEP_SCANS`].
fn scans_to_drop(stored: &[(i64, u64)]) -> Vec<i64> {
    let Some(&(_, newest)) = stored.first() else {
        return Vec::new();
    };
    const DAY: u64 = 24 * 3600 * 1000;
    let mut days = std::collections::HashSet::new();
    let mut kept = 0;
    let mut drop = Vec::new();
    for &(id, at) in stored {
        let age = newest.saturating_sub(at);
        let keep = kept < KEEP_SCANS
            && (age < KEEP_ALL_SCANS.as_millis() as u64
                || (age < KEEP_DAILY_SCANS.as_millis() as u64 && days.insert(at / DAY)));
        if keep {
            kept += 1;
        } else {
            drop.push(id);
        }
    }
    drop
}

/// Whether `child` lies inside `parent`.
fn is_inside(child: &str, parent: &str) -> bool {
    child.len() > parent.len()
        && child.starts_with(parent)
        && (parent.ends_with(['/', '\\']) || child[parent.len()..].starts_with(['/', '\\']))
}

/// How much a drive (or folder) changed between two consecutive analyses,
/// and where.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GrowthStep {
    pub before: ScanSummary,
    pub after: ScanSummary,
    /// The change in each of [`Growth::groups`], in that order, and last
    /// what none of them explains.
    pub by_group: Vec<i64>,
}

/// The growth of a drive over its stored analyses.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Growth {
    /// The folders that changed the most, the largest change first.
    pub groups: Vec<String>,
    /// Oldest first.
    pub steps: Vec<GrowthStep>,
}

/// `path` cut to at most `depth` folders below `root`.
fn group_of(root: &str, path: &str, depth: usize) -> String {
    let Some(rest) = path.get(root.len()..) else {
        return path.to_owned();
    };
    let mut seen = 0;
    let mut in_name = false;
    for (i, c) in rest.char_indices() {
        if c == '/' || c == '\\' {
            if in_name && seen == depth {
                return path[..root.len() + i].to_owned();
            }
            in_name = false;
        } else if !in_name {
            in_name = true;
            seen += 1;
        }
    }
    path.to_owned()
}

/// Each change less what its listed sub-folders explain, so the parts
/// don't overlap and add up to the outermost change.
fn own_deltas(parts: &[FolderChange]) -> Vec<(String, i64)> {
    let keys: Vec<String> = parts.iter().map(|p| key(&p.path)).collect();
    parts
        .iter()
        .enumerate()
        .map(|(i, p)| {
            let inner: i64 = (0..parts.len())
                .filter(|&j| is_inside(&keys[j], &keys[i]))
                .filter(|&j| {
                    !(0..parts.len())
                        .any(|o| is_inside(&keys[j], &keys[o]) && is_inside(&keys[o], &keys[i]))
                })
                .map(|j| parts[j].delta())
                .sum();
            (p.path.clone(), p.delta() - inner)
        })
        .collect()
}

impl StorageHistory {
    /// How `root` changed from one stored analysis to the next, over the
    /// newest `max_steps` steps: per step, the change in each of the `top`
    /// folders (cut to `depth` levels below `root`) that changed the most
    /// over all steps, and the rest. Changes below `min_change` count as
    /// the rest.
    pub fn growth(
        &self,
        root: &str,
        depth: usize,
        top: usize,
        max_steps: usize,
        min_change: u64,
    ) -> rusqlite::Result<Growth> {
        use std::collections::HashMap;
        let mut scans = self.scans(root)?;
        scans.truncate(max_steps + 1);
        scans.reverse();
        let mut steps: Vec<(ScanSummary, ScanSummary, HashMap<String, i64>)> = Vec::new();
        let mut weight: HashMap<String, (String, u64)> = HashMap::new();
        let mut old = match scans.first() {
            Some(s) => self.folders(s.id)?,
            None => return Ok(Growth::default()),
        };
        for pair in scans.windows(2) {
            let new = self.folders(pair[1].id)?;
            let parts = compare(&old, &new, min_change, usize::MAX);
            let mut groups: HashMap<String, i64> = HashMap::new();
            for (path, delta) in own_deltas(&parts) {
                if key(&path) == key(root) || delta == 0 {
                    continue;
                }
                let group = group_of(root, &path, depth);
                *groups.entry(key(&group)).or_default() += delta;
                let w = weight.entry(key(&group)).or_insert((group, 0));
                w.1 += delta.unsigned_abs();
            }
            steps.push((pair[0].clone(), pair[1].clone(), groups));
            old = new;
        }
        let mut ranked: Vec<(String, (String, u64))> = weight.into_iter().collect();
        ranked.sort_by(|a, b| b.1 .1.cmp(&a.1 .1).then_with(|| a.0.cmp(&b.0)));
        ranked.truncate(top);
        let steps = steps
            .into_iter()
            .map(|(before, after, groups)| {
                let mut by_group: Vec<i64> = ranked
                    .iter()
                    .map(|(k, _)| groups.get(k).copied().unwrap_or(0))
                    .collect();
                let total = i64_of(after.total_bytes) - i64_of(before.total_bytes);
                by_group.push(total - by_group.iter().sum::<i64>());
                GrowthStep {
                    before,
                    after,
                    by_group,
                }
            })
            .collect();
        Ok(Growth {
            groups: ranked.into_iter().map(|(_, (path, _))| path).collect(),
            steps,
        })
    }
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

    const GB: u64 = 1 << 30;
    const MIN: u64 = 60_000;

    fn vol(free: u64) -> Vec<(String, u64, u64)> {
        vec![("C:".to_owned(), 100 * GB, free)]
    }

    #[test]
    fn groups_are_cut_below_the_root() {
        assert_eq!(group_of("/d", "/d/a/b/c/e", 3), "/d/a/b/c");
        assert_eq!(group_of("/d", "/d/a", 3), "/d/a");
        assert_eq!(
            group_of("C:\\", "C:\\Users\\n\\Downloads\\x", 3),
            "C:\\Users\\n\\Downloads"
        );
    }

    #[test]
    fn growth_says_when_and_where() {
        let root = format!("{}d", sep());
        let tree = |a: u64, x: u64, b: u64| {
            scan(
                &root,
                vec![
                    node("", None, a + b, vec![1, 2]),
                    node("a", Some(0), a, vec![3]),
                    node("b", Some(0), b, vec![]),
                    node("x", Some(1), x, vec![]),
                ],
            )
        };
        let mut h = StorageHistory::open_in_memory().unwrap();
        h.save(&tree(200 * MB, 100 * MB, 100 * MB), 1000).unwrap();
        // x grew by 200 MB.
        h.save(&tree(400 * MB, 300 * MB, 100 * MB), 2000).unwrap();
        // b was emptied.
        h.save(&tree(400 * MB, 300 * MB, 0), 3000).unwrap();
        let g = h.growth(&root, 1, 5, 10, 16 * MB).unwrap();
        let a = format!("{root}{}a", sep());
        let b = format!("{root}{}b", sep());
        assert_eq!(g.groups, vec![a, b]);
        let m = MB as i64;
        let by: Vec<Vec<i64>> = g.steps.iter().map(|s| s.by_group.clone()).collect();
        assert_eq!(by, vec![vec![200 * m, 0, 0], vec![0, -100 * m, 0]]);
        assert_eq!(g.steps[0].before.at_ms, 1000);
        assert_eq!(g.steps[1].after.at_ms, 3000);
        // Only the newest step, and one group: the rest is the rest.
        let g = h.growth(&root, 1, 1, 1, 16 * MB).unwrap();
        assert_eq!(g.steps.len(), 1);
        assert_eq!(g.steps[0].by_group, vec![-100 * m, 0]);
    }

    #[test]
    fn lists_each_analysed_folder_once() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        assert!(h.roots().unwrap().is_empty());
        let root = format!("{}data", sep());
        let tree = |n: u64| scan(&root, vec![node(&root, None, n * MB, vec![])]);
        h.save(&tree(100), 1000).unwrap();
        h.save(&tree(120), 2000).unwrap();
        assert_eq!(h.roots().unwrap(), vec![root.clone()]);
        let newest = h.scans(&root).unwrap()[0].id;
        assert_eq!(h.folders(newest).unwrap(), vec![(root, 120 * MB)]);
    }

    /// A row written while the clock was far ahead must not make every
    /// later check (every 5 s) write a row until the clock catches up.
    #[test]
    fn a_row_from_the_future_does_not_force_writes() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let day = 24 * 60 * MIN;
        assert_eq!(h.record_space(10 * day, &vol(50 * GB)).unwrap(), 1);
        // The clock is corrected.
        assert_eq!(h.record_space(day, &vol(50 * GB)).unwrap(), 1);
        assert_eq!(h.record_space(day + 5_000, &vol(50 * GB)).unwrap(), 0);
        assert_eq!(h.record_space(day + 10_000, &vol(50 * GB)).unwrap(), 0);
    }

    #[test]
    fn writes_space_when_due_or_changed() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        assert_eq!(h.record_space(0, &vol(50 * GB)).unwrap(), 1);
        // A minute later, almost unchanged: nothing written.
        assert_eq!(h.record_space(MIN, &vol(50 * GB - MB)).unwrap(), 0);
        // A copy of 2 GB: written at once.
        assert_eq!(h.record_space(2 * MIN, &vol(48 * GB)).unwrap(), 1);
        // Unchanged, but due.
        assert_eq!(h.record_space(12 * MIN, &vol(48 * GB)).unwrap(), 1);
        let series = h.space_series("C:", 0, 60 * MIN, 1000).unwrap();
        let used: Vec<u64> = series.iter().map(|p| p.used_bytes() / GB).collect();
        assert_eq!(used, vec![50, 52, 52]);
        assert!(h.space_series("D:", 0, 60 * MIN, 1000).unwrap().is_empty());
    }

    #[test]
    fn fill_levels_are_thinned_with_age() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        const SEC: u64 = 1000;
        // Two days of a copy: 20 MB more every 30 seconds.
        let mut free = 900 * GB;
        let mut t = 0;
        while t < 48 * 60 * MIN {
            free -= 20 * MB;
            h.record_space(t, &[("C:".to_owned(), 1024 * GB, free)])
                .unwrap();
            t += 30 * SEC;
        }
        let day = 24 * 60 * MIN;
        let count =
            |from: u64, to: u64| h.space_series("C:", from, to, u32::MAX).unwrap().len() - 1;
        // The last day in full (every 30 s), the day before one per minute
        // (thinned at each full hour, so its last hour not yet).
        assert_eq!(count(day + MIN, 2 * day - MIN), 2877);
        assert!(count(MIN, day - 61 * MIN) <= 23 * 60);
        // A chart asks for few points.
        assert!(h.space_series("C:", 0, 2 * day, 300).unwrap().len() <= 302);
    }

    #[test]
    fn older_summaries_are_kept_one_per_day() {
        const H: u64 = 3600 * 1000;
        // Hourly for 5 days, newest first.
        let stored: Vec<(i64, u64)> = (0..120).rev().map(|h| (h as i64, h * H)).collect();
        let drop = scans_to_drop(&stored);
        let kept: Vec<u64> = stored
            .iter()
            .filter(|(id, _)| !drop.contains(id))
            .map(|(_, at)| at / H)
            .collect();
        // The last two days in full (hours 72..=119), then the last of each
        // earlier day.
        assert_eq!(kept.len(), 48 + 3);
        assert_eq!(&kept[48..], &[71, 47, 23]);
    }

    #[test]
    fn fill_levels_older_than_a_year_keep_one_per_hour() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        // A day of values every 10 minutes, then nothing for a year.
        let mut t = 0;
        while t < 24 * 60 * MIN {
            h.record_space(t, &vol(50 * GB)).unwrap();
            t += 10 * MIN;
        }
        let day = 24 * 60 * MIN;
        let later = SPACE_COARSE.as_millis() as u64 + 2 * day;
        h.record_space(later, &vol(50 * GB)).unwrap();
        // 144 values became one per hour; the new one is kept too.
        assert_eq!(h.space_series("C:", 0, day, u32::MAX).unwrap().len(), 24);
        assert_eq!(
            h.space_series("C:", later, later, u32::MAX).unwrap().len(),
            2
        );
    }

    #[test]
    fn a_series_from_the_beginning_spreads_over_what_there_is() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let start = 1_700_000_000_000;
        for i in 0..100 {
            h.record_space(start + i * 20 * MIN, &vol((50 + i) * GB))
                .unwrap();
        }
        let points = h.space_series("C:", 0, start + 2000 * MIN, 10).unwrap();
        assert!(points.len() >= 9, "{}", points.len());
        assert_eq!(points[0].at_ms, start);
    }

    #[test]
    fn a_series_starts_with_the_value_before_it() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        h.record_space(0, &vol(60 * GB)).unwrap();
        h.record_space(20 * MIN, &vol(40 * GB)).unwrap();
        h.record_space(40 * MIN, &vol(30 * GB)).unwrap();
        let at: Vec<u64> = h
            .space_series("C:", 30 * MIN, 60 * MIN, 1000)
            .unwrap()
            .iter()
            .map(|p| p.at_ms / MIN)
            .collect();
        assert_eq!(at, vec![20, 40]);
    }

    #[test]
    fn another_process_reads_the_fill_levels() {
        let dir = std::env::temp_dir().join(format!("tm-space-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        assert!(StorageHistory::open_read_only(&dir).is_err());
        let mut writer = StorageHistory::open(&dir).unwrap();
        writer.record_space(0, &vol(60 * GB)).unwrap();
        let reader = StorageHistory::open_read_only(&dir).unwrap();
        assert_eq!(reader.space_series("C:", 0, MIN, 1000).unwrap().len(), 1);
        drop((reader, writer));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn old_space_is_dropped_and_cleared() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        h.record_space(0, &vol(60 * GB)).unwrap();
        let later = KEEP_SPACE.as_millis() as u64 + MIN;
        h.record_space(later, &vol(60 * GB)).unwrap();
        assert_eq!(h.space_series("C:", 0, later, 1000).unwrap().len(), 1);
        h.clear().unwrap();
        assert!(h.space_series("C:", 0, later, 1000).unwrap().is_empty());
    }

    #[test]
    fn a_stored_analysis_can_be_looked_at_again() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let mut nodes = vec![
            node("home", None, 600 * MB, vec![1, 3, 4]),
            node("a", Some(0), 300 * MB, vec![2]),
            node("b", Some(1), 200 * MB, vec![]),
            node("c", Some(0), 100 * MB, vec![]),
            node("tiny", Some(0), MB, vec![]),
        ];
        for (n, files) in nodes.iter_mut().zip([50, 30, 20, 10, 5]) {
            n.files = files;
        }
        let mut first = scan("/home", nodes);
        first.largest_files = vec![LargeFile {
            size: 150 * MB,
            path: format!("/home{0}a{0}b{0}x.iso", sep()),
        }];
        let id = h.save(&first, 1_000).unwrap().unwrap();

        let (summary, back) = h.stored_scan(id).unwrap().unwrap();
        assert_eq!(summary.at_ms, 1_000);
        assert_eq!(back.root_path, "/home");
        let root = &back.nodes[0];
        assert_eq!((root.size, root.files), (600 * MB, 50));
        let names: Vec<_> = back
            .children(0)
            .iter()
            .map(|&c| back.nodes[c].name.clone())
            .collect();
        // The tiny folder wasn't kept: it is part of the root's own size.
        assert_eq!(names, ["a", "c"]);
        assert_eq!(root.own_size, 200 * MB);
        assert_eq!(root.own_files, 10);
        let a = back.children(0)[0];
        assert_eq!(back.nodes[a].own_size, 100 * MB);
        let b = back.nodes[a].children[0];
        assert_eq!(
            (back.nodes[b].name.as_str(), back.nodes[b].size),
            ("b", 200 * MB)
        );
        assert_eq!(
            back.path_of(b),
            std::path::Path::new("/home").join("a").join("b")
        );
        assert_eq!(back.largest_files, first.largest_files);
        assert!(h.stored_scan(id + 1).unwrap().is_none());
    }

    #[test]
    fn keeps_recently_changed_files() {
        let mut h = StorageHistory::open_in_memory().unwrap();
        let file = |path: &str, size: u64, changed_ms: u64| RecentFile {
            changed_ms,
            size,
            path: path.into(),
        };
        let day = 24 * 3600 * 1000;
        let mut first = scan("/home", vec![node("home", None, GB, vec![])]);
        first.recent_files = vec![
            file("/home/a.iso", 5 * GB, 10 * day),
            file("/home/b.zip", MB, 9 * day),
        ];
        h.save(&first, 10 * day).unwrap();

        // The next analysis finds b.zip changed and a new file.
        let mut second = scan("/home", vec![node("home", None, GB, vec![])]);
        second.recent_files = vec![
            file("/home/c.bin", 2 * MB, 12 * day),
            file("/home/b.zip", 3 * MB, 11 * day),
        ];
        h.save(&second, 12 * day).unwrap();
        let got = h.recent_files("/home", 10).unwrap();
        assert_eq!(
            got,
            vec![
                file("/home/c.bin", 2 * MB, 12 * day),
                file("/home/b.zip", 3 * MB, 11 * day),
                file("/home/a.iso", 5 * GB, 10 * day),
            ]
        );
        assert_eq!(h.recent_files("/home", 1).unwrap().len(), 1);
        assert!(h.recent_files("/other", 10).unwrap().is_empty());

        // Files that changed long ago are dropped.
        let later = 12 * day + KEEP_FILES.as_millis() as u64 - day / 2;
        h.save(&scan("/home", vec![node("home", None, GB, vec![])]), later)
            .unwrap();
        let left: Vec<_> = h
            .recent_files("/home", 10)
            .unwrap()
            .into_iter()
            .map(|f| f.path)
            .collect();
        assert_eq!(left, vec!["/home/c.bin"]);
        h.clear().unwrap();
        assert!(h.recent_files("/home", 10).unwrap().is_empty());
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
