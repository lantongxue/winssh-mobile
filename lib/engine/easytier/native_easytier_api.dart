/// 真实 EasyTier 引擎实现：协调 Rust FFI（进程内 SOCKS5 / Android TUN）与原生 VPN 通道（Android VpnService / iOS NEPacketTunnelProvider）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/enums.dart';
import '../api.dart';
import 'easytier_ffi.dart';
import 'easytier_toml.dart';
import 'easytier_vpn_channel.dart';

class _ActiveMeta {
  _ActiveMeta({
    required this.access,
    required this.socks5Port,
    required this.networkName,
    required this.configuredIpv4,
    required this.proxyNetworks,
    this.isIosExtensionTun = false,
    this.lastAppliedTunIpv4 = '',
    this.lastAppliedRoutes = const [],
  });

  final EasyTierAccess access;
  final int socks5Port;
  final String networkName;
  final String configuredIpv4;
  final List<String> proxyNetworks;
  final bool isIosExtensionTun;
  String lastAppliedTunIpv4;
  List<String> lastAppliedRoutes;
}

class NativeEasyTierApi implements EasyTierApi {
  NativeEasyTierApi({
    EasyTierFfi? ffi,
    EasyTierVpnChannel? vpnChannel,
  }) : _ffi = ffi ?? EasyTierFfi.tryLoad(),
       _vpn = vpnChannel ?? const EasyTierVpnChannel();

  final EasyTierFfi? _ffi;
  final EasyTierVpnChannel _vpn;
  final Map<String, _ActiveMeta> _active = {};
  bool _reconfiguringAndroidTun = false;

  @override
  bool get isNativeAvailable => _ffi != null;

  @override
  String? get nativeVersion {
    final ffi = _ffi;
    if (ffi == null) return null;
    try {
      return ffi.version();
    } catch (_) {
      return null;
    }
  }

  EasyTierFfi _requireFfi() {
    final ffi = _ffi;
    if (ffi == null) {
      throw const EngineException(
        '未加载 EasyTier 原生库（libeasytier_ffi），请先运行 tool/build_easytier_rust.sh 编译对应平台产物',
      );
    }
    return ffi;
  }

  @override
  String buildTomlConfig(HostRow host) {
    final json = encodeEasyTierConfigJson(host);
    final ffi = _ffi;
    if (ffi != null) {
      try {
        return ffi.buildConfigToml(json);
      } on EasyTierFfiException catch (e) {
        throw EngineException(e.message);
      }
    }
    try {
      return buildEasyTierTomlFallback(host);
    } on FormatException catch (e) {
      throw EngineException(e.message);
    }
  }

  @override
  Future<void> start(HostRow host) async {
    if (!host.isEasyTier) {
      throw const EngineException('该主机不是 EasyTier 组网配置');
    }
    if (host.hostname.trim().isEmpty) {
      throw const EngineException('EasyTier 网络名称不能为空');
    }

    final instanceId = host.id.isNotEmpty ? host.id : host.hostname.trim();
    final settings = host.easytierSettings;
    final configJson = encodeEasyTierConfigJson(host);
    final toml = buildTomlConfig(host);

    if (settings.access == EasyTierAccess.tun) {
      await _startTun(
        instanceId: instanceId,
        host: host,
        configJson: configJson,
        toml: toml,
      );
      return;
    }

    // SOCKS5 用户态模式：所有平台（Android / iOS / macOS）在进程内直接启动 Rust EasyTier 实例。
    final ffi = _requireFfi();
    try {
      ffi.startInstance(instanceId, toml);
    } on EasyTierFfiException catch (e) {
      throw EngineException(e.message);
    }

    _active[instanceId] = _ActiveMeta(
      access: EasyTierAccess.socks5,
      socks5Port: settings.socks5Port,
      networkName: host.hostname.trim(),
      configuredIpv4: settings.ipv4.trim(),
      proxyNetworks: settings.proxyNetworks,
    );
  }

  Future<void> _startTun({
    required String instanceId,
    required HostRow host,
    required String configJson,
    required String toml,
  }) async {
    final settings = host.easytierSettings;

    if (Platform.isIOS) {
      // iOS TUN 模式：由独立的 EasyTierTunnel NEPacketTunnelProvider 扩展进程承载 Rust 实例与 utun。
      try {
        final res = await _vpn.startTun(
          instanceId: instanceId,
          configJson: configJson,
          tomlConfig: toml,
          networkName: host.hostname.trim(),
          ipv4: settings.ipv4.trim(),
          proxyNetworks: settings.proxyNetworks,
        );
        if (!res.started) {
          throw EngineException(
            res.message?.isNotEmpty == true
                ? res.message!
                : '无法启动 iOS VPN 隧道（请确认已授予 VPN 权限与 NetworkExtension 签名）',
          );
        }
      } on PlatformException catch (e) {
        throw EngineException(e.message ?? 'iOS VPN 启动失败（${e.code}）');
      } on MissingPluginException {
        throw const EngineException('当前运行环境不支持 iOS VPN 扩展通道，请改用 SOCKS5 模式');
      }

      _active[instanceId] = _ActiveMeta(
        access: EasyTierAccess.tun,
        socks5Port: settings.socks5Port,
        networkName: host.hostname.trim(),
        configuredIpv4: settings.ipv4.trim(),
        proxyNetworks: settings.proxyNetworks,
        isIosExtensionTun: true,
        lastAppliedTunIpv4: settings.ipv4.trim(),
        lastAppliedRoutes: List<String>.from(settings.proxyNetworks),
      );
      return;
    }

    if (Platform.isAndroid) {
      // Android TUN 模式：同一进程内运行 Rust 实例 + Android VpnService 创建 TUN fd 注入 et_set_tun_fd。
      final ffi = _requireFfi();
      // 系统同一时间仅允许一个活跃 VpnService：若已有其他 TUN 实例，先停止。
      final otherTunIds = _active.entries
          .where((e) => e.key != instanceId && e.value.access == EasyTierAccess.tun)
          .map((e) => e.key)
          .toList();
      for (final otherId in otherTunIds) {
        await stop(otherId);
      }

      try {
        ffi.startInstance(instanceId, toml);
      } on EasyTierFfiException catch (e) {
        throw EngineException(e.message);
      }

      var vpnStarted = false;
      try {
        // 若配置了静态 IPv4，直接传入 VpnService；若走 DHCP，先用临时链路地址建立 TUN，
        // 随后在 collectInfos 轮询拿到真实 DHCP IPv4 后自动调用 updateTunRoutes 同步路由。
        final initialIpv4 = settings.ipv4.trim().isNotEmpty
            ? settings.ipv4.trim()
            : '10.144.144.254/24';
        final res = await _vpn.startTun(
          instanceId: instanceId,
          configJson: configJson,
          tomlConfig: toml,
          networkName: host.hostname.trim(),
          ipv4: initialIpv4,
          proxyNetworks: settings.proxyNetworks,
        );
        vpnStarted = res.started;
        if (!res.started || res.tunFd == null || res.tunFd! < 0) {
          ffi.stopInstance(instanceId);
          if (vpnStarted) {
            try {
              await _vpn.stopTun(instanceId: instanceId);
            } catch (_) {}
          }
          throw EngineException(
            res.message?.isNotEmpty == true ? res.message! : 'Android VPN 授权被取消或启动失败',
          );
        }
        ffi.setTunFd(instanceId, res.tunFd!);
        _active[instanceId] = _ActiveMeta(
          access: EasyTierAccess.tun,
          socks5Port: settings.socks5Port,
          networkName: host.hostname.trim(),
          configuredIpv4: settings.ipv4.trim(),
          proxyNetworks: settings.proxyNetworks,
          lastAppliedTunIpv4: initialIpv4,
          lastAppliedRoutes: List<String>.from(settings.proxyNetworks),
        );
      } on PlatformException catch (e) {
        try {
          ffi.stopInstance(instanceId);
        } catch (_) {}
        if (vpnStarted) {
          try {
            await _vpn.stopTun(instanceId: instanceId);
          } catch (_) {}
        }
        throw EngineException(e.message ?? 'Android VPN 启动失败（${e.code}）');
      } on MissingPluginException {
        try {
          ffi.stopInstance(instanceId);
        } catch (_) {}
        throw const EngineException('当前环境未注册 Android VPN 通道，请改用 SOCKS5 模式');
      } catch (e) {
        try {
          ffi.stopInstance(instanceId);
        } catch (_) {}
        if (vpnStarted) {
          try {
            await _vpn.stopTun(instanceId: instanceId);
          } catch (_) {}
        }
        rethrow;
      }
      return;
    }

    throw const EngineException(
      'TUN 虚拟网卡模式仅支持 Android 与 iOS 设备，桌面调试请切换为 SOCKS5 代理模式',
    );
  }

  @override
  Future<void> stop(String instanceId) async {
    final meta = _active.remove(instanceId);
    if (meta?.isIosExtensionTun == true) {
      try {
        await _vpn.stopTun(instanceId: instanceId);
      } catch (_) {}
      return;
    }

    if (_ffi != null) {
      try {
        _ffi.stopInstance(instanceId);
      } catch (_) {}
    }

    if (Platform.isAndroid &&
        (meta == null || meta.access == EasyTierAccess.tun)) {
      try {
        await _vpn.stopTun(instanceId: instanceId);
      } catch (_) {}
    }
  }

  @override
  Future<void> stopAll() async {
    final ids = _active.keys.toList();
    for (final id in ids) {
      await stop(id);
    }
    if (_ffi != null) {
      try {
        _ffi.retainInstances(const []);
      } catch (_) {}
    }
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _vpn.stopTun();
      } catch (_) {}
    }
  }

  @override
  Future<Map<String, EasyTierInstanceInfo>> collectInfos({
    String? instanceId,
  }) async {
    final result = <String, EasyTierInstanceInfo>{};

    // 1. 收集进程内 Rust 实例快照（SOCKS5 + Android TUN）
    if (_ffi != null) {
      try {
        final raw = _ffi.collectNetworkInfosRaw(instanceId: instanceId);
        final map = raw['instances'];
        if (map is Map<String, dynamic>) {
          for (final entry in map.entries) {
            if (entry.value is! Map<String, dynamic>) continue;
            final meta = _active[entry.key];
            final info = EasyTierInstanceInfo.fromJson(
              entry.key,
              entry.value as Map<String, dynamic>,
              access: meta?.access ?? EasyTierAccess.socks5,
              socks5Port: meta?.socks5Port ?? 11080,
            );
            result[entry.key] = info;

            // Android TUN 动态同步：DHCP 拿到真实虚拟 IP 或远端广播新子网路由时刷新 VpnService。
            if (Platform.isAndroid &&
                meta != null &&
                meta.access == EasyTierAccess.tun &&
                !meta.isIosExtensionTun) {
              unawaited(_maybeSyncAndroidTunRoutes(entry.key, meta, info));
            }
          }
        }
      } catch (_) {
        // 保持上次状态或仅补充扩展进程状态
      }
    }

    // 2. iOS TUN 扩展进程状态查询（通过 sendProviderMessage 拉取扩展内 Rust 实例快照）
    if (Platform.isIOS) {
      final hasIosTun = _active.values.any((m) => m.isIosExtensionTun);
      if (hasIosTun || instanceId != null) {
        try {
          final tunStatus = await _vpn.getTunStatus(instanceId: instanceId);
          final activeId = tunStatus.activeInstanceId;
          if (tunStatus.rawInfoJson != null &&
              tunStatus.rawInfoJson!.isNotEmpty) {
            final parsed =
                jsonDecode(tunStatus.rawInfoJson!) as Map<String, dynamic>;
            final map = parsed['instances'];
            if (map is Map<String, dynamic>) {
              for (final entry in map.entries) {
                if (entry.value is! Map<String, dynamic>) continue;
                final meta = _active[entry.key];
                result[entry.key] = EasyTierInstanceInfo.fromJson(
                  entry.key,
                  entry.value as Map<String, dynamic>,
                  access: EasyTierAccess.tun,
                  socks5Port: meta?.socks5Port ?? 11080,
                );
              }
            }
          } else if (tunStatus.running && activeId != null) {
            result.putIfAbsent(
              activeId,
              () => EasyTierInstanceInfo(
                instanceId: activeId,
                running: true,
                access: EasyTierAccess.tun,
              ),
            );
          }
        } catch (_) {}
      }
    }

    return result;
  }

  Future<void> _maybeSyncAndroidTunRoutes(
    String instanceId,
    _ActiveMeta meta,
    EasyTierInstanceInfo info,
  ) async {
    if (_reconfiguringAndroidTun) return;
    final assignedIpv4 = info.virtualIpv4.trim();
    if (assignedIpv4.isEmpty) return;

    final remoteCidrs = <String>{
      ...meta.proxyNetworks,
      for (final p in info.peers) ...p.proxyCidrs,
    }.toList()..sort();

    final ipv4Changed = assignedIpv4 != meta.lastAppliedTunIpv4;
    final routesChanged = !_listEquals(remoteCidrs, meta.lastAppliedRoutes);
    if (!ipv4Changed && !routesChanged) return;

    if (!_active.containsKey(instanceId)) return;

    _reconfiguringAndroidTun = true;
    try {
      final res = await _vpn.updateTunRoutes(
        instanceId: instanceId,
        ipv4: assignedIpv4,
        routes: remoteCidrs,
      );
      // 若在等待原生重建 TUN 期间用户已点击断开，立即关闭刚建立的 TUN，避免 VPN 被重新拉起。
      if (!_active.containsKey(instanceId)) {
        if (res.started) {
          try {
            await _vpn.stopTun(instanceId: instanceId);
          } catch (_) {}
        }
        return;
      }
      if (res.started && res.tunFd != null && res.tunFd! >= 0) {
        _ffi?.setTunFd(instanceId, res.tunFd!);
        meta.lastAppliedTunIpv4 = assignedIpv4;
        meta.lastAppliedRoutes = remoteCidrs;
      }
    } catch (_) {
      // 忽略单次路由刷新失败，等待下次轮询重试。
    } finally {
      _reconfiguringAndroidTun = false;
    }
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    unawaited(stopAll());
  }
}
