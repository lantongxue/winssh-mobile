import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/badge.dart';
import '../../ui/breadcrumb.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/menu.dart';
import '../../ui/page.dart';
import '../../ui/sheet.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'sftp_controller.dart';

export 'sftp_controller.dart';

/// SFTP 文件浏览器（§5.5）。
class SftpPage extends StatelessWidget {
  const SftpPage({super.key});

  void _showMenu(BuildContext context, SftpController c) {
    showAppMenu(context, [
      AppMenuEntry(
        id: 'refresh',
        label: 'common.refresh'.tr,
        icon: AppIcons.refresh,
        onTap: c.load,
      ),
      AppMenuEntry(
        id: 'upload',
        label: 'sftp.upload'.tr,
        icon: AppIcons.upload,
        onTap: c.upload,
      ),
      AppMenuEntry(
        id: 'mkdir',
        label: 'sftp.newDir'.tr,
        icon: AppIcons.folderPlus,
        onTap: c.mkdir,
      ),
      AppMenuEntry(
        id: 'sortName',
        label: 'sftp.sortName'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.name,
        onTap: () => c.sort.value = SftpSort.name,
      ),
      AppMenuEntry(
        id: 'sortSize',
        label: 'sftp.sortSize'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.size,
        onTap: () => c.sort.value = SftpSort.size,
      ),
      AppMenuEntry(
        id: 'sortTime',
        label: 'sftp.sortTime'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.time,
        onTap: () => c.sort.value = SftpSort.time,
      ),
      AppMenuEntry(
        id: 'hidden',
        label: 'sftp.showHidden'.tr,
        icon: AppIcons.eye,
        checked: c.showHidden.value,
        onTap: () => c.showHidden.toggle(),
      ),
    ]);
  }

  void _showEntryMenu(BuildContext context, SftpController c, RemoteEntry e) {
    showAppMenu(context, [
      if (e.kind == RemoteEntryKind.file)
        AppMenuEntry(
          id: 'download',
          label: 'sftp.download'.tr,
          icon: AppIcons.download,
          onTap: () => c.download(e),
        ),
      AppMenuEntry(
        id: 'rename',
        label: 'sftp.rename'.tr,
        icon: AppIcons.pencil,
        onTap: () => c.rename(e),
      ),
      AppMenuEntry(
        id: 'details',
        label: 'sftp.details'.tr,
        icon: AppIcons.info,
        onTap: () => _showDetails(context, c, e),
      ),
      AppMenuEntry(
        id: 'copyPath',
        label: 'sftp.copyPath'.tr,
        icon: AppIcons.copy,
        onTap: () => c.copyPath(e),
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'common.delete'.tr,
        icon: AppIcons.trash,
        danger: true,
        onTap: () => c.delete(e),
      ),
    ]);
  }

  void _showDetails(BuildContext context, SftpController c, RemoteEntry e) {
    final isDir = e.kind == RemoteEntryKind.dir;
    showAppSheet(
      context,
      title: e.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DetailRow(
            label: 'sftp.fullPath'.tr,
            value: c.join(e.name),
            copyable: true,
          ),
          if (!isDir)
            _DetailRow(label: 'sftp.size'.tr, value: Fmt.bytes(e.size)),
          _DetailRow(
            label: 'sftp.mode'.tr,
            value:
                '${Fmt.mode(e.mode, isDir: isDir, isLink: e.kind == RemoteEntryKind.link)} (${Fmt.modeOctal(e.mode)})',
          ),
          _DetailRow(label: 'sftp.owner'.tr, value: '${e.uid} / ${e.gid}'),
          _DetailRow(
            label: 'sftp.modified'.tr,
            value: Fmt.dateTime(
              DateTime.fromMillisecondsSinceEpoch(e.mtimeMs),
            ),
          ),
          if (e.linkTarget != null)
            _DetailRow(label: 'sftp.linkTarget'.tr, value: e.linkTarget!),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              if (e.kind == RemoteEntryKind.file)
                Expanded(
                  child: AppButton(
                    label: 'sftp.download'.tr,
                    icon: AppIcons.download,
                    size: AppButtonSize.sm,
                    onPressed: () {
                      Navigator.of(context).pop();
                      c.download(e);
                    },
                  ),
                ),
              if (e.kind == RemoteEntryKind.file)
                const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppButton(
                  label: 'sftp.rename'.tr,
                  variant: AppButtonVariant.secondary,
                  size: AppButtonSize.sm,
                  onPressed: () {
                    Navigator.of(context).pop();
                    c.rename(e);
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppButton(
                label: 'common.delete'.tr,
                variant: AppButtonVariant.danger,
                size: AppButtonSize.sm,
                onPressed: () {
                  Navigator.of(context).pop();
                  c.delete(e);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showAddSheet(BuildContext context, SftpController c) {
    showAppSheet(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppListItem(
            leading: const AppIcon(AppIcons.upload),
            title: 'sftp.upload'.tr,
            subtitle: 'sftp.uploadHint'.tr,
            onTap: () {
              Navigator.of(context).pop();
              c.upload();
            },
          ),
          AppListItem(
            leading: const AppIcon(AppIcons.folderPlus),
            title: 'sftp.newDir'.tr,
            onTap: () {
              Navigator.of(context).pop();
              c.mkdir();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<SftpController>();
    final shell = Get.find<ShellController>();
    final transfers = Get.find<TransfersController>();
    final t = context.tokens;
    return Obx(() => PopScope(
          canPop: c.path.value == '/',
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) c.goUp();
          },
          child: AppPage(
            title: c.entry.host.displayName,
            showBack: true,
            onBack: () {
              // 嵌套栈内 pop 页面所在 Navigator（Get.back() 根栈落空）。
              if (!c.goUp()) Navigator.maybeOf(context)?.maybePop();
            },
            actions: [
              Obx(() {
                final count = transfers.activeCount;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppIconButton(
                      icon: AppIcons.arrowUpDown,
                      tooltip: 'transfers.title'.tr,
                      onPressed: shell.openTransfers,
                    ),
                    if (count > 0)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: AppBadge(
                          label: '$count',
                          tone: AppBadgeTone.warning,
                        ),
                      ),
                  ],
                );
              }),
              Builder(
                builder: (menuContext) => AppIconButton(
                  icon: AppIcons.ellipsisVertical,
                  onPressed: () => _showMenu(menuContext, c),
                ),
              ),
            ],
            floatingActionButton: FloatingActionButton(
              backgroundColor: t.primary,
              foregroundColor: t.primaryForeground,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              onPressed: () => _showAddSheet(context, c),
              child: const AppIcon(AppIcons.plus),
            ),
            body: Column(
              children: [
                AppBreadcrumb(
                  segments: c.segments,
                  onTap: c.jumpTo,
                ),
                Divider(height: 1, color: t.border),
                Expanded(
                  child: Obx(() {
                    if (c.loading.value && c.entries.isEmpty) {
                      return ListView(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        children: [
                          for (var i = 0; i < 8; i++) ...[
                            const AppSkeleton(height: 44),
                            const SizedBox(height: AppSpacing.md),
                          ],
                        ],
                      );
                    }
                    final error = c.error.value;
                    if (error != null) {
                      return AppEmpty(
                        icon: AppIcons.circleAlert,
                        title: SftpController.errorText(error),
                        actionLabel: 'common.retry'.tr,
                        onAction: c.load,
                      );
                    }
                    final list = c.visible;
                    if (list.isEmpty) {
                      return AppEmpty(
                        icon: AppIcons.folder,
                        title: 'sftp.emptyDir'.tr,
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: c.load,
                      color: t.primary,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: list.length +
                            (c.path.value == '/' ? 0 : 1),
                        separatorBuilder: (_, _) => const Padding(
                          padding: EdgeInsets.only(left: AppSpacing.lg),
                          child: Divider(height: 1),
                        ),
                        itemBuilder: (context, i) {
                          if (c.path.value != '/' && i == 0) {
                            return AppListItem(
                              height: 52,
                              leading: AppIcon(
                                AppIcons.arrowUp,
                                size: AppIconSize.md,
                                color: t.mutedForeground,
                              ),
                              title: '..',
                              onTap: c.goUp,
                            );
                          }
                          final e = list[
                              c.path.value == '/' ? i : i - 1];
                          return _EntryRow(
                            entry: e,
                            controller: c,
                            onMenu: (itemContext) =>
                                _showEntryMenu(itemContext, c, e),
                            onDetails: () => _showDetails(context, c, e),
                          );
                        },
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ));
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.controller,
    required this.onMenu,
    required this.onDetails,
  });

  final RemoteEntry entry;
  final SftpController controller;
  final void Function(BuildContext) onMenu;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final (icon, color) = switch (e.kind) {
      RemoteEntryKind.dir => (AppIcons.folder, t.primary),
      RemoteEntryKind.link => (AppIcons.link, t.mutedForeground),
      _ => (AppIcons.file, t.mutedForeground),
    };
    final subtitle = switch (e.kind) {
      RemoteEntryKind.dir => Fmt.relativeTime(
          DateTime.fromMillisecondsSinceEpoch(e.mtimeMs),
        ),
      RemoteEntryKind.link => e.linkTarget != null ? '→ ${e.linkTarget}' : '',
      _ =>
        '${Fmt.bytes(e.size)} · ${Fmt.relativeTime(DateTime.fromMillisecondsSinceEpoch(e.mtimeMs))}',
    };
    return Builder(
      builder: (itemContext) => AppListItem(
        height: 56,
        leading: AppIcon(icon, size: AppIconSize.md, color: color),
        title: e.name,
        subtitle: subtitle.isEmpty ? null : subtitle,
        onTap: () {
          if (e.kind == RemoteEntryKind.dir) {
            controller.enterDir(e);
          } else {
            onDetails();
          }
        },
        onLongPress: () => onMenu(itemContext),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.copyable = false,
  });

  final String label;
  final String value;
  final bool copyable;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontFamily: copyable ? 'JetBrains Mono' : null,
                fontSize: AppFontSize.secondary,
              ),
            ),
          ),
          if (copyable)
            AppIconButton(
              icon: AppIcons.copy,
              size: 32,
              iconSize: AppIconSize.sm,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                AppToast.success('common.copied'.tr);
              },
            ),
        ],
      ),
    );
  }
}