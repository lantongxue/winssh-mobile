import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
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

/// SFTP 文件浏览器（V2）：胶囊面包屑 + 类型彩色编码图标 + 权限标签 + 悬浮批量操作胶囊。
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
      AppMenuEntry(
        id: 'select',
        label: 'sftp.select'.tr,
        icon: AppIcons.circleCheck,
        onTap: c.enterSelect,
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
    final t = context.tokens;
    final rows = <Widget>[
      _DetailRow(
        label: 'sftp.fullPath'.tr,
        value: c.join(e.name),
        copyable: true,
      ),
      if (!isDir) _DetailRow(label: 'sftp.size'.tr, value: Fmt.bytes(e.size)),
      _DetailRow(
        label: 'sftp.mode'.tr,
        value:
            '${Fmt.mode(e.mode, isDir: isDir, isLink: e.kind == RemoteEntryKind.link)} · ${Fmt.modeOctal(e.mode)}',
        monospace: true,
      ),
      _DetailRow(
        label: 'sftp.owner'.tr,
        value: '${e.uid} : ${e.gid}',
        monospace: true,
      ),
      _DetailRow(
        label: 'sftp.modified'.tr,
        value: Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(e.mtimeMs)),
        monospace: true,
      ),
      if (e.linkTarget != null)
        _DetailRow(
          label: 'sftp.linkTarget'.tr,
          value: e.linkTarget!,
          monospace: true,
        ),
    ];

    showAppSheet(
      context,
      title: e.name,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: t.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  rows[i],
                  if (i < rows.length - 1)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: t.border.withValues(alpha: 0.75),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              if (e.kind == RemoteEntryKind.file) ...[
                Expanded(
                  flex: 14,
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
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                flex: 10,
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
    final t = context.tokens;
    showAppSheet(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppListItem(
            leading: _SmallActionTile(icon: AppIcons.upload, color: t.primary),
            title: 'sftp.upload'.tr,
            subtitle: 'sftp.uploadHint'.tr,
            onTap: () {
              Navigator.of(context).pop();
              c.upload();
            },
          ),
          AppListItem(
            leading: _SmallActionTile(
              icon: AppIcons.folderPlus,
              color: t.coral,
            ),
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

  void _cycleSort(SftpController c) {
    c.sort.value = switch (c.sort.value) {
      SftpSort.name => SftpSort.size,
      SftpSort.size => SftpSort.time,
      SftpSort.time => SftpSort.name,
    };
  }

  String _sortLabel(SftpSort sort) => switch (sort) {
    SftpSort.name => 'sftp.sortName'.tr,
    SftpSort.size => 'sftp.sortSize'.tr,
    SftpSort.time => 'sftp.sortTime'.tr,
  };

  @override
  Widget build(BuildContext context) {
    final c = Get.find<SftpController>();
    final shell = Get.find<ShellController>();
    final transfers = Get.find<TransfersController>();
    final t = context.tokens;
    return Obx(() {
      final selecting = c.selecting.value;
      final selCount = c.selected.length;
      final list = c.visible;
      return PopScope(
        canPop: !selecting && c.path.value == '/',
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (selecting) {
            c.exitSelect();
          } else {
            c.goUp();
          }
        },
        child: AppPage(
          title: selecting
              ? 'sftp.selectedCount'.trParams({'count': '$selCount'})
              : c.entry.host.displayName,
          subtitle: selecting ? null : 'sftp.channelReused'.tr,
          showBack: true,
          onBack: () {
            if (selecting) {
              c.exitSelect();
              return;
            }
            Navigator.of(context).pop();
          },
          actions: selecting
              ? [
                  AppIconButton(
                    icon: AppIcons.circleCheck,
                    tooltip: 'sftp.selectAll'.tr,
                    onPressed: c.toggleSelectAll,
                  ),
                ]
              : [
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
                              tone: AppBadgeTone.primary,
                              monospace: true,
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
          floatingActionButton: selecting
              ? null
              : FloatingActionButton.extended(
                  backgroundColor: t.primary,
                  foregroundColor: t.primaryForeground,
                  elevation: 4,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  onPressed: () => _showAddSheet(context, c),
                  icon: AppIcon(
                    AppIcons.plus,
                    size: 18,
                    color: t.primaryForeground,
                  ),
                  label: Text(
                    'sftp.fabLabel'.tr,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
          body: Stack(
            children: [
              Column(
                children: [
                  if (!selecting)
                    Container(
                      decoration: BoxDecoration(
                        color: t.surfaceContainerLow,
                        border: Border(bottom: BorderSide(color: t.border)),
                      ),
                      child: Row(
                        children: [
                          AppIconButton(
                            icon: AppIcons.arrowUp,
                            size: 38,
                            iconSize: 16,
                            tooltip: 'sftp.parentDirectory'.tr,
                            onPressed: c.path.value == '/' ? null : c.goUp,
                          ),
                          Expanded(
                            child: AppBreadcrumb(
                              segments: c.segments,
                              onTap: c.jumpTo,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!selecting && list.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        8,
                        AppSpacing.lg,
                        6,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${'sftp.itemsCount'.trParams({'n': '${list.length}'})}${c.showHidden.value ? ' · ${'sftp.withHidden'.tr}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: t.mutedForeground,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _MiniToolPill(
                            icon: AppIcons.arrowUpDown,
                            label: _sortLabel(c.sort.value),
                            onTap: () => _cycleSort(c),
                          ),
                          const SizedBox(width: 6),
                          _MiniToolPill(
                            icon: AppIcons.circleCheck,
                            label: 'sftp.select'.tr,
                            onTap: c.enterSelect,
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Obx(() {
                      if (c.loading.value && c.entries.isEmpty) {
                        return ListView(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          children: [
                            for (var i = 0; i < 8; i++) ...[
                              const AppSkeleton(
                                height: 50,
                                radius: AppRadius.md,
                              ),
                              const SizedBox(height: AppSpacing.sm),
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
                      final visibleList = c.visible;
                      if (visibleList.isEmpty) {
                        return AppEmpty(
                          icon: AppIcons.folder,
                          title: 'sftp.emptyDir'.tr,
                        );
                      }
                      final isSelecting = c.selecting.value;
                      return RefreshIndicator(
                        onRefresh: c.load,
                        color: t.primary,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            isSelecting ? AppSpacing.sm : 2,
                            AppSpacing.lg,
                            isSelecting ? 94 : 96,
                          ),
                          itemCount: visibleList.length,
                          itemBuilder: (context, i) {
                            final e = visibleList[i];
                            final isFirst = i == 0;
                            final isLast = i == visibleList.length - 1;
                            final borderRadius = BorderRadius.vertical(
                              top: isFirst
                                  ? const Radius.circular(AppRadius.lg)
                                  : Radius.zero,
                              bottom: isLast
                                  ? const Radius.circular(AppRadius.lg)
                                  : Radius.zero,
                            );
                            final side = BorderSide(color: t.border);
                            return Container(
                              decoration: BoxDecoration(
                                color: t.card,
                                borderRadius: borderRadius,
                                border: Border(
                                  left: side,
                                  right: side,
                                  top: isFirst ? side : BorderSide.none,
                                  bottom: isLast ? side : BorderSide.none,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: borderRadius,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _EntryRow(
                                      entry: e,
                                      controller: c,
                                      selecting: isSelecting,
                                      selected: c.isSelected(e.name),
                                      onMenu: (itemContext) =>
                                          _showEntryMenu(itemContext, c, e),
                                      onDetails: () =>
                                          _showDetails(context, c, e),
                                    ),
                                    if (!isLast)
                                      Divider(
                                        height: 1,
                                        indent: 58,
                                        endIndent: 12,
                                        color: t.border.withValues(alpha: 0.75),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    }),
                  ),
                ],
              ),
              if (selecting)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 14,
                  child: _BatchBar(c),
                ),
            ],
          ),
        ),
      );
    });
  }
}

class _MiniToolPill extends StatelessWidget {
  const _MiniToolPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: t.muted,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: t.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 12, color: t.mutedForeground),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: t.foreground.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallActionTile extends StatelessWidget {
  const _SmallActionTile({required this.icon, required this.color});

  final String icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      alignment: Alignment.center,
      child: AppIcon(icon, size: 17, color: color),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.controller,
    required this.onMenu,
    required this.onDetails,
    this.selecting = false,
    this.selected = false,
  });

  final RemoteEntry entry;
  final SftpController controller;
  final void Function(BuildContext) onMenu;
  final VoidCallback onDetails;
  final bool selecting;
  final bool selected;

  static const _codeExts = {
    'env',
    'yml',
    'yaml',
    'json',
    'conf',
    'cfg',
    'toml',
    'ini',
    'sh',
    'bash',
    'zsh',
    'py',
    'rs',
    'dart',
    'js',
    'ts',
    'go',
    'xml',
    'md',
    'sql',
  };
  static const _archiveExts = {
    'tar',
    'gz',
    'tgz',
    'zip',
    'bz2',
    'xz',
    '7z',
    'rar',
    'wspbak',
  };

  (String icon, Color color, Color bg) _visualType(AppTokens t) {
    if (entry.kind == RemoteEntryKind.dir) {
      return (AppIcons.folder, t.coral, t.coral.withValues(alpha: 0.14));
    }
    if (entry.kind == RemoteEntryKind.link) {
      return (AppIcons.link, t.sky, t.sky.withValues(alpha: 0.14));
    }
    final name = entry.name.toLowerCase();
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1) : '';
    if (name.startsWith('.env') || _codeExts.contains(ext)) {
      return (AppIcons.fileText, t.teal, t.teal.withValues(alpha: 0.14));
    }
    if (_archiveExts.contains(ext)) {
      return (AppIcons.archive, t.warning, t.warning.withValues(alpha: 0.14));
    }
    return (AppIcons.file, t.mutedForeground, t.muted);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final (icon, color, bg) = _visualType(t);
    final octal = Fmt.modeOctal(e.mode);
    final timeStr = Fmt.relativeTime(
      DateTime.fromMillisecondsSinceEpoch(e.mtimeMs),
    );
    return Material(
      color: selecting && selected ? t.accent : Colors.transparent,
      child: Builder(
        builder: (itemContext) => InkWell(
          onTap: () {
            if (selecting) {
              controller.toggleSelect(e.name);
            } else if (e.kind == RemoteEntryKind.dir) {
              controller.enterDir(e);
            } else {
              onDetails();
            }
          },
          onLongPress: selecting ? null : () => onMenu(itemContext),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                if (selecting) ...[
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: selected ? t.primary : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? t.primary : t.input,
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? AppIcon(
                            AppIcons.check,
                            size: 12,
                            color: t.primaryForeground,
                          )
                        : null,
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
                  child: AppIcon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (e.kind == RemoteEntryKind.link &&
                          e.linkTarget != null)
                        Text(
                          '→ ${e.linkTarget}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 11.5,
                            color: t.sky,
                          ),
                        )
                      else
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: t.muted,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                octal,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10,
                                  color: t.mutedForeground,
                                  height: 1.1,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                e.kind == RemoteEntryKind.dir
                                    ? timeStr
                                    : '${Fmt.bytes(e.size)} · $timeStr',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: t.mutedForeground,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (!selecting &&
                    (e.kind == RemoteEntryKind.dir ||
                        e.kind == RemoteEntryKind.link))
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 15,
                    color: t.mutedForeground.withValues(alpha: 0.6),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// V2 悬浮批量操作胶囊。
class _BatchBar extends StatelessWidget {
  const _BatchBar(this.c);

  final SftpController c;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Obx(() {
      final count = c.selected.length;
      final fileCount = c.selectedFileCount;
      final totalBytes = c.entries
          .where((e) => c.selected.contains(e.name) && e.kind == RemoteEntryKind.file)
          .fold<int>(0, (acc, e) => acc + e.size);
      return Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: t.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'sftp.totalSize'.trParams({'size': Fmt.bytes(totalBytes)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 12,
                  color: t.mutedForeground,
                ),
              ),
            ),
            AppButton(
              label: 'sftp.download'.tr,
              icon: AppIcons.download,
              size: AppButtonSize.sm,
              onPressed: fileCount == 0 ? null : c.batchDownload,
            ),
            const SizedBox(width: AppSpacing.sm),
            AppButton(
              label: 'common.delete'.tr,
              icon: AppIcons.trash,
              variant: AppButtonVariant.danger,
              size: AppButtonSize.sm,
              onPressed: count == 0 ? null : c.batchDelete,
            ),
          ],
        ),
      );
    });
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.copyable = false,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool copyable;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: t.mutedForeground),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: copyable || monospace ? 'JetBrains Mono' : null,
                fontSize: 12.5,
                color: t.foreground,
              ),
            ),
          ),
          if (copyable) ...[
            const SizedBox(width: 4),
            AppIconButton(
              icon: AppIcons.copy,
              size: 28,
              iconSize: 14,
              color: t.primary,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                AppToast.success('common.copied'.tr);
              },
            ),
          ],
        ],
      ),
    );
  }
}
