import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../state/downloads_controller.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// 已下载文件管理（§5.8 存储组）：分享 / 删除 / 总占用。
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<DownloadsController>();
    final t = context.tokens;
    return AppPage(
      title: 'downloads.title'.tr,
      showBack: true,
      bordered: true,
      body: Obx(() {
        if (c.loading.value) {
          return const Center(child: AppSpinner());
        }
        if (c.files.isEmpty) {
          return AppEmpty(icon: AppIcons.download, title: 'downloads.empty'.tr);
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  AppIcon(
                    AppIcons.hardDrive,
                    size: AppIconSize.sm,
                    color: t.mutedForeground,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'downloads.total'.trParams({
                      'size': Fmt.bytes(c.totalSize.value),
                    }),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: t.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
            AppGroup(
              children: [
                for (final f in c.files)
                  AppListItem(
                    leading: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: t.skySoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: AppIcon(AppIcons.file, size: 15, color: t.sky),
                    ),
                    title: f.name,
                    subtitle:
                        '${Fmt.bytes(f.size)} · ${Fmt.relativeTime(f.modified)}',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          icon: AppIcons.share,
                          size: 34,
                          iconSize: AppIconSize.sm,
                          tooltip: 'transfers.share'.tr,
                          onPressed: () => c.share(f.path),
                        ),
                        AppIconButton(
                          icon: AppIcons.trash,
                          size: 34,
                          iconSize: AppIconSize.sm,
                          color: t.destructive,
                          tooltip: 'common.delete'.tr,
                          onPressed: () async {
                            await c.delete(f.path);
                            AppToast.success('downloads.deleted'.tr);
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      }),
    );
  }
}
