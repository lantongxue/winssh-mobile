import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../engine/api.dart';
import '../routes.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../ui/toast.dart';

/// 壳层状态：tab 索引、各栈深度（dock 显隐联动）、形态。
class ShellController extends GetxController {
  final tab = 0.obs;
  final depths = <int, int>{
    NavIds.hosts: 1,
    NavIds.sessions: 1,
    NavIds.settings: 1,
    NavIds.content: 1,
  }.obs;

  /// 由 RootShell 按宽度断点写入（非响应式，仅导航决策用）。
  bool regular = false;

  // 观察者必须跨 rebuild 稳定：Navigator.didUpdateWidget 会整体替换
  // observers 列表，新建实例会丢失已计深度。
  final Map<int, ShellNavigatorObserver> _observers = {};
  ShellNavigatorObserver observerFor(int navId) =>
      _observers.putIfAbsent(navId, () => ShellNavigatorObserver(navId, this));

  bool get dockVisible => (depths[tab.value + 1] ?? 1) <= 1;

  void setDepth(int navId, int depth) {
    depths[navId] = depth;
  }

  void switchTab(int index) {
    tab.value = index;
  }

  int get _currentNavId => regular ? NavIds.content : tab.value + 1;

  int navIdFor({required bool isRegular}) =>
      isRegular ? NavIds.content : tab.value + 1;

  /// 当前系统返回键是否应由 App 内部消费（而非退出到桌面）：
  /// - 当前活跃嵌套导航栈存在二级页（depth > 1）；或
  /// - 紧凑壳位于非首 tab（会话/设置根页），先回到「主机」tab。
  bool shouldInterceptBack({required bool isRegular}) {
    final depth = depths[navIdFor(isRegular: isRegular)] ?? 1;
    if (depth > 1) return true;
    return !isRegular && tab.value != 0;
  }

  /// 处理系统返回键 / Android 预测返回手势：
  /// 1. 优先交由当前活跃嵌套 Navigator 的 maybePop（自动尊重子页 PopScope，如 SFTP 逐级返回上级目录）；
  /// 2. 嵌套栈已在根页且处于非首 tab 时，切回「主机」tab；
  /// 3. 兜底：若已无可退路径则退出应用。
  Future<bool> handleSystemBack({required bool isRegular}) async {
    final nav = Get.nestedKey(navIdFor(isRegular: isRegular))?.currentState;
    if (nav != null && nav.canPop()) {
      await nav.maybePop();
      return true;
    }
    if (!isRegular && tab.value != 0) {
      switchTab(0);
      return true;
    }
    await SystemNavigator.pop();
    return false;
  }

  /// 点按主机行 → SSH/SFTP 终端、FTP/S3/WebDAV 文件浏览器或 EasyTier 控制台。
  Future<void> connectHost(HostRow host) async {
    if (host.isS3) {
      openS3(host.id);
      return;
    }
    if (host.isWebdav) {
      openWebdav(host.id);
      return;
    }
    if (host.isFtp) {
      openFtp(host.id);
      return;
    }
    if (host.isEasyTier) {
      openEasyTier(host.id);
      return;
    }
    if (!host.connectable) {
      AppToast.info('hosts.desktopOnly'.tr);
      return;
    }
    try {
      final entry = await Get.find<SessionsController>().connect(host);
      openSession(entry.id);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    }
  }

  /// V2 主机行快捷 SFTP 入口：若该主机已有活跃会话直接复用，否则直连后打开 SFTP。
  Future<void> openHostSftp(HostRow host) async {
    if (host.isFtp) {
      openFtp(host.id);
      return;
    }
    if (!host.connectable) {
      AppToast.info('hosts.desktopOnly'.tr);
      return;
    }
    final sessions = Get.find<SessionsController>();
    final existing = sessions.activeSessionForHost(host.id);
    if (existing != null) {
      openSftp(existing.id);
      return;
    }
    try {
      final entry = await sessions.connect(host);
      openSftp(entry.id);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    }
  }

  /// 主机快捷服务器性能监控入口：优先复用该主机活跃 SSH 会话，否则直连后进入监控页。
  Future<void> openHostMonitor(HostRow host) async {
    if (!host.connectable) {
      AppToast.info('hosts.desktopOnly'.tr);
      return;
    }
    final sessions = Get.find<SessionsController>();
    final existing = sessions.activeSessionForHost(host.id);
    if (existing != null) {
      openMonitor(existing.id);
      return;
    }
    try {
      final entry = await sessions.connect(host);
      openMonitor(entry.id);
    } on EngineException catch (e) {
      AppToast.error(e.message);
    }
  }

  void openEasyTier(String hostId) {
    Get.toNamed(Routes.easytier, id: _currentNavId, arguments: hostId);
  }

  /// 打开或复用 S3 会话并进入对象浏览器（留在全局会话中，保留深层路径）。
  void openS3(String hostId, {bool createNew = false, String? initialPath}) {
    if (Get.isRegistered<HostsController>()) {
      Get.find<HostsController>().recordConnect(hostId);
    }
    String? sessionId;
    if (Get.isRegistered<SessionsController>() &&
        Get.isRegistered<HostsController>()) {
      final host = Get.find<HostsController>().byId(hostId);
      if (host != null) {
        final entry = Get.find<SessionsController>().openS3(
          host,
          initialPath: initialPath,
          createNew: createNew,
        );
        sessionId = entry.id;
      }
    }
    Get.toNamed(
      Routes.s3,
      id: _currentNavId,
      arguments: sessionId != null
          ? {'sessionId': sessionId, 'hostId': hostId, 'path': initialPath}
          : hostId,
    );
  }

  /// 打开或复用 WebDAV 会话并进入文件浏览器（留在全局会话中，保留深层路径）。
  void openWebdav(
    String hostId, {
    bool createNew = false,
    String? initialPath,
  }) {
    if (Get.isRegistered<HostsController>()) {
      Get.find<HostsController>().recordConnect(hostId);
    }
    String? sessionId;
    if (Get.isRegistered<SessionsController>() &&
        Get.isRegistered<HostsController>()) {
      final host = Get.find<HostsController>().byId(hostId);
      if (host != null) {
        final entry = Get.find<SessionsController>().openWebdav(
          host,
          initialPath: initialPath,
          createNew: createNew,
        );
        sessionId = entry.id;
      }
    }
    Get.toNamed(
      Routes.webdav,
      id: _currentNavId,
      arguments: sessionId != null
          ? {'sessionId': sessionId, 'hostId': hostId, 'path': initialPath}
          : hostId,
    );
  }

  /// 打开或复用 FTP/FTPS 会话并进入共享文件浏览器。
  void openFtp(String hostId, {bool createNew = false}) {
    final hosts = Get.isRegistered<HostsController>()
        ? Get.find<HostsController>()
        : null;
    final host = hosts?.byId(hostId);
    final sessions = Get.isRegistered<SessionsController>()
        ? Get.find<SessionsController>()
        : null;
    // SftpController 需要具体会话。主机已删除或控制器尚未就绪时不推入裸 hostId。
    if (host == null || sessions == null) {
      return;
    }
    hosts!.recordConnect(hostId);
    final sessionId = sessions.openFtp(host, createNew: createNew).id;
    Get.toNamed(
      Routes.ftp,
      id: _currentNavId,
      arguments: {'sessionId': sessionId, 'hostId': hostId},
    );
  }

  void openSession(String sessionId) {
    if (Get.isRegistered<SessionsController>()) {
      final entry = Get.find<SessionsController>().byId(sessionId);
      if (entry != null && entry.isS3) {
        Get.toNamed(
          Routes.s3,
          id: _currentNavId,
          arguments: {'sessionId': entry.id, 'hostId': entry.host.id},
        );
        return;
      }
      if (entry != null && entry.isWebdav) {
        Get.toNamed(
          Routes.webdav,
          id: _currentNavId,
          arguments: {'sessionId': entry.id, 'hostId': entry.host.id},
        );
        return;
      }
      if (entry != null && entry.isFtp) {
        Get.toNamed(
          Routes.ftp,
          id: _currentNavId,
          arguments: {'sessionId': entry.id, 'hostId': entry.host.id},
        );
        return;
      }
    }
    Get.toNamed(Routes.session, id: _currentNavId, arguments: sessionId);
  }

  void openMonitor(String sessionId) {
    Get.toNamed(Routes.monitor, id: _currentNavId, arguments: sessionId);
  }

  void openSftp(String sessionId, {String? path}) {
    final entry = Get.isRegistered<SessionsController>()
        ? Get.find<SessionsController>().byId(sessionId)
        : null;
    Get.toNamed(
      entry?.isFtp == true ? Routes.ftp : Routes.sftp,
      id: _currentNavId,
      arguments: {'sessionId': sessionId, 'path': path},
    );
  }

  void openTransfers() {
    Get.toNamed(Routes.transfers, id: _currentNavId);
  }

  void openHostEdit({String? hostId, Map<String, dynamic>? preset}) {
    Get.toNamed(
      Routes.hostEdit,
      id: _currentNavId,
      arguments: preset ?? hostId,
    );
  }

  void openBackup() {
    Get.toNamed(Routes.backupSync, id: _currentNavId);
  }

  /// 当前栈内 push 二级页（设置子页等）。
  void push(String route, {Object? arguments}) {
    Get.toNamed(route, id: _currentNavId, arguments: arguments);
  }
}

/// 各 tab 导航栈深度观察者：dock 仅根页显示（§7.5）。
class ShellNavigatorObserver extends NavigatorObserver {
  ShellNavigatorObserver(this.navId, this.controller);

  final int navId;
  final ShellController controller;
  int _depth = 0;

  // Navigator 初始 restoreState 会在 build 阶段同步回调 didPush；
  // 深度上报延到微任务，避免 build 期间触发 Obx setState。
  void _report() {
    final depth = _depth;
    scheduleMicrotask(() => controller.setDepth(navId, depth));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // 初始路由（previousRoute == null）：壳层重挂载时重新基准为 1。
    _depth = previousRoute == null ? 1 : _depth + 1;
    _report();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _depth = (_depth - 1).clamp(0, 1 << 30);
    _report();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _depth = (_depth - 1).clamp(0, 1 << 30);
    _report();
  }
}
