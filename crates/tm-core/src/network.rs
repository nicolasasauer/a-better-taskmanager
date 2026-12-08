//! Network throughput per adapter.

use std::time::Instant;

use sysinfo::Networks;

/// One network adapter, averaged since the previous reading.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkSnapshot {
    pub name: String,
    pub received_bytes_per_sec: u64,
    pub sent_bytes_per_sec: u64,
}

/// Reads [`NetworkSnapshot`]s for physical adapters only. Virtual ones
/// (loopback, bridges, container and VPN interfaces) are left out, because
/// their traffic also passes a physical adapter and would be counted twice.
pub struct NetworkReader {
    /// `None` if the platform's network statistics are unavailable.
    networks: Option<Networks>,
    last: Instant,
}

impl NetworkReader {
    pub fn new() -> Self {
        Self {
            networks: Networks::new_with_refreshed_list().ok(),
            last: Instant::now(),
        }
    }

    pub fn read(&mut self) -> Vec<NetworkSnapshot> {
        let Some(networks) = &mut self.networks else {
            return Vec::new();
        };
        networks.refresh(true);
        let now = Instant::now();
        let secs = now.duration_since(self.last).as_secs_f64();
        self.last = now;
        if secs <= 0.0 {
            return Vec::new();
        }
        let per_sec = |bytes: u64| (bytes as f64 / secs).round() as u64;
        let mut list: Vec<NetworkSnapshot> = networks
            .iter()
            .map(|(name, data)| (name.to_string_lossy(), data))
            .filter(|(name, _)| is_physical(name))
            .map(|(name, data)| NetworkSnapshot {
                name: name.into_owned(),
                received_bytes_per_sec: per_sec(data.received()),
                sent_bytes_per_sec: per_sec(data.transmitted()),
            })
            .collect();
        list.sort_by(|a, b| a.name.cmp(&b.name));
        list
    }
}

impl Default for NetworkReader {
    fn default() -> Self {
        Self::new()
    }
}

/// On Linux, physical adapters have a `device` link in sysfs. On Windows,
/// sysinfo already lists hardware adapters only.
fn is_physical(name: &str) -> bool {
    if cfg!(target_os = "linux") {
        std::path::Path::new("/sys/class/net")
            .join(name)
            .join("device")
            .exists()
    } else {
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn leaves_out_loopback() {
        let mut r = NetworkReader::new();
        std::thread::sleep(std::time::Duration::from_millis(20));
        let list = r.read();
        assert!(list.iter().all(|n| n.name != "lo"));
    }
}
