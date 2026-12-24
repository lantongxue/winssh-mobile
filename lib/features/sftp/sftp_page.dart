import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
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
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'sftp_controller.dart';

export 'sftp_controller.dart';

/// SFTP 文件浏览器（V2）：胶囊面包屑 + 内联 `..` 返回上级行 + 类型彩色图标 +
/// 权限标签 + 悬浮批量操作胶囊。
///
/// 性能优化：拆分 Obx 作用域，多选勾选仅重绘单行 + 顶栏计数 + 底部栏，
/// 消除整目录重复排序与全页重建；中间行免除 ClipRRect。
class SftpPage extends StatelessWidget {
  const SftpPage({super.key, this.controllerTag});

  /// FTP 路由使用独立 tag，避免与导航栈中仍挂载的无 tag SFTP 控制器冲突。
  final String? controllerTag;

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

  static (String icon, Color color, Color bg) visualTypeOf(
    RemoteEntry entry,
    AppTokens t,
  ) {
    if (entry.kind == RemoteEntryKind.dir) {
      return (AppIcons.folder, t.coral, t.coralSoft);
    }
    if (entry.kind == RemoteEntryKind.link) {
      return (AppIcons.link, t.sky, t.skySoft);
    }
    final name = entry.name.toLowerCase();
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 && dot < name.length - 1
        ? name.substring(dot + 1)
        : '';
    if (name.startsWith('.env') || _codeExts.contains(ext)) {
      return (AppIcons.fileText, t.teal, t.tealSoft);
    }
    if (_archiveExts.contains(ext)) {
      return (AppIcons.archive, t.warning, t.warning.withValues(alpha: 0.14));
    }
    return (AppIcons.file, t.mutedForeground, t.well);
  }

  void _showMenu(BuildContext context, SftpController c) {
    final t = context.tokens;
    showAppMenu(context, [
      AppMenuEntry(
        id: 'refresh',
        label: 'common.refresh'.tr,
        icon: AppIcons.refresh,
        iconColor: t.sky,
        onTap: c.load,
      ),
      AppMenuEntry(
        id: 'upload',
        label: c.protocolText('sftp.upload'),
        icon: AppIcons.upload,
        iconColor: t.primary,
        onTap: c.upload,
      ),
      AppMenuEntry(
        id: 'mkdir',
        label: c.protocolText('sftp.newDir'),
        icon: AppIcons.folderPlus,
        iconColor: t.coral,
        onTap: c.mkdir,
      ),
      AppMenuEntry(
        id: 'sortName',
        label: c.protocolText('sftp.sortName'),
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.name,
        separatorBefore: true,
        onTap: () => c.sort.value = SftpSort.name,
      ),
      AppMenuEntry(
        id: 'sortSize',
        label: c.protocolText('sftp.sortSize'),
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.size,
        onTap: () => c.sort.value = SftpSort.size,
      ),
      AppMenuEntry(
        id: 'sortTime',
        label: c.protocolText('sftp.sortTime'),
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == SftpSort.time,
        onTap: () => c.sort.value = SftpSort.time,
      ),
      AppMenuEntry(
        id: 'hidden',
        label: c.protocolText('sftp.showHidden'),
        icon: AppIcons.eye,
        checked: c.showHidden.value,
        separatorBefore: true,
        onTap: () => c.showHidden.toggle(),
      ),
      AppMenuEntry(
        id: 'select',
        label: c.protocolText('sftp.select'),
        icon: AppIcons.circleCheck,
        iconColor: t.teal,
        separatorBefore: true,
        onTap: c.enterSelect,
      ),
    ]);
  }

  void _showEntryMenu(BuildContext context, SftpController c, RemoteEntry e) {
    final t = context.tokens;
    showAppMenu(context, [
      if (e.kind == RemoteEntryKind.file)
        AppMenuEntry(
          id: 'download',
          label: c.protocolText('sftp.download'),
          icon: AppIcons.download,
          iconColor: t.primary,
          onTap: () => c.download(e),
        ),
      AppMenuEntry(
        id: 'rename',
        label: c.protocolText('sftp.rename'),
        icon: AppIcons.pencil,
        iconColor: t.sky,
        onTap: () => c.rename(e),
      ),
      AppMenuEntry(
        id: 'details',
        label: c.protocolText('sftp.details'),
        icon: AppIcons.info,
        iconColor: t.mutedForeground,
        onTap: () => _showDetails(context, c, e),
      ),
      AppMenuEntry(
        id: 'copyPath',
        label: c.protocolText('sftp.copyPath'),
        icon: AppIcons.copy,
        iconColor: t.mutedForeground,
        onTap: () => c.copyPath(e),
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'common.delete'.tr,
        icon: AppIcons.trash,
        danger: true,
        separatorBefore: true,
        onTap: () => c.delete(e),
      ),
    ]);
  }

  void _showDetails(BuildContext context, SftpController c, RemoteEntry e) {
    final isDir = e.kind == RemoteEntryKind.dir;
    final t = context.tokens;
    final (icon, color, bg) = visualTypeOf(e, t);
    final rows = <Widget>[
      _DetailRow(
        label: c.protocolText('sftp.fullPath'),
        value: c.join(e.name),
        copyable: true,
      ),
      if (!isDir)
        _DetailRow(
          label: c.protocolText('sftp.size'),
          value: Fmt.bytes(e.size),
        ),
      _DetailRow(
        label: c.protocolText('sftp.mode'),
        value:
            '${Fmt.mode(e.mode, isDir: isDir, isLink: e.kind == RemoteEntryKind.link)} · ${Fmt.modeOctal(e.mode)}',
        monospace: true,
      ),
      _DetailRow(
        label: c.protocolText('sftp.owner'),
        value: '${e.uid} : ${e.gid}',
        monospace: true,
      ),
      _DetailRow(
        label: c.protocolText('sftp.modified'),
        value: Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(e.mtimeMs)),
        monospace: true,
      ),
      if (e.linkTarget != null)
        _DetailRow(
          label: c.protocolText('sftp.linkTarget'),
          value: e.linkTarget!,
          monospace: true,
        ),
    ];

    showAppSheet(
      context,
      title: e.name,
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: AppIcon(icon, size: 15, color: color),
      ),
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                child: AppSolidScope(
                  child: Container(
                    decoration: BoxDecoration(
                      color: t.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.cardBorder),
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
                              color: t.dividerHairline,
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                if (e.kind == RemoteEntryKind.file) ...[
                  Expanded(
                    flex: 14,
                    child: AppButton(
                      label: c.protocolText('sftp.download'),
                      icon: AppIcons.download,
                      size: AppButtonSize.sm,
                      expanded: true,
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        c.download(e);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  flex: 10,
                  child: AppButton(
                    label: c.protocolText('sftp.rename'),
                    variant: AppButtonVariant.secondary,
                    size: AppButtonSize.sm,
                    expanded: true,
                    onPressed: () {
                      Navigator.of(sheetCtx).pop();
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
                    Navigator.of(sheetCtx).pop();
                    c.delete(e);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showAddSheet(BuildContext context, SftpController c) {
    final t = context.tokens;
    showAppSheet(
      context,
      child: Builder(
        builder: (sheetCtx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppListItem(
              leading: _SmallActionTile(
                icon: AppIcons.upload,
                color: t.primary,
              ),
              title: c.protocolText('sftp.upload'),
              subtitle: c.protocolText('sftp.uploadHint'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                c.upload();
              },
            ),
            AppListItem(
              leading: _SmallActionTile(
                icon: AppIcons.folderPlus,
                color: t.coral,
              ),
              title: c.protocolText('sftp.newDir'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                c.mkdir();
              },
            ),
          ],
        ),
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

  String _sortLabel(SftpSort sort, SftpController c) => switch (sort) {
    SftpSort.name => c.protocolText('sftp.sortName'),
    SftpSort.size => c.protocolText('sftp.sortSize'),
    SftpSort.time => c.protocolText('sftp.sortTime'),
  };

  @override
  Widget build(BuildContext context) {
    final c = controllerTag == null
        ? Get.find<SftpController>()
        : Get.find<SftpController>(tag: controllerTag);
    final shell = Get.find<ShellController>();
    final transfers = Get.find<TransfersController>();
    final t = context.tokens;
    // 外层 Obx 仅订阅 selecting / selected.length / path=='/'，绝不在此调用 c.visible 排序。
    return Obx(() {
      final selecting = c.selecting.value;
      final selCount = c.selected.length;
      final atRoot = c.path.value == '/';
      return PopScope(
        canPop: !selecting && atRoot,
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
              ? c.protocolTextParams('sftp.selectedCount', {
                  'count': '$selCount',
                })
              : c.entry.host.displayName,
          subtitle: selecting ? null : c.protocolText('sftp.channelReused'),
          subtitleLeading: selecting
              ? null
              : AppStatusDot(color: t.teal, size: 6, glow: true),
          centerTitle: selecting,
          bordered: true,
          showBack: !selecting,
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
          onBack: () => Navigator.of(context).pop(),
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
                        c.protocolText('sftp.selectAll'),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ]
              : [
                  Obx(() {
                    final count = transfers.activeCount;
                    return Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          AppIconButton(
                            icon: AppIcons.arrowUpDown,
                            subtle: true,
                            tooltip: 'transfers.title'.tr,
                            onPressed: shell.openTransfers,
                          ),
                          if (count > 0)
                            Positioned(
                              right: -4,
                              top: -4,
                              child: IgnorePointer(
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 17,
                                    minHeight: 17,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: t.primarySolid,
                                    borderRadius: BorderRadius.circular(
                                      AppRadius.full,
                                    ),
                                    border: Border.all(
                                      color: t.background,
                                      width: 1.8,
                                    ),
                                  ),
                                  child: Text(
                                    count > 99 ? '99+' : '$count',
                                    style: TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: t.primaryForeground,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(width: 4),
                  Builder(
                    builder: (menuContext) => AppIconButton(
                      icon: AppIcons.ellipsisVertical,
                      size: 38,
                      iconSize: 18,
                      onPressed: () => _showMenu(menuContext, c),
                    ),
                  ),
                ],
          floatingActionButton: selecting
              ? null
              : _SftpFab(
                  label: c.protocolText('sftp.fabLabel'),
                  onPressed: () => _showAddSheet(context, c),
                ),
          body: Stack(
            children: [
              Column(
                children: [
                  IgnorePointer(
                    ignoring: selecting,
                    child: _SftpBreadcrumbBar(controller: c),
                  ),
                  Expanded(
                    child: _SftpDirectoryBody(
                      controller: c,
                      selecting: selecting,
                      onCycleSort: () => _cycleSort(c),
                      sortLabel: (sort) => _sortLabel(sort, c),
                      onEntryMenu: (ctx, e) => _showEntryMenu(ctx, c, e),
                      onDetails: (e) => _showDetails(context, c, e),
                    ),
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

class _SftpBreadcrumbBar extends StatelessWidget {
  const _SftpBreadcrumbBar({required this.controller});

  final SftpController controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Obx(() {
      final isRoot = controller.path.value == '/';
      final isMiuix = AppStyle.isMiuix(context);
      return AppSolidScope(
        child: Container(
          height: isMiuix ? 48 : 40,
          decoration: BoxDecoration(
            color: t.recessed,
            border: Border(
              bottom: BorderSide(
                color: isMiuix ? t.dividerHairline : t.cardBorder,
              ),
            ),
          ),
          child: Row(
            children: [
              const SizedBox(width: 6),
              AppIconButton(
                icon: AppIcons.arrowUp,
                size: 32,
                iconSize: 15,
                tooltip: controller.protocolText('sftp.parentDirectory'),
                onPressed: isRoot ? null : controller.goUp,
              ),
              Expanded(
                child: AppBreadcrumb(
                  segments: controller.segments,
                  onTap: controller.jumpTo,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _SftpDirectoryBody extends StatelessWidget {
  const _SftpDirectoryBody({
    required this.controller,
    required this.selecting,
    required this.onCycleSort,
    required this.sortLabel,
    required this.onEntryMenu,
    required this.onDetails,
  });

  final SftpController controller;
  final bool selecting;
  final VoidCallback onCycleSort;
  final String Function(SftpSort) sortLabel;
  final void Function(BuildContext, RemoteEntry) onEntryMenu;
  final void Function(RemoteEntry) onDetails;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = context.tokens;
    return Obx(() {
      if (c.loading.value && c.entries.isEmpty) {
        return ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            for (var i = 0; i < 8; i++) ...[
              const AppSkeleton(height: 50, radius: AppRadius.md),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        );
      }
      final error = c.error.value;
      if (error != null) {
        return AppEmpty(
          icon: AppIcons.circleAlert,
          title: c.errorText(error),
          actionLabel: 'common.retry'.tr,
          onAction: c.retry,
        );
      }
      final visibleList = c.visible;
      final showParentRow = !selecting && c.path.value != '/';
      if (visibleList.isEmpty && !showParentRow) {
        return AppEmpty(
          icon: AppIcons.folder,
          title: c.protocolText('sftp.emptyDir'),
        );
      }
      final totalRows = visibleList.length + (showParentRow ? 1 : 0);
      final side = BorderSide(color: t.cardBorder);
      return Column(
        children: [
          if (!selecting && visibleList.isNotEmpty)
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
                      '${c.protocolTextParams('sftp.itemsCount', {'n': '${visibleList.length}'})}${c.showHidden.value ? ' · ${c.protocolText('sftp.withHidden')}' : ''}',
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
                    label: sortLabel(c.sort.value),
                    onTap: onCycleSort,
                  ),
                  const SizedBox(width: 6),
                  _MiniToolPill(
                    icon: AppIcons.circleCheck,
                    label: c.protocolText('sftp.select'),
                    onTap: c.enterSelect,
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: c.load,
              color: t.primary,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                cacheExtent: 400,
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  selecting ? AppSpacing.sm : 2,
                  AppSpacing.lg,
                  selecting ? 94 : 96,
                ),
                itemCount: totalRows,
                itemBuilder: (context, i) {
                  final isFirst = i == 0;
                  final isLast = i == totalRows - 1;
                  final hasCorners = isFirst || isLast;
                  final borderRadius = hasCorners
                      ? BorderRadius.vertical(
                          top: isFirst
                              ? const Radius.circular(AppRadius.lg)
                              : Radius.zero,
                          bottom: isLast
                              ? const Radius.circular(AppRadius.lg)
                              : Radius.zero,
                        )
                      : null;

                  final Widget rowWidget;
                  if (showParentRow && i == 0) {
                    rowWidget = _ParentDirRow(
                      onTap: c.goUp,
                      label: c.protocolText('sftp.parentDirectory'),
                    );
                  } else {
                    final e = visibleList[showParentRow ? i - 1 : i];
                    rowWidget = _EntryRow(
                      entry: e,
                      controller: c,
                      selecting: selecting,
                      onMenu: (itemContext) => onEntryMenu(itemContext, e),
                      onDetails: () => onDetails(e),
                    );
                  }

                  final inner = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      rowWidget,
                      if (!isLast)
                        Divider(
                          height: 1,
                          indent: 58,
                          endIndent: 12,
                          color: t.dividerHairline,
                        ),
                    ],
                  );
                  return AppSolidScope(
                    child: DecoratedBox(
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
                      child: hasCorners
                          ? ClipRRect(borderRadius: borderRadius!, child: inner)
                          : inner,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// V2 内联 `..` 返回上级目录行，单手拇指无需够顶部面包屑即可回退。
class _ParentDirRow extends StatelessWidget {
  const _ParentDirRow({required this.onTap, required this.label});

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: t.well,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: AppIcon(
                  AppIcons.cornerUpLeft,
                  size: 16,
                  color: t.mutedForeground,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Row(
                  children: [
                    Text(
                      '..',
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: t.foreground,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: t.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: t.cardBorder),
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
  });

  final RemoteEntry entry;
  final SftpController controller;
  final void Function(BuildContext) onMenu;
  final VoidCallback onDetails;
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final (icon, color, bg) = SftpPage.visualTypeOf(e, t);
    final octal = Fmt.modeOctal(e.mode);
    final timeStr = Fmt.relativeTime(
      DateTime.fromMillisecondsSinceEpoch(e.mtimeMs),
    );

    Widget buildRow(bool selected) => Material(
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
            child: Row(
              children: [
                if (selecting) ...[
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: selected ? t.primarySolid : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? t.primarySolid : t.input,
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? AppIcon(
                            AppIcons.check,
                            size: 12,
                            color: t.primaryForeground,
                            preserveColor: true,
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
                                color: t.well,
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

    if (!selecting) return buildRow(false);
    // 仅多选模式下订阅本行选中状态，勾选单行零触发整列表重建。
    return Obx(() => buildRow(controller.isSelected(e.name)));
  }
}

/// V2 SFTP 悬浮新建/上传胶囊。
class _SftpFab extends StatelessWidget {
  const _SftpFab({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (AppStyle.isForui(context)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.full),
          boxShadow: t.menuShadow,
        ),
        child: AppButton(
          label: label,
          icon: AppIcons.plus,
          pill: true,
          onPressed: onPressed,
        ),
      );
    }
    if (AppStyle.isMiuix(context)) {
      final mc = MiuixTheme.of(context).colors;
      return MiuixFloatingActionButton(
        onPressed: onPressed,
        minHeight: 50,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                AppIcons.plus,
                size: 18,
                color: mc.onPrimary,
                preserveColor: true,
              ),
              const SizedBox(width: 7),
              MiuixText(
                label,
                style: MiuixTheme.of(context).textStyles.body2,
                fontWeight: FontWeight.w600,
                color: mc.onPrimary,
              ),
            ],
          ),
        ),
      );
    }
    if (AppStyle.isClassic(context)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: t.primaryButtonShadow,
        ),
        child: FloatingActionButton.extended(
          backgroundColor: t.primarySolid,
          foregroundColor: t.primaryForeground,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          onPressed: onPressed,
          icon: AppIcon(
            AppIcons.plus,
            size: 18,
            color: t.primaryForeground,
            preserveColor: true,
          ),
          label: Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: t.primaryButtonShadow,
      ),
      child: FloatingActionButton.extended(
        backgroundColor: t.primarySolid,
        foregroundColor: t.primaryForeground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        onPressed: onPressed,
        icon: AppIcon(
          AppIcons.plus,
          size: 18,
          color: t.primaryForeground,
          preserveColor: true,
        ),
        label: Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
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
          .where(
            (e) =>
                c.selected.contains(e.name) && e.kind == RemoteEntryKind.file,
          )
          .fold<int>(0, (acc, e) => acc + e.size);
      final row = Row(
        children: [
          Expanded(
            child: Text(
              c.protocolTextParams('sftp.totalSize', {
                'size': Fmt.bytes(totalBytes),
              }),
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
            label: c.protocolText('sftp.download'),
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
          padding: const EdgeInsets.symmetric(horizontal: 12),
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
        padding: const EdgeInsets.symmetric(horizontal: 12),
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
