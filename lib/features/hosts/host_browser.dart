import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../ui/badge.dart';
import '../../ui/chip.dart';
import '../../ui/feedback.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'host_actions.dart';

/// 主机浏览器：协议筛选片 + 按 host_groups 分组的可折叠列表（§5.1）。
///
/// 紧凑壳主机页与平板侧栏共用同一个组件；[dense] 只调整内缩与信息密度，
/// 分组/筛选/交互语义完全同源（双端、手机/平板一致性硬规则）。
class HostBrowser extends StatelessWidget {
  const HostBrowser({super.key, this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    return Obx(() {
      if (hosts.loading.value && hosts.hosts.isEmpty) {
        return _BrowserSkeleton(dense: dense);
      }
      if (hosts.hosts.isEmpty) {
        return dense
            ? const _DenseEmpty(messageKey: 'hosts.emptyTitle')
            : _fullEmpty();
      }

      final views = hosts.grouped;
      return Column(
        children: [
          _FilterChips(hosts: hosts, dense: dense),
          Expanded(
            child: views.isEmpty
                ? (dense
                      ? const _DenseEmpty(messageKey: 'hosts.noResults')
                      : AppEmpty(
                          icon: AppIcons.search,
                          title: 'hosts.noResults'.tr,
                          message: 'hosts.noResultsMessage'.tr,
                        ))
                : CustomScrollView(
                    slivers: [
                      for (final view in views)
                        _GroupSection(view: view, dense: dense),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          // dock 净空：内容可滚到悬浮 dock 下方，resting 不遮。
                          height: (dense ? AppSpacing.md : AppSpacing.lg) +
                              DockInsetScope.of(context),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    });
  }

  Widget _fullEmpty() {
    return AppEmpty(
      icon: AppIcons.server,
      title: 'hosts.emptyTitle'.tr,
      message: 'hosts.emptyMessage'.tr,
      actionLabel: 'hosts.add'.tr,
      onAction: () => Get.find<ShellController>().openHostEdit(),
    );
  }
}

class _DenseEmpty extends StatelessWidget {
  const _DenseEmpty({required this.messageKey});

  final String messageKey;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          messageKey.tr,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

/// 一行筛选片：全部 + 数据里出现过的协议。横向可滚，不换行。
class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.hosts, required this.dense});

  final HostsController hosts;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final padding = dense ? AppSpacing.md : AppSpacing.lg;
    final chips = <Widget>[
      AppFilterChip(
        label: '${'hosts.filterAll'.tr} ${hosts.matchedCount}',
        selected: hosts.kindFilter.value == null,
        onTap: () => hosts.setKindFilter(null),
      ),
      for (final kind in hosts.presentKinds)
        AppFilterChip(
          label: kind.label,
          selected: hosts.kindFilter.value == kind,
          onTap: () => hosts.setKindFilter(kind),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 0, padding, AppSpacing.sm),
      child: SizedBox(
        height: 32,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
          itemBuilder: (_, i) => chips[i],
        ),
      ),
    );
  }
}

/// 一个分组：吸顶组头 + 展开时的主机行。空分组在未筛选时保留（与桌面端一致）。
///
/// 用 [SliverMainAxisGroup] 把组头与组内行绑在同一滚动区间：pinned 组头
/// 只在本组范围内吸顶，下一组到达时被自然推走；组结束即随组滚出，
/// 不会越过组边界继续钉在顶部。
///
/// 展开/收起走 [SizeTransition] 高度过渡（200ms easeOutCubic，reduceMotion 直切）：
/// [SliverList] 的每个 item 按同一进度缩放主轴高度，scroll extent 随之平滑变化，
/// 下方分组自然让位/回位；组头 chevron 同步旋转 90°、folder 图标淡入淡出。
class _GroupSection extends StatefulWidget {
  const _GroupSection({required this.view, required this.dense});

  final HostGroupView view;
  final bool dense;

  @override
  State<_GroupSection> createState() => _GroupSectionState();
}

class _GroupSectionState extends State<_GroupSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.normal,
      value: widget.view.expanded ? 1 : 0,
    );
    _curved = CurvedAnimation(parent: _controller, curve: AppMotion.curve);
  }

  @override
  void didUpdateWidget(covariant _GroupSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.expanded != widget.view.expanded) {
      // reduceMotion：直切到目标值，不走动画（§7.3）。
      final duration = AppMotion.of(context, AppMotion.normal);
      if (duration == Duration.zero) {
        _controller.value = widget.view.expanded ? 1 : 0;
      } else if (widget.view.expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    final view = widget.view;
    final t = context.tokens;
    final title = view.title.isEmpty ? 'hosts.ungrouped'.tr : view.title;
    final outerIndent = widget.dense ? AppSpacing.sm : AppSpacing.md;
    // AppListItem 内部 16 + 协议徽标 28 + 间距 12 = 56；再加行外缩进。
    final dividerIndent = outerIndent + 56;
    return SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _GroupHeaderDelegate(
            title: title,
            count: view.count,
            expanded: view.expanded,
            background: t.background,
            onTap: () => hosts.toggleGroup(view.group.id),
            onMenu: view.group.id == -1
                ? null
                : (ctx) => showGroupMenu(ctx, view.group),
          ),
        ),
        if (view.hosts.isNotEmpty)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              Widget item;
              if (index.isOdd) {
                item = Divider(
                  height: 1,
                  indent: dividerIndent,
                  endIndent: AppSpacing.lg,
                );
              } else {
                item = Padding(
                  padding: EdgeInsets.only(left: outerIndent),
                  child: _HostTile(host: view.hosts[index ~/ 2], dense: widget.dense),
                );
              }
              return SizeTransition(
                axis: Axis.vertical,
                sizeFactor: _curved,
                child: item,
              );
            }, childCount: view.hosts.length * 2 - 1),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: widget.dense ? AppSpacing.xs : AppSpacing.sm),
        ),
      ],
    );
  }
}

/// 吸顶组头的 header delegate：固定 44pt，不透明页面底色盖住滚过的行；
/// 有内容从下方滚过（[overlapsContent]）时底边补一条分隔线，
/// 让「浮起」的组头与行内容有明确边界。
class _GroupHeaderDelegate extends SliverPersistentHeaderDelegate {
  _GroupHeaderDelegate({
    required this.title,
    required this.count,
    required this.expanded,
    required this.background,
    required this.onTap,
    this.onMenu,
  });

  final String title;
  final int count;
  final bool expanded;
  final Color background;
  final VoidCallback onTap;

  /// 分组菜单（重命名 / 删除）；null = 不显示（未分组占位）。
  /// 传触发控件自身 context 作锚点（玻璃体系锚定弹层需要）。
  final void Function(BuildContext)? onMenu;

  static const _height = 44.0;

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        border: overlapsContent
            ? Border(bottom: BorderSide(color: context.tokens.border))
            : null,
      ),
      child: _GroupHeader(
        title: title,
        count: count,
        expanded: expanded,
        onTap: onTap,
        onMenu: onMenu,
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _GroupHeaderDelegate oldDelegate) {
    return title != oldDelegate.title ||
        count != oldDelegate.count ||
        expanded != oldDelegate.expanded ||
        background != oldDelegate.background ||
        // 列表位置对应的分组可能变化（如删组后同名组补位），闭包随之更换，
        // 不能只比值：否则吸顶态会点到旧分组。
        onTap != oldDelegate.onTap ||
        onMenu != oldDelegate.onMenu;
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.onTap,
    this.onMenu,
  });

  final String title;
  final int count;
  final bool expanded;
  final VoidCallback onTap;
  final void Function(BuildContext)? onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final motion = AppMotion.of(context, AppMotion.normal);
    return Semantics(
      button: true,
      label: '$title, $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onMenu == null ? null : () => onMenu!(context),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              children: [
                // chevron 展开时旋转 90°（right → down），与组内容高度过渡同步。
                AnimatedRotation(
                  turns: expanded ? 0.25 : 0,
                  duration: motion,
                  curve: AppMotion.curve,
                  child: AppIcon(
                    AppIcons.chevronRight,
                    size: AppIconSize.sm,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                // folder → folderOpen 淡入淡出，避免图标硬切。
                AnimatedSwitcher(
                  duration: motion,
                  switchInCurve: AppMotion.curve,
                  switchOutCurve: AppMotion.curve,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: child,
                  ),
                  child: AppIcon(
                    expanded ? AppIcons.folderOpen : AppIcons.folder,
                    key: ValueKey(expanded),
                    size: AppIconSize.md,
                    color: t.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '$count',
                  style: textTheme.labelSmall?.copyWith(
                    color: t.mutedForeground,
                  ),
                ),
                if (onMenu != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _GroupMenuButton(onTap: onMenu!),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 组头右侧的 ⋯ 菜单按钮：点击弹出分组菜单（重命名 / 删除）。
/// 用 [Builder] 取自身矩形作锚点，菜单在经典体系走底部弹层、玻璃体系走锚定弹层。
class _GroupMenuButton extends StatelessWidget {
  const _GroupMenuButton({required this.onTap});

  final void Function(BuildContext) onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Builder(
      builder: (btnContext) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(btnContext),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: AppIcon(
              AppIcons.ellipsisVertical,
              size: AppIconSize.sm,
              color: t.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

class _HostTile extends StatelessWidget {
  const _HostTile({required this.host, required this.dense});

  final HostRow host;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    final lastMs = hosts.lastConnectedMs(host.id);
    final address = _displayEndpoint(host);
    final detail = host.connectable
        ? '$address · ${hostAuthLabel(host)}'
        : address;
    return AppListItem(
      title: host.displayName,
      leading: _KindTile(kind: host.kind),
      titleWidget: Row(
        children: [
          Flexible(
            child: Text(
              host.displayName,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            detail,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (lastMs != null && !dense)
            Text(
              Fmt.relativeTime(DateTime.fromMillisecondsSinceEpoch(lastMs)),
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ],
      ),
      trailing: host.connectable
          ? null
          : AppBadge(label: 'hosts.desktopOnly'.tr),
      onTap: () => Get.find<ShellController>().connectHost(host),
      onLongPress: () => showHostMenu(context, host),
    );
  }
}

/// 协议徽标：26–28px 的小方块 + 缩写（SSH / SFTP / S3 / DAV / RDP…）。
/// 它不是图标字体，而是可扫读的协议标记；完整名称在筛选片里。
class _KindTile extends StatelessWidget {
  const _KindTile({required this.kind});

  final String kind;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.secondary,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _kindTileLabel(kind),
            maxLines: 1,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: t.mutedForeground,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// 列表副标题里的地址：S3 / WebDAV 的 hostname 本身就是端点 URL，
/// 串口是设备路径，EasyTier 是网络名 —— 这几种不再拼 `user@host:port`
/// （与桌面端 `Host::address()` 同口径）。ssh/sftp 等仍保留完整 endpoint。
String _displayEndpoint(HostRow host) {
  return switch (HostKind.fromStrOrDefault(host.kind)) {
    HostKind.s3 ||
    HostKind.webdav ||
    HostKind.serial ||
    HostKind.easyTier => host.hostname,
    _ => host.endpoint,
  };
}

String _kindTileLabel(String raw) {
  return switch (HostKind.fromStrOrDefault(raw)) {
    HostKind.ssh => 'SSH',
    HostKind.sftp => 'SFTP',
    HostKind.ftp => 'FTP',
    HostKind.s3 => 'S3',
    HostKind.webdav => 'DAV',
    HostKind.vnc => 'VNC',
    HostKind.rdp => 'RDP',
    HostKind.telnet => 'TEL',
    HostKind.serial => 'SER',
    HostKind.easyTier => 'ET',
  };
}

class _BrowserSkeleton extends StatelessWidget {
  const _BrowserSkeleton({required this.dense});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(dense ? AppSpacing.md : AppSpacing.lg),
      children: const [
        AppSkeleton(height: 32),
        SizedBox(height: AppSpacing.md),
        AppSkeleton(height: 56),
        SizedBox(height: AppSpacing.md),
        AppSkeleton(height: 56),
        SizedBox(height: AppSpacing.md),
        AppSkeleton(height: 56),
      ],
    );
  }
}
