import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:get/get.dart';

import '../../domain/webdav.dart';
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
import '../hosts/host_actions.dart';
import 'webdav_controller.dart';

export 'webdav_controller.dart';

/// WebDAV 文件浏览器（手机单栏 + 平板宽栏自适应，默认 Material / MIUIX 同源）。
///
/// 沿用 SFTP / S3 触控骨架（面包屑、内联 `..` 返回、多选批量浮条、悬浮新建/上传胶囊），
/// 面向真实 WebDAV 目录树（MKCOL / MOVE / DELETE / PROPFIND / 流式上传下载），
/// 去 POSIX 化（无权限位/属主列）并支持 RFC 4331 配额展示与完整访问 URL 复制。
class WebdavPage extends StatefulWidget {
  const WebdavPage({super.key});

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
    WebdavEntry entry,
    AppTokens t,
  ) {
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

  static String _sortLabel(WebdavSort sort) => switch (sort) {
    WebdavSort.name => 'sftp.sortName'.tr,
    WebdavSort.size => 'sftp.sortSize'.tr,
    WebdavSort.time => 'sftp.sortTime'.tr,
  };

  @override
  State<WebdavPage> createState() => _WebdavPageState();
}

class _WebdavPageState extends State<WebdavPage> {
  late final String _tag = 'webdav_${identityHashCode(this)}';
  WebdavController? _controller;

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
      WebdavController(
        initialHostId: hostId,
        initialPath: initialPath,
        initialSessionId: sessionId,
      ),
      tag: _tag,
    );
  }

  @override
  void dispose() {
    if (Get.isRegistered<WebdavController>(tag: _tag)) {
      Get.delete<WebdavController>(tag: _tag);
    }
    super.dispose();
  }

  void _showMenu(BuildContext context, WebdavController c) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    final h = c.host;
    final home = c.homePath;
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
      if (home != '/' && c.path.value != home)
        AppMenuEntry(
          id: 'home',
          label: 'webdav.jumpHome'.tr,
          icon: AppIcons.folderOpen,
          iconColor: t.teal,
          onTap: c.jumpToHome,
        ),
      AppMenuEntry(
        id: 'sortName',
        label: 'sftp.sortName'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == WebdavSort.name,
        separatorBefore: true,
        onTap: () => c.setSort(WebdavSort.name),
      ),
      AppMenuEntry(
        id: 'sortSize',
        label: 'sftp.sortSize'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == WebdavSort.size,
        onTap: () => c.setSort(WebdavSort.size),
      ),
      AppMenuEntry(
        id: 'sortTime',
        label: 'sftp.sortTime'.tr,
        icon: AppIcons.arrowUpDown,
        checked: c.sort.value == WebdavSort.time,
        onTap: () => c.setSort(WebdavSort.time),
      ),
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
          label: 'webdav.newSession'.tr,
          icon: AppIcons.plus,
          iconColor: t.teal,
          onTap: () => shell.openWebdav(h.id, createNew: true),
        ),
        AppMenuEntry(
          id: 'test',
          label: 'webdav.testConnection'.tr,
          icon: AppIcons.zap,
          iconColor: t.teal,
          onTap: () => testWebdavHost(h),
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

  void _showEntryMenu(BuildContext context, WebdavController c, WebdavEntry e) {
    final t = context.tokens;
    showAppMenu(context, [
      if (e.isFile)
        AppMenuEntry(
          id: 'download',
          label: 'sftp.download'.tr,
          icon: AppIcons.download,
          iconColor: t.primary,
          onTap: () => c.download(e),
        ),
      AppMenuEntry(
        id: 'rename',
        label: 'sftp.rename'.tr,
        icon: AppIcons.pencil,
        iconColor: t.sky,
        onTap: () => c.rename(context, e),
      ),
      AppMenuEntry(
        id: 'details',
        label: 'sftp.details'.tr,
        icon: AppIcons.info,
        iconColor: t.mutedForeground,
        onTap: () => _showEntryDetails(context, c, e),
      ),
      AppMenuEntry(
        id: 'copyPath',
        label: 'sftp.copyPath'.tr,
        icon: AppIcons.copy,
        iconColor: t.mutedForeground,
        onTap: () => c.copyPath(e),
      ),
      AppMenuEntry(
        id: 'copyUrl',
        label: 'webdav.copyUrl'.tr,
        icon: AppIcons.externalLink,
        iconColor: t.mutedForeground,
        onTap: () => c.copyUrl(e),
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

  void _showEntryDetails(
    BuildContext context,
    WebdavController c,
    WebdavEntry e,
  ) {
    final t = context.tokens;
    final (icon, color, bg) = WebdavPage.visualTypeOf(e, t);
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
      child: _WebdavDetailSheet(controller: c, entry: e),
    );
  }

  void _showAddSheet(BuildContext context, WebdavController c) {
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
              subtitle: 'webdav.uploadHint'.tr,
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
              subtitle: 'webdav.newDirHint'.tr,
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
          title: 'WebDAV',
          showBack: true,
          centerTitle: true,
          bordered: true,
          body: AppEmpty(icon: AppIcons.cloud, title: 'webdav.notFound'.tr),
        );
      }

      final selecting = c.selecting.value;
      final selCount = c.selected.length;
      final atRoot = c.path.value == '/';
      final searchOpen = c.searchOpen.value;
      final badgeLabel = webdavAuthLabel(c.effectiveAuthMode);
      final subtitle = displayWebdavEndpoint(host.hostname);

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
                        color: t.tealSoft,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        badgeLabel,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: t.teal,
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
                      if (isWide) ...[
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
                          tooltip: 'webdav.filterHint'.tr,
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
              floatingActionButton: (selecting || isWide)
                  ? null
                  : _WebdavFab(onPressed: () => _showAddSheet(context, c)),
              body: Stack(
                children: [
                  Column(
                    children: [
                      IgnorePointer(
                        ignoring: selecting,
                        child: _WebdavBreadcrumbBar(
                          controller: c,
                          isWide: isWide,
                        ),
                      ),
                      if (!isWide && searchOpen && !selecting)
                        _WebdavInlineFilterBar(controller: c),
                      Expanded(
                        child: _WebdavDirectoryBody(
                          controller: c,
                          selecting: selecting,
                          isWide: isWide,
                          onEntryMenu: (ctx, e) => _showEntryMenu(ctx, c, e),
                          onDetails: (e) => _showEntryDetails(context, c, e),
                        ),
                      ),
                    ],
                  ),
                  if (selecting)
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 14,
                      child: _WebdavBatchBar(c),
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

class _WebdavBreadcrumbBar extends StatefulWidget {
  const _WebdavBreadcrumbBar({required this.controller, required this.isWide});

  final WebdavController controller;
  final bool isWide;

  @override
  State<_WebdavBreadcrumbBar> createState() => _WebdavBreadcrumbBarState();
}

class _WebdavBreadcrumbBarState extends State<_WebdavBreadcrumbBar> {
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
      final segs = c.segments;

      final crumbs = <Widget>[
        _WebdavCrumbPill(
          icon: AppIcons.cloud,
          label: '/',
          active: isRoot,
          teal: true,
          monospace: true,
          onTap: c.jumpToRoot,
        ),
      ];
      for (var i = 0; i < segs.length; i++) {
        crumbs.add(_CrumbSep(color: t.mutedForeground));
        crumbs.add(
          _WebdavCrumbPill(
            label: segs[i],
            active: i == segs.length - 1,
            monospace: true,
            onTap: () => c.jumpToSegment(i),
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
                      hint: 'webdav.filterHint'.tr,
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

class _WebdavCrumbPill extends StatelessWidget {
  const _WebdavCrumbPill({
    this.icon,
    required this.label,
    required this.active,
    this.teal = false,
    this.monospace = false,
    required this.onTap,
  });

  final String? icon;
  final String label;
  final bool active;
  final bool teal;
  final bool monospace;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final Color bg;
    final Color fg;
    if (teal) {
      bg = active
          ? t.tealSoft
          : t.teal.withValues(alpha: t.isDark ? 0.08 : 0.06);
      fg = active ? t.teal : t.teal.withValues(alpha: 0.85);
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
          border: teal && active ? Border.all(color: t.tealRing) : null,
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
                fontWeight: active || teal ? FontWeight.w600 : FontWeight.w400,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WebdavInlineFilterBar extends StatelessWidget {
  const _WebdavInlineFilterBar({required this.controller});

  final WebdavController controller;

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
                  hint: 'webdav.filterHint'.tr,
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

class _WebdavDirectoryBody extends StatelessWidget {
  const _WebdavDirectoryBody({
    required this.controller,
    required this.selecting,
    required this.isWide,
    required this.onEntryMenu,
    required this.onDetails,
  });

  final WebdavController controller;
  final bool selecting;
  final bool isWide;
  final void Function(BuildContext, WebdavEntry) onEntryMenu;
  final void Function(WebdavEntry) onDetails;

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
          title: 'webdav.loadFailed'.tr,
          message: error,
          actionLabel: 'common.retry'.tr,
          onAction: c.load,
        );
      }

      final visibleList = c.visible;
      final showParentRow = !selecting && c.path.value != '/';
      final hasFilter = c.filterQuery.value.trim().isNotEmpty;

      if (visibleList.isEmpty && !showParentRow) {
        return AppEmpty(
          icon: AppIcons.folder,
          title: hasFilter ? 'webdav.noMatches'.tr : 'sftp.emptyDir'.tr,
          message: hasFilter ? 'hosts.noResultsMessage'.tr : null,
        );
      }

      final totalRows = visibleList.length + (showParentRow ? 1 : 0);
      final side = BorderSide(color: t.cardBorder);

      final dirs = c.visibleDirCount;
      final bytes = c.visibleTotalBytes;
      final quota = c.quota.value;
      final parts = <String>[
        'sftp.itemsCount'.trParams({'n': '${visibleList.length}'}),
        if (dirs > 0) 's3.dirsCount'.trParams({'n': '$dirs'}),
        if (bytes > 0) Fmt.bytes(bytes),
        if (quota != null && quota.totalBytes != null && quota.totalBytes! > 0)
          'webdav.quotaSummary'.trParams({
            'used': Fmt.bytes(quota.usedBytes),
            'total': Fmt.bytes(quota.totalBytes!),
          }),
      ];
      final metaSummary = parts.join(' · ');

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
                    label: WebdavPage._sortLabel(c.sort.value),
                    onTap: c.cycleSort,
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
            child: RefreshIndicator(
              onRefresh: c.load,
              color: t.teal,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                cacheExtent: 400,
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  selecting ? AppSpacing.sm : 2,
                  AppSpacing.lg,
                  selecting ? 94 : (!isWide ? 96 : 28),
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
                    rowWidget = _ParentDirRow(onTap: c.goUp);
                  } else {
                    final e = visibleList[showParentRow ? i - 1 : i];
                    rowWidget = _WebdavEntryRow(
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

class _WebdavEntryRow extends StatelessWidget {
  const _WebdavEntryRow({
    required this.entry,
    required this.controller,
    required this.selecting,
    required this.isWide,
    required this.onMenu,
    required this.onDetails,
  });

  final WebdavEntry entry;
  final WebdavController controller;
  final bool selecting;
  final bool isWide;
  final void Function(BuildContext) onMenu;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final e = entry;
    final (icon, color, bg) = WebdavPage.visualTypeOf(e, t);
    final extBadge = e.extensionBadge;
    final mtime = e.modified != null ? Fmt.relativeTime(e.modified!) : '';

    final String subtitle;
    if (e.isDir) {
      subtitle = mtime.isNotEmpty ? mtime : 'WebDAV';
    } else {
      subtitle = mtime.isNotEmpty
          ? '${Fmt.bytes(e.size)} · $mtime'
          : Fmt.bytes(e.size);
    }

    Widget buildRow(bool checked) => Builder(
      builder: (itemContext) => Material(
        color: checked
            ? t.primary.withValues(alpha: t.isDark ? 0.14 : 0.08)
            : Colors.transparent,
        child: InkWell(
          onTap: () {
            if (selecting) {
              controller.toggleSelect(e.name);
            } else if (e.isDir) {
              controller.enter(e);
            } else {
              onDetails();
            }
          },
          onLongPress: selecting ? null : () => onMenu(itemContext),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                if (selecting) ...[
                  AppIcon(
                    checked ? AppIcons.circleCheck : AppIcons.file,
                    size: 18,
                    color: checked ? t.primary : t.mutedForeground,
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
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.isDir ? '${e.name}/' : e.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: e.isDir
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: t.foreground,
                              ),
                            ),
                          ),
                          if (extBadge.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: t.well,
                                borderRadius: BorderRadius.circular(5),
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
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 11,
                          color: t.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!selecting && e.isFile) ...[
                  if (isWide) ...[
                    AppIconButton(
                      icon: AppIcons.info,
                      size: 30,
                      iconSize: 15,
                      color: t.mutedForeground,
                      tooltip: 'sftp.details'.tr,
                      onPressed: onDetails,
                    ),
                    const SizedBox(width: 2),
                  ],
                  AppIconButton(
                    icon: AppIcons.download,
                    size: 32,
                    iconSize: 17,
                    color: t.primary,
                    tooltip: 'sftp.download'.tr,
                    onPressed: () => controller.download(e),
                  ),
                ] else if (!selecting && e.isDir)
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
    return Obx(() => buildRow(controller.isSelected(e.name)));
  }
}

/// WebDAV 文件/目录详情弹层（平板居中限宽 + 底部操作栏固定不裁剪）。
class _WebdavDetailSheet extends StatefulWidget {
  const _WebdavDetailSheet({required this.controller, required this.entry});

  final WebdavController controller;
  final WebdavEntry entry;

  @override
  State<_WebdavDetailSheet> createState() => _WebdavDetailSheetState();
}

class _WebdavDetailSheetState extends State<_WebdavDetailSheet> {
  WebdavEntry? _detail;
  bool _loadingDetail = true;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  Future<void> _fetchDetail() async {
    final detail = await widget.controller.loadDetail(widget.entry);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loadingDetail = false;
    });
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
    final created = _detail?.created ?? e.created;
    final fullUrl = c.entryUrl(e);

    final rows = <Widget>[
      _DetailRow(label: 'sftp.fullPath'.tr, value: e.path, copyable: true),
      _DetailRow(label: 'webdav.url'.tr, value: fullUrl, copyable: true),
      if (e.isFile) ...[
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
      ],
      if (etag != null && etag.isNotEmpty)
        _DetailRow(label: 'ETag', value: etag, copyable: true),
      if (modified != null)
        _DetailRow(
          label: 'sftp.modified'.tr,
          value: _formatFullTimestamp(modified),
          monospace: true,
        ),
      if (created != null)
        _DetailRow(
          label: 'webdav.createdAt'.tr,
          value: _formatFullTimestamp(created),
          monospace: true,
        ),
    ];

    return Column(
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
            if (e.isFile) ...[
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
            ],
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

class _WebdavFab extends StatelessWidget {
  const _WebdavFab({required this.onPressed});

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
              AppIcon(
                AppIcons.plus,
                size: 18,
                color: mc.onPrimary,
                preserveColor: true,
              ),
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
          icon: AppIcon(
            AppIcons.plus,
            size: 18,
            color: t.primaryForeground,
            preserveColor: true,
          ),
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
        icon: AppIcon(
          AppIcons.plus,
          size: 18,
          color: t.primaryForeground,
          preserveColor: true,
        ),
        label: Text(
          'sftp.fabLabel'.tr,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _WebdavBatchBar extends StatelessWidget {
  const _WebdavBatchBar(this.c);

  final WebdavController c;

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
