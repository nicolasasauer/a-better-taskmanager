//! Installing the service: the program is copied to a folder only
//! administrators (root) can write to, then registered with the system's
//! service manager, which starts it now and with every boot.

use std::path::{Path, PathBuf};

use tm_core::agent::{self, AGENT_EXE, SERVICE_DISPLAY_NAME, SERVICE_NAME};

/// Copies this program into [agent::install_dir]; returns the new path.
fn copy_self() -> Result<PathBuf, String> {
    let me = std::env::current_exe().map_err(|e| e.to_string())?;
    let dir = agent::install_dir();
    std::fs::create_dir_all(&dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    let target = dir.join(AGENT_EXE);
    if same_file(&me, &target) {
        return Ok(target);
    }
    // Copy beside, then rename: a running copy is never half-overwritten.
    let tmp = dir.join(format!("{AGENT_EXE}.new"));
    std::fs::copy(&me, &tmp).map_err(|e| format!("{}: {e}", tmp.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o755));
    }
    std::fs::rename(&tmp, &target).map_err(|e| format!("{}: {e}", target.display()))?;
    Ok(target)
}

fn same_file(a: &Path, b: &Path) -> bool {
    match (a.canonicalize(), b.canonicalize()) {
        (Ok(a), Ok(b)) => a == b,
        _ => false,
    }
}

/// Removes the program and the recorded history.
fn remove_files() {
    let _ = std::fs::remove_dir_all(agent::install_dir());
    let _ = std::fs::remove_dir_all(agent::data_dir());
}

#[cfg(unix)]
pub use systemd::{install, uninstall};

#[cfg(unix)]
mod systemd {
    use super::*;
    use std::process::Command;

    fn unit_path() -> PathBuf {
        PathBuf::from(format!("/etc/systemd/system/{SERVICE_NAME}.service"))
    }

    /// The systemd unit: runs at low CPU and idle I/O priority, restarts
    /// after a crash, and may write only to its data folder.
    pub(crate) fn unit(exe: &Path) -> String {
        format!(
            "[Unit]\n\
             Description={SERVICE_DISPLAY_NAME}\n\
             Documentation=https://github.com/nicolasasauer/a-better-taskmanager\n\
             \n\
             [Service]\n\
             ExecStart={exe} run\n\
             Restart=on-failure\n\
             Nice=10\n\
             IOSchedulingClass=idle\n\
             ProtectSystem=strict\n\
             ProtectHome=read-only\n\
             ReadWritePaths={data}\n\
             PrivateTmp=true\n\
             NoNewPrivileges=true\n\
             \n\
             [Install]\n\
             WantedBy=multi-user.target\n",
            exe = exe.display(),
            data = agent::data_dir().display(),
        )
    }

    fn systemctl(args: &[&str]) -> Result<(), String> {
        let status = Command::new("systemctl")
            .args(args)
            .status()
            .map_err(|e| format!("systemctl: {e}"))?;
        if status.success() {
            Ok(())
        } else {
            Err(format!("systemctl {} failed", args.join(" ")))
        }
    }

    fn require_root() -> Result<(), String> {
        // SAFETY: geteuid has no preconditions.
        if unsafe { libc::geteuid() } == 0 {
            Ok(())
        } else {
            Err("needs root rights".into())
        }
    }

    pub fn install() -> Result<(), String> {
        require_root()?;
        let exe = copy_self()?;
        let data = agent::data_dir();
        std::fs::create_dir_all(&data).map_err(|e| format!("{}: {e}", data.display()))?;
        std::fs::write(unit_path(), unit(&exe)).map_err(|e| e.to_string())?;
        systemctl(&["daemon-reload"])?;
        // `restart` also picks up a newer program when installing again.
        systemctl(&["enable", &format!("{SERVICE_NAME}.service")])?;
        systemctl(&["restart", &format!("{SERVICE_NAME}.service")])
    }

    pub fn uninstall() -> Result<(), String> {
        require_root()?;
        let unit = format!("{SERVICE_NAME}.service");
        if unit_path().exists() {
            let _ = systemctl(&["disable", "--now", &unit]);
            std::fs::remove_file(unit_path()).map_err(|e| e.to_string())?;
            let _ = systemctl(&["daemon-reload"]);
        }
        remove_files();
        Ok(())
    }
}

#[cfg(windows)]
pub use scm::{install, run_as_service, uninstall};

#[cfg(windows)]
mod scm {
    use super::*;
    use std::ffi::OsString;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::{Duration, Instant};
    use windows_service::service::{
        ServiceAccess, ServiceControl, ServiceControlAccept, ServiceErrorControl, ServiceExitCode,
        ServiceInfo, ServiceStartType, ServiceState, ServiceStatus, ServiceType,
    };
    use windows_service::service_control_handler::{self, ServiceControlHandlerResult};
    use windows_service::service_manager::{ServiceManager, ServiceManagerAccess};
    use windows_service::{define_windows_service, service_dispatcher};

    fn manager(access: ServiceManagerAccess) -> Result<ServiceManager, String> {
        ServiceManager::local_computer(None::<&str>, access).map_err(|e| e.to_string())
    }

    /// Stops the service, if it's there and running, and waits up to 20 s.
    fn stop_existing() {
        let Ok(m) = manager(ServiceManagerAccess::CONNECT) else {
            return;
        };
        let Ok(service) = m.open_service(
            SERVICE_NAME,
            ServiceAccess::STOP | ServiceAccess::QUERY_STATUS,
        ) else {
            return;
        };
        let _ = service.stop();
        let start = Instant::now();
        while start.elapsed() < Duration::from_secs(20) {
            match service.query_status() {
                Ok(s) if s.current_state != ServiceState::Stopped => {
                    std::thread::sleep(Duration::from_millis(250))
                }
                _ => break,
            }
        }
    }

    pub fn install() -> Result<(), String> {
        stop_existing(); // a running copy can't be replaced
        let exe = copy_self()?;
        std::fs::create_dir_all(agent::data_dir()).map_err(|e| e.to_string())?;
        let m = manager(ServiceManagerAccess::CONNECT | ServiceManagerAccess::CREATE_SERVICE)?;
        let info = ServiceInfo {
            name: OsString::from(SERVICE_NAME),
            display_name: OsString::from(SERVICE_DISPLAY_NAME),
            service_type: ServiceType::OWN_PROCESS,
            start_type: ServiceStartType::AutoStart,
            error_control: ServiceErrorControl::Normal,
            executable_path: exe,
            launch_arguments: vec![OsString::from("service")],
            dependencies: vec![],
            account_name: None, // LocalSystem
            account_password: None,
        };
        let access = ServiceAccess::START | ServiceAccess::CHANGE_CONFIG;
        let service = match m.create_service(&info, access) {
            Ok(s) => s,
            // Installed before: update it instead.
            Err(_) => {
                let s = m
                    .open_service(SERVICE_NAME, access)
                    .map_err(|e| e.to_string())?;
                s.change_config(&info).map_err(|e| e.to_string())?;
                s
            }
        };
        let _ = service.set_description(
            "Records the system history for a better taskmanager while the app is closed.",
        );
        service.start::<&str>(&[]).map_err(|e| e.to_string())
    }

    pub fn uninstall() -> Result<(), String> {
        stop_existing();
        if let Ok(m) = manager(ServiceManagerAccess::CONNECT) {
            if let Ok(service) = m.open_service(SERVICE_NAME, ServiceAccess::DELETE) {
                service.delete().map_err(|e| e.to_string())?;
            }
        }
        remove_files();
        Ok(())
    }

    define_windows_service!(ffi_service_main, service_main);

    /// Entry point when the service manager starts us (`tm-agent service`).
    pub fn run_as_service() -> Result<(), String> {
        service_dispatcher::start(SERVICE_NAME, ffi_service_main).map_err(|e| e.to_string())
    }

    fn service_main(_args: Vec<OsString>) {
        let stop = Arc::new(AtomicBool::new(false));
        let flag = stop.clone();
        let handler = move |control| match control {
            ServiceControl::Stop | ServiceControl::Shutdown => {
                flag.store(true, Ordering::Relaxed);
                ServiceControlHandlerResult::NoError
            }
            ServiceControl::Interrogate => ServiceControlHandlerResult::NoError,
            _ => ServiceControlHandlerResult::NotImplemented,
        };
        let Ok(handle) = service_control_handler::register(SERVICE_NAME, handler) else {
            return;
        };
        let status = |state, accept| ServiceStatus {
            service_type: ServiceType::OWN_PROCESS,
            current_state: state,
            controls_accepted: accept,
            exit_code: ServiceExitCode::Win32(0),
            checkpoint: 0,
            wait_hint: Duration::from_secs(5),
            process_id: None,
        };
        let _ = handle.set_service_status(status(
            ServiceState::Running,
            ServiceControlAccept::STOP | ServiceControlAccept::SHUTDOWN,
        ));
        let result = crate::record(&agent::data_dir(), &stop, None);
        let mut done = status(ServiceState::Stopped, ServiceControlAccept::empty());
        if result.is_err() {
            done.exit_code = ServiceExitCode::ServiceSpecific(1);
        }
        let _ = handle.set_service_status(done);
    }
}

#[cfg(all(test, unix))]
mod tests {
    #[test]
    fn the_unit_runs_the_installed_copy_quietly() {
        let unit = super::systemd::unit(std::path::Path::new("/usr/local/lib/x/tm-agent"));
        assert!(unit.contains("ExecStart=/usr/local/lib/x/tm-agent run\n"));
        assert!(unit.contains("IOSchedulingClass=idle"));
        assert!(unit.contains("ReadWritePaths=/var/lib/a-better-taskmanager"));
        assert!(unit.contains("WantedBy=multi-user.target"));
    }
}
