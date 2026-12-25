import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../state/app_lock_controller.dart';
import '../../ui/theme.dart';
import '../../ui/tokens.dart';
import 'app_lock_verify_view.dart';

/// 应用根级启动密码门禁：挂载在 [WinSshApp] builder 内层，覆盖整个导航栈。
///
/// 锁定态下：
/// - 底层业务页面保留挂载状态（不断开活跃 SSH/SFTP 会话，不触发终端尺寸重置）；
/// - 通过 [IgnorePointer] + [ExcludeSemantics] + [FocusScope(canRequestFocus: false)]
///   彻底隔离底层交互、焦点与无障碍读取；
/// - 每次前台进入锁定态（[AppLockController.lockEpoch] 变化）按需自动触发一次生物识别。
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  late final AppLockController _controller;
  int _lastAutoPromptedEpoch = 0;

  @override
  void initState() {
    super.initState();
    _controller = Get.isRegistered<AppLockController>()
        ? Get.find<AppLockController>()
        : Get.put(AppLockController(), permanent: true);
  }

  void _maybeAutoPromptBiometric(int epoch) {
    if (epoch <= 0 || epoch == _lastAutoPromptedEpoch) return;
    _lastAutoPromptedEpoch = epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!_controller.isLocked.value || _controller.isLockedOut) return;
      if (!_controller.biometricEnabled.value) return;
      // 若冷启动时生物能力尚未探测完成，再刷新一次确保拿到最新能力状态。
      var avail = _controller.biometricAvailability.value;
      if (!avail.canAuthenticate) {
        avail = await _controller.refreshBiometricAvailability();
      }
      if (!mounted ||
          !_controller.isLocked.value ||
          _controller.isLockedOut ||
          !_controller.biometricEnabled.value ||
          !avail.canAuthenticate) {
        return;
      }
      final method = biometricMethodLabel(avail);
      unawaited(
        _controller.authenticateWithBiometrics(
          title: 'lock.biometricPromptTitle'.tr,
          subtitle: 'lock.biometricPromptSubtitle'.trParams({'method': method}),
          cancelLabel: 'lock.usePassword'.tr,
          unlockApp: true,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final locked = _controller.isLocked.value;
      final epoch = _controller.lockEpoch.value;
      if (locked) {
        _maybeAutoPromptBiometric(epoch);
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: locked,
            child: IgnorePointer(
              ignoring: locked,
              child: FocusScope(
                canRequestFocus: !locked,
                child: widget.child,
              ),
            ),
          ),
          if (locked)
            Positioned.fill(
              child: _AppLockScreen(
                key: ValueKey('app-lock-screen-$epoch'),
                controller: _controller,
              ),
            ),
        ],
      );
    });
  }
}

class _AppLockScreen extends StatelessWidget {
  const _AppLockScreen({super.key, required this.controller});

  final AppLockController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiOverlayStyleFor(
        Theme.of(context).brightness,
        navigationBarColor: t.background,
      ),
      child: Material(
        color: t.background,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.xl,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - AppSpacing.xl * 2)
                        .clamp(0, double.infinity),
                  ),
                  child: Center(
                    child: AppLockVerifyView(
                      controller: controller,
                      unlockApp: true,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
