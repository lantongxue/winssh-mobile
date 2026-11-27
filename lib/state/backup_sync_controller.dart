import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../native/api.dart';

/// 自动备份触发（§6.5 P1）：App 不做后台常驻，启动与回前台时检查到期
/// （引擎按 backup.config 的 enabled + interval_mins 判定，未到期不跑）。
/// 失败由引擎落配置状态，不打断 UI（桌面端定时调度同语义）。
class BackupSyncController extends GetxController with WidgetsBindingObserver {
  bool _checking = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    // 启动视同一次回前台。
    check();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      check();
    }
  }

  /// 跑一次 autoCheck；重叠触发跳过。mock 阶段静默不可用。
  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      await Native.instance.backupSync.autoCheck();
    } on NativeUnavailableException {
      // mock：无远程备份能力。
    } catch (_) {
      // 引擎已把失败状态写进 backup.config，这里不打扰 UI。
    } finally {
      _checking = false;
    }
  }
}