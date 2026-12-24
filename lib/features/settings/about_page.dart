import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

import '../../state/update_controller.dart';
import '../../ui/badge.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../updater/platform_bridge.dart';
import '../../updater/update_models.dart';
import 'update_sheet.dart';

/// 关于页（§5.8）：品牌位（克制的品牌时刻）+ 软件更新 + 许可 + 反馈。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const String feedbackUrl =
      'https://github.com/lantongxue/winssh-mobile/issues';
  static const String sourceUrl = 'https://github.com/lantongxue/winssh-mobile';
  static const String websiteUrl = 'https://winssh.net';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final updater = Get.isRegistered<UpdateController>()
        ? Get.find<UpdateController>()
        : null;

    return AppPage(
      title: 'about.title'.tr,
      showBack: true,
      bordered: true,
      body: ListView(
        // 横向留白由 AppGroup 的库默认 margin(16) 提供。
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        children: [
          const SizedBox(height: AppSpacing.xl),
          Center(
            child: Column(
              children: [
                SvgPicture.asset('assets/logo.svg', width: 92, height: 92),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'WinSSH',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (updater != null)
                  Obx(
                    () => Text(
                      '${'about.version'.tr} v${updater.currentVersion}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: t.mutedForeground,
                        fontFamily: 'JetBrains Mono',
                      ),
                    ),
                  )
                else
                  Text(
                    '${'about.version'.tr} v${MethodChannelUpdatePlatformBridge.fallbackVersion}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: t.mutedForeground,
                      fontFamily: 'JetBrains Mono',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          if (updater != null) ...[
            AppGroup(
              title: 'settings.update'.tr,
              children: [
                Obx(
                  () => AppListItem(
                    leading: _AboutIcon(
                      icon: AppIcons.refresh,
                      bg: t.primaryContainer,
                      color: t.primary,
                    ),
                    title: 'settings.autoCheckUpdates'.tr,
                    trailing: AppSwitch(
                      value: updater.autoCheckUpdates.value,
                      onChanged: (v) =>
                          unawaited(updater.setAutoCheckUpdates(v)),
                    ),
                  ),
                ),
                Obx(() {
                  final checking = updater.checking.value;
                  final update = updater.availableUpdate.value;
                  final dl = updater.downloadState.value;
                  final subtitle = _updateRowSubtitle(
                    checking: checking,
                    update: update,
                    dl: dl,
                  );

                  return AppListItem(
                    leading: _AboutIcon(
                      icon: AppIcons.download,
                      bg: t.skySoft,
                      color: t.sky,
                    ),
                    title: 'settings.checkUpdates'.tr,
                    subtitle: subtitle,
                    trailing: _updateRowTrailing(
                      t: t,
                      checking: checking,
                      update: update,
                      dl: dl,
                    ),
                    onTap: checking
                        ? null
                        : () {
                            if (update != null &&
                                (dl.isBusy || dl.phase == UpdatePhase.ready)) {
                              unawaited(showUpdateSheet(context, update));
                            } else {
                              unawaited(updater.checkNow(context: context));
                            }
                          },
                  );
                }),
              ],
            ),
          ],
          AppGroup(
            children: [
              AppListItem(
                leading: _AboutIcon(
                  icon: AppIcons.fileText,
                  bg: t.primaryContainer,
                  color: t.primary,
                ),
                title: 'about.licenses'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'WinSSH',
                  applicationVersion:
                      updater?.currentVersion ??
                      MethodChannelUpdatePlatformBridge.fallbackVersion,
                  applicationLegalese: '© 2026 WinSSH',
                ),
              ),
              AppListItem(
                leading: _AboutIcon(
                  icon: AppIcons.externalLink,
                  bg: t.skySoft,
                  color: t.sky,
                ),
                title: 'about.feedback'.tr,
                subtitle: feedbackUrl,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => unawaited(_openFeedback(updater)),
                onLongPress: () {
                  Clipboard.setData(const ClipboardData(text: feedbackUrl));
                  AppToast.success('about.feedbackCopied'.tr);
                },
              ),
              AppListItem(
                leading: _AboutIcon(
                  icon: AppIcons.link,
                  bg: t.skySoft,
                  color: t.sky,
                ),
                title: 'about.source'.tr,
                subtitle: sourceUrl,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => unawaited(_openLink(sourceUrl, updater)),
                onLongPress: () => _copyLink(sourceUrl),
              ),
              AppListItem(
                leading: _AboutIcon(
                  icon: AppIcons.globe,
                  bg: t.tealSoft,
                  color: t.teal,
                ),
                title: 'about.website'.tr,
                subtitle: websiteUrl,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => unawaited(_openLink(websiteUrl, updater)),
                onLongPress: () => _copyLink(websiteUrl),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openFeedback(UpdateController? updater) async {
    await _openLink(feedbackUrl, updater, copiedKey: 'about.feedbackCopied');
  }

  Future<void> _openLink(
    String url,
    UpdateController? updater, {
    String copiedKey = 'about.linkCopied',
  }) async {
    final opened =
        await (updater?.platformBridge ??
                const MethodChannelUpdatePlatformBridge())
            .openUrl(url);
    if (!opened) {
      await Clipboard.setData(ClipboardData(text: url));
      AppToast.success(copiedKey.tr);
    }
  }

  void _copyLink(String url) {
    Clipboard.setData(ClipboardData(text: url));
    AppToast.success('about.linkCopied'.tr);
  }

  String? _updateRowSubtitle({
    required bool checking,
    required AvailableUpdate? update,
    required UpdateDownloadState dl,
  }) {
    if (checking) return 'update.checking'.tr;
    if (dl.phase == UpdatePhase.downloading) {
      final pct = dl.fraction != null ? '${(dl.fraction! * 100).round()}%' : '';
      return pct.isEmpty
          ? 'update.downloadingShort'.tr
          : 'update.downloadingPercent'.trParams({'percent': pct});
    }
    if (dl.phase == UpdatePhase.verifying) return 'update.verifying'.tr;
    if (dl.phase == UpdatePhase.ready && update != null) {
      return 'update.readyShort'.trParams({'version': update.version});
    }
    if (update != null) {
      return 'update.available'.trParams({'version': update.version});
    }
    return null;
  }

  Widget _updateRowTrailing({
    required AppTokens t,
    required bool checking,
    required AvailableUpdate? update,
    required UpdateDownloadState dl,
  }) {
    if (checking || dl.isBusy) {
      return AppSpinner(size: 16, color: t.primary);
    }
    if (update != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppBadge(
            label: 'v${update.version}',
            tone: dl.phase == UpdatePhase.ready
                ? AppBadgeTone.success
                : AppBadgeTone.primary,
            monospace: true,
          ),
          const SizedBox(width: 4),
          AppIcon(
            AppIcons.chevronRight,
            size: AppIconSize.sm,
            color: t.mutedForeground,
          ),
        ],
      );
    }
    return AppIcon(
      AppIcons.chevronRight,
      size: AppIconSize.sm,
      color: t.mutedForeground,
    );
  }
}

class _AboutIcon extends StatelessWidget {
  const _AboutIcon({required this.icon, required this.bg, required this.color});

  final String icon;
  final Color bg;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7.5),
      ),
      alignment: Alignment.center,
      child: AppIcon(icon, size: 14, color: color),
    );
  }
}
