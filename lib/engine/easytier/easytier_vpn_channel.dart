/// 移动端原生 VPN 通道（Android `VpnService` / iOS `NEPacketTunnelProvider`）。
library;

import 'package:flutter/services.dart';

class TunStartResult {
  const TunStartResult({
    required this.started,
    this.tunFd,
    this.ipv4,
    this.message,
  });

  final bool started;

  /// Android 返回的 TUN 文件描述符，供 Dart 侧经 FFI 注入 `et_set_tun_fd`。
  /// iOS 在独立 NetworkExtension 进程内直接注入，此处为 null。
  final int? tunFd;
  final String? ipv4;
  final String? message;

  factory TunStartResult.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const TunStartResult(started: false);
    return TunStartResult(
      started: map['started'] as bool? ?? false,
      tunFd: (map['tunFd'] as num?)?.toInt(),
      ipv4: map['ipv4'] as String?,
      message: map['message'] as String?,
    );
  }
}

class TunStatusResult {
  const TunStatusResult({
    required this.running,
    this.activeInstanceId,
    this.rawInfoJson,
  });

  final bool running;
  final String? activeInstanceId;
  final String? rawInfoJson;

  factory TunStatusResult.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const TunStatusResult(running: false);
    return TunStatusResult(
      running: map['running'] as bool? ?? false,
      activeInstanceId: map['activeInstanceId'] as String?,
      rawInfoJson: map['rawInfoJson'] as String?,
    );
  }
}

/// 统一双端 VPN 原生桥接通道（`net.winssh.app/easytier_vpn`）。
class EasyTierVpnChannel {
  const EasyTierVpnChannel([
    this._channel = const MethodChannel('net.winssh.app/easytier_vpn'),
  ]);

  final MethodChannel _channel;

  Future<TunStartResult> startTun({
    required String instanceId,
    required String configJson,
    required String tomlConfig,
    required String networkName,
    required String ipv4,
    required List<String> proxyNetworks,
    int mtu = 1380,
  }) async {
    final res = await _channel.invokeMapMethod<dynamic, dynamic>('startTun', {
      'instanceId': instanceId,
      'configJson': configJson,
      'tomlConfig': tomlConfig,
      'networkName': networkName,
      'ipv4': ipv4,
      'proxyNetworks': proxyNetworks,
      'mtu': mtu,
    });
    return TunStartResult.fromMap(res);
  }

  Future<bool> stopTun({String? instanceId}) async {
    final res = await _channel.invokeMethod<bool>('stopTun', {
      'instanceId': ?instanceId,
    });
    return res ?? true;
  }

  Future<TunStatusResult> getTunStatus({String? instanceId}) async {
    final res = await _channel.invokeMapMethod<dynamic, dynamic>(
      'getTunStatus',
      {'instanceId': ?instanceId},
    );
    return TunStatusResult.fromMap(res);
  }

  /// DHCP 获取到虚拟 IP 或远端发布新子网路由后，通知 Android VpnService 重建 TUN 并返回新 fd。
  Future<TunStartResult> updateTunRoutes({
    required String instanceId,
    required String ipv4,
    required List<String> routes,
    int mtu = 1380,
  }) async {
    final res = await _channel
        .invokeMapMethod<dynamic, dynamic>('updateTunRoutes', {
          'instanceId': instanceId,
          'ipv4': ipv4,
          'routes': routes,
          'mtu': mtu,
        });
    return TunStartResult.fromMap(res);
  }
}
