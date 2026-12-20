//! What works on this computer, for the Capabilities page.

use tm_core::{Availability, Feature, Reason};

/// A feature the Capabilities page reports on.
pub enum CapabilityFeature {
    SystemTotals,
    ProcessList,
    OtherProcessDetails,
    DiskIoPerProcess,
    ConnectionsPerProcess,
    FileLocks,
    GpuPerProcess,
    Temperatures,
    Fans,
    CpuClock,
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
    FileChangesAnytime,
    RemoteAccess,
}

pub enum CapabilityStatus {
    Available,
    Partial,
    Missing,
}

/// Why a feature is limited or missing.
pub enum CapabilityReason {
    None,
    NeedsAdmin,
    SomeNeedAdmin,
    OwnProcessesOnly,
    UserServicesOnly,
    DriverDependent,
    NoGpu,
    NoServiceManager,
    NeedsService,
    ServiceStopped,
    Planned,
    /// The computer doesn't report this sensor.
    NoSensors,
    NoBattery,
    /// Windows reports it only to elevated programs.
    NeedsElevatedService,
    /// Windows: graphics cards, drives and ACPI thermal zones, no CPU sensors.
    DriverFreeOnly,
    /// Windows: needs administrator rights or the background service.
    AdminOrService,
    /// Linux: TCP only.
    TcpOnly,
    /// Linux without root: TCP of the user's own processes only.
    OwnProcessesTcpOnly,
    /// Windows: only a hardware driver reads these sensors, administrator
    /// rights don't help.
    NeedsDriver,
    /// Windows: only the graphics cards' fans.
    GpuFansOnly,
}

pub struct CapabilityEntry {
    pub feature: CapabilityFeature,
    pub status: CapabilityStatus,
    pub reason: CapabilityReason,
}

pub struct CapabilityReport {
    /// Running with administrator (Windows) or root (Linux) rights.
    pub elevated: bool,
    pub entries: Vec<CapabilityEntry>,
}

/// Checks every feature on this computer; takes up to a second or two.
pub fn read_capabilities() -> CapabilityReport {
    let report = tm_core::capabilities();
    CapabilityReport {
        elevated: report.elevated,
        entries: report
            .items
            .into_iter()
            .map(|item| CapabilityEntry {
                feature: feature(item.feature),
                status: match item.availability {
                    Availability::Available => CapabilityStatus::Available,
                    Availability::Partial => CapabilityStatus::Partial,
                    Availability::Missing => CapabilityStatus::Missing,
                },
                reason: reason(item.reason),
            })
            .collect(),
    }
}

fn feature(f: Feature) -> CapabilityFeature {
    use CapabilityFeature as C;
    match f {
        Feature::SystemTotals => C::SystemTotals,
        Feature::ProcessList => C::ProcessList,
        Feature::OtherProcessDetails => C::OtherProcessDetails,
        Feature::DiskIoPerProcess => C::DiskIoPerProcess,
        Feature::ConnectionsPerProcess => C::ConnectionsPerProcess,
        Feature::FileLocks => C::FileLocks,
        Feature::GpuPerProcess => C::GpuPerProcess,
        Feature::Temperatures => C::Temperatures,
        Feature::Fans => C::Fans,
        Feature::CpuClock => C::CpuClock,
        Feature::Battery => C::Battery,
        Feature::EndOtherProcesses => C::EndOtherProcesses,
        Feature::ServicesView => C::ServicesView,
        Feature::ServicesControl => C::ServicesControl,
        Feature::StartupChange => C::StartupChange,
        Feature::StorageScan => C::StorageScan,
        Feature::StorageFast => C::StorageFast,
        Feature::FileLevelIo => C::FileLevelIo,
        Feature::BandwidthPerProcess => C::BandwidthPerProcess,
        Feature::BackgroundHistory => C::BackgroundHistory,
        Feature::FileChangesAnytime => C::FileChangesAnytime,
        Feature::RemoteAccess => C::RemoteAccess,
    }
}

fn reason(r: Reason) -> CapabilityReason {
    use CapabilityReason as C;
    match r {
        Reason::None => C::None,
        Reason::NeedsAdmin => C::NeedsAdmin,
        Reason::SomeNeedAdmin => C::SomeNeedAdmin,
        Reason::OwnProcessesOnly => C::OwnProcessesOnly,
        Reason::UserServicesOnly => C::UserServicesOnly,
        Reason::DriverDependent => C::DriverDependent,
        Reason::NoGpu => C::NoGpu,
        Reason::NoServiceManager => C::NoServiceManager,
        Reason::NeedsService => C::NeedsService,
        Reason::ServiceStopped => C::ServiceStopped,
        Reason::Planned => C::Planned,
        Reason::NoSensors => C::NoSensors,
        Reason::NoBattery => C::NoBattery,
        Reason::NeedsElevatedService => C::NeedsElevatedService,
        Reason::DriverFreeOnly => C::DriverFreeOnly,
        Reason::AdminOrService => C::AdminOrService,
        Reason::TcpOnly => C::TcpOnly,
        Reason::OwnProcessesTcpOnly => C::OwnProcessesTcpOnly,
        Reason::NeedsDriver => C::NeedsDriver,
        Reason::GpuFansOnly => C::GpuFansOnly,
    }
}
