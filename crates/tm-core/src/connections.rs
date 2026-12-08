//! Open network connections and listening ports, with the owning process:
//! "who talks to whom?".
//!
//! Without administrator rights, Windows reports the owner of every
//! connection; Linux only for the user's own processes (others have
//! `pid: None`).

use std::net::{IpAddr, SocketAddr};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Protocol {
    Tcp,
    Udp,
}

/// TCP connection state. UDP sockets are [`ConnectionState::Listen`] when
/// they only receive, [`ConnectionState::Established`] when connected to
/// one peer.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ConnectionState {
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Connection {
    pub protocol: Protocol,
    pub local: SocketAddr,
    /// `None` for listening sockets and unconnected UDP sockets.
    pub remote: Option<SocketAddr>,
    pub state: ConnectionState,
    /// Owning process, if it may be looked up without elevated rights.
    pub pid: Option<u32>,
}

/// All TCP and UDP sockets (IPv4 and IPv6) of the system.
///
/// This is a snapshot, meant to be called on demand (every few seconds
/// while a view shows it), not on every sampling tick.
pub fn connections() -> Vec<Connection> {
    imp::connections()
}

#[cfg_attr(not(any(target_os = "linux", windows)), allow(dead_code))]
fn remote_or_none(addr: SocketAddr) -> Option<SocketAddr> {
    (!addr.ip().is_unspecified() || addr.port() != 0).then_some(addr)
}

#[allow(dead_code)] // unused on platforms without an implementation
fn unspecified(v6: bool) -> IpAddr {
    if v6 {
        IpAddr::V6(std::net::Ipv6Addr::UNSPECIFIED)
    } else {
        IpAddr::V4(std::net::Ipv4Addr::UNSPECIFIED)
    }
}

#[cfg(target_os = "linux")]
mod imp {
    use super::{remote_or_none, Connection, ConnectionState, Protocol};
    use std::collections::HashMap;
    use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};

    pub fn connections() -> Vec<Connection> {
        let owners = socket_owners();
        let mut all = Vec::new();
        for (file, protocol) in [
            ("tcp", Protocol::Tcp),
            ("tcp6", Protocol::Tcp),
            ("udp", Protocol::Udp),
            ("udp6", Protocol::Udp),
        ] {
            let Ok(text) = std::fs::read_to_string(format!("/proc/net/{file}")) else {
                continue;
            };
            all.extend(
                parse_proc_net(&text, protocol)
                    .into_iter()
                    .map(|(mut c, inode)| {
                        c.pid = owners.get(&inode).copied();
                        c
                    }),
            );
        }
        all
    }

    /// Socket inode -> PID, from the `/proc/<pid>/fd` links we may read
    /// (the user's own processes without root).
    fn socket_owners() -> HashMap<u64, u32> {
        let mut owners = HashMap::new();
        let Ok(procs) = std::fs::read_dir("/proc") else {
            return owners;
        };
        for entry in procs.flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|s| s.parse::<u32>().ok())
            else {
                continue;
            };
            let Ok(fds) = std::fs::read_dir(entry.path().join("fd")) else {
                continue;
            };
            for fd in fds.flatten() {
                let Ok(target) = std::fs::read_link(fd.path()) else {
                    continue;
                };
                let target = target.to_string_lossy();
                if let Some(inode) = target
                    .strip_prefix("socket:[")
                    .and_then(|s| s.strip_suffix(']'))
                    .and_then(|s| s.parse().ok())
                {
                    owners.insert(inode, pid);
                }
            }
        }
        owners
    }

    /// Parses `/proc/net/{tcp,tcp6,udp,udp6}`; returns each connection with
    /// its socket inode.
    pub fn parse_proc_net(text: &str, protocol: Protocol) -> Vec<(Connection, u64)> {
        text.lines()
            .skip(1)
            .filter_map(|line| {
                let f: Vec<&str> = line.split_whitespace().collect();
                let local = parse_addr(f.get(1)?)?;
                let remote = parse_addr(f.get(2)?)?;
                let state = u8::from_str_radix(f.get(3)?, 16).ok()?;
                let inode = f.get(9)?.parse().ok()?;
                let state = match (protocol, state) {
                    (Protocol::Udp, 1) => ConnectionState::Established,
                    (Protocol::Udp, _) => ConnectionState::Listen,
                    (_, 1) => ConnectionState::Established,
                    (_, 2) => ConnectionState::SynSent,
                    (_, 3) => ConnectionState::SynReceived,
                    (_, 4) => ConnectionState::FinWait1,
                    (_, 5) => ConnectionState::FinWait2,
                    (_, 6) => ConnectionState::TimeWait,
                    (_, 7) => ConnectionState::Closed,
                    (_, 8) => ConnectionState::CloseWait,
                    (_, 9) => ConnectionState::LastAck,
                    (_, 10) => ConnectionState::Listen,
                    (_, 11) => ConnectionState::Closing,
                    _ => ConnectionState::Unknown,
                };
                Some((
                    Connection {
                        protocol,
                        local,
                        remote: remote_or_none(remote),
                        state,
                        pid: None,
                    },
                    inode,
                ))
            })
            .collect()
    }

    /// `0100007F:0035` (IPv4) or 32 hex digits (IPv6), each 32-bit word in
    /// host byte order, followed by the port in hex.
    fn parse_addr(s: &str) -> Option<SocketAddr> {
        let (ip, port) = s.split_once(':')?;
        let port = u16::from_str_radix(port, 16).ok()?;
        let words: Option<Vec<u32>> = (0..ip.len() / 8)
            .map(|i| u32::from_str_radix(&ip[i * 8..i * 8 + 8], 16).ok())
            .collect();
        let bytes: Vec<u8> = words?.iter().flat_map(|w| w.to_ne_bytes()).collect();
        let ip = match bytes.len() {
            4 => IpAddr::V4(Ipv4Addr::from(<[u8; 4]>::try_from(bytes).ok()?)),
            16 => {
                let v6 = Ipv6Addr::from(<[u8; 16]>::try_from(bytes).ok()?);
                // Show IPv4-mapped addresses (::ffff:a.b.c.d) as IPv4.
                v6.to_ipv4_mapped().map_or(IpAddr::V6(v6), IpAddr::V4)
            }
            _ => return None,
        };
        Some(SocketAddr::new(ip, port))
    }
}

#[cfg(windows)]
mod imp {
    use super::{remote_or_none, unspecified, Connection, ConnectionState, Protocol};
    use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
    use windows_sys::Win32::Foundation::{ERROR_INSUFFICIENT_BUFFER, NO_ERROR};
    use windows_sys::Win32::NetworkManagement::IpHelper::{
        GetExtendedTcpTable, GetExtendedUdpTable, MIB_TCP6ROW_OWNER_PID, MIB_TCPROW_OWNER_PID,
        MIB_UDP6ROW_OWNER_PID, MIB_UDPROW_OWNER_PID, TCP_TABLE_OWNER_PID_ALL, UDP_TABLE_OWNER_PID,
    };

    const AF_INET: u32 = 2;
    const AF_INET6: u32 = 23;

    pub fn connections() -> Vec<Connection> {
        let mut all = Vec::new();
        let tcp = |buf: *mut _, size: &mut u32, af| unsafe {
            GetExtendedTcpTable(buf, size, 0, af, TCP_TABLE_OWNER_PID_ALL, 0)
        };
        let udp = |buf: *mut _, size: &mut u32, af| unsafe {
            GetExtendedUdpTable(buf, size, 0, af, UDP_TABLE_OWNER_PID, 0)
        };
        for r in table::<MIB_TCPROW_OWNER_PID>(|b, s| tcp(b, s, AF_INET)) {
            all.push(Connection {
                protocol: Protocol::Tcp,
                local: v4(r.dwLocalAddr, r.dwLocalPort),
                remote: remote_or_none(v4(r.dwRemoteAddr, r.dwRemotePort)),
                state: tcp_state(r.dwState),
                pid: Some(r.dwOwningPid),
            });
        }
        for r in table::<MIB_TCP6ROW_OWNER_PID>(|b, s| tcp(b, s, AF_INET6)) {
            all.push(Connection {
                protocol: Protocol::Tcp,
                local: v6(r.ucLocalAddr, r.dwLocalPort),
                remote: remote_or_none(v6(r.ucRemoteAddr, r.dwRemotePort)),
                state: tcp_state(r.dwState),
                pid: Some(r.dwOwningPid),
            });
        }
        for r in table::<MIB_UDPROW_OWNER_PID>(|b, s| udp(b, s, AF_INET)) {
            all.push(udp_socket(v4(r.dwLocalAddr, r.dwLocalPort), r.dwOwningPid));
        }
        for r in table::<MIB_UDP6ROW_OWNER_PID>(|b, s| udp(b, s, AF_INET6)) {
            all.push(udp_socket(v6(r.ucLocalAddr, r.dwLocalPort), r.dwOwningPid));
        }
        all
    }

    fn udp_socket(local: SocketAddr, pid: u32) -> Connection {
        Connection {
            protocol: Protocol::Udp,
            local,
            remote: None,
            state: ConnectionState::Listen,
            pid: Some(pid),
        }
    }

    /// Reads an IP Helper table: a `u32` entry count followed by the rows.
    fn table<R: Copy>(fetch: impl Fn(*mut core::ffi::c_void, &mut u32) -> u32) -> Vec<R> {
        let mut size = 0u32;
        // The table may grow between the size query and the read: retry.
        for _ in 0..4 {
            let mut buffer = vec![0u64; (size as usize).div_ceil(8).max(1)];
            size = (buffer.len() * 8) as u32;
            match fetch(buffer.as_mut_ptr().cast(), &mut size) {
                NO_ERROR => {
                    let base = buffer.as_ptr().cast::<u8>();
                    // SAFETY: the table starts with the entry count.
                    let count = unsafe { base.cast::<u32>().read() } as usize;
                    // Rows follow the count, aligned to their own alignment.
                    let offset =
                        std::mem::size_of::<u32>().next_multiple_of(std::mem::align_of::<R>());
                    let rows = unsafe { base.add(offset).cast::<R>() };
                    // SAFETY: Windows wrote `count` rows into the buffer.
                    return (0..count).map(|i| unsafe { rows.add(i).read() }).collect();
                }
                ERROR_INSUFFICIENT_BUFFER => continue,
                _ => break,
            }
        }
        Vec::new()
    }

    /// Ports are stored in network byte order in the low 16 bits.
    fn port(p: u32) -> u16 {
        u16::from_be(p as u16)
    }

    fn v4(addr: u32, p: u32) -> SocketAddr {
        SocketAddr::new(IpAddr::V4(Ipv4Addr::from(addr.to_ne_bytes())), port(p))
    }

    fn v6(addr: [u8; 16], p: u32) -> SocketAddr {
        let ip = Ipv6Addr::from(addr);
        let ip = if ip.is_unspecified() {
            unspecified(true)
        } else {
            ip.to_ipv4_mapped().map_or(IpAddr::V6(ip), IpAddr::V4)
        };
        SocketAddr::new(ip, port(p))
    }

    fn tcp_state(s: u32) -> ConnectionState {
        match s {
            1 => ConnectionState::Closed,
            2 => ConnectionState::Listen,
            3 => ConnectionState::SynSent,
            4 => ConnectionState::SynReceived,
            5 => ConnectionState::Established,
            6 => ConnectionState::FinWait1,
            7 => ConnectionState::FinWait2,
            8 => ConnectionState::CloseWait,
            9 => ConnectionState::Closing,
            10 => ConnectionState::LastAck,
            11 => ConnectionState::TimeWait,
            _ => ConnectionState::Unknown,
        }
    }
}

#[cfg(not(any(target_os = "linux", windows)))]
mod imp {
    pub fn connections() -> Vec<super::Connection> {
        Vec::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;

    #[test]
    fn finds_own_listening_socket() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let all = connections();
        if !cfg!(any(target_os = "linux", windows)) {
            assert!(all.is_empty(), "no implementation on this platform yet");
            return;
        }
        let own = all
            .iter()
            .find(|c| c.protocol == Protocol::Tcp && c.local.port() == port)
            .expect("own listener is listed");
        assert_eq!(own.state, ConnectionState::Listen);
        assert_eq!(own.remote, None);
        assert_eq!(own.local.ip(), IpAddr::V4(std::net::Ipv4Addr::LOCALHOST));
        assert_eq!(own.pid, Some(std::process::id()));
    }

    #[test]
    fn finds_own_established_connection() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let client = std::net::TcpStream::connect(addr).unwrap();
        let _server = listener.accept().unwrap();
        let local = client.local_addr().unwrap();
        let all = connections();
        if !cfg!(any(target_os = "linux", windows)) {
            assert!(all.is_empty(), "no implementation on this platform yet");
            return;
        }
        let c = all
            .iter()
            .find(|c| c.local == local)
            .expect("client side is listed");
        assert_eq!(c.state, ConnectionState::Established);
        assert_eq!(c.remote, Some(addr));
        assert_eq!(c.pid, Some(std::process::id()));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn parses_proc_net() {
        let tcp = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n   0: 0100007F:0035 00000000:0000 0A 00000000:00000000 00:00000000 00000000   101        0 12345 1\n   1: 0F02000A:C350 2D60B95D:01BB 01 00000000:00000000 00:00000000 00000000  1000        0 678 1\n";
        let parsed = imp::parse_proc_net(tcp, Protocol::Tcp);
        assert_eq!(parsed.len(), 2);
        let (listen, inode) = &parsed[0];
        assert_eq!(*inode, 12345);
        assert_eq!(listen.local, "127.0.0.1:53".parse().unwrap());
        assert_eq!(listen.state, ConnectionState::Listen);
        assert_eq!(listen.remote, None);
        let (est, _) = &parsed[1];
        assert_eq!(est.local, "10.0.2.15:50000".parse().unwrap());
        assert_eq!(est.remote, Some("93.185.96.45:443".parse().unwrap()));
        assert_eq!(est.state, ConnectionState::Established);

        let tcp6 = "header\n   0: 0000000000000000FFFF00000100007F:1F90 00000000000000000000000000000000:0000 0A 0:0 0:0 0 0 0 99 1\n";
        let (mapped, _) = &imp::parse_proc_net(tcp6, Protocol::Tcp)[0];
        assert_eq!(mapped.local, "127.0.0.1:8080".parse().unwrap());
    }
}
