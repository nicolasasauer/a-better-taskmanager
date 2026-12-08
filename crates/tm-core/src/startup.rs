//! Programs that start with the computer (when the user signs in), and
//! switching them on or off.
//!
//! - Windows: the `Run` keys of the registry (the user's and the
//!   machine's, 64 and 32 bit) and the Startup folders. On or off is kept
//!   where Windows' own Task Manager keeps it (`Explorer\StartupApproved`),
//!   so both always agree and nothing is deleted. The machine's entries can
//!   only be changed with administrator rights.
//! - Linux: the XDG autostart folders (`~/.config/autostart`,
//!   `/etc/xdg/autostart`). Switching an entry off writes a copy with
//!   `Hidden=true` into the user's folder – the standard way, which also
//!   works for the system's entries without root rights.

use std::fmt;

/// Whom an entry starts for.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum StartupScope {
    /// Only the current user.
    User,
    /// Every user of the computer.
    AllUsers,
}

/// Where an entry is kept.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum StartupSource {
    /// A `Run` value in the Windows registry.
    Registry,
    /// A file or shortcut in a Startup folder.
    Folder,
    /// An XDG `.desktop` file.
    Desktop,
}

/// A program that starts with the computer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StartupItem {
    /// Identifies the entry for [`set_startup_enabled`]; opaque.
    pub id: String,
    pub name: String,
    /// The command it runs, as stored.
    pub command: String,
    /// The program file, when the command names one, to match it with
    /// running processes.
    pub executable: Option<String>,
    /// Where the entry is kept: a registry key or a file.
    pub location: String,
    pub source: StartupSource,
    pub scope: StartupScope,
    pub enabled: bool,
    /// Whether this user may switch it on or off.
    pub can_change: bool,
}

#[derive(Debug)]
pub enum StartupError {
    /// The entry doesn't exist (any more).
    NotFound,
    /// Changing it needs administrator rights.
    AccessDenied,
    Unsupported,
    Os(String),
}

impl fmt::Display for StartupError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            StartupError::NotFound => f.write_str("startup entry not found"),
            StartupError::AccessDenied => f.write_str("access denied"),
            StartupError::Unsupported => f.write_str("not supported on this system"),
            StartupError::Os(e) => f.write_str(e),
        }
    }
}

impl std::error::Error for StartupError {}

/// The programs that start with the computer, sorted by name.
pub fn startup_items() -> Vec<StartupItem> {
    let mut items = imp::items();
    items.sort_by(|a, b| {
        a.name
            .to_lowercase()
            .cmp(&b.name.to_lowercase())
            .then_with(|| a.id.cmp(&b.id))
    });
    items
}

/// Switches the entry `id` (from [`StartupItem::id`]) on or off.
pub fn set_startup_enabled(id: &str, enabled: bool) -> Result<(), StartupError> {
    imp::set_enabled(id, enabled)
}

/// The program file a command line starts: the quoted first part, or the
/// part up to the first `.exe` (Windows paths often contain unquoted
/// spaces), or the first word.
pub fn executable_of(command: &str) -> Option<String> {
    let command = command.trim();
    if let Some(rest) = command.strip_prefix('"') {
        let end = rest.find('"')?;
        return Some(rest[..end].to_string()).filter(|s| !s.is_empty());
    }
    let lower = command.to_ascii_lowercase();
    if let Some(i) = lower.find(".exe") {
        let end = i + 4;
        if lower[end..].is_empty() || lower[end..].starts_with(' ') {
            return Some(command[..end].to_string());
        }
    }
    command
        .split_whitespace()
        .next()
        .map(str::to_string)
        .filter(|s| !s.is_empty())
}

#[cfg(unix)]
mod imp {
    pub(super) use super::xdg::{items, set_enabled};
}

#[cfg(not(any(unix, windows)))]
mod imp {
    use super::*;

    pub(super) fn items() -> Vec<StartupItem> {
        Vec::new()
    }

    pub(super) fn set_enabled(_: &str, _: bool) -> Result<(), StartupError> {
        Err(StartupError::Unsupported)
    }
}

/// XDG autostart (Linux and other free desktops).
#[cfg(unix)]
mod xdg {
    use super::*;
    use std::path::{Path, PathBuf};

    pub(crate) fn user_dir() -> Option<PathBuf> {
        std::env::var_os("XDG_CONFIG_HOME")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|h| Path::new(&h).join(".config")))
            .map(|c| c.join("autostart"))
    }

    pub(crate) fn system_dirs() -> Vec<PathBuf> {
        let dirs = std::env::var("XDG_CONFIG_DIRS")
            .ok()
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| "/etc/xdg".into());
        dirs.split(':')
            .filter(|d| !d.is_empty())
            .map(|d| Path::new(d).join("autostart"))
            .collect()
    }

    pub(super) fn items() -> Vec<StartupItem> {
        match user_dir() {
            Some(user) => items_in(&user, &system_dirs()),
            None => Vec::new(),
        }
    }

    pub(super) fn set_enabled(id: &str, enabled: bool) -> Result<(), StartupError> {
        let user = user_dir().ok_or(StartupError::Unsupported)?;
        set_enabled_in(&user, &system_dirs(), id, enabled)
    }

    /// The fields of a `.desktop` file's `[Desktop Entry]` group.
    #[derive(Default)]
    struct Entry {
        name: Option<String>,
        exec: Option<String>,
        hidden: bool,
        gnome_disabled: bool,
    }

    fn parse(text: &str) -> Entry {
        let mut entry = Entry::default();
        let mut in_group = false;
        for line in text.lines() {
            let line = line.trim();
            if line.starts_with('[') {
                in_group = line == "[Desktop Entry]";
                continue;
            }
            if !in_group {
                continue;
            }
            let Some((key, value)) = line.split_once('=') else {
                continue;
            };
            let (key, value) = (key.trim(), value.trim());
            match key {
                "Name" => entry.name = Some(value.to_string()),
                "Exec" => entry.exec = Some(value.to_string()),
                "Hidden" => entry.hidden = value.eq_ignore_ascii_case("true"),
                "X-GNOME-Autostart-enabled" => {
                    entry.gnome_disabled = value.eq_ignore_ascii_case("false")
                }
                _ => {}
            }
        }
        entry
    }

    fn desktop_files(dir: &Path) -> Vec<(String, PathBuf)> {
        let Ok(read) = std::fs::read_dir(dir) else {
            return Vec::new();
        };
        read.flatten()
            .filter_map(|e| {
                let name = e.file_name().to_string_lossy().into_owned();
                name.ends_with(".desktop").then(|| (name, e.path()))
            })
            .collect()
    }

    /// The system file named `file`: the first folder that has it wins.
    fn system_file(system: &[PathBuf], file: &str) -> Option<PathBuf> {
        system.iter().map(|d| d.join(file)).find(|p| p.is_file())
    }

    pub(crate) fn items_in(user: &Path, system: &[PathBuf]) -> Vec<StartupItem> {
        let mut names: Vec<String> = Vec::new();
        for (name, _) in desktop_files(user)
            .into_iter()
            .chain(system.iter().flat_map(|d| desktop_files(d)))
        {
            if !names.contains(&name) {
                names.push(name);
            }
        }
        let mut items = Vec::new();
        for file in names {
            let user_path = user.join(&file);
            let system_path = system_file(system, &file);
            // The user's file overrides the system's one of the same name.
            let Some(path) = [Some(user_path.clone()), system_path.clone()]
                .into_iter()
                .flatten()
                .find(|p| p.is_file())
            else {
                continue;
            };
            let Ok(text) = std::fs::read_to_string(&path) else {
                continue;
            };
            let entry = parse(&text);
            // A user file that only hides a system entry still shows the
            // system entry's name and command.
            let base = match (&system_path, path == user_path) {
                (Some(sys), true) if entry.exec.is_none() || entry.name.is_none() => {
                    std::fs::read_to_string(sys).ok().map(|t| parse(&t))
                }
                _ => None,
            };
            let exec = entry
                .exec
                .clone()
                .or_else(|| base.as_ref().and_then(|b| b.exec.clone()))
                .unwrap_or_default();
            let name = entry
                .name
                .clone()
                .or_else(|| base.as_ref().and_then(|b| b.name.clone()))
                .unwrap_or_else(|| file.trim_end_matches(".desktop").to_string());
            items.push(StartupItem {
                id: file.clone(),
                name,
                executable: executable_of(&exec).map(|e| resolve(&e)),
                command: exec,
                location: path.to_string_lossy().into_owned(),
                source: StartupSource::Desktop,
                scope: if system_path.is_some() {
                    StartupScope::AllUsers
                } else {
                    StartupScope::User
                },
                enabled: !entry.hidden && !entry.gnome_disabled,
                // Overrides go into the user's own folder.
                can_change: true,
            });
        }
        items
    }

    /// A program name found on `PATH`, or the name as it is.
    fn resolve(program: &str) -> String {
        if program.contains('/') {
            return program.to_string();
        }
        std::env::var_os("PATH")
            .and_then(|paths| {
                std::env::split_paths(&paths)
                    .map(|p| p.join(program))
                    .find(|p| p.is_file())
            })
            .map(|p| p.to_string_lossy().into_owned())
            .unwrap_or_else(|| program.to_string())
    }

    /// `text` with the `[Desktop Entry]` keys set to `values` (`None`
    /// removes a key).
    fn with_keys(text: &str, values: &[(&str, Option<&str>)]) -> String {
        let mut out = Vec::new();
        let mut in_group = false;
        let mut group_seen = false;
        let mut done: Vec<String> = Vec::new();
        let flush = |out: &mut Vec<String>, done: &mut Vec<String>| {
            for (key, value) in values {
                if let (false, Some(v)) = (done.iter().any(|d| d == key), value) {
                    out.push(format!("{key}={v}"));
                    done.push(key.to_string());
                }
            }
        };
        for line in text.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with('[') {
                if in_group {
                    flush(&mut out, &mut done);
                }
                in_group = trimmed == "[Desktop Entry]";
                group_seen |= in_group;
                out.push(line.to_string());
                continue;
            }
            if in_group {
                if let Some((key, _)) = trimmed.split_once('=') {
                    if let Some((k, v)) = values.iter().find(|(k, _)| *k == key.trim()) {
                        if let Some(v) = v {
                            out.push(format!("{k}={v}"));
                        }
                        done.push(k.to_string());
                        continue;
                    }
                }
            }
            out.push(line.to_string());
        }
        if !group_seen {
            out.insert(0, "[Desktop Entry]".to_string());
            in_group = true;
        }
        if in_group {
            flush(&mut out, &mut done);
        }
        out.join("\n") + "\n"
    }

    pub(crate) fn set_enabled_in(
        user: &Path,
        system: &[PathBuf],
        id: &str,
        enabled: bool,
    ) -> Result<(), StartupError> {
        if id.contains('/') || !id.ends_with(".desktop") {
            return Err(StartupError::NotFound);
        }
        let user_path = user.join(id);
        let source = if user_path.is_file() {
            user_path.clone()
        } else {
            system_file(system, id).ok_or(StartupError::NotFound)?
        };
        let text = std::fs::read_to_string(&source).map_err(|e| StartupError::Os(e.to_string()))?;
        let new = if enabled {
            let gnome = parse(&text).gnome_disabled.then_some("true");
            let mut keys = vec![("Hidden", None)];
            if gnome.is_some() {
                keys.push(("X-GNOME-Autostart-enabled", gnome));
            }
            with_keys(&text, &keys)
        } else {
            with_keys(&text, &[("Hidden", Some("true"))])
        };
        std::fs::create_dir_all(user).map_err(|e| StartupError::Os(e.to_string()))?;
        std::fs::write(&user_path, new).map_err(|e| match e.kind() {
            std::io::ErrorKind::PermissionDenied => StartupError::AccessDenied,
            _ => StartupError::Os(e.to_string()),
        })
    }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use std::os::windows::ffi::{OsStrExt, OsStringExt};
    use std::path::{Path, PathBuf};
    use windows_sys::Win32::Foundation::{ERROR_ACCESS_DENIED, ERROR_SUCCESS, FILETIME};
    use windows_sys::Win32::System::Environment::ExpandEnvironmentStringsW;
    use windows_sys::Win32::System::Registry::{
        RegCloseKey, RegEnumValueW, RegOpenKeyExW, RegQueryValueExW, RegSetKeyValueW, HKEY,
        HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_CREATE_SUB_KEY, KEY_READ, KEY_SET_VALUE,
        KEY_WOW64_64KEY, REG_BINARY, REG_EXPAND_SZ, REG_SZ,
    };
    use windows_sys::Win32::System::SystemInformation::GetSystemTimeAsFileTime;

    const RUN: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
    const RUN32: &str = r"Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run";
    const APPROVED: &str = r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved";
    const EXPLORER: &str = r"Software\Microsoft\Windows\CurrentVersion\Explorer";

    fn wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s).encode_wide().chain([0]).collect()
    }

    fn from_wide(s: &[u16]) -> String {
        let end = s.iter().position(|&c| c == 0).unwrap_or(s.len());
        std::ffi::OsString::from_wide(&s[..end])
            .to_string_lossy()
            .into_owned()
    }

    fn expand(s: &str) -> String {
        let src = wide(s);
        let mut buf = vec![0u16; 1024];
        // SAFETY: both buffers are valid; the size is passed.
        let n =
            unsafe { ExpandEnvironmentStringsW(src.as_ptr(), buf.as_mut_ptr(), buf.len() as u32) };
        if n == 0 || n as usize > buf.len() {
            return s.to_string();
        }
        from_wide(&buf)
    }

    /// An open registry key, closed on drop.
    struct Key(HKEY);

    impl Key {
        fn open(root: HKEY, path: &str, access: u32) -> Result<Key, u32> {
            let path = wide(path);
            let mut key: HKEY = std::ptr::null_mut();
            // SAFETY: valid string and out pointer.
            let rc = unsafe { RegOpenKeyExW(root, path.as_ptr(), 0, access, &mut key) };
            if rc == ERROR_SUCCESS {
                Ok(Key(key))
            } else {
                Err(rc)
            }
        }

        /// The string values (name, data) of the key.
        fn strings(&self) -> Vec<(String, String)> {
            let mut out = Vec::new();
            for index in 0.. {
                let mut name = vec![0u16; 16384];
                let mut name_len = name.len() as u32;
                let mut data = vec![0u8; 65536];
                let mut data_len = data.len() as u32;
                let mut kind = 0u32;
                // SAFETY: buffers and their sizes are valid.
                let rc = unsafe {
                    RegEnumValueW(
                        self.0,
                        index,
                        name.as_mut_ptr(),
                        &mut name_len,
                        std::ptr::null(),
                        &mut kind,
                        data.as_mut_ptr(),
                        &mut data_len,
                    )
                };
                if rc != ERROR_SUCCESS {
                    break;
                }
                if kind != REG_SZ && kind != REG_EXPAND_SZ {
                    continue;
                }
                let units: Vec<u16> = data[..data_len as usize]
                    .chunks_exact(2)
                    .map(|c| u16::from_le_bytes([c[0], c[1]]))
                    .collect();
                let name = from_wide(&name[..name_len as usize]);
                if name.is_empty() {
                    continue; // the key's default value
                }
                out.push((name, from_wide(&units)));
            }
            out
        }

        fn binary(&self, name: &str) -> Option<Vec<u8>> {
            let name = wide(name);
            let mut data = vec![0u8; 64];
            let mut len = data.len() as u32;
            let mut kind = 0u32;
            // SAFETY: buffers and their sizes are valid.
            let rc = unsafe {
                RegQueryValueExW(
                    self.0,
                    name.as_ptr(),
                    std::ptr::null(),
                    &mut kind,
                    data.as_mut_ptr(),
                    &mut len,
                )
            };
            (rc == ERROR_SUCCESS && kind == REG_BINARY).then(|| data[..len as usize].to_vec())
        }
    }

    impl Drop for Key {
        fn drop(&mut self) {
            // SAFETY: the key was opened by RegOpenKeyExW.
            unsafe { RegCloseKey(self.0) };
        }
    }

    /// A place startup entries come from.
    #[derive(Clone, Copy)]
    enum Place {
        UserRun,
        MachineRun,
        MachineRun32,
        UserFolder,
        MachineFolder,
    }

    impl Place {
        const ALL: [Place; 5] = [
            Place::UserRun,
            Place::MachineRun,
            Place::MachineRun32,
            Place::UserFolder,
            Place::MachineFolder,
        ];

        fn tag(self) -> &'static str {
            match self {
                Place::UserRun => "hkcu-run",
                Place::MachineRun => "hklm-run",
                Place::MachineRun32 => "hklm-run32",
                Place::UserFolder => "user-folder",
                Place::MachineFolder => "common-folder",
            }
        }

        fn from_tag(tag: &str) -> Option<Place> {
            Place::ALL.into_iter().find(|p| p.tag() == tag)
        }

        fn root(self) -> HKEY {
            match self {
                Place::UserRun | Place::UserFolder => HKEY_CURRENT_USER,
                _ => HKEY_LOCAL_MACHINE,
            }
        }

        fn scope(self) -> StartupScope {
            match self {
                Place::UserRun | Place::UserFolder => StartupScope::User,
                _ => StartupScope::AllUsers,
            }
        }

        /// Where Windows keeps on/off for this place.
        fn approved(self) -> String {
            let sub = match self {
                Place::UserRun | Place::MachineRun => "Run",
                Place::MachineRun32 => "Run32",
                Place::UserFolder | Place::MachineFolder => "StartupFolder",
            };
            format!(r"{APPROVED}\{sub}")
        }

        fn folder(self) -> Option<PathBuf> {
            let base = match self {
                Place::UserFolder => std::env::var_os("APPDATA")?,
                Place::MachineFolder => std::env::var_os("ProgramData")?,
                _ => return None,
            };
            Some(Path::new(&base).join(r"Microsoft\Windows\Start Menu\Programs\Startup"))
        }

        fn location(self) -> String {
            match self {
                Place::UserRun => format!(r"HKEY_CURRENT_USER\{RUN}"),
                Place::MachineRun => format!(r"HKEY_LOCAL_MACHINE\{RUN}"),
                Place::MachineRun32 => format!(r"HKEY_LOCAL_MACHINE\{RUN32}"),
                _ => self
                    .folder()
                    .map(|f| f.to_string_lossy().into_owned())
                    .unwrap_or_default(),
            }
        }

        /// (value name in StartupApproved, name shown, command)
        fn entries(self) -> Vec<(String, String, String)> {
            match self {
                Place::UserRun | Place::MachineRun | Place::MachineRun32 => {
                    let path = if matches!(self, Place::MachineRun32) {
                        RUN32
                    } else {
                        RUN
                    };
                    Key::open(self.root(), path, KEY_READ | KEY_WOW64_64KEY)
                        .map(|k| k.strings())
                        .unwrap_or_default()
                        .into_iter()
                        .map(|(name, command)| (name.clone(), name, command))
                        .collect()
                }
                Place::UserFolder | Place::MachineFolder => {
                    let Some(dir) = self.folder() else {
                        return Vec::new();
                    };
                    let Ok(read) = std::fs::read_dir(&dir) else {
                        return Vec::new();
                    };
                    read.flatten()
                        .filter(|e| e.path().is_file())
                        .filter_map(|e| {
                            let file = e.file_name().to_string_lossy().into_owned();
                            if file.eq_ignore_ascii_case("desktop.ini") {
                                return None;
                            }
                            let shown = Path::new(&file)
                                .file_stem()
                                .map(|s| s.to_string_lossy().into_owned())
                                .unwrap_or_else(|| file.clone());
                            Some((file, shown, e.path().to_string_lossy().into_owned()))
                        })
                        .collect()
                }
            }
        }

        /// Whether this user may write the place's on/off values.
        fn writable(self) -> bool {
            match self.root() {
                r if r == HKEY_CURRENT_USER => true,
                root => Key::open(
                    root,
                    EXPLORER,
                    KEY_SET_VALUE | KEY_CREATE_SUB_KEY | KEY_WOW64_64KEY,
                )
                .is_ok(),
            }
        }
    }

    /// Windows' convention: an even first byte (or no value) means on.
    fn approved_enabled(value: Option<&[u8]>) -> bool {
        value.and_then(|v| v.first()).is_none_or(|b| b & 1 == 0)
    }

    pub(super) fn items() -> Vec<StartupItem> {
        let mut items = Vec::new();
        for place in Place::ALL {
            let entries = place.entries();
            if entries.is_empty() {
                continue;
            }
            let approved =
                Key::open(place.root(), &place.approved(), KEY_READ | KEY_WOW64_64KEY).ok();
            let can_change = place.writable();
            for (value, name, command) in entries {
                let state = approved.as_ref().and_then(|k| k.binary(&value));
                let is_link = command.to_ascii_lowercase().ends_with(".lnk");
                items.push(StartupItem {
                    id: format!("{}|{value}", place.tag()),
                    name,
                    executable: if matches!(place, Place::UserFolder | Place::MachineFolder) {
                        // Shortcuts point elsewhere; other files are the program.
                        (!is_link).then(|| command.clone())
                    } else {
                        executable_of(&command).map(|e| expand(&e))
                    },
                    command,
                    location: place.location(),
                    source: if matches!(place, Place::UserFolder | Place::MachineFolder) {
                        StartupSource::Folder
                    } else {
                        StartupSource::Registry
                    },
                    scope: place.scope(),
                    enabled: approved_enabled(state.as_deref()),
                    can_change,
                });
            }
        }
        items
    }

    pub(super) fn set_enabled(id: &str, enabled: bool) -> Result<(), StartupError> {
        let (tag, value) = id.split_once('|').ok_or(StartupError::NotFound)?;
        let place = Place::from_tag(tag).ok_or(StartupError::NotFound)?;
        if !place.entries().iter().any(|(v, _, _)| v == value) {
            return Err(StartupError::NotFound);
        }
        // 12 bytes: a flag (2 = on, 3 = off), then when it was switched off.
        let mut data = [0u8; 12];
        data[0] = if enabled { 2 } else { 3 };
        if !enabled {
            let mut now = FILETIME {
                dwLowDateTime: 0,
                dwHighDateTime: 0,
            };
            // SAFETY: valid out pointer.
            unsafe { GetSystemTimeAsFileTime(&mut now) };
            data[4..8].copy_from_slice(&now.dwLowDateTime.to_le_bytes());
            data[8..12].copy_from_slice(&now.dwHighDateTime.to_le_bytes());
        }
        let key = wide(&place.approved());
        let name = wide(value);
        // SAFETY: valid strings and data; creates the key if missing.
        let rc = unsafe {
            RegSetKeyValueW(
                place.root(),
                key.as_ptr(),
                name.as_ptr(),
                REG_BINARY,
                data.as_ptr().cast(),
                data.len() as u32,
            )
        };
        match rc {
            ERROR_SUCCESS => Ok(()),
            ERROR_ACCESS_DENIED => Err(StartupError::AccessDenied),
            rc => Err(StartupError::Os(
                std::io::Error::from_raw_os_error(rc as i32).to_string(),
            )),
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        use windows_sys::Win32::System::Registry::{RegDeleteKeyValueW, RegSetKeyValueW};

        #[test]
        fn approved_flags() {
            assert!(approved_enabled(None));
            assert!(approved_enabled(Some(&[2, 0, 0])));
            assert!(approved_enabled(Some(&[6, 0])));
            assert!(!approved_enabled(Some(&[3, 0, 0])));
            assert!(!approved_enabled(Some(&[7])));
        }

        #[test]
        fn a_users_run_entry_is_switched_off_and_on() {
            let name = format!("tm-core-test-{}", std::process::id());
            let run = wide(RUN);
            let value = wide(&name);
            let command = wide(r#""C:\Program Files\Test App\test.exe" --minimized"#);
            // SAFETY: valid strings and data.
            let rc = unsafe {
                RegSetKeyValueW(
                    HKEY_CURRENT_USER,
                    run.as_ptr(),
                    value.as_ptr(),
                    REG_SZ,
                    command.as_ptr().cast(),
                    (command.len() * 2) as u32,
                )
            };
            assert_eq!(rc, ERROR_SUCCESS);
            let cleanup = || unsafe {
                RegDeleteKeyValueW(HKEY_CURRENT_USER, run.as_ptr(), value.as_ptr());
                let approved = wide(&Place::UserRun.approved());
                RegDeleteKeyValueW(HKEY_CURRENT_USER, approved.as_ptr(), value.as_ptr());
            };
            let find = || {
                startup_items()
                    .into_iter()
                    .find(|i| i.name == name)
                    .expect("entry listed")
            };
            let result = std::panic::catch_unwind(|| {
                let item = find();
                assert!(item.enabled);
                assert!(item.can_change);
                assert_eq!(item.scope, StartupScope::User);
                assert_eq!(
                    item.executable.as_deref(),
                    Some(r"C:\Program Files\Test App\test.exe")
                );
                set_startup_enabled(&item.id, false).unwrap();
                assert!(!find().enabled);
                set_startup_enabled(&item.id, true).unwrap();
                assert!(find().enabled);
                assert!(matches!(
                    set_startup_enabled("hkcu-run|tm-core-missing", false),
                    Err(StartupError::NotFound)
                ));
            });
            cleanup();
            result.unwrap();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_the_program_of_a_command() {
        assert_eq!(
            executable_of(r#""C:\Program Files\App\app.exe" --min"#).as_deref(),
            Some(r"C:\Program Files\App\app.exe")
        );
        assert_eq!(
            executable_of(r"C:\Program Files\App\app.exe /background").as_deref(),
            Some(r"C:\Program Files\App\app.exe")
        );
        assert_eq!(
            executable_of("/usr/bin/nextcloud --background").as_deref(),
            Some("/usr/bin/nextcloud")
        );
        assert_eq!(executable_of("  ").as_deref(), None);
        assert_eq!(executable_of(r#""""#).as_deref(), None);
    }

    #[cfg(unix)]
    mod xdg {
        use super::super::xdg::{items_in, set_enabled_in};
        use super::super::*;
        use std::fs;
        use std::path::PathBuf;

        struct Dirs {
            root: PathBuf,
            user: PathBuf,
            system: Vec<PathBuf>,
        }

        impl Drop for Dirs {
            fn drop(&mut self) {
                let _ = fs::remove_dir_all(&self.root);
            }
        }

        fn dirs(tag: &str) -> Dirs {
            let root =
                std::env::temp_dir().join(format!("tm-startup-{tag}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&root);
            let user = root.join("user/autostart");
            let system = vec![root.join("sys1/autostart"), root.join("sys2/autostart")];
            for d in std::iter::once(&user).chain(&system) {
                fs::create_dir_all(d).unwrap();
            }
            Dirs { root, user, system }
        }

        fn desktop(name: &str, exec: &str, extra: &str) -> String {
            format!("[Desktop Entry]\nType=Application\nName={name}\nExec={exec}\n{extra}")
        }

        #[test]
        fn lists_user_and_system_entries() {
            let d = dirs("list");
            fs::write(
                d.user.join("mine.desktop"),
                desktop("Mine", "/opt/mine/run --quiet", ""),
            )
            .unwrap();
            fs::write(
                d.system[0].join("sync.desktop"),
                desktop("Sync", "sync-daemon", "X-GNOME-Autostart-enabled=false\n"),
            )
            .unwrap();
            fs::write(d.system[1].join("sync.desktop"), desktop("Other", "x", "")).unwrap();
            fs::write(d.system[1].join("README"), "not an entry").unwrap();

            let items = items_in(&d.user, &d.system);
            assert_eq!(items.len(), 2);
            let mine = items.iter().find(|i| i.id == "mine.desktop").unwrap();
            assert_eq!(mine.name, "Mine");
            assert_eq!(mine.scope, StartupScope::User);
            assert_eq!(mine.executable.as_deref(), Some("/opt/mine/run"));
            assert!(mine.enabled);
            let sync = items.iter().find(|i| i.id == "sync.desktop").unwrap();
            assert_eq!(sync.name, "Sync", "the first system folder wins");
            assert_eq!(sync.scope, StartupScope::AllUsers);
            assert!(!sync.enabled);
            assert!(sync.can_change);
        }

        #[test]
        fn switching_a_system_entry_writes_a_user_override() {
            let d = dirs("toggle");
            let system_file = d.system[0].join("tray.desktop");
            let original = desktop("Tray", "tray-app", "[Desktop Action New]\nName=New\n");
            fs::write(&system_file, &original).unwrap();

            set_enabled_in(&d.user, &d.system, "tray.desktop", false).unwrap();
            assert_eq!(
                fs::read_to_string(&system_file).unwrap(),
                original,
                "untouched"
            );
            let user_file = fs::read_to_string(d.user.join("tray.desktop")).unwrap();
            assert!(user_file.contains("Hidden=true"));
            // The key lands in the entry's own group, not in an action.
            assert!(user_file.find("Hidden=true") < user_file.find("[Desktop Action New]"));
            let item = &items_in(&d.user, &d.system)[0];
            assert!(!item.enabled);
            assert_eq!(item.name, "Tray");
            assert_eq!(item.scope, StartupScope::AllUsers);

            set_enabled_in(&d.user, &d.system, "tray.desktop", true).unwrap();
            assert!(items_in(&d.user, &d.system)[0].enabled);
            assert!(!fs::read_to_string(d.user.join("tray.desktop"))
                .unwrap()
                .contains("Hidden"));
        }

        #[test]
        fn switching_on_clears_the_gnome_flag() {
            let d = dirs("gnome");
            fs::write(
                d.user.join("a.desktop"),
                desktop("A", "a", "X-GNOME-Autostart-enabled=false\n"),
            )
            .unwrap();
            set_enabled_in(&d.user, &d.system, "a.desktop", true).unwrap();
            assert!(items_in(&d.user, &d.system)[0].enabled);
        }

        #[test]
        fn unknown_or_odd_ids_are_refused() {
            let d = dirs("ids");
            for id in ["missing.desktop", "../x.desktop", "a.txt"] {
                assert!(matches!(
                    set_enabled_in(&d.user, &d.system, id, false),
                    Err(StartupError::NotFound)
                ));
            }
        }
    }
}
