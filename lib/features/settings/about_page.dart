import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 关于页（§5.8）：品牌位（克制的品牌时刻）+ 版本 + 许可 + 反馈。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const String version = '1.0.0';
  static const String feedbackUrl = 'https://winssh.net/feedback';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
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
                Text(
                  '${'about.version'.tr} $version',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: t.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          AppGroup(
            children: [
              AppListItem(
                leading: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: t.primaryContainer,
                    borderRadius: BorderRadius.circular(7.5),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(AppIcons.fileText, size: 14, color: t.primary),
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
                  applicationVersion: version,
                  applicationLegalese: '© 2026 WinSSH',
                ),
              ),
              AppListItem(
                leading: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: t.skySoft,
                    borderRadius: BorderRadius.circular(7.5),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(AppIcons.externalLink, size: 14, color: t.sky),
                ),
                title: 'about.feedback'.tr,
                subtitle: feedbackUrl,
                onTap: () {
                  Clipboard.setData(const ClipboardData(text: feedbackUrl));
                  AppToast.success('about.feedbackCopied'.tr);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
