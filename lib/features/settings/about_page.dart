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
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const SizedBox(height: AppSpacing.xl),
          Center(
            child: Column(
              children: [
                SvgPicture.asset('assets/logo.svg', width: 96, height: 96),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'WinSSH Pro',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${'about.version'.tr} $version',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          AppGroup(
            children: [
              AppListItem(
                height: 52,
                leading: const AppIcon(AppIcons.fileText),
                title: 'about.licenses'.tr,
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'WinSSH Pro',
                  applicationVersion: version,
                  applicationLegalese: '© 2026 WinSSH',
                ),
              ),
              AppListItem(
                height: 52,
                leading: const AppIcon(AppIcons.externalLink),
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
