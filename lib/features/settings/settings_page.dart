import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../routes.dart';
import '../../shell/shell_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/segmented.dart';
import '../../ui/select.dart';
import '../../ui/sheet.dart';
import '../../ui/surface.dart';
import '../../ui/style.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import 'terminal_scheme_sheet.dart';

/// 设置页（§5.8）：统一分组样式（ui 层自绘，非平台原生分组控件）。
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
            Text(
              'root@prod-web-01:~# 中文样例 sample',
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: s.terminalFontSize.value,
                color: context.tokens.foreground,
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
        // 横向留白由 AppGroup 的库默认 margin(16) 提供，页面不再叠加。
        // dock 净空：内容可滚到悬浮 dock 下方，resting 不遮。
        padding: EdgeInsets.only(
          bottom: AppSpacing.xxl + DockInsetScope.of(context),
        ),
        children: [
          AppGroup(
            title: 'settings.appearance'.tr,
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Obx(
                  () => AppSegmentedControl<ThemeMode>(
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
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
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
                  leading: const AppIcon(AppIcons.type),
                  title: 'settings.fontSize'.tr,
                  trailing: Text(
                    '${s.terminalFontSize.value.round()}pt',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  onTap: () => _fontSizeSheet(context, s),
                ),
              ),
              Obx(() {
                final scheme = TerminalSchemes.find(s.terminalScheme.value);
                return AppListItem(
                  leading: const AppIcon(AppIcons.palette),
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
                  leading: const AppIcon(AppIcons.bell),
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
                leading: const AppIcon(AppIcons.shieldCheck),
                title: 'settings.knownHosts'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => shell.push(Routes.knownHosts),
              ),
              AppListItem(
                leading: const AppIcon(AppIcons.key),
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
                leading: const AppIcon(AppIcons.archive),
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
                leading: const AppIcon(AppIcons.globe),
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
                leading: const AppIcon(AppIcons.hardDrive),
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
                leading: const AppIcon(AppIcons.info),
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
                  leading: const AppIcon(AppIcons.grid),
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
