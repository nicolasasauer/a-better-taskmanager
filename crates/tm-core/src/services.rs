//! Background services: what is installed, whether it runs, how it
//! starts, and starting or stopping one.
//!
//! - Windows asks the Service Control Manager. Everyone may read the list;
//!   starting or stopping a service usually needs administrator rights,
//!   which is checked per service up front.
//! - Linux asks systemd (`systemctl`), for the system's services and the
//!   user's own ones. The user's own services can be started and stopped
//!   freely; the system's need root rights (nothing interactive is asked:
//!   `--no-ask-password`).

use std::fmt;

/// Whether a service runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ServiceState {
    Running,
    Stopped,
    Starting,
    Stopping,
    Paused,
    /// Stopped because it failed (systemd).
    Failed,
    Other,
}

/// How a service starts.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ServiceStartMode {
    /// With the computer (or the user's session).
    Automatic,
    /// With the computer, a little after the rest.
    AutomaticDelayed,
    /// When something asks for it.
    Manual,
    Disabled,
    Other,
}

/// What to do with a service.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ServiceAction {
    Start,
    Stop,
    Restart,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServiceInfo {
    /// The service's name, which identifies it.
    pub name: String,
    pub display_name: String,
    pub description: Option<String>,
    pub state: ServiceState,
    pub start_mode: ServiceStartMode,
    /// The process it runs in, while running.
    pub pid: Option<u32>,
    /// A service of the user's own session (systemd `--user`).
    pub user_service: bool,
    /// Whether this user may start and stop it.
    pub can_control: bool,
}

#[derive(Debug)]
pub enum ServiceError {
    /// The service manager can't be reached (e.g. no systemd).
    Unavailable(String),
    NotFound,
    AccessDenied,
    Os(String),
}

impl fmt::Display for ServiceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ServiceError::Unavailable(e) => write!(f, "service manager unavailable: {e}"),
            ServiceError::NotFound => f.write_str("service not found"),
            ServiceError::AccessDenied => f.write_str("access denied"),
            ServiceError::Os(e) => f.write_str(e),
        }
    }
}

impl std::error::Error for ServiceError {}

/// The installed services, sorted by display name.
pub fn services() -> Result<Vec<ServiceInfo>, ServiceError> {
    let mut list = imp::services()?;
    list.sort_by(|a, b| {
        a.display_name
            .to_lowercase()
            .cmp(&b.display_name.to_lowercase())
            .then_with(|| a.name.cmp(&b.name))
    });
    Ok(list)
}

/// Starts, stops or restarts a service. Returns once the service manager
/// accepted the request, not when the service has finished starting.
pub fn control_service(
    name: &str,
    user_service: bool,
    action: ServiceAction,
) -> Result<(), ServiceError> {
    imp::control(name, user_service, action)
}

#[cfg(not(any(unix, windows)))]
mod imp {
    use super::*;

    pub(super) fn services() -> Result<Vec<ServiceInfo>, ServiceError> {
        Err(ServiceError::Unavailable("not supported".into()))
    }

    pub(super) fn control(_: &str, _: bool, _: ServiceAction) -> Result<(), ServiceError> {
        Err(ServiceError::Unavailable("not supported".into()))
    }
}

#[cfg(unix)]
mod imp {
    pub(super) use super::systemd::{control, services};
}

/// systemd, through `systemctl`.
#[cfg(unix)]
mod systemd {
    use super::*;
    use std::collections::HashMap;
    use std::process::Command;

    fn systemctl(user: bool, args: &[&str]) -> Result<String, ServiceError> {
        let mut cmd = Command::new("systemctl");
        if user {
            cmd.arg("--user");
        }
        let out = cmd
            .args(["--no-pager", "--no-ask-password"])
            .args(args)
            .output()
            .map_err(|e| ServiceError::Unavailable(e.to_string()))?;
        if !out.status.success() {
            let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
            return Err(classify(&err));
        }
        Ok(String::from_utf8_lossy(&out.stdout).into_owned())
    }

    pub(crate) fn classify(stderr: &str) -> ServiceError {
        let lower = stderr.to_lowercase();
        if lower.contains("access denied")
            || lower.contains("authentication")
            || lower.contains("permission denied")
        {
            ServiceError::AccessDenied
        } else if lower.contains("not found") || lower.contains("not loaded") {
            ServiceError::NotFound
        } else if lower.contains("failed to connect")
            || lower.contains("not been booted with systemd")
            || lower.contains("no such file")
        {
            ServiceError::Unavailable(stderr.to_string())
        } else {
            ServiceError::Os(stderr.to_string())
        }
    }

    /// One line of `list-units --plain --no-legend`: unit, load, active,
    /// sub, description.
    pub(crate) struct Unit {
        pub name: String,
        pub active: String,
        pub sub: String,
        pub description: String,
    }

    pub(crate) fn parse_units(text: &str) -> Vec<Unit> {
        text.lines()
            .filter_map(|line| {
                // Failed units may be marked with a bullet.
                let line = line.trim_start_matches(['●', '*', ' ']);
                let mut parts = line.split_whitespace();
                let name = parts.next()?.to_string();
                let _load = parts.next()?;
                let active = parts.next()?.to_string();
                let sub = parts.next()?.to_string();
                let description = parts.collect::<Vec<_>>().join(" ");
                name.ends_with(".service").then_some(Unit {
                    name,
                    active,
                    sub,
                    description,
                })
            })
            .collect()
    }

    /// `list-unit-files --plain --no-legend`: unit → state.
    pub(crate) fn parse_unit_files(text: &str) -> HashMap<String, String> {
        text.lines()
            .filter_map(|line| {
                let mut parts = line.split_whitespace();
                let name = parts.next()?;
                let state = parts.next()?;
                name.ends_with(".service")
                    .then(|| (name.to_string(), state.to_string()))
            })
            .collect()
    }

    /// `show -p Id -p MainPID`: unit → PID of running units.
    pub(crate) fn parse_pids(text: &str) -> HashMap<String, u32> {
        let mut out = HashMap::new();
        let mut id = None;
        let mut pid = None;
        for line in text.lines().chain(std::iter::once("")) {
            if line.trim().is_empty() {
                if let (Some(i), Some(p)) = (id.take(), pid.take()) {
                    if p > 0 {
                        out.insert(i, p);
                    }
                }
                id = None;
                pid = None;
                continue;
            }
            if let Some(v) = line.strip_prefix("Id=") {
                id = Some(v.to_string());
            } else if let Some(v) = line.strip_prefix("MainPID=") {
                pid = v.trim().parse::<u32>().ok();
            }
        }
        out
    }

    pub(crate) fn state_of(active: &str, sub: &str) -> ServiceState {
        match (active, sub) {
            ("active", "running") => ServiceState::Running,
            ("active", _) | ("reloading", _) => ServiceState::Running,
            ("activating", _) => ServiceState::Starting,
            ("deactivating", _) => ServiceState::Stopping,
            ("failed", _) => ServiceState::Failed,
            ("inactive", _) => ServiceState::Stopped,
            _ => ServiceState::Other,
        }
    }

    pub(crate) fn start_mode_of(state: Option<&str>) -> ServiceStartMode {
        match state {
            Some("enabled" | "enabled-runtime" | "alias") => ServiceStartMode::Automatic,
            Some("disabled" | "static" | "indirect" | "generated" | "transient") => {
                ServiceStartMode::Manual
            }
            Some("masked" | "masked-runtime") => ServiceStartMode::Disabled,
            _ => ServiceStartMode::Other,
        }
    }

    fn list(user: bool) -> Result<Vec<ServiceInfo>, ServiceError> {
        let units = parse_units(&systemctl(
            user,
            &[
                "list-units",
                "--type=service",
                "--all",
                "--plain",
                "--no-legend",
            ],
        )?);
        let files = systemctl(
            user,
            &[
                "list-unit-files",
                "--type=service",
                "--plain",
                "--no-legend",
            ],
        )
        .map(|t| parse_unit_files(&t))
        .unwrap_or_default();
        let running: Vec<&str> = units
            .iter()
            .filter(|u| u.active == "active")
            .map(|u| u.name.as_str())
            .collect();
        let pids = if running.is_empty() {
            HashMap::new()
        } else {
            let mut args = vec!["show", "-p", "Id", "-p", "MainPID", "--"];
            args.extend(running.iter().copied());
            systemctl(user, &args)
                .map(|t| parse_pids(&t))
                .unwrap_or_default()
        };
        // SAFETY: geteuid has no preconditions.
        let root = unsafe { libc::geteuid() } == 0;
        Ok(units
            .into_iter()
            .map(|u| {
                let state = state_of(&u.active, &u.sub);
                ServiceInfo {
                    display_name: if u.description.is_empty() {
                        u.name.trim_end_matches(".service").to_string()
                    } else {
                        u.description.clone()
                    },
                    description: None,
                    pid: pids.get(&u.name).copied(),
                    start_mode: start_mode_of(files.get(&u.name).map(String::as_str)),
                    state,
                    name: u.name,
                    user_service: user,
                    can_control: user || root,
                }
            })
            .collect())
    }

    pub(crate) fn services() -> Result<Vec<ServiceInfo>, ServiceError> {
        let mut all = list(false)?;
        // No user session manager (e.g. over ssh or as root): system only.
        if let Ok(user) = list(true) {
            all.extend(user);
        }
        Ok(all)
    }

    pub(crate) fn control(
        name: &str,
        user: bool,
        action: ServiceAction,
    ) -> Result<(), ServiceError> {
        if !name.ends_with(".service") || name.starts_with('-') {
            return Err(ServiceError::NotFound);
        }
        let verb = match action {
            ServiceAction::Start => "start",
            ServiceAction::Stop => "stop",
            ServiceAction::Restart => "restart",
        };
        systemctl(user, &[verb, "--", name]).map(|_| ())
    }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use std::os::windows::ffi::{OsStrExt, OsStringExt};
    use windows_sys::core::PWSTR;
    use windows_sys::Win32::Foundation::{
        GetLastError, ERROR_ACCESS_DENIED, ERROR_MORE_DATA, ERROR_SERVICE_ALREADY_RUNNING,
        ERROR_SERVICE_DOES_NOT_EXIST, ERROR_SERVICE_NOT_ACTIVE,
    };
    use windows_sys::Win32::System::Services::{
        CloseServiceHandle, ControlService, EnumServicesStatusExW, OpenSCManagerW, OpenServiceW,
        QueryServiceConfig2W, QueryServiceConfigW, StartServiceW, ENUM_SERVICE_STATUS_PROCESSW,
        QUERY_SERVICE_CONFIGW, SC_ENUM_PROCESS_INFO, SC_HANDLE, SC_MANAGER_CONNECT,
        SC_MANAGER_ENUMERATE_SERVICE, SERVICE_AUTO_START, SERVICE_BOOT_START,
        SERVICE_CONFIG_DELAYED_AUTO_START_INFO, SERVICE_CONFIG_DESCRIPTION, SERVICE_CONTROL_STOP,
        SERVICE_DELAYED_AUTO_START_INFO, SERVICE_DEMAND_START, SERVICE_DESCRIPTIONW,
        SERVICE_DISABLED, SERVICE_PAUSED, SERVICE_QUERY_CONFIG, SERVICE_QUERY_STATUS,
        SERVICE_RUNNING, SERVICE_START, SERVICE_START_PENDING, SERVICE_STATE_ALL, SERVICE_STATUS,
        SERVICE_STOP, SERVICE_STOPPED, SERVICE_STOP_PENDING, SERVICE_SYSTEM_START, SERVICE_WIN32,
    };

    /// A service handle, closed on drop.
    struct Handle(SC_HANDLE);

    impl Drop for Handle {
        fn drop(&mut self) {
            // SAFETY: opened by OpenSCManagerW/OpenServiceW.
            unsafe { CloseServiceHandle(self.0) };
        }
    }

    fn wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s).encode_wide().chain([0]).collect()
    }

    /// A NUL-terminated wide string.
    ///
    /// # Safety
    /// `p` is null or points to a NUL-terminated string.
    unsafe fn read(p: PWSTR) -> String {
        if p.is_null() {
            return String::new();
        }
        let mut len = 0;
        while *p.add(len) != 0 {
            len += 1;
        }
        std::ffi::OsString::from_wide(std::slice::from_raw_parts(p, len))
            .to_string_lossy()
            .into_owned()
    }

    fn last_error() -> u32 {
        // SAFETY: no preconditions.
        unsafe { GetLastError() }
    }

    fn os_error(code: u32) -> ServiceError {
        match code {
            ERROR_ACCESS_DENIED => ServiceError::AccessDenied,
            ERROR_SERVICE_DOES_NOT_EXIST => ServiceError::NotFound,
            c => ServiceError::Os(std::io::Error::from_raw_os_error(c as i32).to_string()),
        }
    }

    fn manager(access: u32) -> Result<Handle, ServiceError> {
        // SAFETY: null names mean the local computer's active database.
        let h = unsafe { OpenSCManagerW(std::ptr::null(), std::ptr::null(), access) };
        if h.is_null() {
            Err(ServiceError::Unavailable(
                std::io::Error::from_raw_os_error(last_error() as i32).to_string(),
            ))
        } else {
            Ok(Handle(h))
        }
    }

    fn open(manager: &Handle, name: &str, access: u32) -> Option<Handle> {
        let name = wide(name);
        // SAFETY: valid handle and string.
        let h = unsafe { OpenServiceW(manager.0, name.as_ptr(), access) };
        (!h.is_null()).then_some(Handle(h))
    }

    /// A buffer of u64s, so structures read from it are aligned.
    fn query(mut call: impl FnMut(*mut u8, u32, &mut u32) -> bool) -> Option<Vec<u64>> {
        let mut buf = vec![0u64; 512];
        for _ in 0..3 {
            let mut needed = 0u32;
            if call(buf.as_mut_ptr().cast(), (buf.len() * 8) as u32, &mut needed) {
                return Some(buf);
            }
            if last_error() != windows_sys::Win32::Foundation::ERROR_INSUFFICIENT_BUFFER {
                return None;
            }
            buf = vec![0u64; (needed as usize).div_ceil(8) + 1];
        }
        None
    }

    fn details(manager: &Handle, name: &str) -> (ServiceStartMode, Option<String>) {
        let Some(service) = open(manager, name, SERVICE_QUERY_CONFIG) else {
            return (ServiceStartMode::Other, None);
        };
        // SAFETY (all three): valid handle; buffer and size from `query`.
        let config = query(|p, len, needed| unsafe {
            QueryServiceConfigW(service.0, p.cast(), len, needed) != 0
        });
        let start = config.map_or(ServiceStartMode::Other, |buf| {
            let config = unsafe { &*(buf.as_ptr() as *const QUERY_SERVICE_CONFIGW) };
            match config.dwStartType {
                SERVICE_AUTO_START | SERVICE_BOOT_START | SERVICE_SYSTEM_START => {
                    ServiceStartMode::Automatic
                }
                SERVICE_DEMAND_START => ServiceStartMode::Manual,
                SERVICE_DISABLED => ServiceStartMode::Disabled,
                _ => ServiceStartMode::Other,
            }
        });
        let start = if start == ServiceStartMode::Automatic {
            let delayed = query(|p, len, needed| unsafe {
                QueryServiceConfig2W(
                    service.0,
                    SERVICE_CONFIG_DELAYED_AUTO_START_INFO,
                    p,
                    len,
                    needed,
                ) != 0
            })
            .is_some_and(|buf| unsafe {
                (*(buf.as_ptr() as *const SERVICE_DELAYED_AUTO_START_INFO)).fDelayedAutostart != 0
            });
            if delayed {
                ServiceStartMode::AutomaticDelayed
            } else {
                start
            }
        } else {
            start
        };
        let description = query(|p, len, needed| unsafe {
            QueryServiceConfig2W(service.0, SERVICE_CONFIG_DESCRIPTION, p, len, needed) != 0
        })
        .map(|buf| unsafe { read((*(buf.as_ptr() as *const SERVICE_DESCRIPTIONW)).lpDescription) })
        .filter(|d| !d.is_empty() && !d.starts_with('@'));
        (start, description)
    }

    pub(super) fn services() -> Result<Vec<ServiceInfo>, ServiceError> {
        let manager = manager(SC_MANAGER_CONNECT | SC_MANAGER_ENUMERATE_SERVICE)?;
        let mut buf = vec![0u64; 32 * 1024];
        let mut out = Vec::new();
        let mut resume = 0u32;
        loop {
            let mut needed = 0u32;
            let mut count = 0u32;
            // SAFETY: valid handle and buffer; size passed in bytes.
            let ok = unsafe {
                EnumServicesStatusExW(
                    manager.0,
                    SC_ENUM_PROCESS_INFO,
                    SERVICE_WIN32,
                    SERVICE_STATE_ALL,
                    buf.as_mut_ptr().cast(),
                    (buf.len() * 8) as u32,
                    &mut needed,
                    &mut count,
                    &mut resume,
                    std::ptr::null(),
                )
            } != 0;
            let more = !ok && last_error() == ERROR_MORE_DATA;
            if !ok && !more {
                return Err(os_error(last_error()));
            }
            // SAFETY: the call wrote `count` entries at the buffer's start.
            let entries = unsafe {
                std::slice::from_raw_parts(
                    buf.as_ptr() as *const ENUM_SERVICE_STATUS_PROCESSW,
                    count as usize,
                )
            };
            for e in entries {
                // SAFETY: the strings point into the buffer.
                let name = unsafe { read(e.lpServiceName) };
                let display_name = unsafe { read(e.lpDisplayName) };
                let status = e.ServiceStatusProcess;
                let state = match status.dwCurrentState {
                    SERVICE_RUNNING => ServiceState::Running,
                    SERVICE_STOPPED => ServiceState::Stopped,
                    SERVICE_START_PENDING => ServiceState::Starting,
                    SERVICE_STOP_PENDING => ServiceState::Stopping,
                    SERVICE_PAUSED => ServiceState::Paused,
                    _ => ServiceState::Other,
                };
                let (start_mode, description) = details(&manager, &name);
                let can_control = open(&manager, &name, SERVICE_START | SERVICE_STOP).is_some();
                out.push(ServiceInfo {
                    display_name: if display_name.is_empty() {
                        name.clone()
                    } else {
                        display_name
                    },
                    name,
                    description,
                    state,
                    start_mode,
                    pid: (status.dwProcessId != 0).then_some(status.dwProcessId),
                    user_service: false,
                    can_control,
                });
            }
            if !more {
                break;
            }
            if (needed as usize) > buf.len() * 8 {
                buf = vec![0u64; (needed as usize).div_ceil(8) + 1];
            }
        }
        Ok(out)
    }

    fn stop(service: &Handle) -> Result<(), ServiceError> {
        // SAFETY: SERVICE_STATUS is plain data.
        let mut status: SERVICE_STATUS = unsafe { std::mem::zeroed() };
        // SAFETY: valid handle and out pointer.
        if unsafe { ControlService(service.0, SERVICE_CONTROL_STOP, &mut status) } != 0 {
            return Ok(());
        }
        match last_error() {
            ERROR_SERVICE_NOT_ACTIVE => Ok(()),
            e => Err(os_error(e)),
        }
    }

    fn start(service: &Handle) -> Result<(), ServiceError> {
        // SAFETY: valid handle; no arguments.
        if unsafe { StartServiceW(service.0, 0, std::ptr::null()) } != 0 {
            return Ok(());
        }
        match last_error() {
            ERROR_SERVICE_ALREADY_RUNNING => Ok(()),
            e => Err(os_error(e)),
        }
    }

    pub(super) fn control(name: &str, _: bool, action: ServiceAction) -> Result<(), ServiceError> {
        let manager = manager(SC_MANAGER_CONNECT)?;
        let access = SERVICE_START | SERVICE_STOP | SERVICE_QUERY_STATUS;
        let name_w = wide(name);
        // SAFETY: valid handle and string.
        let h = unsafe { OpenServiceW(manager.0, name_w.as_ptr(), access) };
        if h.is_null() {
            return Err(os_error(last_error()));
        }
        let service = Handle(h);
        match action {
            ServiceAction::Start => start(&service),
            ServiceAction::Stop => stop(&service),
            ServiceAction::Restart => {
                stop(&service)?;
                // Wait (up to 20 s) until it has stopped, then start it.
                for _ in 0..200 {
                    let mut status: SERVICE_STATUS = unsafe { std::mem::zeroed() };
                    // SAFETY: valid handle and out pointer.
                    let ok = unsafe {
                        windows_sys::Win32::System::Services::QueryServiceStatus(
                            service.0,
                            &mut status,
                        )
                    } != 0;
                    if !ok || status.dwCurrentState == SERVICE_STOPPED {
                        break;
                    }
                    std::thread::sleep(std::time::Duration::from_millis(100));
                }
                start(&service)
            }
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn lists_windows_services() {
            let list = services().unwrap();
            assert!(list.len() > 20, "a Windows installation has many services");
            // The event log service exists on every Windows and runs.
            let log = list
                .iter()
                .find(|s| s.name.eq_ignore_ascii_case("EventLog"))
                .expect("EventLog listed");
            assert_eq!(log.state, ServiceState::Running);
            assert!(log.pid.is_some());
            assert_eq!(log.start_mode, ServiceStartMode::Automatic);
        }

        #[test]
        fn unknown_services_are_reported() {
            assert!(matches!(
                control("tm-core-no-such-service", false, ServiceAction::Start),
                Err(ServiceError::NotFound)
            ));
        }
    }
}

#[cfg(all(test, unix))]
mod tests {
    use super::systemd::*;
    use super::*;

    #[test]
    fn parses_units() {
        let units = parse_units(
            "cron.service loaded active running Regular background program processing daemon\n\
             ● nginx.service loaded failed failed A high performance web server\n\
             dev-sda.device loaded active plugged Disk\n\
             ssh.service loaded inactive dead OpenBSD Secure Shell server\n",
        );
        assert_eq!(units.len(), 3);
        assert_eq!(units[0].name, "cron.service");
        assert_eq!(
            units[0].description,
            "Regular background program processing daemon"
        );
        assert_eq!(units[1].name, "nginx.service");
        assert_eq!(
            state_of(&units[1].active, &units[1].sub),
            ServiceState::Failed
        );
        assert_eq!(
            state_of(&units[2].active, &units[2].sub),
            ServiceState::Stopped
        );
        assert_eq!(state_of("active", "exited"), ServiceState::Running);
        assert_eq!(state_of("activating", "start"), ServiceState::Starting);
    }

    #[test]
    fn parses_unit_files_and_pids() {
        let files = parse_unit_files(
            "cron.service enabled enabled\nssh.service disabled enabled\n\
             x.service masked enabled\nsys.target static -\n",
        );
        assert_eq!(
            start_mode_of(files.get("cron.service").map(String::as_str)),
            ServiceStartMode::Automatic
        );
        assert_eq!(
            start_mode_of(files.get("ssh.service").map(String::as_str)),
            ServiceStartMode::Manual
        );
        assert_eq!(
            start_mode_of(files.get("x.service").map(String::as_str)),
            ServiceStartMode::Disabled
        );
        assert_eq!(start_mode_of(None), ServiceStartMode::Other);
        assert!(!files.contains_key("sys.target"));

        let pids = parse_pids("Id=cron.service\nMainPID=812\n\nId=oneshot.service\nMainPID=0\n\nMainPID=5\nId=b.service\n");
        assert_eq!(pids.get("cron.service"), Some(&812));
        assert_eq!(pids.get("oneshot.service"), None);
        assert_eq!(pids.get("b.service"), Some(&5), "order doesn't matter");
    }

    #[test]
    fn classifies_errors() {
        assert!(matches!(
            classify("Failed to start x.service: Interactive authentication required."),
            ServiceError::AccessDenied
        ));
        assert!(matches!(
            classify("Failed to start x.service: Unit x.service not found."),
            ServiceError::NotFound
        ));
        assert!(matches!(
            classify("System has not been booted with systemd as init system (PID 1). Can't operate.\nFailed to connect to bus: Host is down"),
            ServiceError::Unavailable(_)
        ));
    }

    #[test]
    fn odd_names_are_refused() {
        for name in ["--now", "x.target", "-x.service"] {
            assert!(matches!(
                control_service(name, true, ServiceAction::Stop),
                Err(ServiceError::NotFound)
            ));
        }
    }
}
