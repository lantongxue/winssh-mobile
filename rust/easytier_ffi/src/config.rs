use std::str::FromStr;

use easytier::common::config::{ConfigLoader as _, TomlConfigLoader};
use serde::Deserialize;

/// WinSSH EasyTier host configuration payload serialized as JSON from Dart / Swift / Kotlin.
///
/// Field names match `EasyTierSettings` (`lib/domain/models.dart`) plus host-level
/// `instance_id`, `network_name` (`hosts.hostname`), and `network_secret` (`hosts.password`).
#[derive(Debug, Clone, Deserialize)]
#[serde(default)]
pub struct WinSshEasyTierConfig {
    /// Unique instance identifier (typically `hosts.id`).
    pub instance_id: String,
    /// EasyTier network name (`hosts.hostname`).
    pub network_name: String,
    /// EasyTier network secret (`hosts.password`).
    pub network_secret: String,
    /// Peer URIs, e.g. `tcp://public.easytier.top:11010`.
    pub peers: Vec<String>,
    /// Virtual IPv4 address with optional prefix, e.g. `10.144.144.10/24`. Empty = DHCP.
    pub ipv4: String,
    /// Node hostname shown to peers. Empty = system hostname.
    pub node_name: String,
    /// Local subnets advertised to the mesh, e.g. `192.168.1.0/24`.
    pub proxy_networks: Vec<String>,
    /// Access mode: `"socks5"` (userspace no_tun) or `"tun"` (OS VPN interface).
    pub access: String,
    /// Local SOCKS5 listen port when `access == "socks5"`.
    pub socks5_port: u16,
    /// Whether to listen for incoming peer connections.
    pub listen: bool,
    /// Listener port when `listen == true`.
    pub listen_port: u16,
    /// Prefer lowest latency path over fewest hops.
    pub latency_first: bool,
    /// Enable tunnel payload encryption.
    pub encryption: bool,
    /// Optional MTU override (defaults to 1380 for mobile TUN stability).
    pub mtu: Option<u32>,
    /// Whether to run multi-threaded Tokio worker pool (false recommended on iOS NE).
    pub multi_thread: bool,
}

impl Default for WinSshEasyTierConfig {
    fn default() -> Self {
        Self {
            instance_id: String::new(),
            network_name: String::new(),
            network_secret: String::new(),
            peers: Vec::new(),
            ipv4: String::new(),
            node_name: String::new(),
            proxy_networks: Vec::new(),
            access: "socks5".to_string(),
            socks5_port: 11080,
            listen: false,
            listen_port: 11010,
            latency_first: false,
            encryption: true,
            mtu: None,
            multi_thread: false,
        }
    }
}

fn toml_quote(value: &str) -> String {
    let mut out = String::with_capacity(value.len() + 2);
    out.push('"');
    for ch in value.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Normalize IPv4 input: accepts `10.144.144.10/24` or bare `10.144.144.10` (defaults to `/24`).
fn normalize_ipv4(raw: &str) -> Result<Option<String>, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    let with_prefix = if trimmed.contains('/') {
        trimmed.to_string()
    } else {
        format!("{trimmed}/24")
    };
    cidr::Ipv4Inet::from_str(&with_prefix)
        .map(|inet| Some(inet.to_string()))
        .map_err(|e| format!("invalid ipv4 '{trimmed}': {e}"))
}

/// Build an EasyTier TOML configuration string from WinSSH's JSON config and validate it
/// immediately against EasyTier's `TomlConfigLoader`.
pub fn build_toml_from_config(cfg: &WinSshEasyTierConfig) -> Result<String, String> {
    let network_name = cfg.network_name.trim();
    if network_name.is_empty() {
        return Err("network_name cannot be empty".to_string());
    }

    let instance_name = if cfg.instance_id.trim().is_empty() {
        network_name.to_string()
    } else {
        cfg.instance_id.trim().to_string()
    };

    let access_mode = cfg.access.trim().to_ascii_lowercase();
    let is_tun = access_mode == "tun";
    if !is_tun && access_mode != "socks5" && !access_mode.is_empty() {
        return Err(format!("unsupported access mode: {}", cfg.access));
    }

    let ipv4 = normalize_ipv4(&cfg.ipv4)?;

    let mut lines: Vec<String> = Vec::with_capacity(32);
    lines.push(format!("instance_name = {}", toml_quote(&instance_name)));

    let node_name = cfg.node_name.trim();
    if !node_name.is_empty() {
        lines.push(format!("hostname = {}", toml_quote(node_name)));
    }

    if let Some(ip) = &ipv4 {
        lines.push(format!("ipv4 = {}", toml_quote(ip)));
        lines.push("dhcp = false".to_string());
    } else {
        lines.push("dhcp = true".to_string());
    }

    if !is_tun {
        let port = if cfg.socks5_port == 0 {
            11080
        } else {
            cfg.socks5_port
        };
        let socks_uri = format!("socks5://127.0.0.1:{port}");
        lines.push(format!("socks5_proxy = {}", toml_quote(&socks_uri)));
    }

    if cfg.listen {
        let port = if cfg.listen_port == 0 {
            11010
        } else {
            cfg.listen_port
        };
        lines.push(format!(
            "listeners = [{}, {}]",
            toml_quote(&format!("tcp://0.0.0.0:{port}")),
            toml_quote(&format!("udp://0.0.0.0:{port}")),
        ));
    } else {
        lines.push("listeners = []".to_string());
    }

    lines.push(String::new());
    lines.push("[network_identity]".to_string());
    lines.push(format!("network_name = {}", toml_quote(network_name)));
    lines.push(format!(
        "network_secret = {}",
        toml_quote(&cfg.network_secret)
    ));

    for peer in &cfg.peers {
        let uri = peer.trim();
        if uri.is_empty() {
            continue;
        }
        url::Url::parse(uri).map_err(|e| format!("invalid peer uri '{uri}': {e}"))?;
        lines.push(String::new());
        lines.push("[[peer]]".to_string());
        lines.push(format!("uri = {}", toml_quote(uri)));
    }

    for net in &cfg.proxy_networks {
        let cidr_str = net.trim();
        if cidr_str.is_empty() {
            continue;
        }
        cidr::Ipv4Cidr::from_str(cidr_str)
            .map_err(|e| format!("invalid proxy_network cidr '{cidr_str}': {e}"))?;
        lines.push(String::new());
        lines.push("[[proxy_network]]".to_string());
        lines.push(format!("cidr = {}", toml_quote(cidr_str)));
    }

    lines.push(String::new());
    lines.push("[flags]".to_string());
    lines.push(format!("no_tun = {}", if is_tun { "false" } else { "true" }));
    lines.push(format!(
        "enable_encryption = {}",
        if cfg.encryption { "true" } else { "false" }
    ));
    lines.push(format!(
        "latency_first = {}",
        if cfg.latency_first { "true" } else { "false" }
    ));
    lines.push(format!(
        "multi_thread = {}",
        if cfg.multi_thread { "true" } else { "false" }
    ));
    // Mobile platforms generally lack raw-socket/netns privileges; disable UPnP by default
    // on constrained sandboxes unless needed, and keep MTU conservative (1380) for TUN stability.
    let mtu = cfg.mtu.unwrap_or(1380).clamp(576, 1500);
    lines.push(format!("mtu = {mtu}"));
    if !is_tun && !cfg.proxy_networks.is_empty() {
        lines.push("use_smoltcp = true".to_string());
    }

    let toml_str = lines.join("\n");

    // Validate through EasyTier's real TomlConfigLoader to guarantee 100% compatibility.
    let loader = TomlConfigLoader::new_from_str(&toml_str)
        .map_err(|e| format!("failed to validate generated EasyTier TOML: {e}"))?;
    let _ = loader.get_network_identity();

    Ok(toml_str)
}

pub fn build_toml_from_json(config_json: &str) -> Result<String, String> {
    let cfg: WinSshEasyTierConfig = serde_json::from_str(config_json)
        .map_err(|e| format!("invalid EasyTier config JSON: {e}"))?;
    build_toml_from_config(&cfg)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_valid_socks5_toml_with_dhcp() {
        let json = r#"{
            "instance_id": "host-et-1",
            "network_name": "corp-mesh",
            "network_secret": "s3cr3t",
            "peers": ["tcp://public.easytier.top:11010"],
            "access": "socks5",
            "socks5_port": 11080,
            "encryption": true,
            "latency_first": true
        }"#;
        let toml = build_toml_from_json(json).expect("should build valid toml");
        assert!(toml.contains("no_tun = true"));
        assert!(toml.contains("dhcp = true"));
        assert!(toml.contains("socks5://127.0.0.1:11080"));
        assert!(toml.contains("latency_first = true"));
        let loader = TomlConfigLoader::new_from_str(&toml).expect("loader parses");
        assert_eq!(loader.get_inst_name(), "host-et-1");
        assert!(loader.get_dhcp());
        assert!(loader.get_flags().no_tun);
        assert!(loader.get_flags().latency_first);
        assert_eq!(
            loader.get_socks5_portal().map(|u| u.to_string()),
            Some("socks5://127.0.0.1:11080".to_string())
        );
    }

    #[test]
    fn builds_valid_tun_toml_with_static_ipv4_and_proxy_networks() {
        let json = r#"{
            "instance_id": "host-et-2",
            "network_name": "home-lab",
            "network_secret": "",
            "ipv4": "10.144.144.5",
            "node_name": "iphone-dev",
            "peers": ["udp://1.2.3.4:11010", "wss://relay.example.com:11012"],
            "proxy_networks": ["192.168.10.0/24"],
            "access": "tun",
            "listen": true,
            "listen_port": 11015,
            "encryption": false
        }"#;
        let toml = build_toml_from_json(json).expect("should build valid tun toml");
        assert!(toml.contains("no_tun = false"));
        assert!(toml.contains("ipv4 = \"10.144.144.5/24\""));
        assert!(!toml.contains("socks5_proxy"));
        let loader = TomlConfigLoader::new_from_str(&toml).expect("loader parses");
        assert_eq!(loader.get_hostname(), "iphone-dev");
        assert!(!loader.get_dhcp());
        assert!(!loader.get_flags().no_tun);
        assert!(!loader.get_flags().enable_encryption);
        assert_eq!(loader.get_peers().len(), 2);
        assert_eq!(loader.get_proxy_cidrs().len(), 1);
    }

    #[test]
    fn rejects_empty_network_name_and_bad_cidr() {
        assert!(build_toml_from_json(r#"{"network_name": ""}"#).is_err());
        assert!(
            build_toml_from_json(r#"{"network_name": "net", "ipv4": "not-an-ip"}"#).is_err()
        );
        assert!(
            build_toml_from_json(
                r#"{"network_name": "net", "proxy_networks": ["999.0.0.0/24"]}"#
            )
            .is_err()
        );
    }
}
