import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../engine/api.dart';
import '../routes.dart';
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
  ShellNavigatorObserver observerFor(int navId) => _observers.putIfAbsent(
        navId,
        () => ShellNavigatorObserver(navId, this),
      );

  bool get dockVisible => (depths[tab.value + 1] ?? 1) <= 1;

  void setDepth(int navId, int depth) {
    depths[navId] = depth;
  }

  void switchTab(int index) {
    tab.value = index;
  }

  int get _currentNavId => regular ? NavIds.content : tab.value + 1;

  /// 点按主机行 → 创建会话 → 当前栈 push 终端页（§4.3）。
  Future<void> connectHost(HostRow host) async {
    if (!host.connectable) {
      AppToast.info('hosts.desktopOnly'.tr);
      return;
    }
    final entry = await Get.find<SessionsController>().connect(host);
    openSession(entry.id);
  }

  void openSession(String sessionId) {
    Get.toNamed(
      Routes.session,
      id: _currentNavId,
      arguments: sessionId,
    );
  }

  void openSftp(String sessionId, {String? path}) {
    Get.toNamed(
      Routes.sftp,
      id: _currentNavId,
      arguments: {'sessionId': sessionId, 'path': path},
    );
  }

  void openTransfers() {
    Get.toNamed(Routes.transfers, id: _currentNavId);
  }

  void openHostEdit({String? hostId}) {
    Get.toNamed(Routes.hostEdit, id: _currentNavId, arguments: hostId);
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