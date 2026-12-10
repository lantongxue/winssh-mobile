use std::collections::BTreeMap;
use std::net::Ipv4Addr;

use easytier::proto::api::manage::NetworkInstanceRunningInfo;
use easytier::proto::common::{Ipv4Inet, NatType};
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct NetworkInfosEnvelope {
    pub instances: BTreeMap<String, InstanceSnapshot>,
}

#[derive(Debug, Clone, Serialize)]
pub struct InstanceSnapshot {
    pub running: bool,
    pub error: Option<String>,
    pub dev_name: String,
    pub my_node: Option<MyNodeSnapshot>,
    pub peers: Vec<PeerSnapshot>,
    pub events: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct MyNodeSnapshot {
    pub peer_id: u32,
    pub ipv4: String,
    pub hostname: String,
    pub version: String,
    pub nat_type: String,
    pub listeners: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct PeerSnapshot {
    pub peer_id: u32,
    pub hostname: String,
    pub ipv4: String,
    pub cost: i32,
    pub latency_ms: f64,
    pub loss_rate: f64,
    pub rx_bytes: u64,
    pub tx_bytes: u64,
    pub tunnel_proto: String,
    pub nat_type: String,
    pub version: String,
    pub proxy_cidrs: Vec<String>,
}

pub fn format_ipv4_inet(inet: Option<&Ipv4Inet>) -> String {
    let Some(inet) = inet else {
        return String::new();
    };
    let Some(addr) = inet.address.as_ref() else {
        return String::new();
    };
    if addr.addr == 0 {
        return String::new();
    }
    let ip = Ipv4Addr::from(addr.addr);
    if inet.network_length > 0 && inet.network_length <= 32 {
        format!("{ip}/{}", inet.network_length)
    } else {
        ip.to_string()
    }
}

fn format_nat_type(raw: i32) -> String {
    match NatType::try_from(raw).unwrap_or(NatType::Unknown) {
        NatType::Unknown => "Unknown",
        NatType::OpenInternet => "OpenInternet",
        NatType::NoPat => "NoPAT",
        NatType::FullCone => "FullCone",
        NatType::Restricted => "Restricted",
        NatType::PortRestricted => "PortRestricted",
        NatType::Symmetric => "Symmetric",
        NatType::SymUdpFirewall => "SymUdpFirewall",
        NatType::SymmetricEasyInc => "SymmetricEasyInc",
        NatType::SymmetricEasyDec => "SymmetricEasyDec",
    }
    .to_string()
}

pub fn snapshot_from_running_info(info: &NetworkInstanceRunningInfo) -> InstanceSnapshot {
    let my_node = info.my_node_info.as_ref().map(|n| MyNodeSnapshot {
        peer_id: n.peer_id,
        ipv4: format_ipv4_inet(n.virtual_ipv4.as_ref()),
        hostname: n.hostname.clone(),
        version: n.version.clone(),
        nat_type: n
            .stun_info
            .as_ref()
            .map(|s| format_nat_type(s.udp_nat_type))
            .unwrap_or_else(|| "Unknown".to_string()),
        listeners: n.listeners.iter().map(|u| u.url.clone()).collect(),
    });

    let my_peer_id = my_node.as_ref().map(|n| n.peer_id);

    let mut peers = Vec::new();
    for pair in &info.peer_route_pairs {
        let Some(route) = pair.route.as_ref() else {
            continue;
        };
        if my_peer_id == Some(route.peer_id) {
            continue;
        }

        let mut best_latency_ms = if route.path_latency > 0 {
            route.path_latency as f64
        } else {
            0.0
        };
        let mut loss_rate = 0.0_f64;
        let mut rx_bytes = 0_u64;
        let mut tx_bytes = 0_u64;
        let mut tunnel_proto = String::new();

        if let Some(peer) = pair.peer.as_ref() {
            let mut min_lat_us: Option<u64> = None;
            for conn in &peer.conns {
                if conn.is_closed {
                    continue;
                }
                if let Some(stats) = conn.stats.as_ref() {
                    rx_bytes = rx_bytes.saturating_add(stats.rx_bytes);
                    tx_bytes = tx_bytes.saturating_add(stats.tx_bytes);
                    if stats.latency_us > 0 {
                        min_lat_us = Some(match min_lat_us {
                            Some(cur) => cur.min(stats.latency_us),
                            None => stats.latency_us,
                        });
                    }
                }
                if conn.loss_rate as f64 > loss_rate {
                    loss_rate = conn.loss_rate as f64;
                }
                if tunnel_proto.is_empty() {
                    if let Some(t) = conn.tunnel.as_ref() {
                        tunnel_proto = t.tunnel_type.clone();
                    }
                }
            }
            if let Some(us) = min_lat_us {
                best_latency_ms = (us as f64) / 1000.0;
            }
        }

        peers.push(PeerSnapshot {
            peer_id: route.peer_id,
            hostname: route.hostname.clone(),
            ipv4: format_ipv4_inet(route.ipv4_addr.as_ref()),
            cost: route.cost,
            latency_ms: (best_latency_ms * 10.0).round() / 10.0,
            loss_rate: (loss_rate * 1000.0).round() / 1000.0,
            rx_bytes,
            tx_bytes,
            tunnel_proto,
            nat_type: route
                .stun_info
                .as_ref()
                .map(|s| format_nat_type(s.udp_nat_type))
                .unwrap_or_else(|| "Unknown".to_string()),
            version: route.version.clone(),
            proxy_cidrs: route.proxy_cidrs.clone(),
        });
    }

    // Keep most recent 100 events to bound IPC payload size.
    let events = if info.events.len() > 100 {
        info.events[info.events.len() - 100..].to_vec()
    } else {
        info.events.clone()
    };

    InstanceSnapshot {
        running: info.running,
        error: info.error_msg.clone().filter(|s| !s.is_empty()),
        dev_name: info.dev_name.clone(),
        my_node,
        peers,
        events,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use easytier::proto::common::Ipv4Addr as ProtoIpv4Addr;

    #[test]
    fn formats_ipv4_inet_properly() {
        let inet = Ipv4Inet {
            address: Some(ProtoIpv4Addr {
                addr: u32::from(Ipv4Addr::new(10, 144, 144, 7)),
            }),
            network_length: 24,
        };
        assert_eq!(format_ipv4_inet(Some(&inet)), "10.144.144.7/24");
        assert_eq!(format_ipv4_inet(None), "");
    }
}
