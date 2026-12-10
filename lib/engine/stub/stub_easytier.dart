/// EasyTier 占位引擎（仅测试 / 离线预览，不触发原生 FFI 或系统 VPN）。
library;

import '../api.dart';
import '../easytier/easytier_toml.dart';

class StubEasyTierApi implements EasyTierApi {
  final Map<String, EasyTierInstanceInfo> _running = {};

  @override
  bool get isNativeAvailable => true;

  @override
  String? get nativeVersion => '2.7.1-stub';

  @override
  String buildTomlConfig(HostRow host) => buildEasyTierTomlFallback(host);

  @override
  Future<void> start(HostRow host) async {
    if (host.hostname.trim().isEmpty) {
      throw const EngineException('EasyTier 网络名称不能为空');
    }
    final id = host.id.isNotEmpty ? host.id : host.hostname.trim();
    final settings = host.easytierSettings;
    final ipv4 = settings.ipv4.trim().isNotEmpty
        ? (settings.ipv4.contains('/') ? settings.ipv4 : '${settings.ipv4}/24')
        : '10.144.144.2/24';
    _running[id] = EasyTierInstanceInfo(
      instanceId: id,
      running: true,
      access: settings.access,
      socks5Port: settings.socks5Port,
      devName: settings.access.asStr == 'tun' ? 'tun0' : '',
      myNode: EasyTierMyNodeInfo(
        peerId: 1001,
        ipv4: ipv4,
        hostname: settings.nodeName.isNotEmpty
            ? settings.nodeName
            : host.displayName,
        version: '2.7.1-stub',
        natType: 'FullCone',
      ),
      peers: [
        const EasyTierPeerInfo(
          peerId: 2002,
          hostname: 'office-gateway',
          ipv4: '10.144.144.1/24',
          cost: 1,
          latencyMs: 12.4,
          lossRate: 0.0,
          rxBytes: 128000,
          txBytes: 64000,
          tunnelProto: 'udp',
          natType: 'OpenInternet',
          version: '2.7.1',
          proxyCidrs: ['192.168.10.0/24'],
        ),
      ],
      events: ['[stub] joined network ${host.hostname} (${settings.access.asStr})'],
    );
  }

  @override
  Future<void> stop(String instanceId) async {
    _running.remove(instanceId);
  }

  @override
  Future<void> stopAll() async {
    _running.clear();
  }

  @override
  Future<Map<String, EasyTierInstanceInfo>> collectInfos({
    String? instanceId,
  }) async {
    if (instanceId != null && instanceId.isNotEmpty) {
      final info = _running[instanceId];
      return info == null ? const {} : {instanceId: info};
    }
    return Map<String, EasyTierInstanceInfo>.from(_running);
  }

  @override
  void dispose() {
    _running.clear();
  }
}
