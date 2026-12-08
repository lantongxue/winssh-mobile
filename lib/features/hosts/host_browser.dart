import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/chip.dart';
import '../../ui/feedback.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/surface.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import 'host_actions.dart';

/// 主机浏览器（V2）：协议/活跃筛选片 + 后台活跃会话回切条 + 暖珊瑚吸顶分组头 + 圆角分组卡片。
///
/// 紧凑壳主机页与平板侧栏共用同一个组件；[dense] 只调整内缩与信息密度，
/// 分组/筛选/交互语义完全同源（双端、手机/平板一致性硬规则）。
class HostBrowser extends StatelessWidget {
  const HostBrowser({super.key, this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    final sessions = Get.find<SessionsController>();
    return Obx(() {
      if (hosts.loading.value && hosts.hosts.isEmpty) {
        return _BrowserSkeleton(dense: dense);
      }
      if (hosts.hosts.isEmpty) {
        return dense
            ? const _DenseEmpty(messageKey: 'hosts.emptyTitle')
            : _fullEmpty();
      }

      final activeCount = sessions.activeCount;
      // 最后一个活跃会话关闭后自动退出「仅看活跃」筛选，避免列表空掉。
      if (activeCount == 0 && hosts.activeOnly.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (hosts.activeOnly.value) hosts.setActiveOnly(false);
        });
      }
      final views = hosts.grouped;
      return Column(
        children: [
          _FilterChips(
            hosts: hosts,
            activeCount: activeCount,
            dense: dense,
          ),
          if (!dense && activeCount > 0)
            _LiveSessionsBanner(activeCount: activeCount),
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
                    cacheExtent: 400,
                    slivers: [
                      for (final view in views)
                        _GroupSection(
                          key: ValueKey('group-${view.group.id}'),
                          view: view,
                          dense: dense,
                        ),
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

/// V2 顶部后台活跃会话快捷回切条：有活跃 SSH 会话时自动浮现，点按直达会话页。
class _LiveSessionsBanner extends StatelessWidget {
  const _LiveSessionsBanner({required this.activeCount});

  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        10,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => shell.switchTab(1),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  t.teal.withValues(alpha: 0.13),
                  t.primary.withValues(alpha: 0.10),
                ],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.teal.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                AppStatusDot(color: t.teal, size: 7, glow: true),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'hosts.activeBanner'.trParams({'n': '$activeCount'}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: t.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  'hosts.switchBack'.tr,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: t.teal,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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

/// V2 筛选片条：全部 N + 活跃 N（洋红圆点）+ 数据里出现过的协议（带计数）。横向可滚，不换行。
class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.hosts,
    required this.activeCount,
    required this.dense,
  });

  final HostsController hosts;
  final int activeCount;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final padding = dense ? AppSpacing.md : AppSpacing.lg;
    final counts = hosts.kindCounts;
    final activeOnly = hosts.activeOnly.value;
    final currentKind = hosts.kindFilter.value;
    final chips = <Widget>[
      AppFilterChip(
        label: '${'hosts.filterAll'.tr} ${hosts.matchedCount}',
        selected: !activeOnly && currentKind == null,
        onTap: () => hosts.setKindFilter(null),
      ),
      if (activeCount > 0)
        AppFilterChip(
          label: 'hosts.filterActive'.tr,
          count: '$activeCount',
          dotColor: t.magenta,
          selected: activeOnly,
          onTap: () => hosts.setActiveOnly(!activeOnly),
        ),
      for (final kind in hosts.presentKinds)
        AppFilterChip(
          label: kind.label,
          count: counts[kind] != null && counts[kind]! > 0
              ? '${counts[kind]}'
              : null,
          selected: !activeOnly && currentKind == kind,
          onTap: () => hosts.setKindFilter(kind),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 0, padding, 10),
      child: SizedBox(
        height: 28,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => chips[i],
        ),
      ),
    );
  }
}

/// 一个分组：吸顶暖珊瑚组头 + 展开时的 V2 圆角分组卡片行。
///
/// 保持 [SliverMainAxisGroup] + pinned [SliverPersistentHeader] + 懒加载 [SliverList]；
/// 收起完成后卸载子 Sliver，稳定回调引用避免滚动期重复重建组头。
class _GroupSection extends StatefulWidget {
  const _GroupSection({super.key, required this.view, required this.dense});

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
    _controller.addStatusListener(_onAnimStatus);
    _curved = CurvedAnimation(parent: _controller, curve: AppMotion.curve);
  }

  void _onAnimStatus(AnimationStatus status) {
    // 动画完全收起或刚展开时刷新一次，收起态彻底卸掉子行以减少滚动树节点。
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.completed) {
      if (mounted) setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant _GroupSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.view.expanded != widget.view.expanded) {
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
    _controller.removeStatusListener(_onAnimStatus);
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleToggle() =>
      Get.find<HostsController>().toggleGroup(widget.view.group.id);

  void _handleMenu(BuildContext ctx) => showGroupMenu(ctx, widget.view.group);

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final t = context.tokens;
    final title = view.title.isEmpty ? 'hosts.ungrouped'.tr : view.title;
    final hPad = widget.dense ? AppSpacing.md : AppSpacing.lg;
    final cardRadius = widget.dense ? 13.0 : AppRadius.lg;
    final showRows =
        view.hosts.isNotEmpty && (view.expanded || !_controller.isDismissed);
    final animating = _controller.isAnimating;

    return SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _GroupHeaderDelegate(
            groupId: view.group.id,
            title: title,
            count: view.count,
            expanded: view.expanded,
            dense: widget.dense,
            background: widget.dense ? t.recessed : t.background,
            onTap: _handleToggle,
            onMenu: view.group.id == -1 ? null : _handleMenu,
          ),
        ),
        if (showRows)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final host = view.hosts[index];
              final isFirst = index == 0;
              final isLast = index == view.hosts.length - 1;
              final row = _HostRow(
                host: host,
                dense: widget.dense,
                isFirst: isFirst,
                isLast: isLast,
                radius: cardRadius,
                hPad: hPad,
              );
              // 静止展开态跳过 SizeTransition 包装，减少滚动树深度与裁剪开销。
              if (!animating && view.expanded) return row;
              return SizeTransition(
                axis: Axis.vertical,
                sizeFactor: _curved,
                child: row,
              );
            }, childCount: view.hosts.length),
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: widget.dense ? 6 : 10),
        ),
      ],
    );
  }
}

/// 将虚拟化 SliverList 的首/中/尾项无缝拼接成 V2 圆角卡片容器（1px 描边 + 轻细内分割线）。
/// 仅首/尾项按需施加 ClipRRect，中间行零裁剪开销。
class _CardRowShell extends StatelessWidget {
  const _CardRowShell({
    super.key,
    required this.isFirst,
    required this.isLast,
    required this.radius,
    required this.child,
  });

  final bool isFirst;
  final bool isLast;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasCorners = isFirst || isLast;
    final borderRadius = hasCorners
        ? BorderRadius.vertical(
            top: isFirst ? Radius.circular(radius) : Radius.zero,
            bottom: isLast ? Radius.circular(radius) : Radius.zero,
          )
        : null;
    final side = BorderSide(color: t.cardBorder);
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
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
  }
}

class _GroupHeaderDelegate extends SliverPersistentHeaderDelegate {
  _GroupHeaderDelegate({
    required this.groupId,
    required this.title,
    required this.count,
    required this.expanded,
    required this.dense,
    required this.background,
    required this.onTap,
    this.onMenu,
  });

  final int groupId;
  final String title;
  final int count;
  final bool expanded;
  final bool dense;
  final Color background;
  final VoidCallback onTap;
  final void Function(BuildContext)? onMenu;

  double get _height => dense ? 34.0 : 38.0;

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
        color: overlapsContent ? background : Colors.transparent,
        border: overlapsContent
            ? Border(bottom: BorderSide(color: context.tokens.cardBorder))
            : null,
      ),
      child: _GroupHeader(
        title: title,
        count: count,
        expanded: expanded,
        dense: dense,
        onTap: onTap,
        onMenu: onMenu,
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _GroupHeaderDelegate oldDelegate) {
    return groupId != oldDelegate.groupId ||
        title != oldDelegate.title ||
        count != oldDelegate.count ||
        expanded != oldDelegate.expanded ||
        dense != oldDelegate.dense ||
        background != oldDelegate.background ||
        (onMenu == null) != (oldDelegate.onMenu == null);
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    required this.count,
    required this.expanded,
    required this.dense,
    required this.onTap,
    this.onMenu,
  });

  final String title;
  final int count;
  final bool expanded;
  final bool dense;
  final VoidCallback onTap;
  final void Function(BuildContext)? onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final motion = AppMotion.of(context, AppMotion.normal);
    final hPad = dense ? AppSpacing.md : AppSpacing.lg;
    return Semantics(
      button: true,
      label: '$title, $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onMenu == null ? null : () => onMenu!(context),
        child: SizedBox(
          height: dense ? 34.0 : 38.0,
          child: Padding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad - 4, 0),
            child: Row(
              children: [
                // 左侧标题组独占 Expanded，确保右侧 ⋮ 按钮严丝合缝贴齐卡片右缘。
                Expanded(
                  child: Row(
                    children: [
                      AnimatedRotation(
                        turns: expanded ? 0.25 : 0,
                        duration: motion,
                        curve: AppMotion.curve,
                        child: AppIcon(
                          AppIcons.chevronRight,
                          size: 13,
                          color: t.mutedForeground,
                        ),
                      ),
                      const SizedBox(width: 5),
                      AppIcon(
                        expanded ? AppIcons.folderOpen : AppIcons.folder,
                        size: dense ? 14 : 15,
                        color: t.coral,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: dense ? 12 : 12.5,
                            fontWeight: FontWeight.w600,
                            color: t.foreground.withValues(alpha: 0.86),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: t.well,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: t.mutedForeground,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (onMenu != null) _GroupMenuButton(onTap: onMenu!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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
          width: 30,
          height: 30,
          child: Center(
            child: AppIcon(
              AppIcons.ellipsisVertical,
              size: 15,
              color: t.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

/// V2 长按抬升预览（visual-v2 §2.2）：与列表行同源的静态卡片（无 InkWell），
/// 由上下文菜单抬升到 scrim 之上；外框着 primaryRing 强调抬升态。
class HostCardPreview extends StatelessWidget {
  const HostCardPreview({
    super.key,
    required this.host,
    required this.dense,
    required this.isFirst,
    required this.isLast,
  });

  final HostRow host;
  final bool dense;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = dense ? 13.0 : AppRadius.lg;
    final corners = BorderRadius.vertical(
      top: isFirst ? Radius.circular(radius) : Radius.zero,
      bottom: isLast ? Radius.circular(radius) : Radius.zero,
    );
    return Obx(() {
      final isLive = Get.find<SessionsController>().hasActiveSessionForHost(
        host.id,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: corners,
          border: Border.all(color: t.primaryRing),
        ),
        child: ClipRRect(
          borderRadius: corners,
          child: _hostTileBody(
            context,
            host: host,
            dense: dense,
            isLive: isLive,
            interactive: false,
          ),
        ),
      );
    });
  }
}

/// 一行主机：菜单展开期间原地隐藏本行（留下空槽），由菜单路由在 scrim 上
/// 绘制同源抬升预览；收起后恢复。紧凑壳与平板侧栏同源。
class _HostRow extends StatefulWidget {
  const _HostRow({
    required this.host,
    required this.dense,
    required this.isFirst,
    required this.isLast,
    required this.radius,
    required this.hPad,
  });

  final HostRow host;
  final bool dense;
  final bool isFirst;
  final bool isLast;
  final double radius;
  final double hPad;

  @override
  State<_HostRow> createState() => _HostRowState();
}

class _HostRowState extends State<_HostRow> {
  final GlobalKey _shellKey = GlobalKey();
  bool _lifted = false;

  BorderRadius get _corners => BorderRadius.vertical(
    top: widget.isFirst ? Radius.circular(widget.radius) : Radius.zero,
    bottom: widget.isLast ? Radius.circular(widget.radius) : Radius.zero,
  );

  Future<void> _openMenu() async {
    final box = _shellKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final full = box.localToGlobal(Offset.zero) & box.size;
    // 非末行 shell 含 1px 内分割线：抬升卡片只覆盖行本体。
    final rect = Rect.fromLTRB(
      full.left,
      full.top,
      full.right,
      full.bottom - (widget.isLast ? 0 : 1),
    );
    setState(() => _lifted = true);
    try {
      await showHostMenu(
        context,
        widget.host,
        anchorRect: rect,
        liftPreview: HostCardPreview(
          host: widget.host,
          dense: widget.dense,
          isFirst: widget.isFirst,
          isLast: widget.isLast,
        ),
        liftCorners: _corners,
      );
    } finally {
      if (mounted) setState(() => _lifted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: _lifted ? 0 : 1,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.hPad),
        child: _CardRowShell(
          key: _shellKey,
          isFirst: widget.isFirst,
          isLast: widget.isLast,
          radius: widget.radius,
          child: _HostTile(
            host: widget.host,
            dense: widget.dense,
            onLongPress: _openMenu,
          ),
        ),
      ),
    );
  }
}

class _HostTile extends StatelessWidget {
  const _HostTile({required this.host, required this.dense, this.onLongPress});

  final HostRow host;
  final bool dense;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    return Obx(() {
      final isLive = Get.find<SessionsController>().hasActiveSessionForHost(
        host.id,
      );
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => shell.connectHost(host),
          onLongPress: onLongPress,
          child: _hostTileBody(
            context,
            host: host,
            dense: dense,
            isLive: isLive,
          ),
        ),
      );
    });
  }
}

/// 主机行视觉本体（列表行与长按抬升预览共用）。
/// [interactive] = false 时尾部快捷 SFTP 改为静态块：预览卡只响应菜单的收起手势。
Widget _hostTileBody(
  BuildContext context, {
  required HostRow host,
  required bool dense,
  required bool isLive,
  bool interactive = true,
}) {
  final t = context.tokens;
  final hosts = Get.find<HostsController>();
  final shell = Get.find<ShellController>();
  final lastMs = hosts.lastConnectedMs(host.id);
  final address = _displayEndpoint(host);
  // 桌面专用行直接用柔和文字色，避免 Opacity Widget 触发整行 saveLayer 离屏合成。
  final titleColor = host.connectable
      ? t.foreground
      : t.foreground.withValues(alpha: 0.65);
  final subColor = host.connectable
      ? t.mutedForeground
      : t.mutedForeground.withValues(alpha: 0.72);

  return Padding(
    padding: EdgeInsets.symmetric(
      horizontal: dense ? 10 : 12,
      vertical: dense ? 8 : 10,
    ),
    child: Row(
      children: [
        _KindTile(
          kind: host.kind,
          connectable: host.connectable,
          live: isLive,
          dense: dense,
        ),
        SizedBox(width: dense ? 10 : 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      host.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: dense ? 13.5 : 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.15,
                        color: titleColor,
                      ),
                    ),
                  ),
                  if (isLive) ...[
                    const SizedBox(width: 6),
                    AppBadge(
                      label: 'hosts.filterActive'.tr,
                      tone: AppBadgeTone.teal,
                    ),
                  ] else if (!host.connectable) ...[
                    const SizedBox(width: 6),
                    AppBadge(label: 'hosts.desktopOnly'.tr),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      lastMs != null && !dense
                          ? '$address · ${Fmt.relativeTime(DateTime.fromMillisecondsSinceEpoch(lastMs))}'
                          : address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: dense ? 11 : 11.5,
                        color: subColor,
                      ),
                    ),
                  ),
                  if (host.connectable) ...[
                    const SizedBox(width: 6),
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
                        hostAuthLabel(host),
                        style: TextStyle(
                          fontSize: 10,
                          color: t.mutedForeground,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (host.connectable && !dense) ...[
          const SizedBox(width: 8),
          if (interactive)
            Tooltip(
              message: 'hosts.sftpShortcut'.tr,
              child: Material(
                color: t.well,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                  side: BorderSide(color: t.cardBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => shell.openHostSftp(host),
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                      child: AppIcon(
                        AppIcons.folder,
                        size: 15,
                        color: t.coral,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: t.well,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: t.cardBorder),
              ),
              child: Center(
                child: AppIcon(AppIcons.folder, size: 15, color: t.coral),
              ),
            ),
        ],
      ],
    ),
  );
}

/// V2 协议方角徽标：SSH/SFTP 为微渐变终端图标 + 活跃洋红脉动角标；桌面端协议为中性缩写块。
class _KindTile extends StatelessWidget {
  const _KindTile({
    required this.kind,
    required this.connectable,
    required this.live,
    required this.dense,
  });

  final String kind;
  final bool connectable;
  final bool live;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final size = dense ? 30.0 : 36.0;
    final radius = dense ? 8.0 : 10.0;

    final Color accent = live ? t.teal : t.primary;
    final BoxDecoration deco = connectable
        ? BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: 0.20),
                t.sky.withValues(alpha: 0.10),
              ],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: accent.withValues(alpha: 0.30)),
          )
        : BoxDecoration(
            color: t.well,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: t.cardBorder),
          );

    final tile = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: deco,
      child: connectable
          ? AppIcon(AppIcons.terminal, size: dense ? 14 : 16, color: accent)
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _kindTileLabel(kind),
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontSize: dense ? 9 : 10,
                    fontWeight: FontWeight.w700,
                    color: t.mutedForeground,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ),
    );

    if (!live) return tile;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          top: -3,
          right: -3,
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: t.magenta,
              shape: BoxShape.circle,
              border: Border.all(color: t.card, width: 1.8),
            ),
          ),
        ),
      ],
    );
  }

  static String _kindTileLabel(String raw) {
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
}

/// 列表副标题里的地址：S3 / WebDAV / 串口 / EasyTier 不拼 `user@host:port`。
String _displayEndpoint(HostRow host) {
  return switch (HostKind.fromStrOrDefault(host.kind)) {
    HostKind.s3 ||
    HostKind.webdav ||
    HostKind.serial ||
    HostKind.easyTier => host.hostname,
    _ => host.endpoint,
  };
}

class _BrowserSkeleton extends StatelessWidget {
  const _BrowserSkeleton({required this.dense});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hPad = dense ? AppSpacing.md : AppSpacing.lg;
    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: AppSpacing.sm),
      itemCount: 5,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, _) => Container(
        height: 58,
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: t.cardBorder),
        ),
      ),
    );
  }
}
