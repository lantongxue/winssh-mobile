import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/transfers_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/feedback.dart';
import '../../ui/field.dart';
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
import '../../utils/share.dart';
import '../hosts/host_actions.dart';
import 's3_controller.dart';

export 's3_controller.dart';

/// S3 对象浏览器（手机单栏 + 平板宽栏自适应，默认 Material / MIUIX 同源）。
///
/// 沿用 SFTP 触控骨架（面包屑、内联 `..` 返回、多选批量浮条、悬浮新建/上传胶囊），
/// 针对 S3 去 POSIX 化：无权限位标签、支持根模式全桶只读浏览、当前前缀实时过滤、
/// 以及内置对象详情 + SigV4 预签名外链分享弹层。
class S3Page extends StatefulWidget {
  const S3Page({super.key});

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
    'txt',
    'csv',
    'log',
    'html',
    'css',
  };
  static const _archiveExts = {
    'tar',
    'gz',
    'tgz',
    'zst',
    'zip',
    'bz2',
    'xz',
    '7z',
    'rar',
    'wspbak',
    'apk',
    'ipa',
    'dmg',
    'pkg',
    'deb',
    'rpm',
  };
  static const _imageExts = {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'svg',
    'bmp',
    'ico',
    'heic',
    'avif',
  };

  static (String icon, Color color, Color bg) visualTypeOf(
    S3Entry entry,
    AppTokens t,
  ) {
    if (entry.isBucket) {
      return (AppIcons.hardDrive, t.warning, t.warningSoft);
    }
    if (entry.isDir) {
      return (AppIcons.folder, t.coral, t.coralSoft);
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
      return (AppIcons.archive, t.warning, t.warningSoft);
    }
    if (_imageExts.contains(ext)) {
      return (AppIcons.image, t.sky, t.skySoft);
    }
    return (AppIcons.file, t.mutedForeground, t.well);
  }

  static String _sortLabel(S3Sort sort) => switch (sort) {
    S3Sort.name => 'sftp.sortName'.tr,
    S3Sort.size => 'sftp.sortSize'.tr,
    S3Sort.time => 'sftp.sortTime'.tr,
  };

  @override
  State<S3Page> createState() => _S3PageState();
}

class _S3PageState extends State<S3Page> {
  late final String _tag = 's3_${identityHashCode(this)}';
  S3Controller? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final args = ModalRoute.of(context)?.settings.arguments ?? Get.arguments;
    String? hostId;
    String? initialPath;
    String? sessionId;
    if (args is String) {
      hostId = args;
    } else if (args is Map) {
      hostId = args['hostId'] as String?;
      initialPath = args['path'] as String?;
      sessionId = args['sessionId'] as String?;
    }
    _controller = Get.put(
      S3Controller(
        initialHostId: hostId,
        initialPath: initialPath,
        initialSessionId: sessionId,
      ),
      tag: _tag,
    );
  }

  @override
  void dispose() {
    if (Get.isRegistered<S3Controller>(tag: _tag)) {
      Get.delete<S3Controller>(tag: _tag);
    }
    super.dispose();
  }

  void _showMenu(BuildContext context, S3Controller c) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    final h = c.host;
    showAppMenu(context, [
      AppMenuEntry(
        id: 'refresh',
        label: 'common.refresh'.tr,
        icon: AppIcons.refresh,
        iconColor: t.sky,
        onTap: c.load,
      ),
      if (c.canWrite) ...[
        AppMenuEntry(
          id: 'upload',
          label: 'sftp.upload'.tr,
          icon: AppIcons.upload,
          iconColor: t.primary,
          onTap: c.upload,
        ),
        AppMenuEntry(
          id: 'mkdir',
          label: 'sftp.newDir'.tr,
          icon: AppIcons.folderPlus,
          iconColor: t.coral,
          onTap: () => c.createDir(context),
        ),
      ],
      AppMenuEntry(
        id: 'sortName',
        label: 'sftp.sortName'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == S3Sort.name,
        separatorBefore: true,
        onTap: () => c.setSort(S3Sort.name),
      ),
      AppMenuEntry(
        id: 'sortSize',
        label: 'sftp.sortSize'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == S3Sort.size,
        onTap: () => c.setSort(S3Sort.size),
      ),
      AppMenuEntry(
        id: 'sortTime',
        label: 'sftp.sortTime'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == S3Sort.time,
        onTap: () => c.setSort(S3Sort.time),
      ),
      if (c.canWrite)
        AppMenuEntry(
          id: 'select',
          label: 'sftp.select'.tr,
          icon: AppIcons.circleCheck,
          iconColor: t.teal,
          separatorBefore: true,
          onTap: c.enterSelect,
        ),
      if (h != null) ...[
        AppMenuEntry(
          id: 'new_session',
          label: 's3.newSession'.tr,
          icon: AppIcons.plus,
          iconColor: t.warning,
          separatorBefore: !c.canWrite,
          onTap: () => shell.openS3(h.id, createNew: true),
        ),
        AppMenuEntry(
          id: 'test',
          label: 's3.testConnection'.tr,
          icon: AppIcons.zap,
          iconColor: t.teal,
          onTap: () => testS3Host(h),
        ),
        AppMenuEntry(
          id: 'edit',
          label: 'hosts.editConfig'.tr,
          icon: AppIcons.pencil,
          iconColor: t.sky,
          onTap: () => shell.openHostEdit(hostId: h.id),
        ),
      ],
      if (c.sessionEntry != null && Get.isRegistered<SessionsController>())
        AppMenuEntry(
          id: 'close_session',
          label: 'sessions.close'.tr,
          icon: AppIcons.x,
          danger: true,
          separatorBefore: true,
          onTap: () {
            Get.find<SessionsController>().close(c.sessionEntry!);
            Navigator.of(context).pop();
          },
        ),
    ]);
  }

  void _showEntryMenu(BuildContext context, S3Controller c, S3Entry e) {
    if (e.isBucket) return;
    final t = context.tokens;
    showAppMenu(context, [
      if (e.isFile) ...[
        AppMenuEntry(
          id: 'download',
          label: 'sftp.download'.tr,
          icon: AppIcons.download,
          iconColor: t.primary,
          onTap: () => c.download(e),
        ),
        AppMenuEntry(
          id: 'presign',
          label: 's3.presignTitle'.tr,
          icon: AppIcons.link,
          iconColor: t.warning,
          onTap: () => _showObjectDetails(context, c, e),
        ),
      ],
      AppMenuEntry(
        id: 'rename',
        label: 'sftp.rename'.tr,
        icon: AppIcons.pencil,
        iconColor: t.sky,
        onTap: () => c.rename(context, e),
      ),
      if (e.isFile)
        AppMenuEntry(
          id: 'details',
          label: 'sftp.details'.tr,
          icon: AppIcons.info,
          iconColor: t.mutedForeground,
          onTap: () => _showObjectDetails(context, c, e),
        ),
      AppMenuEntry(
        id: 'copyKey',
        label: 's3.copyKey'.tr,
        icon: AppIcons.copy,
        iconColor: t.mutedForeground,
        onTap: () => c.copyKey(e),
      ),
      AppMenuEntry(
        id: 'copyUri',
        label: 's3.copyUri'.tr,
        icon: AppIcons.externalLink,
        iconColor: t.mutedForeground,
        onTap: () => c.copyS3Uri(e),
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'common.delete'.tr,
        icon: AppIcons.trash,
        danger: true,
        separatorBefore: true,
        onTap: () => c.delete(context, e),
      ),
    ]);
  }

  void _showObjectDetails(BuildContext context, S3Controller c, S3Entry e) {
    final t = context.tokens;
    final (icon, color, bg) = S3Page.visualTypeOf(e, t);
    showAppSheet<void>(
      context,
      title: e.name,
      maxWidth: 560,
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
      child: _S3ObjectDetailSheet(controller: c, entry: e),
    );
  }

  void _showAddSheet(BuildContext context, S3Controller c) {
    final t = context.tokens;
    showAppSheet<void>(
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
              title: 'sftp.upload'.tr,
              subtitle: 's3.uploadHint'.tr,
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
              title: 'sftp.newDir'.tr,
              subtitle: 's3.newDirHint'.tr,
              onTap: () {
                Navigator.of(sheetCtx).pop();
                c.createDir(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller!;
    final shell = Get.find<ShellController>();
    final transfers = Get.find<TransfersController>();
    final t = context.tokens;

    return Obx(() {
      final host = c.host;
      if (host == null) {
        return AppPage(
          title: 'S3',
          showBack: true,
          centerTitle: true,
          bordered: true,
          body: AppEmpty(icon: AppIcons.hardDrive, title: 's3.notFound'.tr),
        );
      }

      final selecting = c.selecting.value;
      final selCount = c.selected.length;
      final atRoot = c.path.value == '/';
      final searchOpen = c.searchOpen.value;
      final canWrite = c.canWrite;
      final presetLabel = 's3.preset.${host.s3Settings.preset}'.tr;
      final addrSuffix = host.s3Settings.addressing == S3Addressing.virtualHost
          ? 's3.addressingVhost'.tr
          : c.resolvedRegion;
      final subtitle = '$presetLabel · $addrSuffix';

      return PopScope(
        canPop: !selecting && !searchOpen && atRoot,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (selecting) {
            c.exitSelect();
          } else if (searchOpen) {
            c.closeSearch();
          } else {
            c.goUp();
          }
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 600;
            return AppPage(
              title: selecting
                  ? 'sftp.selectedCount'.trParams({'count': '$selCount'})
                  : host.displayName,
              subtitle: selecting ? null : subtitle,
              subtitleLeading: selecting
                  ? null
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: t.warningSoft,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        'S3',
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: t.warning,
                          height: 1.05,
                        ),
                      ),
                    ),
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
                            'sftp.selectAll'.tr,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]
                  : [
                      if (isWide && canWrite) ...[
                        Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: AppButton(
                            label: 'sftp.newDir'.tr,
                            icon: AppIcons.folderPlus,
                            variant: AppButtonVariant.secondary,
                            size: AppButtonSize.sm,
                            onPressed: () => c.createDir(context),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: AppButton(
                            label: 'sftp.upload'.tr,
                            icon: AppIcons.upload,
                            size: AppButtonSize.sm,
                            onPressed: c.upload,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (!isWide)
                        AppIconButton(
                          icon: AppIcons.search,
                          subtle: true,
                          tinted: searchOpen,
                          tooltip: 's3.filterHint'.tr,
                          onPressed: () {
                            if (searchOpen) {
                              c.closeSearch();
                            } else {
                              c.openSearch();
                            }
                          },
                        ),
                      if (!isWide) const SizedBox(width: 4),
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
              floatingActionButton: (selecting || !canWrite || isWide)
                  ? null
                  : _S3Fab(onPressed: () => _showAddSheet(context, c)),
              body: Stack(
                children: [
                  Column(
                    children: [
                      IgnorePointer(
                        ignoring: selecting,
                        child: _S3BreadcrumbBar(controller: c, isWide: isWide),
                      ),
                      if (!isWide && searchOpen && !selecting)
                        _S3InlineFilterBar(controller: c),
                      Expanded(
                        child: _S3DirectoryBody(
                          controller: c,
                          selecting: selecting,
                          isWide: isWide,
                          onEntryMenu: (ctx, e) => _showEntryMenu(ctx, c, e),
                          onDetails: (e) => _showObjectDetails(context, c, e),
                        ),
                      ),
                    ],
                  ),
                  if (selecting)
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 14,
                      child: _S3BatchBar(c),
                    ),
                ],
              ),
            );
          },
        ),
      );
    });
  }
}

class _S3BreadcrumbBar extends StatefulWidget {
  const _S3BreadcrumbBar({required this.controller, required this.isWide});

  final S3Controller controller;
  final bool isWide;

  @override
  State<_S3BreadcrumbBar> createState() => _S3BreadcrumbBarState();
}

class _S3BreadcrumbBarState extends State<_S3BreadcrumbBar> {
  final _scrollCtrl = ScrollController();
  String _lastPath = '';

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToEndIfNeeded(String currentPath) {
    if (_lastPath == currentPath) return;
    _lastPath = currentPath;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final max = _scrollCtrl.position.maxScrollExtent;
      if (max > 0) {
        _scrollCtrl.animateTo(
          max,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = widget.controller;
    final isWide = widget.isWide;
    return Obx(() {
      final path = c.path.value;
      _scrollToEndIfNeeded(path);
      final isRoot = path == '/';
      final rootMode = c.isRootMode;
      final bucket = c.currentBucket;
      final segs = c.prefixSegments;

      final crumbs = <Widget>[];
      if (rootMode) {
        crumbs.add(
          _S3CrumbPill(
            icon: AppIcons.layers,
            label: 's3.allBuckets'.tr,
            active: isRoot,
            amber: true,
            onTap: c.jumpToRootList,
          ),
        );
      }
      if (bucket != null) {
        if (crumbs.isNotEmpty) {
          crumbs.add(_CrumbSep(color: t.mutedForeground));
        }
        crumbs.add(
          _S3CrumbPill(
            icon: AppIcons.hardDrive,
            label: bucket,
            active: segs.isEmpty,
            amber: true,
            monospace: true,
            onTap: c.jumpToBucketRoot,
          ),
        );
      }
      for (var i = 0; i < segs.length; i++) {
        crumbs.add(_CrumbSep(color: t.mutedForeground));
        crumbs.add(
          _S3CrumbPill(
            label: segs[i],
            active: i == segs.length - 1,
            monospace: true,
            onTap: () => c.jumpToPrefix(i),
          ),
        );
      }

      final isMiuix = AppStyle.isMiuix(context);
      return AppSolidScope(
        child: Container(
          height: isMiuix ? 48 : 42,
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
                tooltip: 'sftp.parentDirectory'.tr,
                onPressed: isRoot ? null : c.goUp,
              ),
              Expanded(
                child: ListView(
                  controller: _scrollCtrl,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: 7,
                  ),
                  children: crumbs,
                ),
              ),
              if (isWide) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: 196,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: AppTextField(
                      controller: c.filterCtrl,
                      hint: 's3.filterHint'.tr,
                      dense: true,
                      prefix: AppIcon(
                        AppIcons.search,
                        size: 14,
                        color: t.mutedForeground,
                      ),
                      onChanged: c.setFilter,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

class _CrumbSep extends StatelessWidget {
  const _CrumbSep({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Center(
        child: AppIcon(
          AppIcons.chevronRight,
          size: 12,
          color: color.withValues(alpha: 0.65),
        ),
      ),
    );
  }
}

class _S3CrumbPill extends StatelessWidget {
  const _S3CrumbPill({
    this.icon,
    required this.label,
    required this.active,
    this.amber = false,
    this.monospace = false,
    required this.onTap,
  });

  final String? icon;
  final String label;
  final bool active;
  final bool amber;
  final bool monospace;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final Color bg;
    final Color fg;
    if (amber) {
      bg = active
          ? t.warningSoft
          : t.warning.withValues(alpha: t.isDark ? 0.08 : 0.06);
      fg = active ? t.warning : t.warning.withValues(alpha: 0.85);
    } else if (active) {
      bg = t.primaryContainer;
      fg = t.onPrimaryContainer;
    } else {
      bg = Colors.transparent;
      fg = t.mutedForeground;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          border: amber && active ? Border.all(color: t.warningRing) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppIcon(icon!, size: 12, color: fg),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontFamily: monospace ? 'JetBrains Mono' : null,
                fontSize: 12,
                fontWeight: active || amber ? FontWeight.w600 : FontWeight.w400,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _S3InlineFilterBar extends StatelessWidget {
  const _S3InlineFilterBar({required this.controller});

  final S3Controller controller;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = controller;
    return AppSolidScope(
      child: Container(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 8, AppSpacing.lg, 6),
        color: t.background,
        child: Obx(() {
          final hasQuery = c.filterQuery.value.trim().isNotEmpty;
          final hitCount = c.visible.length;
          return Row(
            children: [
              Expanded(
                child: AppTextField(
                  controller: c.filterCtrl,
                  hint: 's3.filterHint'.tr,
                  dense: true,
                  prefix: AppIcon(AppIcons.search, size: 14, color: t.primary),
                  suffix: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (hasQuery)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: AppBadge(
                            label: 's3.filterHits'.trParams({'n': '$hitCount'}),
                            tone: AppBadgeTone.primary,
                            monospace: true,
                          ),
                        ),
                      GestureDetector(
                        onTap: c.closeSearch,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: AppIcon(
                            AppIcons.x,
                            size: 14,
                            color: t.mutedForeground,
                          ),
                        ),
                      ),
                    ],
                  ),
                  onChanged: c.setFilter,
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _S3DirectoryBody extends StatelessWidget {
  const _S3DirectoryBody({
    required this.controller,
    required this.selecting,
    required this.isWide,
    required this.onEntryMenu,
    required this.onDetails,
  });

  final S3Controller controller;
  final bool selecting;
  final bool isWide;
  final void Function(BuildContext, S3Entry) onEntryMenu;
  final void Function(S3Entry) onDetails;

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
          title: 's3.loadFailed'.tr,
          message: error,
          actionLabel: 'common.retry'.tr,
          onAction: c.load,
        );
      }

      final visibleList = c.visible;
      final isRootList = c.isAtRootList;
      final showParentRow = !selecting && c.path.value != '/';
      final hasFilter = c.filterQuery.value.trim().isNotEmpty;

      if (visibleList.isEmpty && !showParentRow) {
        return AppEmpty(
          icon: isRootList ? AppIcons.layers : AppIcons.folder,
          title: hasFilter
              ? 's3.noMatches'.tr
              : (isRootList ? 's3.emptyBuckets'.tr : 'sftp.emptyDir'.tr),
          message: hasFilter ? 'hosts.noResultsMessage'.tr : null,
        );
      }

      final totalRows = visibleList.length + (showParentRow ? 1 : 0);
      final side = BorderSide(color: t.cardBorder);

      final String metaSummary;
      if (isRootList) {
        metaSummary = 's3.bucketsCount'.trParams({
          'n': '${visibleList.length}',
        });
      } else {
        final dirs = c.visibleDirCount;
        final bytes = c.visibleTotalBytes;
        final parts = <String>[
          'sftp.itemsCount'.trParams({'n': '${visibleList.length}'}),
          if (dirs > 0) 's3.dirsCount'.trParams({'n': '$dirs'}),
          if (bytes > 0) Fmt.bytes(bytes),
        ];
        metaSummary = parts.join(' · ');
      }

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
                      metaSummary,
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
                    label: S3Page._sortLabel(c.sort.value),
                    onTap: c.cycleSort,
                  ),
                  if (c.canWrite) ...[
                    const SizedBox(width: 6),
                    _MiniToolPill(
                      icon: AppIcons.circleCheck,
                      label: 'sftp.select'.tr,
                      onTap: c.enterSelect,
                    ),
                  ],
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: c.load,
              color: t.warning,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                cacheExtent: 400,
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  selecting ? AppSpacing.sm : 2,
                  AppSpacing.lg,
                  selecting ? 94 : (c.canWrite && !isWide ? 96 : 28),
                ),
                itemCount: totalRows + (isRootList ? 1 : 0),
                itemBuilder: (context, i) {
                  if (isRootList && i == totalRows) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                      child: Text(
                        's3.rootReadOnlyHint'.tr,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: t.mutedForeground,
                          height: 1.45,
                        ),
                      ),
                    );
                  }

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
                    rowWidget = _ParentDirRow(onTap: c.goUp);
                  } else {
                    final e = visibleList[showParentRow ? i - 1 : i];
                    rowWidget = _S3EntryRow(
                      entry: e,
                      controller: c,
                      selecting: selecting,
                      isWide: isWide,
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

class _S3EntryRow extends StatelessWidget {
  const _S3EntryRow({
    required this.entry,
    required this.controller,
    required this.selecting,
    required this.isWide,
    required this.onMenu,
    required this.onDetails,
  });

  final S3Entry entry;
  final S3Controller controller;
  final bool selecting;
  final bool isWide;
  final void Function(BuildContext) onMenu;
  final VoidCallback onDetails;

  String _formatBucketDate(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final (icon, color, bg) = S3Page.visualTypeOf(e, t);
    final extBadge = e.extensionBadge;
    final timeStr = e.modified != null ? Fmt.relativeTime(e.modified!) : '';

    Widget buildRow(bool selected) => Material(
      color: selecting && selected ? t.accent : Colors.transparent,
      child: Builder(
        builder: (itemContext) => InkWell(
          onTap: () {
            if (selecting && !e.isBucket) {
              controller.toggleSelect(e.name);
            } else if (!e.isFile) {
              controller.enter(e);
            } else {
              onDetails();
            }
          },
          onLongPress: (selecting || e.isBucket)
              ? null
              : () => onMenu(itemContext),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
            child: Row(
              children: [
                if (selecting && !e.isBucket) ...[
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
                        e.isDir ? '${e.name}/' : e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (e.isBucket)
                        Text(
                          e.modified != null
                              ? 's3.bucketCreatedAt'.trParams({
                                  'date': _formatBucketDate(e.modified!),
                                })
                              : 's3.bucketLabel'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: e.modified != null
                                ? 'JetBrains Mono'
                                : null,
                            fontSize: 11.5,
                            color: t.mutedForeground,
                          ),
                        )
                      else if (e.isDir)
                        Text(
                          's3.folderPrefix'.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: t.mutedForeground,
                          ),
                        )
                      else
                        Row(
                          children: [
                            if (extBadge.isNotEmpty) ...[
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
                                  extBadge,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: t.mutedForeground,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                isWide
                                    ? (e.contentType ?? e.key)
                                    : (timeStr.isEmpty
                                          ? Fmt.bytes(e.size)
                                          : '${Fmt.bytes(e.size)} · $timeStr'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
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
                if (isWide && !selecting && e.isFile) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 72,
                    child: Text(
                      Fmt.bytes(e.size),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11.5,
                        color: t.foreground.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                  if (e.modified != null) ...[
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 108,
                      child: Text(
                        Fmt.dateTime(e.modified!),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          color: t.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  AppIconButton(
                    icon: AppIcons.link,
                    size: 30,
                    iconSize: 14,
                    color: t.warning,
                    tooltip: 's3.presignTitle'.tr,
                    onPressed: onDetails,
                  ),
                  AppIconButton(
                    icon: AppIcons.download,
                    size: 30,
                    iconSize: 14,
                    color: t.primary,
                    tooltip: 'sftp.download'.tr,
                    onPressed: () => controller.download(e),
                  ),
                ] else if (!selecting && !e.isFile)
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

    if (!selecting || e.isBucket) return buildRow(false);
    return Obx(() => buildRow(controller.isSelected(e.name)));
  }
}

/// 对象详情 + SigV4 预签名临时外链分享弹层（视觉稿 S4）。
class _S3ObjectDetailSheet extends StatefulWidget {
  const _S3ObjectDetailSheet({required this.controller, required this.entry});

  final S3Controller controller;
  final S3Entry entry;

  @override
  State<_S3ObjectDetailSheet> createState() => _S3ObjectDetailSheetState();
}

class _S3ObjectDetailSheetState extends State<_S3ObjectDetailSheet> {
  static const List<(Duration, String)> _expiries = [
    (Duration(minutes: 15), 's3.exp15m'),
    (Duration(hours: 1), 's3.exp1h'),
    (Duration(hours: 24), 's3.exp24h'),
    (Duration(days: 7), 's3.exp7d'),
  ];

  int _expiryIndex = 1; // 默认 1 小时
  S3ObjectDetail? _detail;
  bool _loadingDetail = true;
  String? _presignUrl;
  String? _presignError;
  bool _loadingPresign = true;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
    _refreshPresign();
  }

  Future<void> _fetchDetail() async {
    final detail = await widget.controller.loadDetail(widget.entry);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loadingDetail = false;
    });
  }

  Future<void> _refreshPresign() async {
    setState(() {
      _loadingPresign = true;
      _presignError = null;
    });
    try {
      final url = await widget.controller.presignUrl(
        widget.entry,
        _expiries[_expiryIndex].$1,
      );
      if (!mounted) return;
      setState(() {
        _presignUrl = url;
        _loadingPresign = false;
      });
    } on EngineException catch (e) {
      if (!mounted) return;
      setState(() {
        _presignUrl = null;
        _presignError = e.message;
        _loadingPresign = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _presignUrl = null;
        _presignError = '$e';
        _loadingPresign = false;
      });
    }
  }

  void _selectExpiry(int index) {
    if (_expiryIndex == index) return;
    setState(() => _expiryIndex = index);
    _refreshPresign();
  }

  String _formatFullTimestamp(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = widget.entry;
    final c = widget.controller;
    final size = _detail?.size ?? e.size;
    final contentType =
        _detail?.contentType ??
        e.contentType ??
        (_loadingDetail ? '…' : 'application/octet-stream');
    final etag = _detail?.etag ?? e.etag;
    final modified = _detail?.modified ?? e.modified;

    final rows = <Widget>[
      _DetailRow(label: 's3.objectKey'.tr, value: e.key, copyable: true),
      _DetailRow(label: 'S3 URI', value: e.s3Uri, copyable: true),
      _DetailRow(
        label: 'sftp.size'.tr,
        value: '${Fmt.bytes(size)} ($size B)',
        monospace: true,
      ),
      _DetailRow(
        label: 's3.contentType'.tr,
        value: contentType,
        monospace: true,
      ),
      if (etag != null && etag.isNotEmpty)
        _DetailRow(label: 'ETag', value: etag, copyable: true),
      if (modified != null)
        _DetailRow(
          label: 'sftp.modified'.tr,
          value: _formatFullTimestamp(modified),
          monospace: true,
        ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSolidScope(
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
                const SizedBox(height: AppSpacing.md),

                // ── 预签名临时外链模块 ──
                AppSolidScope(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t.warning.withValues(
                        alpha: t.isDark ? 0.10 : 0.06,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: t.warningRing),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            AppIcon(AppIcons.link, size: 15, color: t.warning),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                's3.presignTitle'.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: t.foreground,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const AppBadge(
                              label: 'SigV4',
                              tone: AppBadgeTone.warning,
                              monospace: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (var i = 0; i < _expiries.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(
                                child: Material(
                                  color: _expiryIndex == i ? t.warning : t.card,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: BorderSide(
                                      color: _expiryIndex == i
                                          ? t.warning
                                          : t.cardBorder,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => _selectExpiry(i),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 6,
                                      ),
                                      child: Text(
                                        _expiries[i].$2.tr,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: _expiryIndex == i
                                              ? Colors.white
                                              : t.foreground,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: t.recessed,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: t.cardBorder),
                          ),
                          child: _loadingPresign
                              ? Text(
                                  's3.presignGenerating'.tr,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: t.mutedForeground,
                                  ),
                                )
                              : _presignError != null
                              ? Text(
                                  _presignError!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: t.destructive,
                                    height: 1.35,
                                  ),
                                )
                              : Text(
                                  _presignUrl ?? '',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11,
                                    color: t.foreground,
                                    height: 1.35,
                                  ),
                                ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: AppButton(
                                label: 's3.presignCopy'.tr,
                                icon: AppIcons.copy,
                                size: AppButtonSize.sm,
                                expanded: true,
                                disabled: _presignUrl == null,
                                onPressed: () {
                                  final url = _presignUrl;
                                  if (url == null) return;
                                  Clipboard.setData(ClipboardData(text: url));
                                  AppToast.success(
                                    's3.presignCopied'.trParams({
                                      'exp': _expiries[_expiryIndex].$2.tr,
                                    }),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: AppButton(
                                label: 's3.presignShare'.tr,
                                icon: AppIcons.share,
                                variant: AppButtonVariant.secondary,
                                size: AppButtonSize.sm,
                                expanded: true,
                                disabled: _presignUrl == null,
                                onPressed: () {
                                  final url = _presignUrl;
                                  if (url == null) return;
                                  shareText(url, subject: e.name);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              flex: 14,
              child: AppButton(
                label: 'sftp.download'.tr,
                icon: AppIcons.download,
                size: AppButtonSize.sm,
                expanded: true,
                onPressed: () {
                  Navigator.of(context).pop();
                  c.download(e);
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              flex: 10,
              child: AppButton(
                label: 'sftp.rename'.tr,
                variant: AppButtonVariant.secondary,
                size: AppButtonSize.sm,
                expanded: true,
                onPressed: () {
                  Navigator.of(context).pop();
                  c.rename(context, e);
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
                c.delete(context, e);
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _ParentDirRow extends StatelessWidget {
  const _ParentDirRow({required this.onTap});

  final VoidCallback onTap;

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
                        'sftp.parentDirectory'.tr,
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

class _S3Fab extends StatelessWidget {
  const _S3Fab({required this.onPressed});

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
          label: 'sftp.fabLabel'.tr,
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
              AppIcon(AppIcons.plus, size: 18, color: mc.onPrimary),
              const SizedBox(width: 7),
              MiuixText(
                'sftp.fabLabel'.tr,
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
          icon: AppIcon(AppIcons.plus, size: 18, color: t.primaryForeground),
          label: Text(
            'sftp.fabLabel'.tr,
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
        icon: AppIcon(AppIcons.plus, size: 18, color: t.primaryForeground),
        label: Text(
          'sftp.fabLabel'.tr,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _S3BatchBar extends StatelessWidget {
  const _S3BatchBar(this.c);

  final S3Controller c;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Obx(() {
      final count = c.selected.length;
      final fileCount = c.selectedFileCount;
      final totalBytes = c.selectedTotalBytes;
      final row = Row(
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
            onPressed: count == 0 ? null : () => c.batchDelete(context),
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
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: copyable ? 6 : 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 74,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: t.mutedForeground),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: copyable || monospace ? 'JetBrains Mono' : null,
                fontSize: 12,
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
