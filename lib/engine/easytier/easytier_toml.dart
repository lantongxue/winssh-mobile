/// WinSSH EasyTier HostRow ↔ Rust FFI 配置 JSON / TOML 构造器。
library;

import 'dart:convert';
import 'dart:io';

import '../../domain/enums.dart';
import '../api.dart';

/// 把 `HostRow`（kind == 'easytier'）序列化成 `rust/easytier_ffi` 接收的 JSON 载荷。
Map<String, dynamic> buildEasyTierConfigPayload(HostRow host) {
  final s = host.easytierSettings;
  final instanceId = host.id.isNotEmpty ? host.id : host.hostname.trim();
  return {
    'instance_id': instanceId,
    'network_name': host.hostname.trim(),
    'network_secret': host.password,
    'peers': s.peers.map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
    'ipv4': s.ipv4.trim(),
    'node_name': s.nodeName.trim().isNotEmpty
        ? s.nodeName.trim()
        : host.displayName.trim(),
    'proxy_networks': s.proxyNetworks
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(),
    'access': s.access.asStr,
    'socks5_port': s.socks5Port,
    'listen': s.listen,
    'listen_port': s.listenPort,
    'latency_first': s.latencyFirst,
    'encryption': s.encryption,
    'mtu': 1380,
    // iOS NetworkExtension 50MB 内存上限下使用单线程运行时更稳妥；桌面/Android 同样低占用。
    'multi_thread': !Platform.isIOS,
  };
}

String encodeEasyTierConfigJson(HostRow host) =>
    jsonEncode(buildEasyTierConfigPayload(host));

/// 纯 Dart TOML 生成器（与 `rust/easytier_ffi/src/config.rs` 保持同语义，供测试/预览/无原生库环境回退）。
String buildEasyTierTomlFallback(HostRow host) {
  final payload = buildEasyTierConfigPayload(host);
  final networkName = (payload['network_name'] as String).trim();
  if (networkName.isEmpty) {
    throw const FormatException('网络名称不能为空');
  }
  final instanceName = (payload['instance_id'] as String).trim();
  final nodeName = (payload['node_name'] as String).trim();
  final rawIpv4 = (payload['ipv4'] as String).trim();
  final isTun = host.easytierSettings.access == EasyTierAccess.tun;
  final socks5Port = host.easytierSettings.socks5Port == 0
      ? 11080
      : host.easytierSettings.socks5Port;
  final listenPort = host.easytierSettings.listenPort == 0
      ? 11010
      : host.easytierSettings.listenPort;
  final peers = (payload['peers'] as List).cast<String>();
  final proxyNets = (payload['proxy_networks'] as List).cast<String>();

  String quote(String v) =>
      '"${v.replaceAll('\\', '\\\\').replaceAll('"', '\\"').replaceAll('\n', '\\n')}"';

  final lines = <String>[
    'instance_name = ${quote(instanceName.isEmpty ? networkName : instanceName)}',
  ];
  if (nodeName.isNotEmpty) {
    lines.add('hostname = ${quote(nodeName)}');
  }
  if (rawIpv4.isNotEmpty) {
    final cidr = rawIpv4.contains('/') ? rawIpv4 : '$rawIpv4/24';
    lines
      ..add('ipv4 = ${quote(cidr)}')
      ..add('dhcp = false');
  } else {
    lines.add('dhcp = true');
  }

  if (!isTun) {
    lines.add('socks5_proxy = ${quote('socks5://127.0.0.1:$socks5Port')}');
  }

  if (host.easytierSettings.listen) {
    lines.add(
      'listeners = [${quote('tcp://0.0.0.0:$listenPort')}, ${quote('udp://0.0.0.0:$listenPort')}]',
    );
  } else {
    lines.add('listeners = []');
  }

  lines
    ..add('')
    ..add('[network_identity]')
    ..add('network_name = ${quote(networkName)}')
    ..add('network_secret = ${quote(host.password)}');

  for (final peer in peers) {
    lines
      ..add('')
      ..add('[[peer]]')
      ..add('uri = ${quote(peer)}');
  }

  for (final net in proxyNets) {
    lines
      ..add('')
      ..add('[[proxy_network]]')
      ..add('cidr = ${quote(net)}');
  }

  lines
    ..add('')
    ..add('[flags]')
    ..add('no_tun = ${isTun ? 'false' : 'true'}')
    ..add('enable_encryption = ${host.easytierSettings.encryption ? 'true' : 'false'}')
    ..add('latency_first = ${host.easytierSettings.latencyFirst ? 'true' : 'false'}')
    ..add('multi_thread = ${!Platform.isIOS ? 'true' : 'false'}')
    ..add('mtu = 1380');

  if (!isTun && proxyNets.isNotEmpty) {
    lines.add('use_smoltcp = true');
  }

  return lines.join('\n');
}
