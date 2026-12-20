//! Starting the app itself when the user signs in.
//!
//! - Windows, app package (Store): the package's startup task
//!   ([`STARTUP_TASK_ID`], declared in the package manifest). Windows keeps
//!   its on/off state; a user who switched it off in Windows' settings can
//!   only switch it on there again.
//! - Windows, unpacked: a `Run` value in the user's registry. Windows' own
//!   Task Manager can switch it off (`Explorer\StartupApproved`); switching
//!   it on here switches it on there too.
//! - Linux: an XDG autostart file in `~/.config/autostart`.
//!
//! The app is started with [`AUTOSTART_ARGUMENT`], so it can open
//! minimised.

use std::path::Path;

/// The argument the app gets when it is started at sign-in.
pub const AUTOSTART_ARGUMENT: &str = "--autostart";

/// The startup task in the app package's manifest (`msix_config` in
/// `app/pubspec.yaml`).
pub const STARTUP_TASK_ID: &str = "GlassTaskStartup";

/// The name of the `Run` value and of the autostart file.
#[cfg_attr(any(target_os = "macos", target_os = "android"), allow(dead_code))]
const ENTRY_NAME: &str = "GlassTask";

/// Whether the app starts when the user signs in.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AutostartState {
    Off,
    On,
    /// Switched off in the system's settings, where only the user can
    /// switch it on again (Windows: Settings > Apps > Startup).
    OffInSystemSettings,
    /// Set by an administrator's policy, on or off.
    ManagedOn,
    ManagedOff,
    /// Not possible here (macOS, Android, a sandboxed Linux package, an
    /// app package without the startup task).
    Unsupported,
}

impl AutostartState {
    /// Whether the app starts at sign-in.
    pub fn is_on(self) -> bool {
        matches!(self, AutostartState::On | AutostartState::ManagedOn)
    }
}

/// Whether the app starts when the user signs in. An entry that points at a
/// program that no longer exists (the app's folder was moved) is pointed at
/// this one.
pub fn autostart_state() -> AutostartState {
    imp::state()
}

/// Switches starting at sign-in on or off; returns the state afterwards,
/// which can differ from the one asked for (switched off in the system's
/// settings, or managed by policy).
pub fn set_autostart(enabled: bool) -> Result<AutostartState, String> {
    imp::set(enabled)
}

/// The command line that starts `program` at sign-in, as Windows' `Run`
/// values keep it.
#[cfg_attr(not(windows), allow(dead_code))]
fn run_command(program: &Path) -> String {
    format!("\"{}\" {AUTOSTART_ARGUMENT}", program.display())
}

/// `s` as one argument of a `.desktop` file's `Exec` key: quoted, with the
/// characters the specification reserves escaped, and `%` doubled (field
/// codes).
#[cfg_attr(
    not(all(unix, not(target_os = "macos"), not(target_os = "android"))),
    allow(dead_code)
)]
fn desktop_exec_argument(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' | '`' | '$' | '\\' => {
                out.push('\\');
                out.push(c);
            }
            '%' => out.push_str("%%"),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// The autostart file that starts `program`.
#[cfg_attr(
    not(all(unix, not(target_os = "macos"), not(target_os = "android"))),
    allow(dead_code)
)]
fn desktop_file(program: &Path) -> String {
    format!(
        "[Desktop Entry]\n\
         Type=Application\n\
         Name={ENTRY_NAME}\n\
         Exec={} {AUTOSTART_ARGUMENT}\n\
         Terminal=false\n\
         X-GNOME-Autostart-enabled=true\n",
        desktop_exec_argument(&program.to_string_lossy())
    )
}

/// The program of a `.desktop` file's `Exec` value: the first argument,
/// unquoted and unescaped.
#[cfg_attr(
    not(all(unix, not(target_os = "macos"), not(target_os = "android"))),
    allow(dead_code)
)]
fn desktop_exec_program(exec: &str) -> Option<String> {
    let exec = exec.trim();
    let mut out = String::new();
    if let Some(rest) = exec.strip_prefix('"') {
        let mut chars = rest.chars();
        loop {
            match chars.next()? {
                '"' => break,
                '\\' => out.push(chars.next()?),
                c => out.push(c),
            }
        }
    } else {
        out.push_str(exec.split_whitespace().next()?);
    }
    Some(out.replace("%%", "%")).filter(|s| !s.is_empty())
}

/// Whether an autostart file's text starts its program: not hidden, not
/// switched off in GNOME's way.
#[cfg_attr(
    not(all(unix, not(target_os = "macos"), not(target_os = "android"))),
    allow(dead_code)
)]
fn desktop_enabled(text: &str) -> bool {
    !text.lines().any(|l| {
        let l = l.trim().replace(' ', "");
        l.eq_ignore_ascii_case("Hidden=true")
            || l.eq_ignore_ascii_case("X-GNOME-Autostart-enabled=false")
    })
}

#[cfg(all(unix, not(target_os = "macos"), not(target_os = "android")))]
mod imp {
    use super::*;
    use std::path::PathBuf;

    /// `~/.config/autostart`, or `None` where the app can't start itself
    /// (sandboxed packages start through their own launcher).
    fn folder() -> Option<PathBuf> {
        if std::env::var_os("FLATPAK_ID").is_some() || std::env::var_os("SNAP").is_some() {
            return None;
        }
        let config = std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
        Some(config.join("autostart"))
    }

    /// The program to start: an AppImage starts through its own file.
    fn program() -> Option<PathBuf> {
        std::env::var_os("APPIMAGE")
            .map(PathBuf::from)
            .or_else(|| std::env::current_exe().ok())
    }

    pub(super) fn state() -> AutostartState {
        match (folder(), program()) {
            (Some(dir), Some(program)) => state_in(&dir, &program),
            _ => AutostartState::Unsupported,
        }
    }

    pub(super) fn set(enabled: bool) -> Result<AutostartState, String> {
        match (folder(), program()) {
            (Some(dir), Some(program)) => set_in(&dir, &program, enabled),
            _ => Ok(AutostartState::Unsupported),
        }
    }

    fn file(dir: &Path) -> PathBuf {
        dir.join(format!("{}.desktop", ENTRY_NAME.to_lowercase()))
    }

    pub(super) fn state_in(dir: &Path, program: &Path) -> AutostartState {
        let Ok(text) = std::fs::read_to_string(file(dir)) else {
            return AutostartState::Off;
        };
        if !desktop_enabled(&text) {
            return AutostartState::Off;
        }
        let exec = text
            .lines()
            .find_map(|l| l.trim().strip_prefix("Exec="))
            .and_then(desktop_exec_program);
        // Moved: start this copy instead of nothing.
        if exec.is_none_or(|e| !Path::new(&e).exists()) {
            let _ = std::fs::write(file(dir), desktop_file(program));
        }
        AutostartState::On
    }

    pub(super) fn set_in(
        dir: &Path,
        program: &Path,
        enabled: bool,
    ) -> Result<AutostartState, String> {
        let path = file(dir);
        if enabled {
            std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
            std::fs::write(&path, desktop_file(program)).map_err(|e| e.to_string())?;
        } else {
            match std::fs::remove_file(&path) {
                Err(e) if e.kind() != std::io::ErrorKind::NotFound => return Err(e.to_string()),
                _ => {}
            }
        }
        Ok(state_in(dir, program))
    }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use std::os::windows::ffi::OsStrExt;
    use windows::core::HSTRING;
    use windows::ApplicationModel::{StartupTask, StartupTaskState};
    use windows_sys::Win32::Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS};
    use windows_sys::Win32::Storage::Packaging::Appx::GetCurrentPackageFullName;
    use windows_sys::Win32::System::Com::CoIncrementMTAUsage;
    use windows_sys::Win32::System::Registry::{
        RegDeleteKeyValueW, RegGetValueW, RegSetKeyValueW, HKEY_CURRENT_USER, REG_SZ, RRF_RT_REG_SZ,
    };

    const RUN: &str = r"Software\Microsoft\Windows\CurrentVersion\Run";
    /// The entry's id in [`crate::startup_items`].
    const STARTUP_ITEM: &str = "hkcu-run|GlassTask";

    fn wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s).encode_wide().chain([0]).collect()
    }

    fn os_error(rc: u32) -> String {
        std::io::Error::from_raw_os_error(rc as i32).to_string()
    }

    /// Whether the app runs from an app package (then registry writes go to
    /// the package's own copy, which Windows doesn't start from).
    fn packaged() -> bool {
        let mut len = 0u32;
        // SAFETY: asks for the length only; no buffer is written.
        let rc = unsafe { GetCurrentPackageFullName(&mut len, std::ptr::null_mut()) };
        // APPMODEL_ERROR_NO_PACKAGE = 15700; else ERROR_INSUFFICIENT_BUFFER.
        rc != 15700
    }

    pub(super) fn state() -> AutostartState {
        if packaged() {
            task_state()
        } else {
            run_state()
        }
    }

    pub(super) fn set(enabled: bool) -> Result<AutostartState, String> {
        if packaged() {
            set_task(enabled)
        } else {
            set_run(enabled)
        }
    }

    // -- App package: the startup task --------------------------------

    fn task() -> windows::core::Result<StartupTask> {
        // The bridge's threads have no COM apartment; this keeps the
        // process's shared one alive, which they then use.
        static MTA: std::sync::Once = std::sync::Once::new();
        MTA.call_once(|| {
            let mut cookie = std::ptr::null_mut();
            // SAFETY: valid out pointer; the cookie is kept for good.
            unsafe { CoIncrementMTAUsage(&mut cookie) };
        });
        StartupTask::GetAsync(&HSTRING::from(STARTUP_TASK_ID))?.join()
    }

    fn from_task(state: StartupTaskState) -> AutostartState {
        match state {
            StartupTaskState::Enabled => AutostartState::On,
            StartupTaskState::DisabledByUser => AutostartState::OffInSystemSettings,
            StartupTaskState::DisabledByPolicy => AutostartState::ManagedOff,
            StartupTaskState::EnabledByPolicy => AutostartState::ManagedOn,
            _ => AutostartState::Off,
        }
    }

    fn task_state() -> AutostartState {
        task()
            .and_then(|t| t.State())
            .map(from_task)
            .unwrap_or(AutostartState::Unsupported)
    }

    fn set_task(enabled: bool) -> Result<AutostartState, String> {
        let Ok(task) = task() else {
            return Ok(AutostartState::Unsupported);
        };
        let result = if enabled {
            task.RequestEnableAsync().and_then(|op| op.join())
        } else {
            task.Disable().and_then(|()| task.State())
        };
        result.map(from_task).map_err(|e| e.message())
    }

    // -- Unpacked: the user's Run key ---------------------------------

    fn run_value() -> Option<String> {
        let key = wide(RUN);
        let name = wide(ENTRY_NAME);
        let mut buf = vec![0u16; 2048];
        let mut len = (buf.len() * 2) as u32;
        // SAFETY: valid strings, buffer and size.
        let rc = unsafe {
            RegGetValueW(
                HKEY_CURRENT_USER,
                key.as_ptr(),
                name.as_ptr(),
                RRF_RT_REG_SZ,
                std::ptr::null_mut(),
                buf.as_mut_ptr().cast(),
                &mut len,
            )
        };
        if rc != ERROR_SUCCESS {
            return None;
        }
        let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
        Some(String::from_utf16_lossy(&buf[..end]))
    }

    fn write_run_value(program: &Path) -> Result<(), String> {
        let key = wide(RUN);
        let name = wide(ENTRY_NAME);
        let data = wide(&run_command(program));
        // SAFETY: valid strings and data; creates the key if missing.
        let rc = unsafe {
            RegSetKeyValueW(
                HKEY_CURRENT_USER,
                key.as_ptr(),
                name.as_ptr(),
                REG_SZ,
                data.as_ptr().cast(),
                (data.len() * 2) as u32,
            )
        };
        if rc == ERROR_SUCCESS {
            Ok(())
        } else {
            Err(os_error(rc))
        }
    }

    /// Whether Windows' Task Manager lets the Run value start.
    fn approved() -> bool {
        crate::startup_items()
            .into_iter()
            .find(|i| i.id == STARTUP_ITEM)
            .is_none_or(|i| i.enabled)
    }

    fn run_state() -> AutostartState {
        let Some(command) = run_value() else {
            return AutostartState::Off;
        };
        if !approved() {
            return AutostartState::Off;
        }
        // The app's folder was moved: start this copy instead of nothing.
        let points_nowhere = crate::executable_of(&command).is_none_or(|e| !Path::new(&e).exists());
        if points_nowhere {
            if let Ok(program) = std::env::current_exe() {
                let _ = write_run_value(&program);
            }
        }
        AutostartState::On
    }

    fn set_run(enabled: bool) -> Result<AutostartState, String> {
        if enabled {
            let program = std::env::current_exe().map_err(|e| e.to_string())?;
            write_run_value(&program)?;
            if !approved() {
                crate::set_startup_enabled(STARTUP_ITEM, true).map_err(|e| e.to_string())?;
            }
        } else {
            let key = wide(RUN);
            let name = wide(ENTRY_NAME);
            // SAFETY: valid strings.
            let rc = unsafe { RegDeleteKeyValueW(HKEY_CURRENT_USER, key.as_ptr(), name.as_ptr()) };
            if rc != ERROR_SUCCESS && rc != ERROR_FILE_NOT_FOUND {
                return Err(os_error(rc));
            }
        }
        Ok(run_state())
    }
}

#[cfg(any(target_os = "macos", target_os = "android", not(any(unix, windows))))]
mod imp {
    use super::*;

    pub(super) fn state() -> AutostartState {
        AutostartState::Unsupported
    }

    pub(super) fn set(_enabled: bool) -> Result<AutostartState, String> {
        Ok(AutostartState::Unsupported)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn windows_command_quotes_the_program() {
        assert_eq!(
            run_command(Path::new(r"C:\Program Files\GlassTask\glasstask.exe")),
            r#""C:\Program Files\GlassTask\glasstask.exe" --autostart"#
        );
        assert_eq!(
            crate::executable_of(&run_command(Path::new(r"C:\Apps\glasstask.exe"))).as_deref(),
            Some(r"C:\Apps\glasstask.exe")
        );
    }

    #[test]
    fn desktop_exec_escapes_and_reads_back() {
        let program = r#"/home/me/My "Apps"/100% $cool\glasstask"#;
        let exec = desktop_exec_argument(program);
        assert_eq!(exec, r#""/home/me/My \"Apps\"/100%% \$cool\\glasstask""#);
        assert_eq!(
            desktop_exec_program(&format!("{exec} --autostart")).as_deref(),
            Some(program)
        );
        assert_eq!(
            desktop_exec_program("/usr/bin/glasstask --autostart").as_deref(),
            Some("/usr/bin/glasstask")
        );
        assert_eq!(desktop_exec_program(""), None);
    }

    #[test]
    fn hidden_or_gnome_disabled_files_are_off() {
        let file = desktop_file(Path::new("/opt/glasstask/glasstask"));
        assert!(desktop_enabled(&file));
        assert!(file.contains("Exec=\"/opt/glasstask/glasstask\" --autostart\n"));
        assert!(!desktop_enabled(&format!("{file}Hidden=true\n")));
        assert!(!desktop_enabled(
            &file.replace("enabled=true", "enabled=false")
        ));
    }

    #[cfg(all(unix, not(target_os = "macos"), not(target_os = "android")))]
    #[test]
    fn linux_file_is_written_moved_and_removed() {
        let dir = tempfile::tempdir().unwrap();
        let autostart = dir.path().join("autostart");
        let program = dir.path().join("glasstask");
        std::fs::write(&program, "").unwrap();
        assert_eq!(imp::state_in(&autostart, &program), AutostartState::Off);
        assert_eq!(
            imp::set_in(&autostart, &program, true).unwrap(),
            AutostartState::On
        );
        let file = autostart.join("glasstask.desktop");
        assert!(std::fs::read_to_string(&file)
            .unwrap()
            .contains("--autostart"));

        // The app moved: the file is pointed at the copy that runs now.
        let moved = dir.path().join("moved-glasstask");
        std::fs::write(&moved, "").unwrap();
        std::fs::remove_file(&program).unwrap();
        assert_eq!(imp::state_in(&autostart, &moved), AutostartState::On);
        assert!(std::fs::read_to_string(&file)
            .unwrap()
            .contains("moved-glasstask"));

        // Switched off elsewhere (a session manager writes Hidden=true).
        let text = std::fs::read_to_string(&file).unwrap();
        std::fs::write(&file, format!("{text}Hidden=true\n")).unwrap();
        assert_eq!(imp::state_in(&autostart, &moved), AutostartState::Off);
        assert_eq!(
            imp::set_in(&autostart, &moved, true).unwrap(),
            AutostartState::On
        );

        assert_eq!(
            imp::set_in(&autostart, &moved, false).unwrap(),
            AutostartState::Off
        );
        assert!(!file.exists());
        // Switching off twice is fine.
        assert_eq!(
            imp::set_in(&autostart, &moved, false).unwrap(),
            AutostartState::Off
        );
    }
}
