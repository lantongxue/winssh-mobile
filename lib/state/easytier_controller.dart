/// 全局 EasyTier 组网状态控制器：生命周期管理、定时快照轮询、SSH 代理联动解析。
library;

import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';

import '../domain/enums.dart';
import '../domain/models.dart';
import '../engine/api.dart';
import 'hosts_controller.dart';

/// EasyTier 组网全局控制器（注册于 `RootBinding`，跨页面存活）。
class EasyTierController extends GetxController {
  /// 每个 EasyTier 主机 id 对应的运行态。
  final states = <String, EasyTierRuntimeState>{}.obs;

  /// 每个 EasyTier 主机 id 最新采集到的运行快照（虚拟 IP、Peers、事件等）。
  final infos = <String, EasyTierInstanceInfo>{}.obs;

  /// 最近一次启动或运行时错误文案（按主机 id 索引）。
  final errors = <String, String>{}.obs;

  Timer? _pollTimer;
  bool _polling = false;

  EasyTierApi get _api => Engine.instance.easytier;

  bool get isNativeAvailable => _api.isNativeAvailable;

  String? get nativeVersion => _api.nativeVersion;

  EasyTierRuntimeState stateOf(String hostId) =>
      states[hostId] ?? EasyTierRuntimeState.stopped;

  EasyTierInstanceInfo? infoOf(String hostId) => infos[hostId];

  String? errorOf(String hostId) => errors[hostId];

  bool isRunning(String hostId) =>
      stateOf(hostId) == EasyTierRuntimeState.running;

  bool isBusy(String hostId) {
    final s = stateOf(hostId);
    return s == EasyTierRuntimeState.starting ||
        s == EasyTierRuntimeState.stopping;
  }

  /// 当前处于运行中状态的 EasyTier 组网数量。
  int get activeCount => states.values
      .where((s) => s == EasyTierRuntimeState.running)
      .length;

  /// 启动指定 EasyTier 组网条目；成功返回 true，失败记录 [errors] 并返回 false。
  Future<bool> start(HostRow host) async {
    final id = host.id.isNotEmpty ? host.id : host.hostname.trim();
    if (isBusy(id)) return false;

    errors.remove(id);
    states[id] = EasyTierRuntimeState.starting;
    try {
      await _api.start(host);
      states[id] = EasyTierRuntimeState.running;
      await refreshAll();
      _ensurePolling();
      if (Get.isRegistered<HostsController>()) {
        Get.find<HostsController>().recordConnect(host.id);
      }
      return true;
    } on EngineException catch (e) {
      states[id] = EasyTierRuntimeState.error;
      errors[id] = e.message;
      return false;
    } catch (e) {
      states[id] = EasyTierRuntimeState.error;
      errors[id] = e.toString();
      return false;
    }
  }

  /// 停止指定 EasyTier 组网条目。
  Future<void> stop(String hostId) async {
    if (stateOf(hostId) == EasyTierRuntimeState.stopped) return;
    states[hostId] = EasyTierRuntimeState.stopping;
    try {
      await _api.stop(hostId);
    } finally {
      states[hostId] = EasyTierRuntimeState.stopped;
      infos.remove(hostId);
      errors.remove(hostId);
      _maybeStopPolling();
    }
  }

  /// 切换启停状态。
  Future<bool> toggle(HostRow host) async {
    final id = host.id.isNotEmpty ? host.id : host.hostname.trim();
    if (isRunning(id)) {
      await stop(id);
      return false;
    }
    return start(host);
  }

  /// 立即拉取所有运行中实例的状态快照。
  Future<void> refreshAll() async {
    if (_polling) return;
    _polling = true;
    try {
      final collected = await _api.collectInfos();
      for (final entry in collected.entries) {
        infos[entry.key] = entry.value;
        if (entry.value.error != null && entry.value.error!.isNotEmpty) {
          errors[entry.key] = entry.value.error!;
        } else {
          errors.remove(entry.key);
        }
        if (entry.value.running) {
          states[entry.key] = EasyTierRuntimeState.running;
        }
      }
      // 同步已停止的实例（排除正在 starting 的实例，避免刚拉起尚未出现在 map 中被误标 stopped）。
      final runningIds = collected.keys.toSet();
      final knownRunning = states.entries
          .where((e) => e.value == EasyTierRuntimeState.running)
          .map((e) => e.key)
          .toList();
      for (final id in knownRunning) {
        if (!runningIds.contains(id)) {
          // 仅在原生已明确上报空且该实例无快照时保持原状或更新；若之前已有快照但现在消失则视为已停止。
          if (infos.containsKey(id)) {
            infos.remove(id);
            states[id] = EasyTierRuntimeState.stopped;
          }
        }
      }
      _maybeStopPolling();
    } catch (_) {
      // 单次轮询失败不打断运行态，留待下次重试。
    } finally {
      _polling = false;
    }
  }

  void _ensurePolling() {
    _pollTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => refreshAll(),
    );
  }

  void _maybeStopPolling() {
    final anyActive = states.values.any(
      (s) =>
          s == EasyTierRuntimeState.running ||
          s == EasyTierRuntimeState.starting,
    );
    if (!anyActive) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  /// 按 `HostProxy.network`（支持存主机 id、网络名 hostname 或显示名）查找对应 EasyTier 条目。
  HostRow? findNetworkHost(String networkRef, List<HostRow> allHosts) {
    final key = networkRef.trim();
    if (key.isEmpty) return null;
    final etHosts = allHosts.where((h) => h.isEasyTier).toList(growable: false);
    for (final h in etHosts) {
      if (h.id == key) return h;
    }
    final lower = key.toLowerCase();
    for (final h in etHosts) {
      if (h.hostname.trim().toLowerCase() == lower) return h;
    }
    for (final h in etHosts) {
      if (h.displayName.trim().toLowerCase() == lower) return h;
    }
    return null;
  }

  /// 为即将发起的 SSH/SFTP 连接解析最终 SOCKS5 代理配置。
  ///
  /// - `ProxyMode.disabled` → `null`（直连）
  /// - `ProxyMode.custom` → 主机自定义 SOCKS5 配置
  /// - `ProxyMode.global` → 读取 `settings['proxy.global']`（启用时生效）
  /// - `ProxyMode.easyTier` → 查找目标 EasyTier 组网，若未运行则自动启动：
  ///   - `access == socks5` → 等待本地 SOCKS5 监听就绪并返回 `127.0.0.1:<socks5Port>`
  ///   - `access == tun` → 返回 `null`（流量由系统 VPN 路由转发）
  Future<ProxyConfig?> resolveSshProxy(
    HostRow sshHost,
    List<HostRow> allHosts,
  ) async {
    final proxy = sshHost.proxy;
    switch (proxy.mode) {
      case ProxyMode.disabled:
      case ProxyMode.clash:
        return null;

      case ProxyMode.custom:
        if (proxy.config.host.trim().isEmpty) return null;
        return proxy.config;

      case ProxyMode.global:
        final raw = await Engine.instance.settings.get('proxy.global');
        if (raw == null || raw.trim().isEmpty) return null;
        final global = decodeGlobalProxy(raw);
        if (!global.enabled || global.config.host.trim().isEmpty) return null;
        return global.config;

      case ProxyMode.easyTier:
        final target = findNetworkHost(proxy.network, allHosts);
        if (target == null) {
          throw EngineException(
            '未找到所选 EasyTier 组网（${proxy.network.isEmpty ? "未指定" : proxy.network}），请检查主机代理配置',
          );
        }
        if (!isRunning(target.id)) {
          final ok = await start(target);
          if (!ok) {
            throw EngineException(
              errorOf(target.id) ?? '无法自动启动 EasyTier 组网「${target.displayName}」',
            );
          }
        }
        if (target.easytierSettings.access == EasyTierAccess.tun) {
          // TUN 模式由系统路由直通，无需经 SOCKS5 包装。
          return null;
        }
        final port = target.easytierSettings.socks5Port;
        await _waitForLocalPort('127.0.0.1', port);
        return ProxyConfig(host: '127.0.0.1', port: port);
    }
  }

  /// 等待本地 SOCKS5 端口开始接受 TCP 连接（最长 4 秒），避免刚启动 EasyTier 就立刻建连触发 ECONNREFUSED。
  Future<void> _waitForLocalPort(String host, int port) async {
    // 占位引擎无真实监听端口，直接放行。
    if ((nativeVersion ?? '').endsWith('-stub')) return;
    final deadline = DateTime.now().add(const Duration(seconds: 4));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final s = await Socket.connect(
          host,
          port,
          timeout: const Duration(milliseconds: 250),
        );
        s.destroy();
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
  }

  @override
  void onClose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    unawaited(_api.stopAll());
    super.onClose();
  }
}
