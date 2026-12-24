import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../routes.dart';
import '../../shell/shell_controller.dart';
import '../../state/downloads_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/toggle.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import '../../utils/share.dart';

/// 传输页（V2）：
/// - 按状态独立分组（进行中 / 失败 / 已完成 / 已取消），不把成功记录混在「异常」标题下；
/// - 已完成下载卡片清晰展示本地保存路径（点击一键复制），并提供打开目录（桌面）或分享/保存（移动）；
/// - 删除单条、批量删除及清空已结束记录时，均弹出确认框并在包含已下载文件时提供「同时删除本地文件」选项。
class TransfersPage extends StatefulWidget {
  const TransfersPage({super.key});

  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> {
  @override
  void dispose() {
    if (Get.isRegistered<TransfersController>()) {
      Get.find<TransfersController>().exitSelect();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TransfersController>();
    final t = context.tokens;
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;

    return Obx(() {
      final selecting = c.selecting.value;
      final selCount = c.selectedTasks.length;
      final hasDeletable = c.deletableTasks.isNotEmpty;
      final allSelected = c.allDeletableSelected;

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
              : 'transfers.title'.tr,
          subtitle: selecting ? null : 'transfers.subtitle'.tr,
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
                  if (hasDeletable) ...[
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
                    const SizedBox(width: 2),
                  ],
                  if (Get.isRegistered<ShellController>()) ...[
                    Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: wide
                          ? AppButton(
                              label: 'transfers.downloads'.tr,
                              icon: AppIcons.folderOpen,
                              variant: AppButtonVariant.ghost,
                              size: AppButtonSize.sm,
                              onPressed: () => Get.find<ShellController>().push(
                                Routes.downloads,
                              ),
                            )
                          : AppIconButton(
                              icon: AppIcons.folderOpen,
                              size: 34,
                              iconSize: AppIconSize.sm,
                              tooltip: 'transfers.downloads'.tr,
                              onPressed: () => Get.find<ShellController>().push(
                                Routes.downloads,
                              ),
                            ),
                    ),
                    const SizedBox(width: 2),
                  ],
                  Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: AppButton(
                      label: 'transfers.clear'.tr,
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.sm,
                      disabled: !hasDeletable,
                      onPressed: () => _clearAllFinished(context, c),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
          body: Stack(
            children: [
              _TransfersBody(selecting: selecting),
              if (selecting)
                Positioned(
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  bottom: AppSpacing.md,
                  child: _TransfersBatchBar(
                    onDelete: () => _deleteSelected(context, c),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}

class _TransfersBody extends StatelessWidget {
  const _TransfersBody({required this.selecting});

  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final c = Get.find<TransfersController>();
    final t = context.tokens;

    return Obx(() {
      if (c.tasks.isEmpty) {
        return AppEmpty(
          icon: AppIcons.arrowUpDown,
          title: 'transfers.emptyTitle'.tr,
          message: 'transfers.emptyMessage'.tr,
        );
      }
      final sorted = c.sorted;
      final active = sorted
          .where(
            (p) =>
                p.state == TransferState.running ||
                p.state == TransferState.queued,
          )
          .toList();
      final failed = sorted
          .where((p) => p.state == TransferState.failed)
          .toList();
      final completed = sorted
          .where((p) => p.state == TransferState.done)
          .toList();
      final cancelled = sorted
          .where((p) => p.state == TransferState.cancelled)
          .toList();

      final items = <Object>[
        if (active.isNotEmpty) ...[
          _SectionHeader(
            '${'transfers.inProgress'.tr} · ${active.length}',
            color: t.primary,
          ),
          ...active,
        ],
        if (failed.isNotEmpty) ...[
          _SectionHeader(
            '${'transfers.failedSection'.tr} · ${failed.length}',
            color: t.destructive,
          ),
          ...failed,
        ],
        if (completed.isNotEmpty) ...[
          _SectionHeader(
            '${'transfers.finished'.tr} · ${completed.length}',
            color: t.mutedForeground,
          ),
          ...completed,
        ],
        if (cancelled.isNotEmpty) ...[
          _SectionHeader(
            '${'transfers.cancelledSection'.tr} · ${cancelled.length}',
            color: t.mutedForeground,
          ),
          ...cancelled,
        ],
      ];

      return ListView.builder(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.lg,
          selecting ? 92 : AppSpacing.xl,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          if (item is _SectionHeader) {
            return Padding(
              padding: EdgeInsets.only(top: i > 0 ? AppSpacing.sm : 0),
              child: _SectionTitle(item.text, color: item.color),
            );
          }
          return _TransferCard(taskId: (item as TransferProgress).id);
        },
      );
    });
  }
}

/// 删除传输记录统一确认框：当待删记录包含已下载文件时，展示「同时删除已下载的本地文件」勾选项。
Future<({bool confirmed, bool deleteLocalFiles})> _confirmDeleteTransfers(
  BuildContext context, {
  required String title,
  required String message,
  required List<TransferProgress> targets,
}) async {
  final t = context.tokens;
  final fileMap = <String, int>{};
  for (final p in targets) {
    if (TransfersController.hasDownloadedFile(p)) {
      fileMap.putIfAbsent(p.localPath, () => p.total);
    }
  }
  final fileCount = fileMap.length;
  final totalFileBytes = fileMap.values.fold<int>(0, (acc, n) => acc + n);
  final deleteFiles = false.obs;

  final ok = await showAppDialog<bool>(
    context,
    title: title,
    titleColor: t.destructive,
    borderColor: t.destructive.withValues(alpha: 0.45),
    barrierDismissible: false,
    equalWidthActions: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: TextStyle(
            color: t.mutedForeground,
            height: 1.5,
            fontSize: 13.5,
          ),
        ),
        if (fileCount > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          Obx(
            () => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppCheckboxLabel(
                  value: deleteFiles.value,
                  label: fileCount == 1
                      ? 'transfers.deleteLocalFile'.trParams({
                          'size': Fmt.bytes(totalFileBytes),
                        })
                      : 'transfers.deleteLocalFiles'.trParams({
                          'count': '$fileCount',
                          'size': Fmt.bytes(totalFileBytes),
                        }),
                  onChanged: (v) => deleteFiles.value = v,
                ),
                if (deleteFiles.value)
                  Padding(
                    padding: const EdgeInsets.only(left: 30, bottom: 2),
                    child: Text(
                      'transfers.deleteLocalFileWarning'.tr,
                      style: TextStyle(fontSize: 11.5, color: t.destructive),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    ),
    actions: [
      AppButton(
        label: 'common.cancel'.tr,
        variant: AppButtonVariant.secondary,
        size: AppButtonSize.sm,
        expanded: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
      AppButton(
        label: 'common.delete'.tr,
        variant: AppButtonVariant.danger,
        size: AppButtonSize.sm,
        expanded: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  return (
    confirmed: ok == true,
    deleteLocalFiles: ok == true && deleteFiles.value,
  );
}

Future<void> _deleteSingle(
  BuildContext context,
  TransfersController c,
  TransferProgress p,
) async {
  final decision = await _confirmDeleteTransfers(
    context,
    title: 'transfers.deleteTitle'.tr,
    message: 'transfers.deleteMessage'.trParams({'name': p.fileName}),
    targets: [p],
  );
  if (!decision.confirmed) return;
  final res = await c.removeTasks([
    p,
  ], deleteLocalFiles: decision.deleteLocalFiles);
  if (res.records == 0) return;
  AppToast.success(
    res.files > 0 ? 'transfers.deletedWithFiles'.tr : 'transfers.deleted'.tr,
  );
}

Future<void> _deleteSelected(
  BuildContext context,
  TransfersController c,
) async {
  final targets = c.selectedTasks;
  if (targets.isEmpty) return;
  final decision = await _confirmDeleteTransfers(
    context,
    title: 'transfers.deleteBatchTitle'.tr,
    message: 'transfers.deleteBatchMessage'.trParams({
      'count': '${targets.length}',
    }),
    targets: targets,
  );
  if (!decision.confirmed) return;
  final res = await c.removeTasks(
    targets,
    deleteLocalFiles: decision.deleteLocalFiles,
  );
  c.exitSelect();
  if (res.records == 0) return;
  AppToast.success(
    res.files > 0
        ? 'transfers.batchDeletedWithFiles'.trParams({
            'count': '${res.records}',
            'files': '${res.files}',
          })
        : 'transfers.batchDeleted'.trParams({'count': '${res.records}'}),
  );
}

Future<void> _clearAllFinished(
  BuildContext context,
  TransfersController c,
) async {
  final targets = c.deletableTasks;
  if (targets.isEmpty) return;
  final decision = await _confirmDeleteTransfers(
    context,
    title: 'transfers.clearTitle'.tr,
    message: 'transfers.clearMessage'.trParams({'count': '${targets.length}'}),
    targets: targets,
  );
  if (!decision.confirmed) return;
  final res = await c.clearFinishedTasks(
    deleteLocalFiles: decision.deleteLocalFiles,
  );
  AppToast.success(
    res.files > 0
        ? 'transfers.batchDeletedWithFiles'.trParams({
            'count': '${res.records}',
            'files': '${res.files}',
          })
        : 'transfers.cleared'.tr,
  );
}

class _TransfersBatchBar extends StatelessWidget {
  const _TransfersBatchBar({required this.onDelete});

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = Get.find<TransfersController>();

    return Obx(() {
      final targets = c.selectedTasks;
      final count = targets.length;
      final fileMap = <String, int>{};
      for (final p in targets) {
        if (TransfersController.hasDownloadedFile(p)) {
          fileMap.putIfAbsent(p.localPath, () => p.total);
        }
      }
      final fileCount = fileMap.length;
      final totalBytes = fileMap.values.fold<int>(0, (acc, n) => acc + n);
      final summaryText = fileCount > 0
          ? 'transfers.batchSummary'.trParams({
              'files': '$fileCount',
              'size': Fmt.bytes(totalBytes),
            })
          : 'transfers.batchRecordsOnly'.trParams({'count': '$count'});

      final row = Row(
        children: [
          Expanded(
            child: Text(
              summaryText,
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

class _SectionHeader {
  const _SectionHeader(this.text, {required this.color});

  final String text;
  final Color color;
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = Get.find<TransfersController>();
    final downloads = Get.find<DownloadsController>();
    final progress = c.progressOf(taskId);

    return Obx(() {
      final p = progress.value;
      final deletable = TransfersController.isDeletable(p);
      final (icon, accent, bg) = switch (p.state) {
        TransferState.done => (
          AppIcons.circleCheck,
          t.success,
          t.success.withValues(alpha: 0.14),
        ),
        TransferState.failed => (
          AppIcons.circleX,
          t.destructive,
          t.destructive.withValues(alpha: 0.14),
        ),
        TransferState.running => (
          p.direction == TransferDirection.down
              ? AppIcons.download
              : AppIcons.upload,
          p.direction == TransferDirection.down ? t.primary : t.warning,
          (p.direction == TransferDirection.down ? t.primary : t.warning)
              .withValues(alpha: 0.14),
        ),
        TransferState.queued => (
          p.direction == TransferDirection.down
              ? AppIcons.download
              : AppIcons.upload,
          t.warning,
          t.warning.withValues(alpha: 0.14),
        ),
        TransferState.cancelled => (
          AppIcons.circleX,
          t.mutedForeground,
          t.well,
        ),
      };
      final eta = p.bytesPerSec > 0
          ? Fmt.eta(((p.total - p.done) / p.bytesPerSec).ceil())
          : '';
      final isDoneDownload = TransfersController.hasDownloadedFile(p);
      final selecting = c.selecting.value;
      final isSelected = selecting && deletable && c.selected.contains(p.id);

      final borderColor = isSelected
          ? t.primary
          : (p.state == TransferState.failed
                ? t.destructive.withValues(alpha: 0.30)
                : t.cardBorder);

      Widget card = AppSolidScope(
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: isSelected
                ? Color.alphaBlend(t.primary.withValues(alpha: 0.06), t.card)
                : t.card,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(
              color: borderColor,
              width: isSelected ? 1.4 : 1.0,
            ),
            boxShadow: t.cardShadow,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: selecting && deletable ? () => c.toggleSelect(p.id) : null,
              onLongPress: !selecting && deletable
                  ? () => c.enterSelect(p.id)
                  : null,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.topGlow)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (selecting && deletable) ...[
                            AppCheckbox(
                              value: isSelected,
                              onChanged: (_) => c.toggleSelect(p.id),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            alignment: Alignment.center,
                            child: AppIcon(icon, size: 17, color: accent),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    AppBadge(
                                      label: p.isS3
                                          ? 'S3'
                                          : p.isFtp
                                          ? 'FTP'
                                          : p.isWebdav
                                          ? 'WebDAV'
                                          : 'SFTP',
                                      tone: p.isS3
                                          ? AppBadgeTone.warning
                                          : p.isFtp
                                          ? AppBadgeTone.teal
                                          : p.isWebdav
                                          ? AppBadgeTone.teal
                                          : AppBadgeTone.muted,
                                      monospace: true,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        p.state == TransferState.failed
                                            ? '${'transfers.failed'.tr} · ${p.error ?? ''}'
                                            : p.hostLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily:
                                              p.state == TransferState.failed
                                              ? null
                                              : 'JetBrains Mono',
                                          fontSize: 11.5,
                                          color: p.state == TransferState.failed
                                              ? t.destructive
                                              : t.mutedForeground,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          switch (p.state) {
                            TransferState.running => Text(
                              '${(p.fraction * 100).round()}%',
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.direction == TransferDirection.up
                                    ? t.warning
                                    : t.primary,
                              ),
                            ),
                            TransferState.queued => AppBadge(
                              label: 'transfers.queued'.tr,
                              tone: AppBadgeTone.warning,
                            ),
                            TransferState.failed || TransferState.cancelled =>
                              selecting
                                  ? const SizedBox.shrink()
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppButton(
                                          label: 'transfers.retry'.tr,
                                          icon: AppIcons.refresh,
                                          variant: AppButtonVariant.secondary,
                                          size: AppButtonSize.sm,
                                          onPressed: () => c.retry(p.id),
                                        ),
                                        const SizedBox(width: 2),
                                        AppIconButton(
                                          icon: AppIcons.trash,
                                          size: 34,
                                          iconSize: 15,
                                          tooltip: 'transfers.delete'.tr,
                                          onPressed: () =>
                                              _deleteSingle(context, c, p),
                                        ),
                                      ],
                                    ),
                            TransferState.done =>
                              selecting
                                  ? const SizedBox.shrink()
                                  : AppIconButton(
                                      icon: AppIcons.trash,
                                      size: 34,
                                      iconSize: 15,
                                      tooltip: 'transfers.delete'.tr,
                                      onPressed: () =>
                                          _deleteSingle(context, c, p),
                                    ),
                          },
                        ],
                      ),
                      if (p.state == TransferState.running) ...[
                        const SizedBox(height: 11),
                        AppProgress(
                          value: p.fraction,
                          height: 6,
                          color: p.direction == TransferDirection.down
                              ? t.primarySolid
                              : t.warning,
                          gradientEnd: p.direction == TransferDirection.down
                              ? t.sky
                              : t.coral,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${Fmt.bytes(p.done)} / ${Fmt.bytes(p.total)}'
                                '${p.partTotal != null && p.partTotal! > 1 ? ' · ${'transfers.partProgress'.trParams({'cur': '${p.partIndex ?? 0}', 'total': '${p.partTotal}'})}' : ''}'
                                ' · ${Fmt.bytes(p.bytesPerSec)}/s'
                                '${eta.isEmpty ? '' : ' · ${'transfers.eta'.trParams({'t': eta})}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 11,
                                  color: t.mutedForeground,
                                ),
                              ),
                            ),
                            if (!selecting) ...[
                              const SizedBox(width: 8),
                              AppButton(
                                label: 'transfers.cancel'.tr,
                                variant: AppButtonVariant.secondary,
                                size: AppButtonSize.sm,
                                onPressed: () => c.cancel(p.id),
                              ),
                            ],
                          ],
                        ),
                      ] else if (p.state == TransferState.queued) ...[
                        const SizedBox(height: 9),
                        Row(
                          children: [
                            Text(
                              Fmt.bytes(p.total),
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 11,
                                color: t.mutedForeground,
                              ),
                            ),
                            const Spacer(),
                            if (!selecting)
                              AppButton(
                                label: 'transfers.cancel'.tr,
                                variant: AppButtonVariant.secondary,
                                size: AppButtonSize.sm,
                                onPressed: () => c.cancel(p.id),
                              ),
                          ],
                        ),
                      ] else if (p.state == TransferState.done) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${'transfers.done'.tr} · ${Fmt.bytes(p.total)}',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 11,
                            color: t.success,
                          ),
                        ),
                        if (isDoneDownload) ...[
                          const SizedBox(height: 8),
                          _SavedLocationBar(
                            path: p.localPath,
                            onCopy: selecting
                                ? null
                                : () => downloads.copyPath(p.localPath),
                          ),
                          if (!selecting) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (supportsRevealInFolder) ...[
                                  AppButton(
                                    label: 'transfers.openFolder'.tr,
                                    icon: AppIcons.folderOpen,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    onPressed: () =>
                                        downloads.reveal(p.localPath),
                                  ),
                                  AppButton(
                                    label: 'transfers.share'.tr,
                                    icon: AppIcons.share,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    onPressed: () =>
                                        downloads.share(p.localPath),
                                  ),
                                ] else ...[
                                  AppButton(
                                    label: 'transfers.shareOrSave'.tr,
                                    icon: AppIcons.share,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    onPressed: () =>
                                        downloads.share(p.localPath),
                                  ),
                                  AppButton(
                                    label: 'transfers.copyPath'.tr,
                                    icon: AppIcons.copy,
                                    variant: AppButtonVariant.secondary,
                                    size: AppButtonSize.sm,
                                    onPressed: () =>
                                        downloads.copyPath(p.localPath),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ] else if (p.state == TransferState.cancelled) ...[
                        const SizedBox(height: 6),
                        Text(
                          'transfers.cancelled'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            color: t.mutedForeground,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      if (selecting && !deletable) {
        card = Opacity(opacity: 0.55, child: card);
      }
      return RepaintBoundary(child: card);
    });
  }
}

/// 已完成下载的本地落盘路径条（点击即可复制完整路径）。
class _SavedLocationBar extends StatelessWidget {
  const _SavedLocationBar({required this.path, required this.onCopy});

  final String path;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.recessed,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: t.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onCopy,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              AppIcon(AppIcons.folder, size: 13, color: t.mutedForeground),
              const SizedBox(width: 6),
              Text(
                '${'transfers.savedTo'.tr}:',
                style: TextStyle(fontSize: 11, color: t.mutedForeground),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11,
                    color: t.foreground,
                  ),
                ),
              ),
              if (onCopy != null) ...[
                const SizedBox(width: 6),
                AppIcon(AppIcons.copy, size: 13, color: t.primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
