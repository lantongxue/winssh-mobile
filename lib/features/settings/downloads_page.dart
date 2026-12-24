import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';

import '../../engine/file_store_base.dart';
import '../../state/downloads_controller.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import '../../utils/share.dart';

/// 已下载文件管理（§5.8 存储组）：展示下载目录路径、支持打开目录（桌面）/ 分享 / 复制路径 / 单删确认 / 批量删除。
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  @override
  void initState() {
    super.initState();
    Get.find<DownloadsController>().load();
  }

  @override
  void dispose() {
    if (Get.isRegistered<DownloadsController>()) {
      Get.find<DownloadsController>().exitSelect();
    }
    super.dispose();
  }

  Future<void> _confirmDeleteSingle(StoredFile f) async {
    final c = Get.find<DownloadsController>();
    final ok = await showAppConfirm(
      context,
      title: 'downloads.deleteTitle'.tr,
      message: 'downloads.deleteMessage'.trParams({'name': f.name}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    await c.delete(f.path);
    AppToast.success('downloads.deleted'.tr);
  }

  Future<void> _confirmBatchDelete() async {
    final c = Get.find<DownloadsController>();
    final targets = c.selectedFiles;
    if (targets.isEmpty) return;
    final total = c.selectedTotalSize;
    final ok = await showAppConfirm(
      context,
      title: 'downloads.batchDeleteTitle'.tr,
      message: 'downloads.batchDeleteMessage'.trParams({
        'count': '${targets.length}',
        'size': Fmt.bytes(total),
      }),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    final count = await c.deleteMany(targets.map((f) => f.path));
    c.exitSelect();
    if (count > 0) {
      AppToast.success('downloads.batchDeleted'.trParams({'count': '$count'}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<DownloadsController>();
    final t = context.tokens;

    return Obx(() {
      final selecting = c.selecting.value;
      final selCount = c.selectedFiles.length;
      final hasFiles = c.files.isNotEmpty;
      final allSelected = c.allSelected;

      return PopScope(
        canPop: !selecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && selecting) {
            c.exitSelect();
          }
        },
        child: AppPage(
          title: selecting
              ? 'transfers.selectedCount'.trParams({'count': '$selCount'})
              : 'downloads.title'.tr,
          centerTitle: selecting,
          showBack: !selecting,
          bordered: true,
          leadingWidth: selecting ? 72 : null,
          leading: selecting
              ? Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: TextButton(
                    onPressed: c.exitSelect,
                    style: TextButton.styleFrom(
                      foregroundColor: t.mutedForeground,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 34),
                    ),
                    child: Text(
                      'common.cancel'.tr,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                )
              : null,
          actions: selecting
              ? [
                  Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: TextButton(
                      onPressed: c.toggleSelectAll,
                      style: TextButton.styleFrom(
                        foregroundColor: t.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 34),
                      ),
                      child: Text(
                        allSelected
                            ? 'transfers.deselectAll'.tr
                            : 'transfers.selectAll'.tr,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ]
              : [
                  if (hasFiles) ...[
                    Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: AppButton(
                        label: 'transfers.select'.tr,
                        variant: AppButtonVariant.ghost,
                        size: AppButtonSize.sm,
                        onPressed: () => c.enterSelect(),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                ],
          body: Stack(
            children: [
              _buildBody(context, c, t, selecting),
              if (selecting)
                Positioned(
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  bottom: AppSpacing.md,
                  child: _DownloadsBatchBar(onDelete: _confirmBatchDelete),
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildBody(
    BuildContext context,
    DownloadsController c,
    AppTokens t,
    bool selecting,
  ) {
    if (c.loading.value) {
      return const Center(child: AppSpinner());
    }
    final dir = c.downloadsDir.value;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        0,
        AppSpacing.md,
        0,
        selecting ? 92 : AppSpacing.xl,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AppSolidScope(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: t.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppIcon(
                        AppIcons.hardDrive,
                        size: AppIconSize.sm,
                        color: t.mutedForeground,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          'downloads.total'.trParams({
                            'size': Fmt.bytes(c.totalSize.value),
                          }),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: t.foreground,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      if (dir.isNotEmpty)
                        supportsRevealInFolder
                            ? AppButton(
                                label: 'transfers.openFolder'.tr,
                                icon: AppIcons.folderOpen,
                                variant: AppButtonVariant.secondary,
                                size: AppButtonSize.sm,
                                onPressed: c.openDownloadsFolder,
                              )
                            : AppButton(
                                label: 'transfers.copyPath'.tr,
                                icon: AppIcons.copy,
                                variant: AppButtonVariant.secondary,
                                size: AppButtonSize.sm,
                                onPressed: () => c.copyPath(dir),
                              ),
                    ],
                  ),
                  if (dir.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Material(
                      color: t.recessed,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        side: BorderSide(color: t.cardBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => c.copyPath(dir),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Row(
                            children: [
                              AppIcon(
                                AppIcons.folder,
                                size: 13,
                                color: t.mutedForeground,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${'downloads.location'.tr}:',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: t.mutedForeground,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  dir,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11,
                                    color: t.foreground,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              AppIcon(
                                AppIcons.copy,
                                size: 13,
                                color: t.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (c.files.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: AppEmpty(
              icon: AppIcons.download,
              title: 'downloads.empty'.tr,
            ),
          )
        else
          AppGroup(
            children: [
              for (final f in c.files)
                AppListItem(
                  selected: selecting && c.selected.contains(f.path),
                  leading: selecting
                      ? AppCheckbox(
                          value: c.selected.contains(f.path),
                          onChanged: (_) => c.toggleSelect(f.path),
                        )
                      : Container(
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
                  subtitleWidget: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${Fmt.bytes(f.size)} · ${Fmt.relativeTime(f.modified)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFontSize.secondary,
                          color: t.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        f.path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          color: t.mutedForeground.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                  onTap: selecting
                      ? () => c.toggleSelect(f.path)
                      : () => c.copyPath(f.path),
                  onLongPress: selecting ? null : () => c.enterSelect(f.path),
                  trailing: selecting
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (supportsRevealInFolder)
                              AppIconButton(
                                icon: AppIcons.folderOpen,
                                size: 34,
                                iconSize: AppIconSize.sm,
                                tooltip: 'transfers.openFolder'.tr,
                                onPressed: () => c.reveal(f.path),
                              ),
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
                              onPressed: () => _confirmDeleteSingle(f),
                            ),
                          ],
                        ),
                ),
            ],
          ),
      ],
    );
  }
}

class _DownloadsBatchBar extends StatelessWidget {
  const _DownloadsBatchBar({required this.onDelete});

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = Get.find<DownloadsController>();

    return Obx(() {
      final count = c.selectedFiles.length;
      final totalBytes = c.selectedTotalSize;

      final row = Row(
        children: [
          Expanded(
            child: Text(
              'downloads.total'.trParams({'size': Fmt.bytes(totalBytes)}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 12,
                color: t.mutedForeground,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppButton(
            label: 'common.delete'.tr,
            icon: AppIcons.trash,
            variant: AppButtonVariant.danger,
            size: AppButtonSize.sm,
            disabled: count == 0,
            onPressed: onDelete,
          ),
        ],
      );

      if (AppStyle.isForui(context)) {
        return Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: t.menuSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.border),
            boxShadow: t.menuShadow,
          ),
          child: row,
        );
      }

      if (AppStyle.isMiuix(context)) {
        return MiuixFloatingToolbar(
          cornerRadius: 20,
          outSidePadding: EdgeInsets.zero,
          child: SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: row,
            ),
          ),
        );
      }

      if (AppStyle.isClassic(context)) {
        return Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: t.menuSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.borderStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: t.isDark ? 0.42 : 0.14),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              border: Border(top: BorderSide(color: t.topGlow)),
            ),
            child: row,
          ),
        );
      }

      return Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: t.menuSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.borderStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: t.isDark ? 0.42 : 0.14),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            border: Border(top: BorderSide(color: t.topGlow)),
          ),
          child: row,
        ),
      );
    });
  }
}
