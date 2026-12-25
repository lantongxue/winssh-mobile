import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import '../../routes.dart';
import '../../shell/shell_controller.dart';
import '../../state/app_lock_controller.dart';
import '../../state/downloads_controller.dart';
import '../../state/settings_controller.dart';
import '../../state/update_controller.dart';
import '../lock/app_lock_verify_view.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icon_tile.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/sheet.dart';
import '../../ui/slider.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/terminal_schemes.dart';
import '../../ui/theme.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'terminal_scheme_sheet.dart';

/// 设置页（V2 §5.2）：顶部桌面端 .wspbak 互通矢量品牌横幅 + 统一紧凑语义图标分组列表。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  String _themeLabel(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'settings.followSystem'.tr,
    ThemeMode.light => 'settings.light'.tr,
    ThemeMode.dark => 'settings.dark'.tr,
  };

  String _styleLabel(VisualStyle style) => switch (style) {
    VisualStyle.classic => 'settings.styleClassic'.tr,
    VisualStyle.miuix => 'settings.styleMiuix'.tr,
    VisualStyle.forui => 'settings.styleForui'.tr,
  };

  String _keepaliveLabel(int secs) =>
      secs <= 0 ? 'settings.keepaliveOff'.tr : '${secs}s';

  void _showOptionSheet<T>(
    BuildContext context, {
    required String title,
    required String icon,
    required Color iconColor,
    required T value,
    required List<(T value, String label, String? subtitle)> options,
    required ValueChanged<T> onSelected,
  }) {
    final t = context.tokens;
    showAppSheet<void>(
      context,
      title: title,
      leading: AppIconTile(icon: icon, color: iconColor),
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              AppListItem(
                title: opt.$2,
                subtitle: opt.$3,
                selected: opt.$1 == value,
                trailing: opt.$1 == value
                    ? AppIcon(
                        AppIcons.check,
                        size: 16,
                        color: t.primary,
                        preserveColor: true,
                      )
                    : null,
                onTap: () {
                  onSelected(opt.$1);
                  Navigator.of(sheetCtx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  void _fontSizeSheet(BuildContext context, SettingsController s) {
    final t = context.tokens;
    showAppSheet(
      context,
      title: 'settings.fontSize'.tr,
      leading: AppIconTile(icon: AppIcons.type, color: t.primary),
      child: Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.previewBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.keycapBorder),
              ),
              child: Text(
                'root@prod-web-01:~# 中文样例 sample',
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: s.terminalFontSize.value,
                  color: t.terminalFg,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Text(
                  '10',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppSlider(
                    value: s.terminalFontSize.value,
                    min: 10,
                    max: 20,
                    divisions: 10,
                    label: '${s.terminalFontSize.value.round()}pt',
                    onChanged: s.setTerminalFontSize,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '20',
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    color: t.mutedForeground,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _valueTrailing(
    BuildContext context,
    String text, {
    bool monospace = false,
  }) {
    final t = context.tokens;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 132),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: monospace ? 'JetBrains Mono' : null,
              fontSize: monospace ? 12.5 : 13,
              color: t.mutedForeground,
            ),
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

  Widget _chevron(AppTokens t) => AppIcon(
    AppIcons.chevronRight,
    size: AppIconSize.sm,
    color: t.mutedForeground.withValues(alpha: 0.6),
  );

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
          // V2 §5.2 顶部桌面端数据互通矢量品牌横幅；HyperOS 用 MiuixCard，Forui 用 FCard。
          if (AppStyle.isForui(context))
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                4,
                AppSpacing.lg,
                6,
              ),
              child: ForuiThemeBridge(
                child: Builder(
                  builder: (fCtx) {
                    final fTheme = FTheme.of(fCtx);
                    final fc = fTheme.colors;
                    return FTappable(
                      onPress: () => shell.push(Routes.backupSync),
                      child: FCard(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: fc.secondary,
                                  borderRadius: fTheme.style.borderRadius.sm,
                                  border: Border.all(color: fc.border),
                                ),
                                child: SvgPicture.asset('assets/logo.svg'),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'settings.syncHeroTitle'.tr,
                                      style: fTheme.typography.body.sm.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: fc.foreground,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'settings.syncHeroDesc'.tr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: fTheme.typography.body.xs.copyWith(
                                        color: fc.mutedForeground,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              AppButton(
                                label: 'settings.syncAction'.tr,
                                size: AppButtonSize.sm,
                                onPressed: () => shell.push(Routes.backupSync),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            )
          else if (AppStyle.isMiuix(context))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: MiuixCard(
                insideMargin: const EdgeInsets.all(14),
                onPressed: () => shell.push(Routes.backupSync),
                feedbackType: MiuixPressFeedbackType.sink,
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      padding: const EdgeInsets.all(4),
                      decoration: ShapeDecoration(
                        color: MiuixTheme.of(context).colors.tertiaryContainer,
                        shape: const MiuixSquircleBorder(cornerRadius: 11),
                      ),
                      child: SvgPicture.asset('assets/logo.svg'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MiuixText(
                            'settings.syncHeroTitle'.tr,
                            style: MiuixTheme.of(context).textStyles.headline2,
                            fontWeight: FontWeight.w500,
                          ),
                          const SizedBox(height: 2),
                          MiuixText(
                            'settings.syncHeroDesc'.tr,
                            style: MiuixTheme.of(context).textStyles.body2,
                            color: MiuixTheme.of(context)
                                .colors
                                .onSurfaceVariantSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AppButton(
                      label: 'settings.syncAction'.tr,
                      size: AppButtonSize.sm,
                      onPressed: () => shell.push(Routes.backupSync),
                    ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                2,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: AppSolidScope(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    onTap: () => shell.push(Routes.backupSync),
                    child: Ink(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            t.sky.withValues(alpha: t.isDark ? 0.14 : 0.12),
                            t.primary.withValues(alpha: t.isDark ? 0.12 : 0.10),
                            t.teal.withValues(alpha: t.isDark ? 0.10 : 0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(
                          color: t.primary.withValues(alpha: 0.28),
                        ),
                        boxShadow: t.cardShadow,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: t.card.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: t.cardBorder),
                            ),
                            child: SvgPicture.asset('assets/logo.svg'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'settings.syncHeroTitle'.tr,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'settings.syncHeroDesc'.tr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                            onPressed: () => shell.push(Routes.backupSync),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          AppGroup(
            title: 'settings.appearance'.tr,
            children: [
              Obx(
                () => AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.moonFill,
                    color: t.primary,
                  ),
                  title: 'settings.appearance'.tr,
                  trailing: _valueTrailing(
                    context,
                    _themeLabel(s.themeMode.value),
                  ),
                  onTap: () => _showOptionSheet<ThemeMode>(
                    context,
                    title: 'settings.appearance'.tr,
                    icon: AppIcons.moonFill,
                    iconColor: t.primary,
                    value: s.themeMode.value,
                    options: [
                      (ThemeMode.system, 'settings.followSystem'.tr, null),
                      (ThemeMode.light, 'settings.light'.tr, null),
                      (ThemeMode.dark, 'settings.dark'.tr, null),
                    ],
                    onSelected: s.setThemeMode,
                  ),
                ),
              ),
              Obx(
                () => AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.layersFill,
                    color: t.sky,
                  ),
                  title: 'settings.visualStyle'.tr,
                  trailing: _valueTrailing(
                    context,
                    _styleLabel(SettingsController.visualStyle.value),
                  ),
                  onTap: () => _showOptionSheet<VisualStyle>(
                    context,
                    title: 'settings.visualStyle'.tr,
                    icon: AppIcons.layersFill,
                    iconColor: t.sky,
                    value: SettingsController.visualStyle.value,
                    options: [
                      (VisualStyle.miuix, 'settings.styleMiuix'.tr, null),
                      (VisualStyle.forui, 'settings.styleForui'.tr, null),
                      (VisualStyle.classic, 'settings.styleClassic'.tr, null),
                    ],
                    onSelected: s.setVisualStyle,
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
                  leading: AppIconTile(icon: AppIcons.type, color: t.primary),
                  title: 'settings.fontSize'.tr,
                  trailing: _valueTrailing(
                    context,
                    '${s.terminalFontSize.value.round()}pt',
                    monospace: true,
                  ),
                  onTap: () => _fontSizeSheet(context, s),
                ),
              ),
              Obx(() {
                final scheme = TerminalSchemes.find(s.terminalScheme.value);
                return AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.paletteFill,
                    color: t.teal,
                  ),
                  title: 'settings.scheme'.tr,
                  trailing: _valueTrailing(
                    context,
                    scheme?.name ?? 'scheme.defaultShort'.tr,
                  ),
                  onTap: () => showTerminalSchemeSheet(
                    context,
                    selected: s.terminalScheme.value,
                    followLabel: 'scheme.followDefault'.tr,
                    onSelected: s.setTerminalScheme,
                  ),
                );
              }),
              Obx(
                () => AppListItem(
                  leading: AppIconTile(icon: AppIcons.history, color: t.sky),
                  title: 'settings.scrollback'.tr,
                  trailing: _valueTrailing(
                    context,
                    '${s.scrollback.value}',
                    monospace: true,
                  ),
                  onTap: () => _showOptionSheet<int>(
                    context,
                    title: 'settings.scrollback'.tr,
                    icon: AppIcons.history,
                    iconColor: t.sky,
                    value: s.scrollback.value,
                    options: const [
                      (500, '500', null),
                      (1000, '1000', null),
                      (5000, '5000', null),
                    ],
                    onSelected: s.setScrollback,
                  ),
                ),
              ),
              Obx(
                () => AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.bellFill,
                    color: t.warning,
                  ),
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
              Obx(
                () => AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.keepaliveFill,
                    color: t.teal,
                  ),
                  title: 'settings.keepalive'.tr,
                  trailing: _valueTrailing(
                    context,
                    _keepaliveLabel(s.keepaliveSecs.value),
                    monospace: s.keepaliveSecs.value > 0,
                  ),
                  onTap: () => _showOptionSheet<int>(
                    context,
                    title: 'settings.keepalive'.tr,
                    icon: AppIcons.keepaliveFill,
                    iconColor: t.teal,
                    value: s.keepaliveSecs.value,
                    options: [
                      (0, 'settings.keepaliveOff'.tr, null),
                      (15, '15s', null),
                      (30, '30s', null),
                      (60, '60s', null),
                    ],
                    onSelected: s.setKeepaliveSecs,
                  ),
                ),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.security'.tr,
            children: [
              if (Get.isRegistered<AppLockController>())
                Obx(() {
                  final lock = Get.find<AppLockController>();
                  final statusText = lock.enabled.value
                      ? lockTypeLabel(lock.lockType.value)
                      : 'settings.appLockOff'.tr;
                  return AppListItem(
                    leading: AppIconTile(
                      icon: AppIcons.lockFill,
                      color: t.primary,
                    ),
                    title: 'settings.appLock'.tr,
                    trailing: _valueTrailing(context, statusText),
                    onTap: () => shell.push(Routes.appLock),
                  );
                })
              else
                AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.lockFill,
                    color: t.primary,
                  ),
                  title: 'settings.appLock'.tr,
                  trailing: _chevron(t),
                  onTap: () => shell.push(Routes.appLock),
                ),
              AppListItem(
                leading: AppIconTile(
                  icon: AppIcons.shieldCheckFill,
                  color: t.success,
                ),
                title: 'settings.knownHosts'.tr,
                trailing: _chevron(t),
                onTap: () => shell.push(Routes.knownHosts),
              ),
              AppListItem(
                leading: AppIconTile(icon: AppIcons.keyFill, color: t.coral),
                title: 'settings.keys'.tr,
                trailing: _chevron(t),
                onTap: () => shell.push(Routes.keys),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.backup'.tr,
            children: [
              AppListItem(
                leading: AppIconTile(icon: AppIcons.cloudFill, color: t.sky),
                title: 'settings.backupSync'.tr,
                subtitle: 'settings.backupSyncDesc'.tr,
                trailing: _chevron(t),
                onTap: () => shell.push(Routes.backupSync),
              ),
            ],
          ),
          AppGroup(
            title: 'settings.storage'.tr,
            children: [
              if (Get.isRegistered<DownloadsController>())
                Obx(() {
                  final total = Get.find<DownloadsController>().totalSize.value;
                  return AppListItem(
                    leading: const AppIconTile(
                      icon: AppIcons.hardDriveFill,
                      neutral: true,
                    ),
                    title: 'settings.downloads'.tr,
                    trailing: total > 0
                        ? _valueTrailing(
                            context,
                            Fmt.bytes(total),
                            monospace: true,
                          )
                        : _chevron(t),
                    onTap: () => shell.push(Routes.downloads),
                  );
                })
              else
                AppListItem(
                  leading: const AppIconTile(
                    icon: AppIcons.hardDriveFill,
                    neutral: true,
                  ),
                  title: 'settings.downloads'.tr,
                  trailing: _chevron(t),
                  onTap: () => shell.push(Routes.downloads),
                ),
            ],
          ),
          AppGroup(
            title: 'settings.about'.tr,
            children: [
              if (Get.isRegistered<UpdateController>())
                Obx(() {
                  final updater = Get.find<UpdateController>();
                  final update = updater.availableUpdate.value;
                  final showBadge =
                      updater.hasUnacknowledgedUpdate && update != null;
                  return AppListItem(
                    leading: const AppIconTile(
                      icon: AppIcons.infoFill,
                      neutral: true,
                    ),
                    title: 'settings.aboutWinSSH'.tr,
                    trailing: showBadge
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppBadge(
                                label: 'v${update.version}',
                                tone: AppBadgeTone.primary,
                                monospace: true,
                              ),
                              const SizedBox(width: 4),
                              _chevron(t),
                            ],
                          )
                        : _chevron(t),
                    onTap: () => shell.push(Routes.about),
                  );
                })
              else
                AppListItem(
                  leading: const AppIconTile(
                    icon: AppIcons.infoFill,
                    neutral: true,
                  ),
                  title: 'settings.aboutWinSSH'.tr,
                  trailing: _chevron(t),
                  onTap: () => shell.push(Routes.about),
                ),
              if (kDebugMode)
                AppListItem(
                  leading: AppIconTile(
                    icon: AppIcons.gridFill,
                    color: t.magenta,
                  ),
                  title: 'ui Gallery',
                  subtitle: 'debug',
                  trailing: _chevron(t),
                  onTap: () => shell.push(Routes.gallery),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
