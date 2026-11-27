import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../routes.dart';
import '../state/backup_sync_controller.dart';
import '../state/downloads_controller.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../state/settings_controller.dart';
import '../state/transfers_controller.dart';
import '../ui/tokens.dart';
import 'compact_shell.dart';
import 'regular_shell.dart';
import 'shell_controller.dart';

/// 根绑定：全局状态一次注入，永久存活（会话/传输跨页面存活，§4.3）。
class RootBinding extends Bindings {
  @override
  void dependencies() {
    Get.put(SettingsController(), permanent: true);
    Get.put(HostsController(), permanent: true);
    Get.put(SessionsController(), permanent: true);
    Get.put(TransfersController(), permanent: true);
    Get.put(DownloadsController(), permanent: true);
    Get.put(BackupSyncController(), permanent: true);
    Get.put(ShellController(), permanent: true);
  }
}

/// 两套壳一套页面（§4.1）：宽度断点判定形态，组件/token/交互同源。
class RootShell extends StatelessWidget {
  const RootShell({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final regular = width >= AppBreakpoints.regular;
    Get.find<ShellController>().regular = regular;
    return regular ? const RegularShell() : const CompactShell();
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