//! What works on this computer, checked live: which features are available
//! with the rights the app runs with, which only partly, and why.

use crate::agent::{agent_state, AgentState};
use crate::{services, startup_items, GpuReader, SensorReader, ServiceError};

/// A feature the Capabilities page reports on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Feature {
    SystemTotals,
    ProcessList,
    OtherProcessDetails,
    DiskIoPerProcess,
    ConnectionsPerProcess,
    FileLocks,
    GpuPerProcess,
    /// Temperatures of CPU, graphics card, drives and board.
    Temperatures,
    Fans,
    /// The current clock of each core.
    CpuClock,
    /// Battery charge, power and wear.
    Battery,
    EndOtherProcesses,
    ServicesView,
    ServicesControl,
    StartupChange,
    StorageScan,
    StorageFast,
    FileLevelIo,
    BandwidthPerProcess,
    BackgroundHistory,
    /// Big new files and growing caches on whole drives, also while the
    /// app is closed (the service's file journal).
    FileChangesAnytime,
    RemoteAccess,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Availability {
    Available,
    Partial,
    Missing,
}

/// Why a feature is limited or missing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reason {
    None,
    /// Needs administrator (Windows) or root (Linux) rights.
    NeedsAdmin,
    /// Works for most items; some need administrator / root rights.
    SomeNeedAdmin,
    /// Only for the user's own processes.
    OwnProcessesOnly,
    /// Only the user's own (systemd user) services.
    UserServicesOnly,
    /// Depends on the graphics driver.
    DriverDependent,
    NoGpu,
    NoServiceManager,
    /// Needs the optional background service, which isn't installed.
    NeedsService,
    /// The background service is installed but not running.
    ServiceStopped,
    /// Planned for a later version of the background service.
    Planned,
    /// The computer doesn't report this sensor (common in virtual machines).
    NoSensors,
    NoBattery,
    /// Windows reports it only to elevated programs: planned for the
    /// elevated background service.
    NeedsElevatedService,
    /// Windows: what it shares without a driver (graphics cards, drives,
    /// ACPI thermal zones); the CPU's and board's own sensors need a kernel
    /// driver (administrator rights don't help).
    DriverFreeOnly,
    /// Windows: needs administrator rights, or the background service
    /// (which has them) running.
    AdminOrService,
    /// Linux: TCP only (the kernel counts no bytes for UDP sockets).
    TcpOnly,
    /// Linux without root and without the service: TCP of the user's own
    /// processes only.
    OwnProcessesTcpOnly,
    /// Windows has no interface for these sensors, not even for elevated
    /// programs: only a kernel driver reads them, which GlassTask doesn't
    /// install (see the concept, section 3.1).
    NeedsDriver,
    /// Windows: only the graphics cards' fans; case and CPU fans need a
    /// kernel driver.
    GpuFansOnly,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CapabilityItem {
    pub feature: Feature,
    pub availability: Availability,
    pub reason: Reason,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Capabilities {
    /// Whether the app runs with administrator (Windows) or root (Linux) rights.
    pub elevated: bool,
    pub items: Vec<CapabilityItem>,
}

/// Checks every feature on this computer. Takes up to a second or two
/// (services and startup items are read), so call it off the UI thread.
pub fn capabilities() -> Capabilities {
    let elevated = is_elevated();
    let probe = Probe {
        elevated,
        others_readable: others_readable(),
        gpus: GpuReader::new().read().gpus.len(),
        sensors: {
            let mut reader = SensorReader::new();
            reader.read();
            // Rates (the clock on Windows) need two readings.
            std::thread::sleep(std::time::Duration::from_millis(250));
            let s = reader.read();
            Sensors {
                temperatures: s.temperatures.len(),
                fans: s.fans.len(),
                clock: s.cpu_clock.is_some(),
                batteries: s.batteries.len(),
            }
        },
        services: services().map(|list| {
            let controllable = list.iter().filter(|s| s.can_control).count();
            let user = list.iter().filter(|s| s.user_service).count();
            (list.len(), controllable, user)
        }),
        agent: agent_state(),
        startup: {
            let items = startup_items();
            (
                items.len(),
                items.iter().filter(|item| item.can_change).count(),
            )
        },
    };
    Capabilities {
        elevated,
        items: evaluate(&probe, cfg!(windows)),
    }
}

/// What was found on this computer; [`evaluate`] turns it into the report.
struct Probe {
    elevated: bool,
    /// Linux: other users' `/proc/<pid>` details can be read.
    others_readable: bool,
    gpus: usize,
    sensors: Sensors,
    /// (all, controllable, user services)
    services: Result<(usize, usize, usize), ServiceError>,
    /// (all, changeable)
    startup: (usize, usize),
    agent: AgentState,
}

/// How many sensors of each kind were found.
#[derive(Default)]
struct Sensors {
    temperatures: usize,
    fans: usize,
    clock: bool,
    batteries: usize,
}

fn evaluate(p: &Probe, windows: bool) -> Vec<CapabilityItem> {
    use Availability::*;
    let item = |feature, availability, reason| CapabilityItem {
        feature,
        availability,
        reason,
    };
    let admin_only = |feature| {
        if p.elevated {
            item(feature, Available, Reason::None)
        } else {
            item(feature, Missing, Reason::NeedsAdmin)
        }
    };
    // Per-process details on Linux: readable for others only as root (or
    // where /proc isn't restricted).
    let others = |feature| {
        if windows || p.elevated || p.others_readable {
            item(feature, Available, Reason::None)
        } else {
            item(feature, Partial, Reason::OwnProcessesOnly)
        }
    };
    // What the background service brings: there while it runs.
    let service = |feature| match p.agent {
        AgentState::Running(_) => item(feature, Available, Reason::None),
        AgentState::Stopped => item(feature, Missing, Reason::ServiceStopped),
        AgentState::NotInstalled => item(feature, Missing, Reason::NeedsService),
    };

    let other_details = if p.elevated || (!windows && p.others_readable) {
        item(Feature::OtherProcessDetails, Available, Reason::None)
    } else {
        item(Feature::OtherProcessDetails, Partial, Reason::SomeNeedAdmin)
    };

    let gpu = match (p.gpus, windows) {
        (0, _) => item(Feature::GpuPerProcess, Missing, Reason::NoGpu),
        (_, true) => item(Feature::GpuPerProcess, Available, Reason::None),
        (_, false) => item(Feature::GpuPerProcess, Partial, Reason::DriverDependent),
    };

    let sensors = &p.sensors;
    let temperatures = match (sensors.temperatures, windows) {
        (0, true) => item(Feature::Temperatures, Missing, Reason::NeedsDriver),
        (0, false) => item(Feature::Temperatures, Missing, Reason::NoSensors),
        // Without a driver Windows shows graphics cards, drives and the ACPI
        // thermal zones, not the CPU's own sensors.
        (_, true) => item(Feature::Temperatures, Partial, Reason::DriverFreeOnly),
        (_, false) => item(Feature::Temperatures, Available, Reason::None),
    };
    let fans = match (sensors.fans, windows) {
        (0, true) => item(Feature::Fans, Missing, Reason::NeedsDriver),
        (_, true) => item(Feature::Fans, Partial, Reason::GpuFansOnly),
        (0, false) => item(Feature::Fans, Missing, Reason::NoSensors),
        _ => item(Feature::Fans, Available, Reason::None),
    };
    let clock = if sensors.clock {
        item(Feature::CpuClock, Available, Reason::None)
    } else {
        item(Feature::CpuClock, Missing, Reason::NoSensors)
    };
    let battery = if sensors.batteries > 0 {
        item(Feature::Battery, Available, Reason::None)
    } else {
        item(Feature::Battery, Missing, Reason::NoBattery)
    };

    let (services_view, services_control) = match p.services {
        Err(_) => (
            item(Feature::ServicesView, Missing, Reason::NoServiceManager),
            item(Feature::ServicesControl, Missing, Reason::NoServiceManager),
        ),
        Ok((all, controllable, user)) => {
            let control = if controllable == all {
                item(Feature::ServicesControl, Available, Reason::None)
            } else if controllable == 0 {
                item(Feature::ServicesControl, Missing, Reason::NeedsAdmin)
            } else if !windows && controllable == user {
                item(Feature::ServicesControl, Partial, Reason::UserServicesOnly)
            } else {
                item(Feature::ServicesControl, Partial, Reason::SomeNeedAdmin)
            };
            (
                item(Feature::ServicesView, Available, Reason::None),
                control,
            )
        }
    };

    // Traffic per process: Windows needs administrator rights (in the app
    // or the service); Linux counts TCP, for every process with root.
    let service_running = matches!(p.agent, AgentState::Running(_));
    let bandwidth = match (windows, cfg!(target_os = "linux")) {
        (true, _) if p.elevated || service_running => {
            item(Feature::BandwidthPerProcess, Available, Reason::None)
        }
        (true, _) => match p.agent {
            AgentState::Stopped => item(
                Feature::BandwidthPerProcess,
                Missing,
                Reason::ServiceStopped,
            ),
            _ => item(
                Feature::BandwidthPerProcess,
                Missing,
                Reason::NeedsElevatedService,
            ),
        },
        (false, true) if p.elevated || service_running => {
            item(Feature::BandwidthPerProcess, Partial, Reason::TcpOnly)
        }
        (false, true) => item(
            Feature::BandwidthPerProcess,
            Partial,
            Reason::OwnProcessesTcpOnly,
        ),
        _ => item(Feature::BandwidthPerProcess, Missing, Reason::Planned),
    };

    let startup = match p.startup {
        (all, changeable) if changeable < all => {
            item(Feature::StartupChange, Partial, Reason::SomeNeedAdmin)
        }
        _ => item(Feature::StartupChange, Available, Reason::None),
    };

    vec![
        item(Feature::SystemTotals, Available, Reason::None),
        item(Feature::ProcessList, Available, Reason::None),
        other_details,
        others(Feature::DiskIoPerProcess),
        others(Feature::ConnectionsPerProcess),
        others(Feature::FileLocks),
        gpu,
        temperatures,
        fans,
        clock,
        battery,
        admin_only(Feature::EndOtherProcesses),
        services_view,
        services_control,
        startup,
        item(Feature::StorageScan, Available, Reason::None),
        item(Feature::StorageFast, Missing, Reason::Planned),
        item(Feature::FileLevelIo, Missing, Reason::Planned),
        bandwidth,
        service(Feature::BackgroundHistory),
        // The service reads file changes on Windows and Linux.
        if cfg!(any(windows, target_os = "linux")) {
            service(Feature::FileChangesAnytime)
        } else {
            item(Feature::FileChangesAnytime, Missing, Reason::Planned)
        },
        item(Feature::RemoteAccess, Missing, Reason::Planned),
    ]
}

/// Linux: whether another user's process (init, pid 1) can be inspected.
#[cfg(unix)]
fn others_readable() -> bool {
    std::fs::read_link("/proc/1/exe").is_ok() && std::fs::read_dir("/proc/1/fd").is_ok()
}

#[cfg(not(unix))]
fn others_readable() -> bool {
    false
}

#[cfg(unix)]
pub(crate) fn is_elevated() -> bool {
    // SAFETY: geteuid has no preconditions.
    unsafe { libc::geteuid() == 0 }
}

#[cfg(windows)]
pub(crate) fn is_elevated() -> bool {
    use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
    use windows_sys::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};

    let mut token: HANDLE = std::ptr::null_mut();
    // SAFETY: the pseudo handle of the current process is always valid;
    // `token` is closed below.
    if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) } == 0 {
        return false;
    }
    let mut elevation = TOKEN_ELEVATION { TokenIsElevated: 0 };
    let mut size = 0u32;
    // SAFETY: the buffer is a TOKEN_ELEVATION of the given size.
    let ok = unsafe {
        GetTokenInformation(
            token,
            TokenElevation,
            (&mut elevation as *mut TOKEN_ELEVATION).cast(),
            std::mem::size_of::<TOKEN_ELEVATION>() as u32,
            &mut size,
        )
    };
    // SAFETY: `token` was opened above.
    unsafe { CloseHandle(token) };
    ok != 0 && elevation.TokenIsElevated != 0
}

#[cfg(test)]
mod tests {
    use super::*;

    fn probe() -> Probe {
        Probe {
            elevated: false,
            others_readable: false,
            gpus: 1,
            sensors: Sensors {
                temperatures: 3,
                fans: 1,
                clock: true,
                batteries: 0,
            },
            services: Ok((100, 0, 0)),
            startup: (5, 3),
            agent: AgentState::NotInstalled,
        }
    }

    fn find(items: &[CapabilityItem], feature: Feature) -> (Availability, Reason) {
        let item = items.iter().find(|i| i.feature == feature).unwrap();
        (item.availability, item.reason)
    }

    #[test]
    fn a_standard_user_on_linux_sees_own_processes_only() {
        let items = evaluate(&probe(), false);
        assert_eq!(
            find(&items, Feature::ConnectionsPerProcess),
            (Availability::Partial, Reason::OwnProcessesOnly)
        );
        assert_eq!(
            find(&items, Feature::EndOtherProcesses),
            (Availability::Missing, Reason::NeedsAdmin)
        );
        assert_eq!(
            find(&items, Feature::StartupChange),
            (Availability::Partial, Reason::SomeNeedAdmin)
        );
        assert_eq!(
            find(&items, Feature::GpuPerProcess),
            (Availability::Partial, Reason::DriverDependent)
        );
    }

    #[test]
    fn root_unlocks_the_rights_dependent_features() {
        let p = Probe {
            elevated: true,
            services: Ok((100, 100, 0)),
            startup: (5, 5),
            ..probe()
        };
        let items = evaluate(&p, false);
        for feature in [
            Feature::OtherProcessDetails,
            Feature::ConnectionsPerProcess,
            Feature::EndOtherProcesses,
            Feature::ServicesControl,
            Feature::StartupChange,
        ] {
            assert_eq!(
                find(&items, feature).0,
                Availability::Available,
                "{feature:?}"
            );
        }
        // Planned service features stay missing, whatever the rights.
        assert_eq!(
            find(&items, Feature::BackgroundHistory),
            (Availability::Missing, Reason::NeedsService)
        );
    }

    #[test]
    fn traffic_per_process_needs_rights_on_windows_and_is_tcp_on_linux() {
        let status = crate::agent::AgentStatus {
            version: "0.1.0".into(),
            pid: 1,
            started_ms: 0,
            heartbeat_ms: 0,
        };
        let user = probe();
        let admin = Probe {
            elevated: true,
            ..probe()
        };
        let with_service = Probe {
            agent: AgentState::Running(status),
            ..probe()
        };
        let stopped = Probe {
            agent: AgentState::Stopped,
            ..probe()
        };
        let on_windows = |p: &Probe| find(&evaluate(p, true), Feature::BandwidthPerProcess);
        assert_eq!(
            on_windows(&user),
            (Availability::Missing, Reason::NeedsElevatedService)
        );
        assert_eq!(
            on_windows(&stopped),
            (Availability::Missing, Reason::ServiceStopped)
        );
        assert_eq!(on_windows(&admin), (Availability::Available, Reason::None));
        assert_eq!(
            on_windows(&with_service),
            (Availability::Available, Reason::None)
        );
        if cfg!(target_os = "linux") {
            let on_linux = |p: &Probe| find(&evaluate(p, false), Feature::BandwidthPerProcess);
            assert_eq!(
                on_linux(&user),
                (Availability::Partial, Reason::OwnProcessesTcpOnly)
            );
            assert_eq!(on_linux(&admin), (Availability::Partial, Reason::TcpOnly));
            assert_eq!(
                on_linux(&with_service),
                (Availability::Partial, Reason::TcpOnly)
            );
        }
    }

    #[test]
    fn user_services_are_named_as_such() {
        let p = Probe {
            services: Ok((100, 12, 12)),
            ..probe()
        };
        assert_eq!(
            find(&evaluate(&p, false), Feature::ServicesControl),
            (Availability::Partial, Reason::UserServicesOnly)
        );
        assert_eq!(
            find(&evaluate(&p, true), Feature::ServicesControl),
            (Availability::Partial, Reason::SomeNeedAdmin)
        );
    }

    #[test]
    fn missing_hardware_and_service_manager_are_explained() {
        let p = Probe {
            gpus: 0,
            services: Err(ServiceError::Unavailable(String::new())),
            ..probe()
        };
        let items = evaluate(&p, false);
        assert_eq!(
            find(&items, Feature::GpuPerProcess),
            (Availability::Missing, Reason::NoGpu)
        );
        assert_eq!(
            find(&items, Feature::ServicesControl),
            (Availability::Missing, Reason::NoServiceManager)
        );
    }

    #[test]
    fn the_running_service_records_the_history() {
        let status = crate::agent::AgentStatus {
            version: "0.1.0".into(),
            pid: 1,
            started_ms: 0,
            heartbeat_ms: 0,
        };
        let running = Probe {
            agent: AgentState::Running(status),
            ..probe()
        };
        assert_eq!(
            find(&evaluate(&running, true), Feature::BackgroundHistory).0,
            Availability::Available
        );
        // The service reads file changes on Windows and Linux only.
        assert_eq!(
            find(&evaluate(&running, true), Feature::FileChangesAnytime).0,
            if cfg!(any(windows, target_os = "linux")) {
                Availability::Available
            } else {
                Availability::Missing
            }
        );
        let stopped = Probe {
            agent: AgentState::Stopped,
            ..probe()
        };
        assert_eq!(
            find(&evaluate(&stopped, true), Feature::BackgroundHistory),
            (Availability::Missing, Reason::ServiceStopped)
        );
    }

    #[test]
    fn windows_reads_other_processes_without_admin() {
        let items = evaluate(&probe(), true);
        assert_eq!(
            find(&items, Feature::DiskIoPerProcess).0,
            Availability::Available
        );
        assert_eq!(
            find(&items, Feature::OtherProcessDetails),
            (Availability::Partial, Reason::SomeNeedAdmin)
        );
    }

    #[test]
    fn sensors_are_explained_per_platform() {
        let linux = evaluate(&probe(), false);
        assert_eq!(
            find(&linux, Feature::Temperatures),
            (Availability::Available, Reason::None)
        );
        assert_eq!(
            find(&linux, Feature::Fans),
            (Availability::Available, Reason::None)
        );
        assert_eq!(
            find(&linux, Feature::Battery),
            (Availability::Missing, Reason::NoBattery)
        );
        // Windows without a driver: graphics card, drives and ACPI zones,
        // the graphics card's fan.
        let windows = evaluate(&probe(), true);
        assert_eq!(
            find(&windows, Feature::Temperatures),
            (Availability::Partial, Reason::DriverFreeOnly)
        );
        assert_eq!(
            find(&windows, Feature::Fans),
            (Availability::Partial, Reason::GpuFansOnly)
        );
        let no_gpu_fan = Probe {
            sensors: Sensors {
                fans: 0,
                ..probe().sensors
            },
            ..probe()
        };
        assert_eq!(
            find(&evaluate(&no_gpu_fan, true), Feature::Fans),
            (Availability::Missing, Reason::NeedsDriver)
        );
        // A virtual machine reports nothing.
        let vm = Probe {
            sensors: Sensors::default(),
            ..probe()
        };
        let items = evaluate(&vm, false);
        for feature in [Feature::Temperatures, Feature::Fans, Feature::CpuClock] {
            assert_eq!(
                find(&items, feature),
                (Availability::Missing, Reason::NoSensors),
                "{feature:?}"
            );
        }
        assert_eq!(
            find(&evaluate(&vm, true), Feature::Temperatures),
            (Availability::Missing, Reason::NeedsDriver)
        );
        let laptop = Probe {
            sensors: Sensors {
                batteries: 1,
                ..Sensors::default()
            },
            ..probe()
        };
        assert_eq!(
            find(&evaluate(&laptop, false), Feature::Battery).0,
            Availability::Available
        );
    }

    #[test]
    fn checks_this_computer() {
        let report = capabilities();
        assert_eq!(report.items.len(), 22);
        assert_eq!(
            report.items[0].availability,
            Availability::Available,
            "system totals always work"
        );
    }
}
