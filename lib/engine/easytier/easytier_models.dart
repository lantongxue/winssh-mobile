/// EasyTier 运行时数据模型与抽象接口（与 rust/easytier_ffi 输出的 JSON 逐字段对齐）。
library;

import '../../domain/enums.dart';

/// 单个 EasyTier 组网实例的生命周期状态。
enum EasyTierRuntimeState { stopped, starting, running, stopping, error }

/// 本机节点在 EasyTier 虚拟网内的身份与地址信息。
class EasyTierMyNodeInfo {
  const EasyTierMyNodeInfo({
    required this.peerId,
    required this.ipv4,
    required this.hostname,
    required this.version,
    required this.natType,
    this.listeners = const [],
  });

  final int peerId;
  final String ipv4;
  final String hostname;
  final String version;
  final String natType;
  final List<String> listeners;

  /// 去掉 CIDR 掩码后的裸 IPv4 地址（如 `10.144.144.1/24` → `10.144.144.1`）。
  String get ipOnly => ipv4.contains('/') ? ipv4.split('/').first : ipv4;

  factory EasyTierMyNodeInfo.fromJson(Map<String, dynamic> json) {
    return EasyTierMyNodeInfo(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      ipv4: json['ipv4'] as String? ?? '',
      hostname: json['hostname'] as String? ?? '',
      version: json['version'] as String? ?? '',
      natType: json['nat_type'] as String? ?? 'Unknown',
      listeners:
          (json['listeners'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }
}

/// 组网内的一个远端对等节点状态。
class EasyTierPeerInfo {
  const EasyTierPeerInfo({
    required this.peerId,
    required this.hostname,
    required this.ipv4,
    required this.cost,
    required this.latencyMs,
    required this.lossRate,
    required this.rxBytes,
    required this.txBytes,
    required this.tunnelProto,
    required this.natType,
    required this.version,
    this.proxyCidrs = const [],
  });

  final int peerId;
  final String hostname;
  final String ipv4;

  /// 路由跳数：1 = P2P 直连，>1 = 中继转发。
  final int cost;
  final double latencyMs;
  final double lossRate;
  final int rxBytes;
  final int txBytes;
  final String tunnelProto;
  final String natType;
  final String version;
  final List<String> proxyCidrs;

  bool get isDirect => cost <= 1;

  String get ipOnly => ipv4.contains('/') ? ipv4.split('/').first : ipv4;

  String get displayName =>
      hostname.isNotEmpty ? hostname : (ipOnly.isNotEmpty ? ipOnly : '#$peerId');

  factory EasyTierPeerInfo.fromJson(Map<String, dynamic> json) {
    return EasyTierPeerInfo(
      peerId: (json['peer_id'] as num?)?.toInt() ?? 0,
      hostname: json['hostname'] as String? ?? '',
      ipv4: json['ipv4'] as String? ?? '',
      cost: (json['cost'] as num?)?.toInt() ?? 0,
      latencyMs: (json['latency_ms'] as num?)?.toDouble() ?? 0,
      lossRate: (json['loss_rate'] as num?)?.toDouble() ?? 0,
      rxBytes: (json['rx_bytes'] as num?)?.toInt() ?? 0,
      txBytes: (json['tx_bytes'] as num?)?.toInt() ?? 0,
      tunnelProto: json['tunnel_proto'] as String? ?? '',
      natType: json['nat_type'] as String? ?? 'Unknown',
      version: json['version'] as String? ?? '',
      proxyCidrs:
          (json['proxy_cidrs'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }
}

/// 单个 EasyTier 运行实例的完整状态快照。
class EasyTierInstanceInfo {
  const EasyTierInstanceInfo({
    required this.instanceId,
    required this.running,
    this.access = EasyTierAccess.socks5,
    this.socks5Port = 11080,
    this.error,
    this.devName = '',
    this.myNode,
    this.peers = const [],
    this.events = const [],
  });

  final String instanceId;
  final bool running;
  final EasyTierAccess access;
  final int socks5Port;
  final String? error;
  final String devName;
  final EasyTierMyNodeInfo? myNode;
  final List<EasyTierPeerInfo> peers;
  final List<String> events;

  String get virtualIpv4 => myNode?.ipv4 ?? '';

  String get virtualIpOnly => myNode?.ipOnly ?? '';

  String? get socks5Endpoint =>
      access == EasyTierAccess.socks5 ? '127.0.0.1:$socks5Port' : null;

  factory EasyTierInstanceInfo.fromJson(
    String instanceId,
    Map<String, dynamic> json, {
    EasyTierAccess access = EasyTierAccess.socks5,
    int socks5Port = 11080,
  }) {
    final myNodeMap = json['my_node'];
    final peersList = json['peers'] as List?;
    final eventsList = json['events'] as List?;
    return EasyTierInstanceInfo(
      instanceId: instanceId,
      running: json['running'] as bool? ?? false,
      access: access,
      socks5Port: socks5Port,
      error: json['error'] as String?,
      devName: json['dev_name'] as String? ?? '',
      myNode: myNodeMap is Map<String, dynamic>
          ? EasyTierMyNodeInfo.fromJson(myNodeMap)
          : null,
      peers: peersList == null
          ? const []
          : peersList
                .whereType<Map<String, dynamic>>()
                .map(EasyTierPeerInfo.fromJson)
                .toList(growable: false),
      events: eventsList == null
          ? const []
          : eventsList.map((e) => e.toString()).toList(growable: false),
    );
  }

  EasyTierInstanceInfo copyWith({
    bool? running,
    EasyTierAccess? access,
    int? socks5Port,
    String? error,
    String? devName,
    EasyTierMyNodeInfo? myNode,
    List<EasyTierPeerInfo>? peers,
    List<String>? events,
  }) {
    return EasyTierInstanceInfo(
      instanceId: instanceId,
      running: running ?? this.running,
      access: access ?? this.access,
      socks5Port: socks5Port ?? this.socks5Port,
      error: error ?? this.error,
      devName: devName ?? this.devName,
      myNode: myNode ?? this.myNode,
      peers: peers ?? this.peers,
      events: events ?? this.events,
    );
  }
}

/// 推荐的 EasyTier 公共协调节点预设（供新建组网表单一键填入）。
const List<String> kDefaultEasyTierPublicPeers = [
  'tcp://public.easytier.top:11010',
  'tcp://public.easytier.cn:11010',
];
