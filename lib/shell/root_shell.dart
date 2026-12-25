import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../routes.dart';
import '../state/app_lock_controller.dart';
import '../state/backup_sync_controller.dart';
import '../state/downloads_controller.dart';
import '../state/easytier_controller.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../state/settings_controller.dart';
import '../state/transfers_controller.dart';
import '../state/update_controller.dart';
import '../ui/tokens.dart';
import 'compact_shell.dart';
import 'regular_shell.dart';
import 'shell_controller.dart';

/// 根绑定：全局状态一次注入，永久存活（会话/传输跨页面存活，§4.3）。
class RootBinding extends Bindings {
  @override
  void dependencies() {
    if (!Get.isRegistered<AppLockController>()) {
      Get.put(AppLockController(), permanent: true);
    }
    Get.put(SettingsController(), permanent: true);
    Get.put(HostsController(), permanent: true);
    Get.put(EasyTierController(), permanent: true);
    Get.put(SessionsController(), permanent: true);
    Get.put(TransfersController(), permanent: true);
    if (!Get.isRegistered<DownloadsController>()) {
      Get.put(DownloadsController(), permanent: true);
    }
    Get.put(BackupSyncController(), permanent: true);
    if (!Get.isRegistered<UpdateController>()) {
      Get.put(UpdateController(), permanent: true);
    }
    Get.put(ShellController(), permanent: true);
  }
}

/// 两套壳一套页面（§4.1）：宽度断点判定形态，组件/token/交互同源。
///
/// 根层挂载 [PopScope] 接管系统返回键 / Android 预测返回：
/// - 嵌套导航栈有子页（或紧凑壳处于非首 tab）时拦截根返回，转发给当前活跃嵌套
///   Navigator 的 maybePop（保留 SFTP 逐级回上级目录等页内 PopScope 语义），
///   避免按手机返回键直接退回桌面；
/// - 内部以 [NotificationListener] 吞掉嵌套 Navigator 上报的
///   [NavigationNotification]，防止 IndexedStack 中离屏 tab 的栈状态覆盖
///   Android 预测返回（`SystemNavigator.setFrameworkHandlesBack`），统一由根
///   PopScope 与根 Navigator 决定是否拦截。
class RootShell extends StatelessWidget {
  const RootShell({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final regular = width >= AppBreakpoints.regular;
    final shell = Get.find<ShellController>();
    shell.regular = regular;
    final lock = Get.isRegistered<AppLockController>()
        ? Get.find<AppLockController>()
        : null;
    final child = regular ? const RegularShell() : const CompactShell();
    return Obx(() {
      final isAppLocked = lock?.isLocked.value ?? false;
      final intercept =
          isAppLocked || shell.shouldInterceptBack(isRegular: regular);
      return PopScope(
        canPop: !intercept,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (isAppLocked) {
            SystemNavigator.pop();
            return;
          }
          shell.handleSystemBack(isRegular: regular);
        },
        child: NotificationListener<NavigationNotification>(
          onNotification: (_) => true,
          child: child,
        ),
      );
    });
  }
}

/// 路由装配：根壳 + 各 tab 页表（GetPage 配置跨壳复用）。
List<GetPage> rootPages() => [
  GetPage(
    name: Routes.root,
    page: () => const RootShell(),
    binding: RootBinding(),
  ),
];
