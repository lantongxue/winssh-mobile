import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../routes.dart';
import '../../security/app_lock_models.dart';
import '../../security/biometric_auth.dart';
import '../../shell/shell_controller.dart';
import '../../state/app_lock_controller.dart';
import '../../ui/badge.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/sheet.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'app_lock_verify_view.dart';

/// 设置 → 安全 → 启动密码管理页。
class AppLockSettingsPage extends StatefulWidget {
  const AppLockSettingsPage({super.key});

  @override
  State<AppLockSettingsPage> createState() => _AppLockSettingsPageState();
}

class _AppLockSettingsPageState extends State<AppLockSettingsPage> {
  late final AppLockController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = Get.find<AppLockController>();
    _ctrl.refreshBiometricAvailability();
    _ctrl.refreshLockout();
  }

  String _timeoutLabel(AppLockTimeout timeout) => switch (timeout) {
    AppLockTimeout.immediate => 'lock.timeoutImmediate'.tr,
    AppLockTimeout.after1Min => 'lock.timeout1Min'.tr,
    AppLockTimeout.after5Min => 'lock.timeout5Min'.tr,
    AppLockTimeout.onLaunchOnly => 'lock.timeoutOnLaunch'.tr,
  };

  Future<void> _toggleEnabled(bool target) async {
    final shell = Get.find<ShellController>();
    if (target) {
      shell.push(
        Routes.appLockSetup,
        arguments: {'initialType': AppLockType.pin6, 'isChange': false},
      );
      return;
    }

    final ok = await showAppLockVerifySheet(
      context,
      controller: _ctrl,
      title: 'lock.verifyDisableTitle'.tr,
      subtitle: 'lock.verifyDisableSubtitle'.tr,
    );
    if (!ok || !mounted) return;
    await _ctrl.disableLock();
    AppToast.success('lock.passwordDisabled'.tr);
  }

  Future<void> _changePassword() async {
    final ok = await showAppLockVerifySheet(
      context,
      controller: _ctrl,
      title: 'lock.verifyChangeTitle'.tr,
      subtitle: 'lock.verifyChangeSubtitle'.tr,
    );
    if (!ok || !mounted) return;
    Get.find<ShellController>().push(
      Routes.appLockSetup,
      arguments: {'initialType': _ctrl.lockType.value, 'isChange': true},
    );
  }

  Future<void> _toggleBiometric(bool target) async {
    if (!target) {
      await _ctrl.setBiometricEnabled(false);
      AppToast.info('lock.biometricDisabledToast'.tr);
      return;
    }

    final avail = await _ctrl.refreshBiometricAvailability();
    if (!mounted) return;
    if (!avail.supported) {
      AppToast.info('lock.biometricUnavailable'.tr);
      return;
    }
    if (!avail.enrolled) {
      AppToast.info('lock.biometricNotEnrolled'.tr);
      return;
    }

    final method = biometricMethodLabel(avail);
    final result = await _ctrl.authenticateWithBiometrics(
      title: 'lock.biometricPromptTitle'.tr,
      subtitle: 'lock.biometricSetupSubtitle'.trParams({'method': method}),
      cancelLabel: 'common.cancel'.tr,
      unlockApp: false,
      countFailure: false,
    );
    if (!mounted) return;
    if (result.isSuccess) {
      await _ctrl.setBiometricEnabled(true);
      AppToast.success('lock.biometricEnabledToast'.trParams({'method': method}));
    } else if (result.status != BiometricAuthStatus.canceled) {
      AppToast.error('lock.biometricFailed'.tr);
    }
  }

  void _showTimeoutSheet() {
    final t = context.tokens;
    showAppSheet<void>(
      context,
      title: 'lock.autoLock'.tr,
      leading: AppIconTile(icon: AppIcons.timerFill, color: t.sky),
      child: Builder(
        builder: (sheetCtx) => Obx(() {
          final current = _ctrl.timeout.value;
          final options = [
            (
              AppLockTimeout.immediate,
              'lock.timeoutImmediate'.tr,
              'lock.timeoutImmediateDesc'.tr,
            ),
            (AppLockTimeout.after1Min, 'lock.timeout1Min'.tr, null),
            (AppLockTimeout.after5Min, 'lock.timeout5Min'.tr, null),
            (
              AppLockTimeout.onLaunchOnly,
              'lock.timeoutOnLaunch'.tr,
              'lock.timeoutOnLaunchDesc'.tr,
            ),
          ];
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in options)
                AppListItem(
                  title: opt.$2,
                  subtitle: opt.$3,
                  selected: opt.$1 == current,
                  trailing: opt.$1 == current
                      ? AppIcon(
                          AppIcons.check,
                          size: 16,
                          color: t.primary,
                          preserveColor: true,
                        )
                      : null,
                  onTap: () {
                    _ctrl.setTimeout(opt.$1);
                    Navigator.of(sheetCtx).pop();
                  },
                ),
            ],
          );
        }),
      ),
    );
  }

  Widget _valueTrailing(BuildContext context, String text) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: t.mutedForeground),
          ),
        ),
        const SizedBox(width: 4),
        AppIcon(
          AppIcons.chevronRight,
          size: AppIconSize.sm,
          color: t.mutedForeground.withValues(alpha: 0.6),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return AppPage(
      title: 'lock.title'.tr,
      showBack: true,
      bordered: true,
      body: Obx(() {
        final isEnabled = _ctrl.enabled.value;
        final type = _ctrl.lockType.value;
        final bioEnabled = _ctrl.biometricEnabled.value;
        final bioAvail = _ctrl.biometricAvailability.value;
        final bioMethod = biometricMethodLabel(bioAvail);

        final bioSubtitle = !bioAvail.supported
            ? 'lock.biometricUnavailable'.tr
            : !bioAvail.enrolled
            ? 'lock.biometricNotEnrolled'.tr
            : 'lock.biometricDesc'.trParams({'method': bioMethod});

        return ListView(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
              child: AppSurface(
                radius: AppRadius.lg,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppIconTile(
                      icon: isEnabled
                          ? AppIcons.lockFill
                          : AppIcons.lockOpenFill,
                      color: isEnabled ? t.success : t.mutedForeground,
                      neutral: !isEnabled,
                      size: 40,
                      radius: 12,
                      iconSize: 20,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                isEnabled
                                    ? 'lock.statusEnabled'.tr
                                    : 'lock.statusDisabled'.tr,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              if (isEnabled)
                                AppBadge(
                                  label: lockTypeLabel(type),
                                  tone: AppBadgeTone.primary,
                                ),
                              if (isEnabled &&
                                  bioEnabled &&
                                  bioAvail.canAuthenticate)
                                AppBadge(
                                  label: bioMethod,
                                  tone: AppBadgeTone.success,
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isEnabled
                                ? 'lock.statusEnabledDesc'.tr
                                : 'lock.statusDisabledDesc'.tr,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: t.mutedForeground,
                                  height: 1.45,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AppGroup(
              children: [
                AppListItem(
                  leading: AppIconTile(icon: AppIcons.lockFill, color: t.primary),
                  title: 'lock.enableSwitch'.tr,
                  subtitle: 'lock.enableSwitchDesc'.tr,
                  trailing: AppSwitch(
                    key: const ValueKey('app-lock-enable-switch'),
                    value: isEnabled,
                    onChanged: _toggleEnabled,
                  ),
                ),
              ],
            ),
            if (isEnabled) ...[
              AppGroup(
                title: 'lock.sectionAuth'.tr,
                children: [
                  AppListItem(
                    leading: AppIconTile(
                      icon: switch (type) {
                        AppLockType.pin6 => AppIcons.pinFill,
                        AppLockType.pattern => AppIcons.patternFill,
                        AppLockType.custom => AppIcons.keyFill,
                      },
                      color: t.coral,
                    ),
                    title: 'lock.changeMethodOrPassword'.tr,
                    subtitle: 'lock.supportedTypesSummary'.tr,
                    trailing: _valueTrailing(context, lockTypeLabel(type)),
                    onTap: _changePassword,
                  ),
                  AppListItem(
                    leading: AppIconTile(
                      icon: AppIcons.biometricFill,
                      color: t.teal,
                    ),
                    title: 'lock.biometricToggleTitle'.trParams({
                      'method': bioMethod,
                    }),
                    subtitle: bioSubtitle,
                    trailing: AppSwitch(
                      key: const ValueKey('app-lock-biometric-switch'),
                      value: bioEnabled && bioAvail.canAuthenticate,
                      onChanged: bioAvail.canAuthenticate
                          ? _toggleBiometric
                          : null,
                    ),
                  ),
                ],
              ),
              AppGroup(
                title: 'lock.sectionBehavior'.tr,
                children: [
                  AppListItem(
                    leading: AppIconTile(
                      icon: AppIcons.timerFill,
                      color: t.sky,
                    ),
                    title: 'lock.autoLock'.tr,
                    trailing: _valueTrailing(
                      context,
                      _timeoutLabel(_ctrl.timeout.value),
                    ),
                    onTap: _showTimeoutSheet,
                  ),
                  if (type == AppLockType.pattern)
                    AppListItem(
                      leading: AppIconTile(
                        icon: AppIcons.patternFill,
                        color: t.magenta,
                      ),
                      title: 'lock.showPatternTrail'.tr,
                      subtitle: 'lock.showPatternTrailDesc'.tr,
                      trailing: AppSwitch(
                        key: const ValueKey('app-lock-pattern-trail-switch'),
                        value: _ctrl.showPatternTrail.value,
                        onChanged: _ctrl.setShowPatternTrail,
                      ),
                    ),
                  AppListItem(
                    leading: AppIconTile(
                      icon: AppIcons.lockCircleFill,
                      color: t.warning,
                    ),
                    title: 'lock.lockNow'.tr,
                    subtitle: 'lock.lockNowDesc'.tr,
                    onTap: _ctrl.lockNow,
                  ),
                ],
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.xl,
              ),
              child: AppSurface(
                color: t.recessed,
                bordered: false,
                radius: AppRadius.md,
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          AppIcons.shieldCheck,
                          size: 15,
                          color: t.mutedForeground,
                          preserveColor: true,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'lock.policyTitle'.tr,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: t.foreground,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'lock.policyBody'.tr,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: t.mutedForeground,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}
