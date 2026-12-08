//! Background services for the Flutter UI.

use crate::api::actions::{ActionOutcome, ActionStatus};
use tm_core::{ServiceAction, ServiceError, ServiceStartMode, ServiceState};

/// Whether a service runs.
pub enum ServiceRunState {
    Running,
    Stopped,
    Starting,
    Stopping,
    Paused,
    /// Stopped because it failed.
    Failed,
    Other,
}

/// How a service starts.
pub enum ServiceStartKind {
    Automatic,
    AutomaticDelayed,
    Manual,
    Disabled,
    Other,
}

/// What to do with a service.
pub enum ServiceCommand {
    Start,
    Stop,
    Restart,
}

pub struct ServiceEntry {
    /// The service's name, which identifies it.
    pub name: String,
    pub display_name: String,
    pub description: Option<String>,
    pub state: ServiceRunState,
    pub start_mode: ServiceStartKind,
    /// The process it runs in, while running.
    pub pid: Option<u32>,
    /// A service of the user's own session (Linux).
    pub user_service: bool,
    /// Whether this user may start and stop it.
    pub can_control: bool,
}

/// The installed services, or why they can't be read.
pub struct ServiceList {
    pub services: Vec<ServiceEntry>,
    /// Set when the service manager can't be reached (e.g. no systemd).
    pub unavailable: Option<String>,
}

/// The installed services, sorted by display name.
pub fn list_services() -> ServiceList {
    match tm_core::services() {
        Ok(list) => ServiceList {
            services: list
                .into_iter()
                .map(|s| ServiceEntry {
                    name: s.name,
                    display_name: s.display_name,
                    description: s.description,
                    state: match s.state {
                        ServiceState::Running => ServiceRunState::Running,
                        ServiceState::Stopped => ServiceRunState::Stopped,
                        ServiceState::Starting => ServiceRunState::Starting,
                        ServiceState::Stopping => ServiceRunState::Stopping,
                        ServiceState::Paused => ServiceRunState::Paused,
                        ServiceState::Failed => ServiceRunState::Failed,
                        ServiceState::Other => ServiceRunState::Other,
                    },
                    start_mode: match s.start_mode {
                        ServiceStartMode::Automatic => ServiceStartKind::Automatic,
                        ServiceStartMode::AutomaticDelayed => ServiceStartKind::AutomaticDelayed,
                        ServiceStartMode::Manual => ServiceStartKind::Manual,
                        ServiceStartMode::Disabled => ServiceStartKind::Disabled,
                        ServiceStartMode::Other => ServiceStartKind::Other,
                    },
                    pid: s.pid,
                    user_service: s.user_service,
                    can_control: s.can_control,
                })
                .collect(),
            unavailable: None,
        },
        Err(e) => ServiceList {
            services: Vec::new(),
            unavailable: Some(e.to_string()),
        },
    }
}

/// Starts, stops or restarts a service. [ActionStatus::Gone] means the
/// service doesn't exist (any more).
pub fn control_service(name: String, user_service: bool, command: ServiceCommand) -> ActionOutcome {
    let action = match command {
        ServiceCommand::Start => ServiceAction::Start,
        ServiceCommand::Stop => ServiceAction::Stop,
        ServiceCommand::Restart => ServiceAction::Restart,
    };
    let (status, message) = match tm_core::control_service(&name, user_service, action) {
        Ok(()) => (ActionStatus::Done, None),
        Err(ServiceError::NotFound) => (ActionStatus::Gone, None),
        Err(ServiceError::AccessDenied) => (ActionStatus::AccessDenied, None),
        Err(ServiceError::Unavailable(e)) | Err(ServiceError::Os(e)) => {
            (ActionStatus::Failed, Some(e))
        }
    };
    ActionOutcome { status, message }
}
