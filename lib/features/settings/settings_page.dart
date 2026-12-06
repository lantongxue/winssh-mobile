import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../routes.dart';
import '../../shell/shell_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/button.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/select.dart';
import '../../ui/sheet.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'terminal_scheme_sheet.dart';

/// 设置页（V2）：顶部桌面端 .wspbak 互通品牌横幅 + 语义色圆角图标分组列表。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  void _fontSizeSheet(BuildContext context, SettingsController s) {
    showAppSheet(
      context,
      title: 'settings.fontSize'.tr,
      child: Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.tokens.previewBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.tokens.keycapBorder),
              ),
              child: Text(
                'root@prod-web-01:~# 中文样例 sample',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: s.terminalFontSize.value,
                  color: context.tokens.terminalFg,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Slider(
              value: s.terminalFontSize.value,
              min: 10,
              max: 20,
              divisions: 10,
              label: '${s.terminalFontSize.value.round()}pt',
              onChanged: s.setTerminalFontSize,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SettingsController>();
    final shell = Get.find<ShellController>();
    final t = context.tokens;
    return AppPage(
      title: 'settings.title'.tr,
      large: true,
      body: ListView(
        // 横向留白由 AppGroup 自管；底部留足悬浮 dock 净空。
        padding: EdgeInsets.only(
          bottom: AppSpacing.xxl + DockInsetScope.of(context),
        ),
        children: [
          // V2 顶部桌面端数据互通品牌横幅
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: () => shell.push(Routes.backup),
                child: Ink(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        t.sky.withValues(alpha: 0.14),
                        t.primary.withValues(alpha: 0.11),
                        t.teal.withValues(alpha: 0.10),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: t.primary.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/app-icon.png',
                          width: 40,
                          height: 40,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'settings.syncHeroTitle'.tr,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'settings.syncHeroDesc'.tr,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: t.mutedForeground,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppButton(
                        label: 'settings.syncAction'.tr,
                        size: AppButtonSize.sm,
                        onPressed: () => shell.push(Routes.backup),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AppGroup(
            title: 'settings.appearance'.tr,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Obx(
                  () => SizedBox(
                    width: double.infinity,
                    child: AppSegmentedControl<ThemeMode>(
                      value: s.themeMode.value,
                      segments: [
                        AppSegment(
                          value: ThemeMode.system,
                          label: 'settings.followSystem'.tr,
                        ),
                        AppSegment(
                          value: ThemeMode.light,
                          label: 'settings.light'.tr,
                        ),
                        AppSegment(
                          value: ThemeMode.dark,
                          label: 'settings.dark'.tr,
                        ),
                      ],
                      onChanged: s.setThemeMode,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.lg,
                ),
                child: Obx(
                  () => AppSelect<VisualStyle>(
                    label: 'settings.visualStyle'.tr,
                    value: SettingsController.visualStyle.value,
                    options: [
                      AppSelectOption(
                        value: VisualStyle.classic,
                        label: 'settings.styleClassic'.tr,
                      ),
                      AppSelectOption(
                        value: VisualStyle.glass,
                        label: 'settings.styleGlass'.tr,
                      ),
                    ],
                    onChanged: s.setVisualStyle,
                  ),
                ),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.terminal'.tr,
            children: [
              Obx(
                () => AppListItem(
                  leading: _SettingIcon(icon: AppIcons.type, color: t.primary),
                  title: 'settings.fontSize'.tr,
                  trailing: Text(
                    '${s.terminalFontSize.value.round()}pt',
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 12.5,
                      color: t.mutedForeground,
                    ),
                  ),
                  onTap: () => _fontSizeSheet(context, s),
                ),
              ),
              Obx(() {
                final scheme = TerminalSchemes.find(s.terminalScheme.value);
                return AppListItem(
                  leading: _SettingIcon(
                    icon: AppIcons.palette,
                    color: t.teal,
                  ),
                  title: 'settings.scheme'.tr,
                  trailing: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      scheme?.name ?? 'scheme.defaultShort'.tr,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  onTap: () => showTerminalSchemeSheet(
                    context,
                    selected: s.terminalScheme.value,
                    followLabel: 'scheme.followDefault'.tr,
                    onSelected: s.setTerminalScheme,
                  ),
                );
              }),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Obx(
                  () => AppSelect<int>(
                    label: 'settings.scrollback'.tr,
                    value: s.scrollback.value,
                    options: const [
                      AppSelectOption(value: 500, label: '500'),
                      AppSelectOption(value: 1000, label: '1000'),
                      AppSelectOption(value: 5000, label: '5000'),
                    ],
                    onChanged: s.setScrollback,
                  ),
                ),
              ),
              Obx(
                () => AppListItem(
                  leading: _SettingIcon(icon: AppIcons.bell, color: t.warning),
                  title: 'settings.bellHaptics'.tr,
                  trailing: AppSwitch(
                    value: s.bellHaptics.value,
                    onChanged: s.setBellHaptics,
                  ),
                ),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.connection'.tr,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Obx(
                  () => AppSelect<int>(
                    label: 'settings.keepalive'.tr,
                    value: s.keepaliveSecs.value,
                    options: [
                      AppSelectOption(
                        value: 0,
                        label: 'settings.keepaliveOff'.tr,
                      ),
                      const AppSelectOption(value: 15, label: '15s'),
                      const AppSelectOption(value: 30, label: '30s'),
                      const AppSelectOption(value: 60, label: '60s'),
                    ],
                    onChanged: s.setKeepaliveSecs,
                  ),
                ),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.security'.tr,
            children: [
              AppListItem(
                leading: _SettingIcon(
                  icon: AppIcons.shieldCheck,
                  color: t.success,
                ),
                title: 'settings.knownHosts'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.knownHosts),
              ),
              AppListItem(
                leading: _SettingIcon(icon: AppIcons.key, color: t.coral),
                title: 'settings.keys'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.keys),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.backup'.tr,
            children: [
              AppListItem(
                leading: _SettingIcon(
                  icon: AppIcons.archive,
                  color: t.primary,
                ),
                title: 'settings.backupManage'.tr,
                subtitle: 'settings.backupDesc'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.backup),
              ),
              AppListItem(
                leading: _SettingIcon(icon: AppIcons.globe, color: t.sky),
                title: 'settings.backupSync'.tr,
                subtitle: 'settings.backupSyncDesc'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.backupSync),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.storage'.tr,
            children: [
              AppListItem(
                leading: _SettingIcon(
                  icon: AppIcons.hardDrive,
                  color: t.mutedForeground,
                ),
                title: 'settings.downloads'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.downloads),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.about'.tr,
            children: [
              AppListItem(
                leading: _SettingIcon(
                  icon: AppIcons.info,
                  color: t.mutedForeground,
                ),
                title: 'settings.aboutWinSSH'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.about),
              ),
              if (kDebugMode)
                AppListItem(
                  leading: _SettingIcon(icon: AppIcons.grid, color: t.magenta),
                  title: 'ui Gallery',
                  subtitle: 'debug',
                  trailing: AppIcon(
                    AppIcons.chevronRight,
                    size: AppIconSize.sm,
                    color: t.mutedForeground,
                  ),
                  onTap: () => shell.push(Routes.gallery),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// V2 设置行语义色圆角图标徽标（28×28）。
class _SettingIcon extends StatelessWidget {
  const _SettingIcon({required this.icon, required this.color});

  final String icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: AppIcon(icon, size: 15, color: color),
    );
  }
}
