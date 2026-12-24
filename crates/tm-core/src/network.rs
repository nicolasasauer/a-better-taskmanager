//! Network throughput per adapter.

use std::time::Instant;

use sysinfo::Networks;

/// One network adapter, averaged since the previous reading.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkSnapshot {
    pub name: String,
    /// The adapter is made of software: a virtual switch's port (WSL,
    /// Hyper-V), a VPN. What it carries to the network also passes a
    /// physical adapter, and the rest never leaves the computer – so it is
    /// shown, but not added to the total (see [`network_total`]).
    pub is_virtual: bool,
    pub received_bytes_per_sec: u64,
    pub sent_bytes_per_sec: u64,
}

/// Received and sent bytes per second between the computer and the network:
/// the sum of the physical adapters, so traffic that also passes a virtual
/// one is not counted twice. `None` without any adapter.
pub fn network_total(adapters: &[NetworkSnapshot]) -> Option<(u64, u64)> {
    (!adapters.is_empty()).then(|| {
        adapters
            .iter()
            .filter(|n| !n.is_virtual)
            .fold((0, 0), |(received, sent), n| {
                (
                    received + n.received_bytes_per_sec,
                    sent + n.sent_bytes_per_sec,
                )
            })
    })
}

/// Reads [`NetworkSnapshot`]s. On Linux, virtual adapters (loopback,
/// bridges, container and VPN interfaces) are left out; on Windows, those
/// with a link of their own are listed and marked.
pub struct NetworkReader {
    /// `None` if the platform's network statistics are unavailable.
    networks: Option<Networks>,
    last: Instant,
    #[cfg(windows)]
    kinds: windows::AdapterKinds,
}

impl NetworkReader {
    pub fn new() -> Self {
        Self {
            networks: Networks::new_with_refreshed_list().ok(),
            last: Instant::now(),
            #[cfg(windows)]
            kinds: Default::default(),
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
        #[cfg(windows)]
        self.kinds
            .update(networks.keys().map(|n| n.to_string_lossy().into_owned()));
        let mut list: Vec<NetworkSnapshot> = networks
            .iter()
            .map(|(name, data)| (name.to_string_lossy(), data))
            .filter(|(name, _)| is_listed(name))
            .map(|(name, data)| NetworkSnapshot {
                #[cfg(windows)]
                is_virtual: self.kinds.is_virtual(&name),
                #[cfg(not(windows))]
                is_virtual: false,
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

/// On Linux, physical adapters have a `device` link in sysfs; the others are
/// left out. On Windows, sysinfo lists adapters with a link and a hardware
/// address, which virtual ones can have too: see [`windows::AdapterKinds`].
fn is_listed(name: &str) -> bool {
    if cfg!(target_os = "linux") {
        std::path::Path::new("/sys/class/net")
            .join(name)
            .join("device")
            .exists()
    } else {
        true
    }
}

/// What Windows says about one network interface.
#[cfg(any(windows, test))]
struct Interface {
    name: String,
    description: String,
    hardware: bool,
    connector: bool,
}

/// The names of the virtual adapters among `interfaces`. None if no
/// interface is physical: inside a virtual machine, its virtual adapter is
/// the way to the network and has to count.
#[cfg(any(windows, test))]
fn virtual_names(interfaces: &[Interface]) -> std::collections::HashSet<String> {
    let is_virtual = |i: &Interface| {
        !i.hardware
            || !i.connector
            // The computer's own port on a Hyper-V switch (WSL has one).
            || i.description.starts_with("Hyper-V Virtual Ethernet Adapter")
    };
    if interfaces.iter().all(is_virtual) {
        return Default::default();
    }
    interfaces
        .iter()
        .filter(|i| is_virtual(i))
        .map(|i| i.name.clone())
        .collect()
}

#[cfg(windows)]
mod windows {
    use std::collections::{BTreeSet, HashSet};

    use windows_sys::Win32::NetworkManagement::IpHelper::{
        FreeMibTable, GetIfTable2, MIB_IF_TABLE2,
    };

    use super::Interface;

    /// Which adapters are virtual; asked again only when adapters come or go.
    #[derive(Default)]
    pub struct AdapterKinds {
        seen: BTreeSet<String>,
        virtual_names: HashSet<String>,
    }

    impl AdapterKinds {
        pub fn update(&mut self, names: impl Iterator<Item = String>) {
            let names: BTreeSet<String> = names.collect();
            if names == self.seen {
                return;
            }
            // On failure, every adapter counts, and the next reading asks
            // again.
            if let Some(list) = interfaces() {
                self.virtual_names = super::virtual_names(&list);
                self.seen = names;
            }
        }

        pub fn is_virtual(&self, name: &str) -> bool {
            self.virtual_names.contains(name)
        }
    }

    /// All network interfaces, also those without a link: a computer whose
    /// cable is unplugged still has a physical adapter.
    pub fn interfaces() -> Option<Vec<Interface>> {
        // Bits of `InterfaceAndOperStatusFlags` (netioapi.h).
        const HARDWARE_INTERFACE: u8 = 1 << 0;
        const CONNECTOR_PRESENT: u8 = 1 << 2;
        let text = |s: &[u16]| {
            let end = s.iter().position(|&c| c == 0).unwrap_or(s.len());
            String::from_utf16_lossy(&s[..end])
        };
        let mut table: *mut MIB_IF_TABLE2 = std::ptr::null_mut();
        // SAFETY: on success, `table` points to a table of `NumEntries` rows
        // allocated by Windows, which is freed once, after the last use.
        unsafe {
            if GetIfTable2(&mut table) != 0 || table.is_null() {
                return None;
            }
            let first = std::ptr::addr_of!((*table).Table).cast();
            let rows: &[windows_sys::Win32::NetworkManagement::IpHelper::MIB_IF_ROW2] =
                std::slice::from_raw_parts(first, (*table).NumEntries as usize);
            let list = rows
                .iter()
                .map(|r| {
                    let flags = r.InterfaceAndOperStatusFlags._bitfield;
                    Interface {
                        name: text(&r.Alias),
                        description: text(&r.Description),
                        hardware: flags & HARDWARE_INTERFACE != 0,
                        connector: flags & CONNECTOR_PRESENT != 0,
                    }
                })
                .collect();
            FreeMibTable(table.cast());
            Some(list)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn interface(name: &str, description: &str, hardware: bool, connector: bool) -> Interface {
        Interface {
            name: name.into(),
            description: description.into(),
            hardware,
            connector,
        }
    }

    #[test]
    fn a_download_through_wsl_counts_once() {
        let adapter = |name: &str, is_virtual, received, sent| NetworkSnapshot {
            name: name.into(),
            is_virtual,
            received_bytes_per_sec: received,
            sent_bytes_per_sec: sent,
        };
        let list = [
            adapter("Ethernet", false, 87_000, 560),
            adapter("vEthernet (WSL)", true, 560, 83_000),
        ];
        assert_eq!(network_total(&list), Some((87_000, 560)));
        // Between the computer and WSL only: nothing reaches the network.
        assert_eq!(network_total(&list[1..]), Some((0, 0)));
        assert_eq!(network_total(&[]), None);
    }

    #[test]
    fn tells_virtual_adapters_from_physical_ones() {
        let ethernet = || interface("Ethernet", "PCIe GbE Family Controller", true, true);
        let wsl = |hardware, connector| {
            let description = "Hyper-V Virtual Ethernet Adapter #2";
            interface("vEthernet (WSL)", description, hardware, connector)
        };
        let vpn = || interface("VPN", "WireGuard Tunnel", false, false);
        let names = |list: &[Interface]| {
            let mut names: Vec<_> = virtual_names(list).into_iter().collect();
            names.sort();
            names
        };
        assert_eq!(
            names(&[ethernet(), wsl(false, false), vpn()]),
            ["VPN", "vEthernet (WSL)"]
        );
        // Whatever its flags say.
        assert_eq!(names(&[ethernet(), wsl(true, true)]), ["vEthernet (WSL)"]);
        // Inside a virtual machine there is nothing else to count.
        let guest = interface("Ethernet", "Virtual NIC", false, false);
        assert!(names(&[guest]).is_empty());
    }

    /// Hyper-V names the computer's ports on its switches `vEthernet (…)`.
    #[cfg(windows)]
    #[test]
    fn hyper_v_ports_of_this_computer_are_virtual() {
        let list = windows::interfaces().expect("the interface table");
        assert!(!list.is_empty());
        let names = virtual_names(&list);
        for i in &list {
            println!(
                "{} | {} | hardware {} | connector {} | virtual {}",
                i.name,
                i.description,
                i.hardware,
                i.connector,
                names.contains(&i.name)
            );
        }
        if !names.is_empty() {
            for i in list.iter().filter(|i| i.name.starts_with("vEthernet (")) {
                assert!(names.contains(&i.name), "{} is virtual", i.name);
            }
        }
    }

    #[test]
    fn leaves_out_loopback() {
        let mut r = NetworkReader::new();
        std::thread::sleep(std::time::Duration::from_millis(20));
        let list = r.read();
        assert!(list.iter().all(|n| n.name != "lo"));
    }
}
