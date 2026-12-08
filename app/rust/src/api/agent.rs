//! The optional background service (`tm-agent`), for the Capabilities page.

use tm_core::agent::{self, AgentState, ElevatedError};

pub enum AgentRunState {
    NotInstalled,
    /// Installed, but not running.
    Stopped,
    Running,
}

pub struct AgentInfo {
    pub state: AgentRunState,
    /// Of the running service.
    pub version: Option<String>,
    pub started_ms: Option<i64>,
    /// This build ships the service program, so it can be installed.
    pub bundled: bool,
}

/// Whether the service is installed and running; cheap, reads one file.
#[flutter_rust_bridge::frb(sync)]
pub fn agent_info() -> AgentInfo {
    let bundled = agent::bundled_agent().is_some();
    match agent::agent_state() {
        AgentState::NotInstalled => AgentInfo {
            state: AgentRunState::NotInstalled,
            version: None,
            started_ms: None,
            bundled,
        },
        AgentState::Stopped => AgentInfo {
            state: AgentRunState::Stopped,
            version: None,
            started_ms: None,
            bundled,
        },
        AgentState::Running(s) => AgentInfo {
            state: AgentRunState::Running,
            version: Some(s.version),
            started_ms: i64::try_from(s.started_ms).ok(),
            bundled,
        },
    }
}

pub enum AgentActionStatus {
    Done,
    /// The user declined the administrator / root prompt.
    Declined,
    /// This build doesn't include the service program.
    NotBundled,
    Failed,
}

pub struct AgentActionResult {
    pub status: AgentActionStatus,
    pub message: Option<String>,
}

fn result(r: Result<(), ElevatedError>) -> AgentActionResult {
    let (status, message) = match r {
        Ok(()) => (AgentActionStatus::Done, None),
        Err(ElevatedError::Declined) => (AgentActionStatus::Declined, None),
        Err(ElevatedError::Failed(code)) => {
            (AgentActionStatus::Failed, Some(format!("exit code {code}")))
        }
        Err(ElevatedError::Unavailable(e)) => (AgentActionStatus::Failed, Some(e)),
    };
    AgentActionResult { status, message }
}

/// Installs and starts the service; asks for administrator / root rights.
pub fn install_agent() -> AgentActionResult {
    match agent::bundled_agent() {
        Some(exe) => result(agent::run_elevated(&exe, &["install"])),
        None => AgentActionResult {
            status: AgentActionStatus::NotBundled,
            message: None,
        },
    }
}

/// Stops and removes the service with its recorded history; asks for
/// administrator / root rights.
pub fn uninstall_agent() -> AgentActionResult {
    // Its files can't be removed while we hold the history open.
    super::history::close_agent_history();
    // Prefer the copy next to the app: the installed one can't delete
    // itself while it runs (Windows).
    let installed = agent::install_dir().join(agent::AGENT_EXE);
    let exe = agent::bundled_agent().or_else(|| installed.is_file().then_some(installed));
    match exe {
        Some(exe) => result(agent::run_elevated(&exe, &["uninstall"])),
        None => AgentActionResult {
            status: AgentActionStatus::NotBundled,
            message: None,
        },
    }
}
