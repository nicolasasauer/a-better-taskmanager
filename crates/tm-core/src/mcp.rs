//! What the app and its MCP server (`tm-mcp`) share: which commands an AI
//! assistant may use, and where the app keeps its history.
//!
//! The app writes the settings, the server reads them before every request,
//! so a change in the app applies at once. The file is plain `key=value`
//! text in the user's configuration folder:
//!
//! ```text
//! access=read
//! disabled=process_details,file_users
//! history_dir=/home/me/.local/share/io.github.abettertaskmanager
//! ```

use std::io;
use std::path::{Path, PathBuf};

/// Name of the server program, shipped next to the app.
pub const SERVER_EXE: &str = if cfg!(windows) {
    "tm-mcp.exe"
} else {
    "tm-mcp"
};

const SETTINGS_FILE: &str = "mcp.conf";

/// The commands that only read, in the order the app lists them.
pub const READ_TOOLS: &[&str] = &[
    "system_overview",
    "list_processes",
    "process_details",
    "network_connections",
    "history",
    "processes_at",
    "events",
    "file_users",
    "startup_programs",
    "services",
    "storage_overview",
    "storage_folders",
    "storage_changes",
];

/// How far an assistant may go. Writing always includes reading.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum McpAccess {
    /// The server answers no command. The default.
    #[default]
    Off,
    /// The reading commands.
    Read,
    /// Reading, and the commands that change something (each confirmed in
    /// the app). None exists yet.
    ReadWrite,
}

impl McpAccess {
    fn name(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Read => "read",
            Self::ReadWrite => "write",
        }
    }

    fn parse(name: &str) -> Self {
        match name {
            "read" => Self::Read,
            "write" => Self::ReadWrite,
            _ => Self::Off,
        }
    }
}

/// Which commands an assistant may use.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct McpSettings {
    /// How far assistants may go; off unless the user turns it on.
    pub access: McpAccess,
    /// Commands turned off one by one.
    pub disabled: Vec<String>,
    /// The app's history (its support folder), once the app has run.
    pub history_dir: Option<PathBuf>,
}

impl McpSettings {
    /// Whether `tool` may be used now.
    pub fn allows(&self, tool: &str) -> bool {
        READ_TOOLS.contains(&tool)
            && self.access != McpAccess::Off
            && !self.disabled.iter().any(|d| d == tool)
    }

    /// Reads the settings file; missing or unreadable means the defaults.
    pub fn load_from(path: &Path) -> Self {
        std::fs::read_to_string(path)
            .map(|text| Self::parse(&text))
            .unwrap_or_default()
    }

    /// Writes the settings file (via a temporary file, so the server never
    /// reads half of it).
    pub fn save_to(&self, path: &Path) -> io::Result<()> {
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        let tmp = path.with_extension("conf.tmp");
        std::fs::write(&tmp, self.to_text())?;
        std::fs::rename(&tmp, path)
    }

    fn parse(text: &str) -> Self {
        let mut s = Self::default();
        for line in text.lines() {
            let Some((key, value)) = line.split_once('=') else {
                continue;
            };
            match key.trim() {
                "access" => s.access = McpAccess::parse(value.trim()),
                // Before the access level, `read=true` was the default and
                // the app wrote it on every start, so it says nothing about
                // a choice: it stays off until turned on.
                "disabled" => {
                    s.disabled = value
                        .split(',')
                        .map(str::trim)
                        .filter(|t| !t.is_empty())
                        .map(String::from)
                        .collect();
                }
                "history_dir" if !value.is_empty() => s.history_dir = Some(value.into()),
                _ => {}
            }
        }
        s
    }

    fn to_text(&self) -> String {
        let mut text = format!(
            "# Written by GlassTask; change it in the app's settings.\n\
             access={}\ndisabled={}\n",
            self.access.name(),
            self.disabled.join(",")
        );
        if let Some(dir) = &self.history_dir {
            text += &format!("history_dir={}\n", dir.display());
        }
        text
    }
}

/// The user's configuration folder for this app: `%APPDATA%` on Windows,
/// `~/Library/Application Support` on macOS, `$XDG_CONFIG_HOME` (or
/// `~/.config`) elsewhere.
pub fn config_dir() -> Option<PathBuf> {
    let base = if cfg!(windows) {
        std::env::var_os("APPDATA").map(PathBuf::from)
    } else if cfg!(target_os = "macos") {
        std::env::var_os("HOME").map(|h| PathBuf::from(h).join("Library/Application Support"))
    } else {
        std::env::var_os("XDG_CONFIG_HOME")
            .filter(|v| !v.is_empty())
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
    };
    Some(base?.join("a-better-taskmanager"))
}

/// Where the settings are kept.
pub fn settings_path() -> Option<PathBuf> {
    Some(config_dir()?.join(SETTINGS_FILE))
}

/// The current settings (the defaults if the app never saved any).
pub fn load() -> McpSettings {
    settings_path()
        .map(|p| McpSettings::load_from(&p))
        .unwrap_or_default()
}

/// Saves the settings.
pub fn save(settings: &McpSettings) -> io::Result<()> {
    let path = settings_path().ok_or_else(|| io::Error::other("no configuration folder"))?;
    settings.save_to(&path)
}

/// Records where the app keeps its history, keeping the other settings.
/// Written only when it changed.
pub fn remember_history_dir(dir: &Path) -> io::Result<()> {
    let mut settings = load();
    if settings.history_dir.as_deref() == Some(dir) {
        return Ok(());
    }
    settings.history_dir = Some(dir.to_path_buf());
    save(&settings)
}

/// The server program shipped next to the running program, if any. In the
/// Windows app package (MSIX) that is the command `tm-mcp.exe`: the
/// package's own folder can't be started from outside, its alias can.
pub fn bundled_server() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let path = exe.parent()?.join(SERVER_EXE);
    if !path.is_file() {
        return None;
    }
    Some(if is_packaged(&exe) {
        PathBuf::from(SERVER_EXE)
    } else {
        path
    })
}

/// Whether `exe` runs from an installed Windows app package.
fn is_packaged(exe: &Path) -> bool {
    exe.components().any(|c| {
        c.as_os_str()
            .to_str()
            .is_some_and(|s| s.eq_ignore_ascii_case("WindowsApps"))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_a_file_with_windows_line_endings() {
        let s = McpSettings::parse("access=read\r\nhistory_dir=/d\r\n");
        assert_eq!(s.history_dir.as_deref(), Some(std::path::Path::new("/d")));
    }

    #[test]
    fn off_by_default() {
        let s = McpSettings::default();
        assert_eq!(s.access, McpAccess::Off);
        assert!(READ_TOOLS.iter().all(|t| !s.allows(t)));
    }

    #[test]
    fn reading_and_writing_allow_every_reading_command() {
        for access in [McpAccess::Read, McpAccess::ReadWrite] {
            let s = McpSettings {
                access,
                ..Default::default()
            };
            assert!(READ_TOOLS.iter().all(|t| s.allows(t)));
            assert!(!s.allows("end_process"), "only known commands");
        }
    }

    #[test]
    fn the_master_switch_and_single_commands_turn_tools_off() {
        let mut s = McpSettings {
            access: McpAccess::Read,
            disabled: vec!["process_details".into()],
            ..Default::default()
        };
        assert!(!s.allows("process_details"));
        assert!(s.allows("list_processes"));
        s.access = McpAccess::Off;
        assert!(READ_TOOLS.iter().all(|t| !s.allows(t)));
    }

    #[test]
    fn saves_and_loads_the_settings() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("sub").join(SETTINGS_FILE);
        assert_eq!(McpSettings::load_from(&path), McpSettings::default());
        let s = McpSettings {
            access: McpAccess::ReadWrite,
            disabled: vec!["services".into(), "events".into()],
            history_dir: Some(dir.path().join("a b")),
        };
        s.save_to(&path).unwrap();
        assert_eq!(McpSettings::load_from(&path), s);
        assert!(!path.with_extension("conf.tmp").exists());
    }

    #[test]
    fn ignores_what_it_does_not_know() {
        let s = McpSettings::parse("# comment\naccess = read\nfoo=bar\ndisabled=,events,\n");
        assert_eq!(s.access, McpAccess::Read);
        assert_eq!(s.disabled, ["events"]);
        assert_eq!(s.history_dir, None);
        assert_eq!(McpSettings::parse("access=sideways").access, McpAccess::Off);
    }

    #[test]
    fn knows_an_app_package_by_its_folder() {
        assert!(is_packaged(Path::new(
            "C:/Program Files/WindowsApps/ABetterTaskmanager_1.0.0.0_x64__abc/app.exe"
        )));
        assert!(is_packaged(Path::new("/x/windowsapps/y/app.exe")));
        assert!(!is_packaged(Path::new(
            "C:/Apps/a-better-taskmanager/app.exe"
        )));
    }

    #[test]
    fn the_old_read_switch_turns_into_off() {
        for old in ["read=true\n", "read=false\n"] {
            assert_eq!(McpSettings::parse(old).access, McpAccess::Off);
        }
    }
}
