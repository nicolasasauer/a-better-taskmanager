//! Starting the app when the user signs in, for the Flutter UI.

use tm_core::autostart::AutostartState;

/// Whether the app starts when the user signs in.
pub enum AutostartStatus {
    Disabled,
    Enabled,
    /// Switched off in the system's settings; only the user can switch it
    /// on there again.
    DisabledInSystemSettings,
    /// Set by an administrator's policy.
    EnabledByPolicy,
    DisabledByPolicy,
    /// Not possible on this system or in this kind of installation.
    Unsupported,
}

impl From<AutostartState> for AutostartStatus {
    fn from(s: AutostartState) -> Self {
        match s {
            AutostartState::Off => AutostartStatus::Disabled,
            AutostartState::On => AutostartStatus::Enabled,
            AutostartState::OffInSystemSettings => AutostartStatus::DisabledInSystemSettings,
            AutostartState::ManagedOn => AutostartStatus::EnabledByPolicy,
            AutostartState::ManagedOff => AutostartStatus::DisabledByPolicy,
            AutostartState::Unsupported => AutostartStatus::Unsupported,
        }
    }
}

/// Whether the app starts at sign-in (runs off the UI thread: Windows asks
/// the package's startup task).
pub fn autostart_status() -> AutostartStatus {
    tm_core::autostart::autostart_state().into()
}

/// Switches starting at sign-in on or off; the state afterwards, which can
/// differ from the one asked for.
pub fn set_autostart(enabled: bool) -> Result<AutostartStatus, String> {
    tm_core::autostart::set_autostart(enabled).map(Into::into)
}
