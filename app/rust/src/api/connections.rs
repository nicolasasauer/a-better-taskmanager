//! Open network connections, for the connections view.

use tm_core::{Connection, ConnectionState, Protocol};

pub enum NetProtocol {
    Tcp,
    Udp,
}

pub enum NetState {
    Listen,
    SynSent,
    SynReceived,
    Established,
    FinWait1,
    FinWait2,
    CloseWait,
    Closing,
    LastAck,
    TimeWait,
    Closed,
    Unknown,
}

/// One socket, as sent to Dart.
pub struct ConnectionInfo {
    pub protocol: NetProtocol,
    pub local_address: String,
    pub local_port: u16,
    /// `None` for listening sockets.
    pub remote_address: Option<String>,
    pub remote_port: Option<u16>,
    pub state: NetState,
    /// `None` where the owner can't be looked up without elevated rights.
    pub pid: Option<u32>,
}

impl From<Connection> for ConnectionInfo {
    fn from(c: Connection) -> Self {
        Self {
            protocol: match c.protocol {
                Protocol::Tcp => NetProtocol::Tcp,
                Protocol::Udp => NetProtocol::Udp,
            },
            local_address: c.local.ip().to_string(),
            local_port: c.local.port(),
            remote_address: c.remote.map(|r| r.ip().to_string()),
            remote_port: c.remote.map(|r| r.port()),
            state: match c.state {
                ConnectionState::Listen => NetState::Listen,
                ConnectionState::SynSent => NetState::SynSent,
                ConnectionState::SynReceived => NetState::SynReceived,
                ConnectionState::Established => NetState::Established,
                ConnectionState::FinWait1 => NetState::FinWait1,
                ConnectionState::FinWait2 => NetState::FinWait2,
                ConnectionState::CloseWait => NetState::CloseWait,
                ConnectionState::Closing => NetState::Closing,
                ConnectionState::LastAck => NetState::LastAck,
                ConnectionState::TimeWait => NetState::TimeWait,
                ConnectionState::Closed => NetState::Closed,
                ConnectionState::Unknown => NetState::Unknown,
            },
            pid: c.pid,
        }
    }
}

/// All TCP and UDP sockets of the system. Runs on a worker thread; meant
/// to be called every few seconds while the connections view is visible.
pub fn list_connections() -> Vec<ConnectionInfo> {
    tm_core::connections().into_iter().map(Into::into).collect()
}
