//! Settings of the optional MCP server (`tm-mcp`), which lets an AI
//! assistant read what the computer is doing. The server reads them before
//! every request, so changes apply at once.

use tm_core::mcp::{self, McpSettings};

/// What the settings page shows.
pub struct McpSettingsInfo {
    /// Master switch for the reading commands.
    pub read: bool,
    /// Commands turned off one by one.
    pub disabled: Vec<String>,
    /// All reading commands, in the order to list them.
    pub tools: Vec<String>,
    /// The server program shipped next to the app, if this build has one.
    pub server_path: Option<String>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn mcp_settings() -> McpSettingsInfo {
    let s = mcp::load();
    McpSettingsInfo {
        read: s.read,
        disabled: s.disabled,
        tools: mcp::READ_TOOLS.iter().map(|t| t.to_string()).collect(),
        server_path: mcp::bundled_server().map(|p| p.display().to_string()),
    }
}

/// Saves the switches; keeps what the app recorded about its history.
pub fn set_mcp_settings(read: bool, disabled: Vec<String>) -> anyhow::Result<()> {
    let settings = McpSettings {
        read,
        disabled,
        ..mcp::load()
    };
    Ok(mcp::save(&settings)?)
}

/// Tells the server where the app keeps its history.
pub fn remember_mcp_history_dir(directory: String) -> anyhow::Result<()> {
    Ok(mcp::remember_history_dir(std::path::Path::new(&directory))?)
}
