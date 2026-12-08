//! Programs that start with the computer, for the Flutter UI.

use crate::api::actions::{ActionOutcome, ActionStatus};
use tm_core::{StartupError, StartupScope, StartupSource};

/// Whom an entry starts for.
pub enum StartupScopeKind {
    User,
    AllUsers,
}

/// Where an entry is kept.
pub enum StartupSourceKind {
    /// A `Run` value in the Windows registry.
    Registry,
    /// A file or shortcut in a Startup folder.
    Folder,
    /// An XDG `.desktop` file.
    Desktop,
}

/// A program that starts with the computer.
pub struct StartupEntry {
    /// Identifies the entry for [set_startup_enabled].
    pub id: String,
    pub name: String,
    pub command: String,
    /// The program file, to match it with running processes.
    pub executable: Option<String>,
    /// A registry key or a file.
    pub location: String,
    pub source: StartupSourceKind,
    pub scope: StartupScopeKind,
    pub enabled: bool,
    /// Whether this user may switch it on or off.
    pub can_change: bool,
}

/// The programs that start with the computer, sorted by name.
pub fn list_startup_items() -> Vec<StartupEntry> {
    tm_core::startup_items()
        .into_iter()
        .map(|i| StartupEntry {
            id: i.id,
            name: i.name,
            command: i.command,
            executable: i.executable,
            location: i.location,
            source: match i.source {
                StartupSource::Registry => StartupSourceKind::Registry,
                StartupSource::Folder => StartupSourceKind::Folder,
                StartupSource::Desktop => StartupSourceKind::Desktop,
            },
            scope: match i.scope {
                StartupScope::User => StartupScopeKind::User,
                StartupScope::AllUsers => StartupScopeKind::AllUsers,
            },
            enabled: i.enabled,
            can_change: i.can_change,
        })
        .collect()
}

/// Switches a startup entry on or off. [ActionStatus::Gone] means the
/// entry no longer exists.
pub fn set_startup_enabled(id: String, enabled: bool) -> ActionOutcome {
    let (status, message) = match tm_core::set_startup_enabled(&id, enabled) {
        Ok(()) => (ActionStatus::Done, None),
        Err(StartupError::NotFound) => (ActionStatus::Gone, None),
        Err(StartupError::AccessDenied) => (ActionStatus::AccessDenied, None),
        Err(StartupError::Unsupported) => (ActionStatus::Unsupported, None),
        Err(StartupError::Os(e)) => (ActionStatus::Failed, Some(e)),
    };
    ActionOutcome { status, message }
}
