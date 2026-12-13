//! Cleanup suggestions for a storage scan: space that can be freed without
//! losing data – caches, temporary files, crash dumps, the recycle bin and
//! build folders of projects that haven't been touched for a while.
//!
//! Suggestions only: nothing is removed until [`clean`] is called for one
//! of them, and only known locations are ever offered. Removing goes through
//! the recycle bin, so it can be undone.

use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

use crate::storage::StorageScan;

/// Smallest suggestion worth showing.
pub const MIN_SIZE: u64 = 1 << 20;
/// A project's build folder is suggested once the project has been left
/// alone this long.
pub const UNTOUCHED_FOR: Duration = Duration::from_secs(30 * 24 * 60 * 60);
/// Temporary files are only offered and removed once they are this old:
/// younger ones may belong to an installer or a program that is running.
pub const TEMP_MIN_AGE: Duration = Duration::from_secs(24 * 60 * 60);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CleanupKind {
    BrowserCache,
    Thumbnails,
    /// Downloaded packages of a developer tool (npm, pip, Cargo, …).
    PackageCache,
    Temp,
    CrashDumps,
    WindowsUpdate,
    RecycleBin,
    /// `target/`, `node_modules/`, … of a project left alone for a while.
    BuildFolder,
}

/// What [`clean`] does with a suggestion.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CleanupMode {
    /// Moves everything inside the folder to the recycle bin; the folder
    /// itself stays, as the program that uses it expects it.
    Contents,
    /// Moves the folder itself to the recycle bin.
    Folder,
    /// Empties the recycle bin the suggestion names (one drive's on
    /// Windows, one trash folder elsewhere) – the one step that can't be
    /// undone.
    EmptyRecycleBin,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CleanupSuggestion {
    pub kind: CleanupKind,
    /// The program or project it belongs to ("Firefox", "npm", a project
    /// folder name); empty where the kind says it all.
    pub name: String,
    pub path: PathBuf,
    pub size: u64,
    pub files: u64,
    /// For build folders: days since the project was last changed.
    pub untouched_days: Option<u32>,
    /// Removing it needs administrator rights the app doesn't have.
    pub needs_admin: bool,
    pub mode: CleanupMode,
}

/// What [`clean`] achieved.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CleanResult {
    /// Items moved to the recycle bin (or removed from it).
    pub moved: u64,
    /// Items that couldn't be moved, typically because they're in use.
    pub failed: u64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CleanError {
    /// The folder is no longer there.
    NotFound,
    AccessDenied,
    /// The path is a link; it's never followed.
    Refused,
    Failed(String),
}

/// A location that is safe to clean, where it exists.
struct Known {
    kind: CleanupKind,
    name: &'static str,
    path: PathBuf,
    mode: CleanupMode,
}

/// Build folders: folder name, and the files that mark the project they
/// belong to (any of them).
const BUILD_FOLDERS: &[(&str, &[&str])] = &[
    ("target", &["Cargo.toml"]),
    ("node_modules", &["package.json"]),
    (".dart_tool", &["pubspec.yaml"]),
    (
        "build",
        &["pubspec.yaml", "build.gradle", "build.gradle.kts"],
    ),
    (
        ".gradle",
        &["build.gradle", "build.gradle.kts", "settings.gradle"],
    ),
    ("__pycache__", &["pyproject.toml", "setup.py"]),
];

/// Suggestions within a finished scan, largest first. Sizes come from the
/// scan; only build folders cost a few extra file-system lookups.
pub fn suggestions(scan: &StorageScan) -> Vec<CleanupSuggestion> {
    suggestions_with(scan, &known_locations(), SystemTime::now())
}

fn suggestions_with(
    scan: &StorageScan,
    known: &[Known],
    now: SystemTime,
) -> Vec<CleanupSuggestion> {
    let mut out = Vec::new();
    for k in known {
        let Some(node) = find(scan, &k.path) else {
            continue;
        };
        let n = &scan.nodes[node];
        // Temporary files: only what `clean` will take, see TEMP_MIN_AGE.
        let (size, files) = if k.kind == CleanupKind::Temp {
            old_contents(scan, node, &k.path, now)
        } else {
            (n.size, n.files)
        };
        out.push(CleanupSuggestion {
            kind: k.kind,
            name: k.name.to_string(),
            path: k.path.clone(),
            size,
            files,
            untouched_days: None,
            needs_admin: k.kind == CleanupKind::WindowsUpdate
                && !crate::capabilities::is_elevated(),
            mode: k.mode,
        });
    }
    out.extend(build_folders(scan, known, now));
    if let Some(bin) = recycle_bin(scan) {
        out.push(bin);
    }
    out.retain(|s| s.size >= MIN_SIZE);
    out.sort_by_key(|s| std::cmp::Reverse(s.size));
    out
}

fn build_folders(scan: &StorageScan, known: &[Known], now: SystemTime) -> Vec<CleanupSuggestion> {
    let mut picked: Vec<usize> = Vec::new();
    let mut out = Vec::new();
    // Nodes are in scan order, so a parent comes before its children.
    for (id, node) in scan.nodes.iter().enumerate() {
        let Some(parent) = node.parent else { continue };
        let Some((_, markers)) = BUILD_FOLDERS.iter().find(|(name, _)| *name == node.name) else {
            continue;
        };
        if node.size < MIN_SIZE || has_ancestor_in(scan, id, &picked) {
            continue;
        }
        let path = scan.path_of(id);
        if known.iter().any(|k| path.starts_with(&k.path)) {
            continue;
        }
        let project = scan.path_of(parent);
        let Some(marker) = markers
            .iter()
            .map(|m| project.join(m))
            .find(|m| m.is_file())
        else {
            continue; // not a recognised project: never offered
        };
        let changed = [&marker, &project, &path]
            .iter()
            .filter_map(|p| p.metadata().and_then(|m| m.modified()).ok())
            .max();
        let Some(age) = changed.and_then(|c| now.duration_since(c).ok()) else {
            continue;
        };
        if age < UNTOUCHED_FOR {
            continue;
        }
        picked.push(id);
        out.push(CleanupSuggestion {
            kind: CleanupKind::BuildFolder,
            name: scan.nodes[parent].name.clone(),
            path,
            size: node.size,
            files: node.files,
            untouched_days: Some((age.as_secs() / 86_400) as u32),
            needs_admin: false,
            mode: CleanupMode::Folder,
        });
    }
    out
}

/// Whether a file or folder was created and last changed at least `age`
/// before `now`. Unknown times count as young: when in doubt, it stays.
fn older_than(meta: &std::fs::Metadata, now: SystemTime, age: Duration) -> bool {
    // An unpacked file keeps the change time from its archive, so the time
    // it was created here counts too (where the file system tells).
    let newest = match (meta.modified().ok(), meta.created().ok()) {
        (Some(m), Some(c)) => Some(m.max(c)),
        (m, c) => m.or(c),
    };
    newest
        .and_then(|t| now.duration_since(t).ok())
        .is_some_and(|d| d >= age)
}

/// Bytes and files of the entries directly in `path` (the scan's `node`)
/// that are at least [`TEMP_MIN_AGE`] old.
fn old_contents(scan: &StorageScan, node: usize, path: &Path, now: SystemTime) -> (u64, u64) {
    let Ok(entries) = std::fs::read_dir(path) else {
        return (0, 0);
    };
    let (mut size, mut files) = (0, 0);
    for entry in entries.flatten() {
        let Ok(meta) = std::fs::symlink_metadata(entry.path()) else {
            continue;
        };
        if !older_than(&meta, now, TEMP_MIN_AGE) {
            continue;
        }
        if meta.is_dir() {
            let name = entry.file_name();
            let child = scan.nodes[node].children.iter().find(|&&c| {
                let n = &scan.nodes[c].name;
                name.to_str().is_some_and(|name| {
                    if cfg!(windows) {
                        n.eq_ignore_ascii_case(name)
                    } else {
                        n == name
                    }
                })
            });
            if let Some(&c) = child {
                size += scan.nodes[c].size;
                files += scan.nodes[c].files;
            }
        } else {
            size += meta.len();
            files += 1;
        }
    }
    (size, files)
}

fn has_ancestor_in(scan: &StorageScan, node: usize, set: &[usize]) -> bool {
    let mut cur = scan.nodes[node].parent;
    while let Some(i) = cur {
        if set.contains(&i) {
            return true;
        }
        cur = scan.nodes[i].parent;
    }
    false
}

/// The node of `path` in the scan, if the scan covers it.
pub fn find(scan: &StorageScan, path: &Path) -> Option<usize> {
    let rest = path.strip_prefix(&scan.root_path).ok().or_else(|| {
        // Drive letters and folder names don't depend on case on Windows.
        if !cfg!(windows) {
            return None;
        }
        let p = path.to_str()?;
        let root = &scan.root_path;
        let head = p.get(..root.len())?;
        head.eq_ignore_ascii_case(root)
            .then(|| Path::new(&p[root.len()..]))
    })?;
    let rest = rest
        .strip_prefix(std::path::MAIN_SEPARATOR_STR)
        .unwrap_or(rest);
    let mut node = 0;
    if scan.nodes.is_empty() {
        return None;
    }
    for part in rest.components() {
        let name = part.as_os_str().to_str()?;
        node = *scan.nodes[node].children.iter().find(|&&c| {
            let n = &scan.nodes[c].name;
            if cfg!(windows) {
                n.eq_ignore_ascii_case(name)
            } else {
                n == name
            }
        })?;
    }
    Some(node)
}

/// Moves a suggestion to the recycle bin, or empties the recycle bin it
/// names.
pub fn clean(s: &CleanupSuggestion) -> Result<CleanResult, CleanError> {
    clean_at(s, SystemTime::now())
}

fn clean_at(s: &CleanupSuggestion, now: SystemTime) -> Result<CleanResult, CleanError> {
    if s.mode == CleanupMode::EmptyRecycleBin {
        return empty_recycle_bin(&s.path);
    }
    let meta = std::fs::symlink_metadata(&s.path).map_err(io_error)?;
    if meta.file_type().is_symlink() || !meta.is_dir() {
        return Err(CleanError::Refused);
    }
    match s.mode {
        CleanupMode::Folder => move_to_trash(&s.path).map(|()| CleanResult {
            moved: 1,
            failed: 0,
        }),
        _ => {
            let mut result = CleanResult::default();
            for entry in std::fs::read_dir(&s.path).map_err(io_error)? {
                let Ok(entry) = entry else {
                    result.failed += 1;
                    continue;
                };
                // Young temporary files stay: something may be using them.
                if s.kind == CleanupKind::Temp
                    && !std::fs::symlink_metadata(entry.path())
                        .is_ok_and(|m| older_than(&m, now, TEMP_MIN_AGE))
                {
                    continue;
                }
                match move_to_trash(&entry.path()) {
                    Ok(()) => result.moved += 1,
                    Err(_) => result.failed += 1,
                }
            }
            if result.moved == 0 && result.failed > 0 {
                return Err(CleanError::Failed(format!(
                    "{} items in use",
                    result.failed
                )));
            }
            Ok(result)
        }
    }
}

/// Whether an item of the system's recycle bins lies in `bin`: on Windows
/// the bin of one drive (`C:\$Recycle.Bin`, told by where the item came
/// from), elsewhere one trash folder (told by where its record is kept).
#[cfg_attr(any(target_os = "macos", target_os = "android"), allow(dead_code))]
fn in_bin(bin: &Path, id: &std::ffi::OsStr, original_parent: &Path) -> bool {
    if cfg!(windows) {
        let Some(drive) = bin.parent().and_then(|d| d.to_str()) else {
            return false;
        };
        let from = original_parent.to_string_lossy();
        from.get(..drive.len())
            .is_some_and(|head| head.eq_ignore_ascii_case(drive))
    } else {
        Path::new(id).starts_with(bin)
    }
}

/// Empties `bin` only – other drives' bins and other trash folders keep
/// what they hold, as the suggestion showed the size of this one.
fn empty_recycle_bin(bin: &Path) -> Result<CleanResult, CleanError> {
    #[cfg(any(
        windows,
        all(unix, not(target_os = "macos"), not(target_os = "android"))
    ))]
    {
        let items: Vec<_> = trash::os_limited::list()
            .map_err(trash_error)?
            .into_iter()
            .filter(|i| in_bin(bin, &i.id, &i.original_parent))
            .collect();
        let count = items.len() as u64;
        trash::os_limited::purge_all(items).map_err(trash_error)?;
        Ok(CleanResult {
            moved: count,
            failed: 0,
        })
    }
    #[cfg(not(any(
        windows,
        all(unix, not(target_os = "macos"), not(target_os = "android"))
    )))]
    {
        let _ = bin;
        Err(CleanError::Failed("unsupported".into()))
    }
}

/// Moves one file or folder to the recycle bin. Android has no recycle bin
/// (and the app is only a remote viewer there).
#[cfg(not(target_os = "android"))]
fn move_to_trash(path: &std::path::Path) -> Result<(), CleanError> {
    #[cfg(target_os = "macos")]
    {
        // The default asks Finder by AppleScript, which needs an automation
        // permission and a logged-in Finder; the file manager call needs
        // neither (but offers no "Put Back").
        use trash::macos::{DeleteMethod, TrashContextExtMacos};
        let mut ctx = trash::TrashContext::default();
        ctx.set_delete_method(DeleteMethod::NsFileManager);
        ctx.delete(path).map_err(trash_error)
    }
    #[cfg(not(target_os = "macos"))]
    trash::delete(path).map_err(trash_error)
}

#[cfg(target_os = "android")]
fn move_to_trash(_path: &std::path::Path) -> Result<(), CleanError> {
    Err(CleanError::Failed("unsupported".into()))
}

fn io_error(e: std::io::Error) -> CleanError {
    match e.kind() {
        std::io::ErrorKind::NotFound => CleanError::NotFound,
        std::io::ErrorKind::PermissionDenied => CleanError::AccessDenied,
        _ => CleanError::Failed(e.to_string()),
    }
}

#[cfg(not(target_os = "android"))]
fn trash_error(e: trash::Error) -> CleanError {
    let text = e.to_string();
    if text.contains("ermission") || text.contains("denied") {
        CleanError::AccessDenied
    } else {
        CleanError::Failed(text)
    }
}

fn env_path(name: &str) -> Option<PathBuf> {
    std::env::var_os(name)
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
}

/// Subfolders of `dir` (browser profiles), for `dir/<profile>/<rest>`.
#[cfg(windows)]
fn profiles(dir: &Path, rest: &[&str]) -> Vec<PathBuf> {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return Vec::new();
    };
    entries
        .flatten()
        .map(|e| rest.iter().fold(e.path(), |p, r| p.join(r)))
        .filter(|p| p.is_dir())
        .collect()
}

#[cfg(windows)]
fn known_locations() -> Vec<Known> {
    use CleanupKind::*;
    use CleanupMode::Contents;
    let mut out = Vec::new();
    let mut add = |kind, name, path: PathBuf| {
        out.push(Known {
            kind,
            name,
            path,
            mode: Contents,
        })
    };
    if let Some(local) = env_path("LOCALAPPDATA") {
        for (name, base) in [
            ("Chrome", local.join(r"Google\Chrome\User Data")),
            ("Edge", local.join(r"Microsoft\Edge\User Data")),
            (
                "Brave",
                local.join(r"BraveSoftware\Brave-Browser\User Data"),
            ),
        ] {
            for p in profiles(&base, &["Cache"]) {
                add(BrowserCache, name, p);
            }
            for p in profiles(&base, &["Code Cache"]) {
                add(BrowserCache, name, p);
            }
        }
        for p in profiles(&local.join(r"Mozilla\Firefox\Profiles"), &["cache2"]) {
            add(BrowserCache, "Firefox", p);
        }
        add(CrashDumps, "", local.join("CrashDumps"));
        add(
            CrashDumps,
            "",
            local.join(r"Microsoft\Windows\WER\ReportArchive"),
        );
        add(PackageCache, "pip", local.join(r"pip\cache"));
        add(PackageCache, "npm", local.join("npm-cache"));
        add(PackageCache, "Yarn", local.join(r"Yarn\Cache"));
        add(PackageCache, "NuGet", local.join(r"NuGet\v3-cache"));
    }
    if let Some(home) = env_path("USERPROFILE") {
        add(PackageCache, "Cargo", home.join(r".cargo\registry\cache"));
        add(PackageCache, "Gradle", home.join(r".gradle\caches"));
    }
    if let Some(temp) = env_path("TEMP") {
        add(Temp, "", temp);
    }
    if let Some(windows) = env_path("SystemRoot") {
        add(
            WindowsUpdate,
            "",
            windows.join(r"SoftwareDistribution\Download"),
        );
    }
    out
}

#[cfg(not(windows))]
fn known_locations() -> Vec<Known> {
    use CleanupKind::*;
    use CleanupMode::Contents;
    let Some(home) = env_path("HOME") else {
        return Vec::new();
    };
    let cache = env_path("XDG_CACHE_HOME").unwrap_or_else(|| home.join(".cache"));
    let data = env_path("XDG_DATA_HOME").unwrap_or_else(|| home.join(".local/share"));
    let mut out = Vec::new();
    let mut add = |kind, name, path: PathBuf| {
        out.push(Known {
            kind,
            name,
            path,
            mode: Contents,
        })
    };
    add(BrowserCache, "Firefox", cache.join("mozilla/firefox"));
    add(BrowserCache, "Chrome", cache.join("google-chrome"));
    add(BrowserCache, "Chromium", cache.join("chromium"));
    add(BrowserCache, "Brave", cache.join("BraveSoftware"));
    add(Thumbnails, "", cache.join("thumbnails"));
    add(PackageCache, "pip", cache.join("pip"));
    add(PackageCache, "Yarn", cache.join("yarn"));
    add(PackageCache, "npm", home.join(".npm/_cacache"));
    add(PackageCache, "Cargo", home.join(".cargo/registry/cache"));
    add(PackageCache, "Gradle", home.join(".gradle/caches"));
    out.push(Known {
        kind: RecycleBin,
        name: "",
        path: data.join("Trash"),
        mode: CleanupMode::EmptyRecycleBin,
    });
    out
}

/// Windows: the recycle bin of a scanned drive, which the scan itself can't
/// read (it holds other users' folders).
#[cfg(windows)]
fn recycle_bin(scan: &StorageScan) -> Option<CleanupSuggestion> {
    use windows_sys::Win32::UI::Shell::{SHQueryRecycleBinW, SHQUERYRBINFO};
    let root = Path::new(&scan.root_path);
    // Only for a whole drive, such as "C:\".
    if root.parent().is_some() {
        return None;
    }
    let wide: Vec<u16> = scan.root_path.encode_utf16().chain([0]).collect();
    let mut info = SHQUERYRBINFO {
        cbSize: std::mem::size_of::<SHQUERYRBINFO>() as u32,
        i64Size: 0,
        i64NumItems: 0,
    };
    // SAFETY: `wide` is NUL-terminated, `info` is sized as required.
    if unsafe { SHQueryRecycleBinW(wide.as_ptr(), &mut info) } != 0 {
        return None;
    }
    Some(CleanupSuggestion {
        kind: CleanupKind::RecycleBin,
        name: String::new(),
        path: root.join("$Recycle.Bin"),
        size: info.i64Size.max(0) as u64,
        files: info.i64NumItems.max(0) as u64,
        untouched_days: None,
        needs_admin: false,
        mode: CleanupMode::EmptyRecycleBin,
    })
}

#[cfg(not(windows))]
fn recycle_bin(_scan: &StorageScan) -> Option<CleanupSuggestion> {
    None // A known location on Linux, see `known_locations`.
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::storage::scan;
    use std::fs;
    use std::sync::atomic::AtomicBool;

    fn write(path: &Path, bytes: usize) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, vec![0u8; bytes]).unwrap();
    }

    fn scanned(root: &Path) -> StorageScan {
        scan(root, &AtomicBool::new(false), |_| {}).unwrap()
    }

    fn later(days: u64) -> SystemTime {
        SystemTime::now() + Duration::from_secs(days * 86_400)
    }

    const MB: usize = 1 << 20;

    #[test]
    fn finds_folders_in_the_scan() {
        let dir = tempfile::tempdir().unwrap();
        write(&dir.path().join("a/b/c.bin"), 10);
        let s = scanned(dir.path());
        let node = find(&s, &dir.path().join("a/b")).unwrap();
        assert_eq!(s.path_of(node), dir.path().join("a/b"));
        assert_eq!(find(&s, &dir.path().join("a/x")), None);
        assert_eq!(find(&s, Path::new("/elsewhere")), None);
    }

    #[test]
    fn offers_known_caches_with_their_size() {
        let dir = tempfile::tempdir().unwrap();
        let cache = dir.path().join("cache/pip");
        write(&cache.join("wheels/x.whl"), 2 * MB);
        write(&dir.path().join("cache/tiny/x"), 10);
        let known = [
            Known {
                kind: CleanupKind::PackageCache,
                name: "pip",
                path: cache.clone(),
                mode: CleanupMode::Contents,
            },
            Known {
                kind: CleanupKind::Thumbnails,
                name: "",
                path: dir.path().join("cache/tiny"),
                mode: CleanupMode::Contents,
            },
            Known {
                kind: CleanupKind::Temp,
                name: "",
                path: dir.path().join("missing"),
                mode: CleanupMode::Contents,
            },
        ];
        let found = suggestions_with(&scanned(dir.path()), &known, SystemTime::now());
        assert_eq!(found.len(), 1, "too small and missing ones are left out");
        assert_eq!(found[0].name, "pip");
        assert_eq!(found[0].size, 2 * MB as u64);
        assert_eq!(found[0].files, 1);
    }

    #[test]
    fn offers_build_folders_of_projects_left_alone() {
        let dir = tempfile::tempdir().unwrap();
        let project = dir.path().join("old-project");
        write(&project.join("Cargo.toml"), 10);
        write(&project.join("target/debug/big"), 3 * MB);
        // Nested build folders are part of the outer one.
        write(
            &project.join("target/debug/node_modules/x/package.json"),
            10,
        );
        // A "target" folder without a Cargo.toml isn't a Rust project.
        write(&dir.path().join("photos/target/img.jpg"), 3 * MB);

        let s = scanned(dir.path());
        assert!(
            suggestions_with(&s, &[], SystemTime::now()).is_empty(),
            "recently changed"
        );

        let found = suggestions_with(&s, &[], later(40));
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].kind, CleanupKind::BuildFolder);
        assert_eq!(found[0].name, "old-project");
        assert_eq!(found[0].path, project.join("target"));
        assert_eq!(found[0].mode, CleanupMode::Folder);
        assert!(found[0].untouched_days.unwrap() >= 39);
    }

    /// Leaves two tiny files in the recycle bin of whoever runs the tests.
    #[test]
    fn moves_the_contents_to_the_recycle_bin_and_keeps_the_folder() {
        let dir = tempfile::tempdir().unwrap();
        let cache = dir.path().join("cache");
        write(&cache.join("a.bin"), 10);
        write(&cache.join("sub/b.bin"), 10);
        let s = CleanupSuggestion {
            kind: CleanupKind::Thumbnails,
            name: String::new(),
            path: cache.clone(),
            size: 20,
            files: 2,
            untouched_days: None,
            needs_admin: false,
            mode: CleanupMode::Contents,
        };
        let result = clean(&s).unwrap();
        assert_eq!(
            result,
            CleanResult {
                moved: 2,
                failed: 0
            }
        );
        assert!(cache.is_dir(), "the folder itself stays");
        assert_eq!(fs::read_dir(&cache).unwrap().count(), 0);
    }

    #[test]
    fn empties_only_the_bin_the_suggestion_names() {
        use std::ffi::OsStr;
        if cfg!(windows) {
            let bin = Path::new(r"D:\$Recycle.Bin");
            let id = OsStr::new("anything");
            assert!(in_bin(bin, id, Path::new(r"D:\photos\2024")));
            assert!(in_bin(bin, id, Path::new(r"d:\")), "any case");
            assert!(
                !in_bin(bin, id, Path::new(r"C:\Users\me\Documents")),
                "another drive's bin is left alone"
            );
            assert!(!in_bin(bin, id, Path::new("")));
        } else {
            let bin = Path::new("/home/me/.local/share/Trash");
            let from = Path::new("/home/me/Documents");
            let here = OsStr::new("/home/me/.local/share/Trash/info/a.trashinfo");
            let usb = OsStr::new("/media/usb/.Trash-1000/info/a.trashinfo");
            let alike = OsStr::new("/home/me/.local/share/Trash2/info/a.trashinfo");
            assert!(in_bin(bin, here, from));
            assert!(!in_bin(bin, usb, from), "another drive's trash stays");
            assert!(!in_bin(bin, alike, from), "whole folder names only");
        }
    }

    fn temp_suggestion(path: &Path) -> CleanupSuggestion {
        CleanupSuggestion {
            kind: CleanupKind::Temp,
            name: String::new(),
            path: path.to_path_buf(),
            size: 0,
            files: 0,
            untouched_days: None,
            needs_admin: false,
            mode: CleanupMode::Contents,
        }
    }

    #[test]
    fn offers_only_temporary_files_older_than_a_day() {
        let dir = tempfile::tempdir().unwrap();
        let temp = dir.path().join("temp");
        write(&temp.join("setup/payload.bin"), 2 * MB);
        write(&temp.join("log.txt"), MB);
        let known = [Known {
            kind: CleanupKind::Temp,
            name: "",
            path: temp.clone(),
            mode: CleanupMode::Contents,
        }];
        let s = scanned(dir.path());
        assert!(
            suggestions_with(&s, &known, SystemTime::now()).is_empty(),
            "just written: an installer may be running"
        );
        let found = suggestions_with(&s, &known, later(2));
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].size, 3 * MB as u64);
        assert_eq!(found[0].files, 2);
    }

    /// Leaves two tiny files in the recycle bin of whoever runs the tests.
    #[test]
    fn keeps_temporary_files_younger_than_a_day() {
        let dir = tempfile::tempdir().unwrap();
        let temp = dir.path().join("temp");
        write(&temp.join("setup/payload.bin"), 10);
        write(&temp.join("log.txt"), 10);
        let s = temp_suggestion(&temp);

        let now = clean_at(&s, SystemTime::now()).unwrap();
        assert_eq!(now, CleanResult::default(), "nothing moved, nothing failed");
        assert!(temp.join("setup/payload.bin").is_file());
        assert!(temp.join("log.txt").is_file());

        let later = clean_at(&s, later(2)).unwrap();
        assert_eq!(later.moved, 2);
        assert_eq!(fs::read_dir(&temp).unwrap().count(), 0);
    }

    #[test]
    fn refuses_links() {
        let dir = tempfile::tempdir().unwrap();
        let s = CleanupSuggestion {
            kind: CleanupKind::Temp,
            name: String::new(),
            path: dir.path().join("missing"),
            size: 0,
            files: 0,
            untouched_days: None,
            needs_admin: false,
            mode: CleanupMode::Contents,
        };
        assert_eq!(clean(&s), Err(CleanError::NotFound));
        #[cfg(unix)]
        {
            let target = dir.path().join("real");
            fs::create_dir(&target).unwrap();
            std::os::unix::fs::symlink(&target, dir.path().join("link")).unwrap();
            let link = CleanupSuggestion {
                path: dir.path().join("link"),
                ..s
            };
            assert_eq!(clean(&link), Err(CleanError::Refused));
        }
    }
}
