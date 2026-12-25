import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../domain/enums.dart';
import '../../domain/s3.dart';
import '../../domain/webdav.dart';
import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/easytier_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/chip.dart';
import '../../ui/feedback.dart';
import '../../ui/floating_dock.dart';
import '../../ui/icon.dart';
import '../../ui/icons.dart';
import '../../ui/os_icon.dart';
import '../../ui/style.dart';
import '../../ui/surface.dart';
import '../../ui/tokens.dart';
import 'host_actions.dart';

/// 主机浏览器（V3 精密主机工作台）：
/// 范围/分组快跳轨 + 活跃会话直跳微卡（含终端尾输出）+ 一体化可折叠机架分组卡 / 双列卡片网格
/// + 真实 OS 徽标 + 行内左滑快捷操作 + 长按原地抬升浮层。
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
    final settings = Get.find<SettingsController>();
    return Obx(() {
      if (hosts.loading.value && hosts.hosts.isEmpty) {
        return _BrowserSkeleton(dense: dense);
      }
      if (hosts.hosts.isEmpty) {
        return dense
            ? const _DenseEmpty(messageKey: 'hosts.emptyTitle')
            : const _EmptyHostsOnboarding();
      }

      final activeSessions = sessions.readyEntries.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final activeCount = activeSessions.length;

      // 最后一个活跃会话关闭后自动退出「仅看活跃」筛选，避免列表空掉。
      if (activeCount == 0 && hosts.activeOnly.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (hosts.activeOnly.value) hosts.setActiveOnly(false);
        });
      }

      final views = hosts.grouped;
      final isGrid = !dense && settings.hostsGridView.value;
      final query = hosts.query.value;
      final isNarrowed =
          query.trim().isNotEmpty ||
          hosts.activeOnly.value ||
          hosts.kindFilter.value != null ||
          hosts.groupFilter.value != null;

      return Column(
        children: [
          _ScopeRail(hosts: hosts, activeCount: activeCount, dense: dense),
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
                    cacheExtent: 420,
                    slivers: [
                      if (!dense && activeSessions.isNotEmpty && !isNarrowed)
                        SliverToBoxAdapter(
                          child: _LiveSessionsStrip(sessions: activeSessions),
                        ),
                      for (final view in views)
                        if (isGrid)
                          _FleetGridGroupSection(
                            key: ValueKey('grid-group-${view.group.id}'),
                            view: view,
                            query: query,
                          )
                        else
                          _RackGroupSection(
                            key: ValueKey('group-${view.group.id}'),
                            view: view,
                            dense: dense,
                            query: query,
                          ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          // dock 净空：内容可滚到悬浮 dock 下方，resting 不遮。
                          height:
                              (dense ? AppSpacing.md : AppSpacing.xl) +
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
}

/// V3 首次启动冷启动空态引导（添加第一台主机 + 从 `.wspbak` 备份恢复）。
class _EmptyHostsOnboarding extends StatelessWidget {
  const _EmptyHostsOnboarding();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    final bottomInset = DockInsetScope.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(28, 24, 28, 32 + bottomInset),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: t.card,
                  borderRadius: BorderRadius.circular(22),
                  border: t.isMiuix ? null : Border.all(color: t.cardBorder),
                  boxShadow: [
                    BoxShadow(
                      color: t.primary.withValues(
                        alpha: t.isDark ? 0.24 : 0.14,
                      ),
                      blurRadius: 28,
                      spreadRadius: -8,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: AppIcon(AppIcons.server, size: 30, color: t.primary),
              ),
              const SizedBox(height: 18),
              Text(
                'hosts.emptyTitle'.tr,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'hosts.emptyMessage'.tr,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: t.mutedForeground, height: 1.55),
              ),
              const SizedBox(height: 22),
              AppButton(
                label: 'hosts.addFirst'.tr,
                icon: AppIcons.plus,
                expanded: true,
                onPressed: () => shell.openHostEdit(),
              ),
              const SizedBox(height: 9),
              AppSolidScope(
                child: AppButton(
                  label: 'hosts.restoreBackup'.tr,
                  icon: AppIcons.upload,
                  variant: AppButtonVariant.secondary,
                  expanded: true,
                  onPressed: shell.openBackup,
                ),
              ),
            ],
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

/// V3 范围与分组快跳轨：全部 N + 在线 N（青绿点）| 分组快跳（多组时出现）| 协议筛选（多协议时出现）。
class _ScopeRail extends StatelessWidget {
  const _ScopeRail({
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
    final kindCounts = hosts.kindCounts;
    final groupCounts = hosts.groupCounts;
    final activeOnly = hosts.activeOnly.value;
    final currentKind = hosts.kindFilter.value;
    final currentGroup = hosts.groupFilter.value;
    final showGroups = hosts.groups.length > 1;
    final presentKinds = hosts.presentKinds;
    final showKinds = presentKinds.length > 1;

    final items = <Widget>[
      AppFilterChip(
        label: 'hosts.filterAll'.tr,
        count: '${hosts.matchedCount}',
        inlineCount: true,
        compact: dense,
        selected: !activeOnly && currentKind == null && currentGroup == null,
        onTap: () => hosts.setKindFilter(null),
      ),
      if (activeCount > 0)
        AppFilterChip(
          label: 'hosts.filterActive'.tr,
          count: '$activeCount',
          dotColor: t.teal,
          compact: dense,
          selected: activeOnly,
          onTap: () => hosts.setActiveOnly(!activeOnly),
        ),
    ];

    if (showGroups) {
      items.add(_ScopeDivider(color: t.borderStrong));
      for (final g in hosts.groups) {
        final label = g.name.isEmpty ? 'hosts.ungrouped'.tr : g.name;
        final c = groupCounts[g.id] ?? 0;
        items.add(
          AppFilterChip(
            label: label,
            count: '$c',
            inlineCount: true,
            compact: dense,
            selected: !activeOnly && currentGroup == g.id,
            onTap: () => hosts.setGroupFilter(g.id),
          ),
        );
      }
    }

    if (showKinds) {
      items.add(_ScopeDivider(color: t.borderStrong));
      for (final kind in presentKinds) {
        final c = kindCounts[kind];
        items.add(
          AppFilterChip(
            label: kind.label,
            count: c != null && c > 0 ? '$c' : null,
            dotColor: switch (kind) {
              HostKind.s3 => t.warning,
              HostKind.webdav => t.teal,
              _ => null,
            },
            compact: dense,
            selected: !activeOnly && currentKind == kind,
            onTap: () => hosts.setKindFilter(kind),
          ),
        );
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(padding, 0, 0, dense ? 8 : 10),
      child: SizedBox(
        height: dense ? 25 : 27,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.only(right: padding),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => items[i],
        ),
      ),
    );
  }
}

class _ScopeDivider extends StatelessWidget {
  const _ScopeDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 1,
        height: 14,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        color: color,
      ),
    );
  }
}

/// V3 运行中会话直跳微卡条（替代 V2 文本横幅）：
/// 展示实时运行中的 SSH 会话及其 1 行终端尾输出，点按 1 次直达目标终端；无活跃会话时不渲染。
class _LiveSessionsStrip extends StatelessWidget {
  const _LiveSessionsStrip({required this.sessions});

  final List<SessionEntry> sessions;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();

    Widget cards;
    if (sessions.length == 1) {
      cards = _LiveMiniCard(entry: sessions.first);
    } else if (sessions.length == 2) {
      cards = Row(
        children: [
          Expanded(child: _LiveMiniCard(entry: sessions[0])),
          const SizedBox(width: 8),
          Expanded(child: _LiveMiniCard(entry: sessions[1])),
        ],
      );
    } else {
      cards = SizedBox(
        height: 68,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: sessions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) =>
              SizedBox(width: 176, child: _LiveMiniCard(entry: sessions[i])),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 2, bottom: 7),
            child: Row(
              children: [
                AppStatusDot(color: t.teal, size: 6.5, glow: true),
                const SizedBox(width: 6),
                Text(
                  'hosts.liveStripTitle'.tr,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: t.mutedForeground,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => shell.switchTab(1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      'hosts.allSessions'.tr,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: t.teal,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          cards,
        ],
      ),
    );
  }
}

class _LiveMiniCard extends StatelessWidget {
  const _LiveMiniCard({required this.entry});

  final SessionEntry entry;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final shell = Get.find<ShellController>();
    final radius = t.isMiuix ? 18.0 : 14.0;
    final elapsedMins = DateTime.now().difference(entry.createdAt).inMinutes;
    final statusBadge = elapsedMins < 1
        ? 'session.stateReady'.tr
        : '${elapsedMins}m';

    return AppSolidScope(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () => shell.openSession(entry.id),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
            decoration: BoxDecoration(
              color: (t.isMiuix || t.isForui) ? t.card : null,
              gradient: (t.isMiuix || t.isForui)
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        t.teal.withValues(alpha: t.isDark ? 0.11 : 0.085),
                        t.card,
                      ],
                      stops: const [0.0, 0.72],
                    ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: t.tealRing),
              boxShadow: t.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.host.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: t.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: t.tealSoft,
                        borderRadius: BorderRadius.circular(AppRadius.full),
                      ),
                      child: Text(
                        statusBadge,
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: t.teal,
                          height: 1.05,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Obx(() {
                  final isS3 = entry.isS3;
                  final isWebdav = entry.isWebdav;
                  final tail = isS3
                      ? (entry.s3Path.value == '/' &&
                                entry.host.s3Settings.bucket.trim().isEmpty
                            ? 's3.allBuckets'.tr
                            : entry.s3DisplayPath)
                      : isWebdav
                      ? entry.webdavDisplayPath
                      : (entry.recentLines.isNotEmpty
                            ? entry.recentLines.last
                            : _displayEndpoint(entry.host));
                  final prefix = isS3
                      ? 'S3 '
                      : isWebdav
                      ? 'DAV '
                      : r'$ ';
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: t.termMiniBg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: t.dividerHairline),
                    ),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: prefix,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isS3 ? t.warning : t.teal,
                            ),
                          ),
                          TextSpan(
                            text: tail,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10,
                              color: t.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// V3 一体化可折叠「机架」分组卡片（列表态）：
/// 保持 [SliverMainAxisGroup] + pinned [SliverPersistentHeader] + 虚拟化 [SliverList]，
/// 展开态顶栏与主机行严丝合缝构成完整模块，折叠态收拢为 44pt 摘要条并预览组内 OS 微标。
class _RackGroupSection extends StatefulWidget {
  const _RackGroupSection({
    super.key,
    required this.view,
    required this.dense,
    required this.query,
  });

  final HostGroupView view;
  final bool dense;
  final String query;

  @override
  State<_RackGroupSection> createState() => _RackGroupSectionState();
}

class _RackGroupSectionState extends State<_RackGroupSection>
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
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.completed) {
      if (mounted) setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant _RackGroupSection oldWidget) {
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
    final sessions = Get.find<SessionsController>();
    final easytier = Get.isRegistered<EasyTierController>()
        ? Get.find<EasyTierController>()
        : null;
    final title = view.title.isEmpty ? 'hosts.ungrouped'.tr : view.title;
    final hPad = widget.dense ? AppSpacing.md : AppSpacing.lg;
    final cardRadius = widget.dense ? 14.0 : t.hostCardRadius;
    final showRows =
        view.hosts.isNotEmpty && (view.expanded || !_controller.isDismissed);
    final animating = _controller.isAnimating;
    final isOpenCard = showRows && view.hosts.isNotEmpty;

    final liveInGroup = view.hosts.where((h) {
      if (h.isEasyTier) return easytier?.isRunning(h.id) ?? false;
      return sessions.hasActiveSessionForHost(h.id);
    }).length;
    final previewHosts = view.hosts
        .where((h) => h.isSupported)
        .take(3)
        .toList(growable: false);

    return SliverMainAxisGroup(
      slivers: [
        SliverPersistentHeader(
          pinned: true,
          delegate: _RackHeaderDelegate(
            groupId: view.group.id,
            title: title,
            count: view.count,
            liveCount: liveInGroup,
            expanded: view.expanded,
            openBottom: isOpenCard,
            dense: widget.dense,
            radius: cardRadius,
            hPad: hPad,
            background: widget.dense ? t.recessed : t.background,
            previewPlatforms: previewHosts
                .map(
                  (h) => (
                    h.platform,
                    h.connectable,
                    h.kind,
                    h.isS3 && h.s3Settings.bucket.trim().isEmpty,
                  ),
                )
                .toList(growable: false),
            onTap: _handleToggle,
            onMenu: view.group.id == -1 ? null : _handleMenu,
          ),
        ),
        if (showRows)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final host = view.hosts[index];
              final isLast = index == view.hosts.length - 1;
              final row = _HostRow(
                host: host,
                dense: widget.dense,
                isFirst: false,
                isLast: isLast,
                radius: cardRadius,
                hPad: hPad,
                query: widget.query,
              );
              if (!animating && view.expanded) return row;
              return SizeTransition(
                axis: Axis.vertical,
                sizeFactor: _curved,
                child: row,
              );
            }, childCount: view.hosts.length),
          ),
        SliverToBoxAdapter(child: SizedBox(height: widget.dense ? 8 : 11)),
      ],
    );
  }
}

/// 机架分组卡片行外壳：延续机架顶栏的左右描边与底色，末行闭合底部圆角；
/// MIUIX 模式使用无硬描边卡片，并保留内部分隔细线。
class _RackRowShell extends StatelessWidget {
  const _RackRowShell({
    super.key,
    required this.isLast,
    required this.radius,
    required this.child,
  });

  final bool isLast;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final classic = !AppStyle.isMiuix(context);
    final borderRadius = isLast
        ? BorderRadius.vertical(bottom: Radius.circular(radius))
        : null;
    final side = BorderSide(color: t.cardBorder);
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        if (!isLast)
          Divider(
            height: 1,
            indent: 62,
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
          border: classic
              ? Border(
                  left: side,
                  right: side,
                  bottom: isLast ? side : BorderSide.none,
                )
              : null,
        ),
        child: isLast
            ? ClipRRect(borderRadius: borderRadius!, child: inner)
            : inner,
      ),
    );
  }
}

class _RackHeaderDelegate extends SliverPersistentHeaderDelegate {
  _RackHeaderDelegate({
    required this.groupId,
    required this.title,
    required this.count,
    required this.liveCount,
    required this.expanded,
    required this.openBottom,
    required this.dense,
    required this.radius,
    required this.hPad,
    required this.background,
    required this.previewPlatforms,
    required this.onTap,
    this.onMenu,
  });

  final int groupId;
  final String title;
  final int count;
  final int liveCount;
  final bool expanded;
  final bool openBottom;
  final bool dense;
  final double radius;
  final double hPad;
  final Color background;
  final List<(String, bool, String, bool)> previewPlatforms;
  final VoidCallback onTap;
  final void Function(BuildContext)? onMenu;

  double get _height =>
      openBottom ? (dense ? 34.0 : 38.0) : (dense ? 38.0 : 44.0);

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
    final t = context.tokens;
    final classic = !AppStyle.isMiuix(context);
    final corners = openBottom
        ? BorderRadius.vertical(top: Radius.circular(radius))
        : BorderRadius.circular(radius);
    final side = BorderSide(color: t.cardBorder);

    return SizedBox(
      height: _height,
      child: ColoredBox(
        color: overlapsContent ? background : Colors.transparent,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: openBottom ? t.cardHeader : t.card,
              borderRadius: corners,
              border: classic
                  ? Border(
                      top: side,
                      left: side,
                      right: side,
                      bottom: openBottom ? BorderSide.none : side,
                    )
                  : null,
            ),
            child: ClipRRect(
              borderRadius: corners,
              child: Column(
                children: [
                  Expanded(
                    child: _RackHeaderContent(
                      title: title,
                      count: count,
                      liveCount: liveCount,
                      expanded: expanded,
                      openBottom: openBottom,
                      dense: dense,
                      previewPlatforms: previewPlatforms,
                      onTap: onTap,
                      onMenu: onMenu,
                    ),
                  ),
                  if (openBottom)
                    Divider(height: 1, thickness: 1, color: t.dividerHairline),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _RackHeaderDelegate oldDelegate) {
    return groupId != oldDelegate.groupId ||
        title != oldDelegate.title ||
        count != oldDelegate.count ||
        liveCount != oldDelegate.liveCount ||
        expanded != oldDelegate.expanded ||
        openBottom != oldDelegate.openBottom ||
        dense != oldDelegate.dense ||
        radius != oldDelegate.radius ||
        hPad != oldDelegate.hPad ||
        background != oldDelegate.background ||
        previewPlatforms.length != oldDelegate.previewPlatforms.length ||
        (onMenu == null) != (oldDelegate.onMenu == null);
  }
}

class _RackHeaderContent extends StatelessWidget {
  const _RackHeaderContent({
    required this.title,
    required this.count,
    required this.liveCount,
    required this.expanded,
    required this.openBottom,
    required this.dense,
    required this.previewPlatforms,
    required this.onTap,
    this.onMenu,
  });

  final String title;
  final int count;
  final int liveCount;
  final bool expanded;
  final bool openBottom;
  final bool dense;
  final List<(String, bool, String, bool)> previewPlatforms;
  final VoidCallback onTap;
  final void Function(BuildContext)? onMenu;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final motion = AppMotion.of(context, AppMotion.normal);
    final showCollapsedDots =
        !openBottom && !dense && previewPlatforms.isNotEmpty;

    return Semantics(
      button: true,
      label: '$title, $count',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onMenu == null ? null : () => onMenu!(context),
        child: Padding(
          padding: EdgeInsets.fromLTRB(dense ? 10 : 12, 0, dense ? 6 : 8, 0),
          child: Row(
            children: [
              // 左侧标题组独占 Expanded，避免 Flexible + Spacer 平分剩余空间导致右侧 ⋮ 偏中。
              Expanded(
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: expanded ? 0.25 : 0,
                      duration: motion,
                      curve: AppMotion.curve,
                      child: AppIcon(
                        AppIcons.chevronRight,
                        size: 12.5,
                        color: t.faintForeground,
                      ),
                    ),
                    const SizedBox(width: 6),
                    AppIcon(
                      expanded ? AppIcons.folderOpen : AppIcons.folder,
                      size: dense ? 13.5 : 15,
                      color: t.coral,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 12 : (openBottom ? 12.5 : 13),
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                          color: openBottom
                              ? t.foreground.withValues(alpha: 0.84)
                              : t.foreground,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6.5,
                        vertical: 2,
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
                          height: 1.05,
                        ),
                      ),
                    ),
                    if (liveCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: t.tealSoft,
                          borderRadius: BorderRadius.circular(AppRadius.full),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: t.teal,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              dense
                                  ? '$liveCount'
                                  : 'hosts.livePill'.trParams({
                                      'n': '$liveCount',
                                    }),
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: t.teal,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showCollapsedDots) ...[
                const SizedBox(width: 6),
                for (var i = 0; i < previewPlatforms.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  OsPlatformMiniDot(
                    platform: previewPlatforms[i].$1,
                    connectable: previewPlatforms[i].$2,
                    kind: previewPlatforms[i].$3,
                    s3RootMode: previewPlatforms[i].$4,
                  ),
                ],
                const SizedBox(width: 4),
              ],
              if (onMenu != null) _GroupMenuButton(onTap: onMenu!),
            ],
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
          width: 28,
          height: 28,
          child: Center(
            child: AppIcon(
              AppIcons.ellipsisVertical,
              size: 14.5,
              color: t.faintForeground,
            ),
          ),
        ),
      ),
    );
  }
}

/// V3 双列卡片网格分组（Fleet Grid 视图）：适合大屏手机与高频主机一屏直连。
class _FleetGridGroupSection extends StatelessWidget {
  const _FleetGridGroupSection({
    super.key,
    required this.view,
    required this.query,
  });

  final HostGroupView view;
  final String query;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final sessions = Get.find<SessionsController>();
    final hosts = Get.find<HostsController>();
    final title = view.title.isEmpty ? 'hosts.ungrouped'.tr : view.title;
    final liveInGroup = view.hosts
        .where((h) => sessions.hasActiveSessionForHost(h.id))
        .length;

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg + 2,
              2,
              AppSpacing.lg,
              8,
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => hosts.toggleGroup(view.group.id),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        AppIcon(
                          view.expanded ? AppIcons.folderOpen : AppIcons.folder,
                          size: 14.5,
                          color: t.coral,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: t.foreground.withValues(alpha: 0.84),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6.5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: t.well,
                            borderRadius: BorderRadius.circular(AppRadius.full),
                          ),
                          child: Text(
                            '${view.count}',
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: t.mutedForeground,
                              height: 1.05,
                            ),
                          ),
                        ),
                        if (liveInGroup > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: t.tealSoft,
                              borderRadius: BorderRadius.circular(
                                AppRadius.full,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: t.teal,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'hosts.livePill'.trParams({
                                    'n': '$liveInGroup',
                                  }),
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: t.teal,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (view.group.id != -1)
                    _GroupMenuButton(
                      onTap: (ctx) => showGroupMenu(ctx, view.group),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (view.expanded && view.hosts.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 9,
                mainAxisSpacing: 9,
                mainAxisExtent: 132,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) =>
                    _FleetGridCard(host: view.hosts[index], query: query),
                childCount: view.hosts.length,
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 14)),
      ],
    );
  }
}

class _FleetGridCard extends StatefulWidget {
  const _FleetGridCard({required this.host, required this.query});

  final HostRow host;
  final String query;

  @override
  State<_FleetGridCard> createState() => _FleetGridCardState();
}

class _FleetGridCardState extends State<_FleetGridCard> {
  final GlobalKey _cardKey = GlobalKey();
  bool _lifted = false;

  Future<void> _openMenu() async {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final radius = context.tokens.hostCardRadius;
    setState(() => _lifted = true);
    try {
      await showHostMenu(
        context,
        widget.host,
        anchorRect: rect,
        liftPreview: HostCardPreview(
          host: widget.host,
          dense: false,
          isFirst: true,
          isLast: true,
        ),
        liftCorners: BorderRadius.circular(radius),
      );
    } finally {
      if (mounted) setState(() => _lifted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final classic = !AppStyle.isMiuix(context);
    final hosts = Get.find<HostsController>();
    final shell = Get.find<ShellController>();
    final host = widget.host;
    final radius = t.hostCardRadius;

    return Obx(() {
      final lastMs = hosts.lastConnectedMs(host.id);
      final easytier = Get.isRegistered<EasyTierController>()
          ? Get.find<EasyTierController>()
          : null;
      final isLive = host.isEasyTier
          ? (easytier?.isRunning(host.id) ?? false)
          : Get.find<SessionsController>().hasActiveSessionForHost(host.id);
      final borderSide = isLive
          ? BorderSide(color: t.tealRing)
          : (classic ? BorderSide(color: t.cardBorder) : BorderSide.none);

      return Opacity(
        opacity: _lifted ? 0 : (host.isSupported ? 1.0 : 0.80),
        child: AppSolidScope(
          child: Container(
            key: _cardKey,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: t.cardShadow,
            ),
            child: Material(
              color: t.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
                side: borderSide,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => shell.connectHost(host),
                onLongPress: _openMenu,
                child: Stack(
                  children: [
                    if (isLive)
                      Positioned(
                        top: 0,
                        left: 16,
                        right: 16,
                        child: Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: t.teal,
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              OsPlatformTile(
                                kind: host.kind,
                                platform: host.platform,
                                connectable: host.connectable,
                                live: isLive,
                                s3RootMode:
                                    host.isS3 &&
                                    host.s3Settings.bucket.trim().isEmpty,
                                size: 34,
                                radius: 10,
                              ),
                              if (isLive)
                                _MicroBadge(
                                  label: host.isEasyTier
                                      ? 'easytier.statusRunning'.tr
                                      : 'hosts.filterActive'.tr,
                                  fg: t.teal,
                                  bg: t.tealSoft,
                                )
                              else if (!host.isSupported)
                                _MicroBadge(
                                  label: 'hosts.desktopOnly'.tr,
                                  fg: t.faintForeground,
                                  bg: t.well,
                                  border: t.cardBorder,
                                )
                              else if (host.isS3)
                                _MicroBadge(
                                  label: host.s3Settings.bucket.trim().isEmpty
                                      ? 's3.allBucketsShort'.tr
                                      : 'S3',
                                  fg: t.warning,
                                  bg: t.warningSoft,
                                )
                              else if (host.isWebdav)
                                _MicroBadge(
                                  label: 'WebDAV',
                                  fg: t.teal,
                                  bg: t.tealSoft,
                                  monospace: true,
                                )
                              else if (host.isFtp)
                                _MicroBadge(
                                  label: host.ftpSettings.security.label,
                                  fg: t.teal,
                                  bg: t.tealSoft,
                                  monospace: true,
                                )
                              else if (host.isEasyTier)
                                _MicroBadge(
                                  label:
                                      host.easytierSettings.access ==
                                          EasyTierAccess.tun
                                      ? 'TUN'
                                      : 'SOCKS5',
                                  fg: t.sky,
                                  bg: t.skySoft,
                                )
                              else if (lastMs != null)
                                Text(
                                  _compactRecency(lastMs),
                                  style: TextStyle(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                    color: t.faintForeground,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _HighlightedText(
                            text: host.displayName,
                            query: widget.query,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: t.foreground,
                            ),
                          ),
                          const SizedBox(height: 2),
                          _EndpointText(
                            host: host,
                            fontSize: 10.5,
                            color: t.mutedForeground,
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.only(top: 7),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: t.dividerHairline),
                              ),
                            ),
                            child: Row(
                              children: [
                                if (host.connectable) ...[
                                  _AuthGlyph(host: host),
                                  if (host.tags.isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: _TagMicroPill(
                                        tag: host.tags.first,
                                        query: widget.query,
                                      ),
                                    ),
                                  ],
                                ] else if (host.isS3) ...[
                                  Flexible(
                                    child:
                                        host.s3Settings.bucket.trim().isNotEmpty
                                        ? _TagMicroPill(
                                            tag: host.s3Settings.bucket.trim(),
                                            query: widget.query,
                                          )
                                        : Text(
                                            's3.preset.${host.s3Settings.preset}'
                                                .tr,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: t.faintForeground,
                                            ),
                                          ),
                                  ),
                                ] else if (host.isWebdav) ...[
                                  Flexible(
                                    child:
                                        host.webdavSettings.root
                                            .trim()
                                            .isNotEmpty
                                        ? _TagMicroPill(
                                            tag: host.webdavSettings.root
                                                .trim(),
                                            query: widget.query,
                                          )
                                        : Text(
                                            webdavAuthLabel(
                                              host.webdavSettings.auth,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: t.faintForeground,
                                            ),
                                          ),
                                  ),
                                ] else if (host.isFtp) ...[
                                  Flexible(
                                    child: Text(
                                      host.ftpSettings.security.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'JetBrains Mono',
                                        fontSize: 10,
                                        color: t.teal,
                                      ),
                                    ),
                                  ),
                                ] else if (!host.isSupported) ...[
                                  Text(
                                    HostKind.fromStrOrDefault(host.kind).label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: t.faintForeground,
                                    ),
                                  ),
                                  if (host.tags.isNotEmpty) ...[
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: _TagMicroPill(
                                        tag: host.tags.first,
                                        query: widget.query,
                                      ),
                                    ),
                                  ],
                                ] else if (host.tags.isNotEmpty)
                                  Flexible(
                                    child: _TagMicroPill(
                                      tag: host.tags.first,
                                      query: widget.query,
                                    ),
                                  ),
                                const Spacer(),
                                if (host.connectable)
                                  Material(
                                    color: t.well,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7),
                                      side: classic
                                          ? BorderSide(color: t.cardBorder)
                                          : BorderSide.none,
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => shell.openHostSftp(host),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6.5,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppIcon(
                                              AppIcons.folder,
                                              size: 11,
                                              color: t.coral,
                                            ),
                                            const SizedBox(width: 3.5),
                                            Text(
                                              'SFTP',
                                              style: TextStyle(
                                                fontFamily: 'JetBrains Mono',
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: t.coral,
                                                height: 1.0,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else if (host.isFtp)
                                  Material(
                                    color: t.tealSoft,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7),
                                      side: BorderSide(
                                        color: t.teal.withValues(alpha: 0.28),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => shell.openFtp(host.id),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6.5,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppIcon(
                                              AppIcons.folder,
                                              size: 11,
                                              color: t.teal,
                                            ),
                                            const SizedBox(width: 3.5),
                                            Text(
                                              host.ftpSettings.security.label,
                                              style: TextStyle(
                                                fontFamily: 'JetBrains Mono',
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: t.teal,
                                                height: 1.0,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else if (host.isS3)
                                  Material(
                                    color: t.warningSoft,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7),
                                      side: BorderSide(
                                        color: t.warning.withValues(
                                          alpha: 0.28,
                                        ),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => shell.openS3(host.id),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6.5,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppIcon(
                                              host.s3Settings.bucket
                                                      .trim()
                                                      .isEmpty
                                                  ? AppIcons.layers
                                                  : AppIcons.folder,
                                              size: 11,
                                              color: t.warning,
                                            ),
                                            const SizedBox(width: 3.5),
                                            Text(
                                              host.s3Settings.bucket
                                                      .trim()
                                                      .isEmpty
                                                  ? 's3.buckets'.tr
                                                  : 's3.browse'.tr,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: t.warning,
                                                height: 1.0,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else if (host.isWebdav)
                                  Material(
                                    color: t.tealSoft,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7),
                                      side: BorderSide(
                                        color: t.teal.withValues(alpha: 0.28),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => shell.openWebdav(host.id),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6.5,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppIcon(
                                              AppIcons.folder,
                                              size: 11,
                                              color: t.teal,
                                            ),
                                            const SizedBox(width: 3.5),
                                            Text(
                                              's3.browse'.tr,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: t.teal,
                                                height: 1.0,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else if (host.isEasyTier)
                                  Material(
                                    color: isLive ? t.tealSoft : t.well,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7),
                                      side: BorderSide(
                                        color: isLive
                                            ? t.tealRing
                                            : (classic
                                                  ? t.cardBorder
                                                  : Colors.transparent),
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => toggleEasyTierHost(host),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6.5,
                                          vertical: 4,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            AppIcon(
                                              AppIcons.power,
                                              size: 11,
                                              color: isLive
                                                  ? t.teal
                                                  : t.mutedForeground,
                                            ),
                                            const SizedBox(width: 3.5),
                                            Text(
                                              isLive ? 'ON' : 'OFF',
                                              style: TextStyle(
                                                fontFamily: 'JetBrains Mono',
                                                fontSize: 9.5,
                                                fontWeight: FontWeight.w600,
                                                color: isLive
                                                    ? t.teal
                                                    : t.mutedForeground,
                                                height: 1.0,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    'hosts.desktopReadOnly'.tr,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: t.faintForeground,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// V2/V3 长按抬升预览：与列表行同源的静态卡片（无 InkWell），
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
    final radius = dense ? 14.0 : t.hostCardRadius;
    final corners = BorderRadius.circular(radius);
    return Obx(() {
      final easytier = Get.isRegistered<EasyTierController>()
          ? Get.find<EasyTierController>()
          : null;
      final isLive = host.isEasyTier
          ? (easytier?.isRunning(host.id) ?? false)
          : Get.find<SessionsController>().hasActiveSessionForHost(host.id);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: corners,
          border: Border.all(color: t.primaryRing, width: 1.4),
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

/// 一行主机：支持点按连接、左滑露出快捷动作胶囊、长按原地抬升并弹出语义浮层。
class _HostRow extends StatefulWidget {
  const _HostRow({
    required this.host,
    required this.dense,
    required this.isFirst,
    required this.isLast,
    required this.radius,
    required this.hPad,
    required this.query,
  });

  final HostRow host;
  final bool dense;
  final bool isFirst;
  final bool isLast;
  final double radius;
  final double hPad;
  final String query;

  @override
  State<_HostRow> createState() => _HostRowState();
}

class _HostRowState extends State<_HostRow>
    with SingleTickerProviderStateMixin {
  final GlobalKey _shellKey = GlobalKey();
  bool _lifted = false;
  late final AnimationController _swipeCtrl;

  double get _revealExtent => widget.host.isSupported ? 156.0 : 106.0;

  @override
  void initState() {
    super.initState();
    _swipeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 0,
    );
  }

  @override
  void dispose() {
    _swipeCtrl.dispose();
    super.dispose();
  }

  void _closeSwipe() {
    if (_swipeCtrl.value > 0) {
      _swipeCtrl.animateTo(0, curve: AppMotion.curve);
    }
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = -details.primaryDelta! / _revealExtent;
    _swipeCtrl.value = (_swipeCtrl.value + delta).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    final vx = details.velocity.pixelsPerSecond.dx;
    final shouldOpen = vx < -220 || (vx <= 220 && _swipeCtrl.value > 0.36);
    _swipeCtrl.animateTo(shouldOpen ? 1.0 : 0.0, curve: AppMotion.curve);
  }

  Future<void> _openMenu() async {
    _closeSwipe();
    final box = _shellKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final full = box.localToGlobal(Offset.zero) & box.size;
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
          isFirst: true,
          isLast: true,
        ),
        liftCorners: BorderRadius.circular(widget.radius),
      );
    } finally {
      if (mounted) setState(() => _lifted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tile = _HostTile(
      host: widget.host,
      dense: widget.dense,
      query: widget.query,
      onBeforeTap: _swipeCtrl.value > 0.05
          ? () {
              _closeSwipe();
              return false;
            }
          : null,
      onLongPress: _openMenu,
    );

    final Widget body = widget.dense
        ? tile
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: _onDragUpdate,
            onHorizontalDragEnd: _onDragEnd,
            child: AnimatedBuilder(
              animation: _swipeCtrl,
              child: tile,
              builder: (context, child) {
                final progress = _swipeCtrl.value;
                if (progress <= 0.001) return child!;
                final dx = -progress * _revealExtent;
                final t = context.tokens;
                final shell = Get.find<ShellController>();
                return ClipRect(
                  child: Stack(
                    alignment: Alignment.centerRight,
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: t.recessed,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (widget.host.connectable) ...[
                                  _SwipeActionPill(
                                    icon: AppIcons.folder,
                                    label: 'SFTP',
                                    fg: t.coral,
                                    bg: t.coralSoft,
                                    onTap: () {
                                      _closeSwipe();
                                      shell.openHostSftp(widget.host);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                ] else if (widget.host.isFtp) ...[
                                  _SwipeActionPill(
                                    icon: AppIcons.folder,
                                    label:
                                        widget.host.ftpSettings.security.label,
                                    fg: t.teal,
                                    bg: t.tealSoft,
                                    onTap: () {
                                      _closeSwipe();
                                      shell.openFtp(widget.host.id);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                ] else if (widget.host.isS3) ...[
                                  _SwipeActionPill(
                                    icon: AppIcons.hardDrive,
                                    label: 'S3',
                                    fg: t.warning,
                                    bg: t.warningSoft,
                                    onTap: () {
                                      _closeSwipe();
                                      shell.openS3(widget.host.id);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                ] else if (widget.host.isWebdav) ...[
                                  _SwipeActionPill(
                                    icon: AppIcons.cloud,
                                    label: 'DAV',
                                    fg: t.teal,
                                    bg: t.tealSoft,
                                    onTap: () {
                                      _closeSwipe();
                                      shell.openWebdav(widget.host.id);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                ] else if (widget.host.isEasyTier) ...[
                                  _SwipeActionPill(
                                    icon: AppIcons.power,
                                    label: 'EasyTier',
                                    fg: t.teal,
                                    bg: t.tealSoft,
                                    onTap: () {
                                      _closeSwipe();
                                      toggleEasyTierHost(widget.host);
                                    },
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                _SwipeActionPill(
                                  icon: AppIcons.pencil,
                                  label: 'common.edit'.tr,
                                  fg: t.sky,
                                  bg: t.skySoft,
                                  onTap: () {
                                    _closeSwipe();
                                    shell.openHostEdit(hostId: widget.host.id);
                                  },
                                ),
                                const SizedBox(width: 6),
                                _SwipeActionPill(
                                  icon: AppIcons.trash,
                                  label: 'common.delete'.tr,
                                  fg: t.destructive,
                                  bg: t.destructiveContainer,
                                  onTap: () {
                                    _closeSwipe();
                                    confirmDeleteHost(context, widget.host);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Transform.translate(
                        offset: Offset(dx, 0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: t.card,
                            border: Border(
                              right: BorderSide(color: t.cardBorder),
                            ),
                          ),
                          child: child,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );

    return Opacity(
      opacity: _lifted ? 0 : 1,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.hPad),
        child: _RackRowShell(
          key: _shellKey,
          isLast: widget.isLast,
          radius: widget.radius,
          child: body,
        ),
      ),
    );
  }
}

class _SwipeActionPill extends StatelessWidget {
  const _SwipeActionPill({
    required this.icon,
    required this.label,
    required this.fg,
    required this.bg,
    required this.onTap,
  });

  final String icon;
  final String label;
  final Color fg;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 40,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, size: 13.5, color: fg),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 1.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HostTile extends StatelessWidget {
  const _HostTile({
    required this.host,
    required this.dense,
    required this.query,
    this.onBeforeTap,
    this.onLongPress,
  });

  final HostRow host;
  final bool dense;
  final String query;
  final bool Function()? onBeforeTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<ShellController>();
    return Obx(() {
      final easytier = Get.isRegistered<EasyTierController>()
          ? Get.find<EasyTierController>()
          : null;
      final isLive = host.isEasyTier
          ? (easytier?.isRunning(host.id) ?? false)
          : Get.find<SessionsController>().hasActiveSessionForHost(host.id);
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (onBeforeTap != null && !onBeforeTap!()) return;
            shell.connectHost(host);
          },
          onLongPress: onLongPress,
          child: _hostTileBody(
            context,
            host: host,
            dense: dense,
            isLive: isLive,
            query: query,
          ),
        ),
      );
    });
  }
}

/// 主机行视觉本体（列表行与长按抬升预览共用）：
/// 左侧活跃青绿光轨 + OS 平台徽标 + 名称/状态/#标签 + 等宽端点(非22高亮)/图标化认证/紧凑时间 + 尾部 SFTP。
Widget _hostTileBody(
  BuildContext context, {
  required HostRow host,
  required bool dense,
  required bool isLive,
  String query = '',
  bool interactive = true,
}) {
  final t = context.tokens;
  final classic = !AppStyle.isMiuix(context);
  final hosts = Get.find<HostsController>();
  final shell = Get.find<ShellController>();
  final easytier = Get.isRegistered<EasyTierController>()
      ? Get.find<EasyTierController>()
      : null;
  final etInfo = host.isEasyTier ? easytier?.infoOf(host.id) : null;
  final lastMs = hosts.lastConnectedMs(host.id);
  final titleColor = host.isSupported
      ? t.foreground
      : t.foreground.withValues(alpha: 0.72);
  final subColor = host.isSupported
      ? t.mutedForeground
      : t.mutedForeground.withValues(alpha: 0.78);
  final shownTags = host.tags.take(isLive ? 1 : 2).toList(growable: false);

  final s3Bucket = host.s3Settings.bucket.trim();
  final s3RootMode = host.isS3 && s3Bucket.isEmpty;

  final content = Padding(
    padding: EdgeInsets.fromLTRB(
      dense ? 11 : 13,
      dense ? 8 : 10,
      dense ? 10 : 12,
      dense ? 8 : 10,
    ),
    child: Row(
      children: [
        OsPlatformTile(
          kind: host.kind,
          platform: host.platform,
          connectable: host.connectable,
          live: isLive,
          s3RootMode: s3RootMode,
          size: dense ? 30.0 : 38.0,
          radius: dense ? 8.5 : 11.0,
        ),
        SizedBox(width: dense ? 9 : 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // 标题行按可用宽度分级收起徽标：窄栏（如网格双列）优先保住主机名，
              // 避免定宽徽标挤爆 Row（活跃态仍由左侧光轨/平台徽标体现）。
              LayoutBuilder(
                builder: (context, c) {
                  final w = c.maxWidth;
                  final showStatus = w >= 130;
                  final showExtra = !dense && w >= 220;
                  return Row(
                    children: [
                      Flexible(
                        child: _HighlightedText(
                          text: host.displayName,
                          query: query,
                          style: TextStyle(
                            fontSize: dense ? 13 : 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: titleColor,
                          ),
                        ),
                      ),
                      if (isLive && showStatus) ...[
                        const SizedBox(width: 5.5),
                        _MicroBadge(
                          label: host.isEasyTier
                              ? 'easytier.statusRunning'.tr
                              : 'hosts.filterActive'.tr,
                          fg: t.teal,
                          bg: t.tealSoft,
                        ),
                      ],
                      if (showExtra && shownTags.isNotEmpty)
                        for (final tag in shownTags) ...[
                          const SizedBox(width: 5),
                          _TagMicroPill(tag: tag, query: query),
                        ],
                      if (!host.isSupported && showStatus) ...[
                        if (showExtra) ...[
                          const SizedBox(width: 5.5),
                          _MicroBadge(
                            label: HostKind.fromStrOrDefault(host.kind).label,
                            fg: t.mutedForeground,
                            bg: t.well,
                            monospace: true,
                          ),
                        ],
                        const SizedBox(width: 5),
                        _MicroBadge(
                          label: 'hosts.desktopOnly'.tr,
                          fg: t.faintForeground,
                          bg: t.well,
                          border: t.cardBorder,
                        ),
                      ] else if (host.isSupported &&
                          host.isS3 &&
                          showExtra) ...[
                        const SizedBox(width: 5.5),
                        _MicroBadge(
                          label: 'S3',
                          fg: t.warning,
                          bg: t.warningSoft,
                          monospace: true,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          flex: 0,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 112),
                            child: _MicroBadge(
                              label: s3Bucket.isNotEmpty
                                  ? s3Bucket
                                  : 's3.allBuckets'.tr,
                              fg: t.mutedForeground,
                              bg: t.well,
                              monospace: s3Bucket.isNotEmpty,
                            ),
                          ),
                        ),
                      ] else if (host.isSupported &&
                          host.isWebdav &&
                          showExtra) ...[
                        const SizedBox(width: 5.5),
                        _MicroBadge(
                          label: 'WebDAV',
                          fg: t.teal,
                          bg: t.tealSoft,
                          monospace: true,
                        ),
                        if (host.webdavSettings.root.trim().isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Flexible(
                            flex: 0,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 112),
                              child: _MicroBadge(
                                label: host.webdavSettings.root.trim(),
                                fg: t.mutedForeground,
                                bg: t.well,
                                monospace: true,
                              ),
                            ),
                          ),
                        ],
                      ] else if (host.isSupported &&
                          host.isFtp &&
                          showExtra) ...[
                        const SizedBox(width: 5.5),
                        _MicroBadge(
                          label: host.ftpSettings.security.label,
                          fg: t.teal,
                          bg: t.tealSoft,
                          monospace: true,
                        ),
                      ] else if (host.isSupported &&
                          host.isEasyTier &&
                          showExtra) ...[
                        const SizedBox(width: 5.5),
                        _MicroBadge(
                          label:
                              host.easytierSettings.access == EasyTierAccess.tun
                              ? 'TUN'
                              : 'SOCKS5 :${host.easytierSettings.socks5Port}',
                          fg: t.sky,
                          bg: t.skySoft,
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Flexible(
                    child: host.isS3 && dense
                        ? Text(
                            '${s3Bucket.isNotEmpty ? s3Bucket : 's3.allBuckets'.tr} · ${displayS3Endpoint(host.hostname)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 10.5,
                              color: subColor,
                            ),
                          )
                        : _EndpointText(
                            host: host,
                            fontSize: dense ? 10.5 : 11.5,
                            color: subColor,
                          ),
                  ),
                  if (host.connectable && !dense) ...[
                    const SizedBox(width: 6),
                    _AuthGlyph(host: host),
                    if (lastMs != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        _compactRecency(lastMs),
                        style: TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: t.faintForeground,
                        ),
                      ),
                    ],
                  ] else if ((host.isS3 || host.isWebdav || host.isFtp) &&
                      !dense &&
                      lastMs != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      _compactRecency(lastMs),
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: t.faintForeground,
                      ),
                    ),
                  ] else if (host.isEasyTier &&
                      isLive &&
                      etInfo != null &&
                      etInfo.virtualIpOnly.isNotEmpty &&
                      !dense) ...[
                    const SizedBox(width: 6),
                    Text(
                      '· ${etInfo.virtualIpOnly}',
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: t.teal,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if ((host.isS3 || host.isWebdav || host.isFtp) && !dense) ...[
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: AppIcon(
              AppIcons.chevronRight,
              size: 15,
              color: t.faintForeground,
            ),
          ),
        ],
        if ((host.connectable || host.isFtp) && !dense) ...[
          const SizedBox(width: 8),
          if (interactive && host.isFtp)
            Tooltip(
              message: 'ftp.openBrowser'.tr,
              child: Material(
                color: t.tealSoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(classic ? 10 : 11),
                  side: BorderSide(color: t.teal.withValues(alpha: 0.28)),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => shell.openFtp(host.id),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: AppIcon(AppIcons.folder, size: 15, color: t.teal),
                    ),
                  ),
                ),
              ),
            )
          else if (interactive)
            Tooltip(
              message: 'hosts.sftpShortcut'.tr,
              child: Material(
                color: t.well,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(classic ? 10 : 11),
                  side: classic
                      ? BorderSide(color: t.cardBorder)
                      : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => shell.openHostSftp(host),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: AppIcon(AppIcons.folder, size: 15, color: t.coral),
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: t.well,
                borderRadius: BorderRadius.circular(classic ? 10 : 11),
                border: classic ? Border.all(color: t.cardBorder) : null,
              ),
              child: Center(
                child: AppIcon(AppIcons.folder, size: 15, color: t.coral),
              ),
            ),
        ],
        if (host.isEasyTier && !dense) ...[
          const SizedBox(width: 8),
          if (interactive)
            Tooltip(
              message: isLive ? 'easytier.stop'.tr : 'easytier.start'.tr,
              child: Material(
                color: isLive ? t.tealSoft : t.well,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(classic ? 10 : 11),
                  side: isLive
                      ? BorderSide(color: t.tealRing)
                      : (classic
                            ? BorderSide(color: t.cardBorder)
                            : BorderSide.none),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => toggleEasyTierHost(host),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: AppIcon(
                        AppIcons.power,
                        size: 15,
                        color: isLive ? t.teal : t.mutedForeground,
                      ),
                    ),
                  ),
                ),
              ),
            )
          else
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isLive ? t.tealSoft : t.well,
                borderRadius: BorderRadius.circular(classic ? 10 : 11),
                border: classic ? Border.all(color: t.cardBorder) : null,
              ),
              child: Center(
                child: AppIcon(
                  AppIcons.power,
                  size: 15,
                  color: isLive ? t.teal : t.mutedForeground,
                ),
              ),
            ),
        ],
      ],
    ),
  );

  if (!isLive) return content;
  return Stack(
    children: [
      content,
      Positioned(
        left: 0,
        top: dense ? 8 : 10,
        bottom: dense ? 8 : 10,
        child: Container(
          width: 2.5,
          decoration: BoxDecoration(
            color: t.teal,
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(3),
            ),
          ),
        ),
      ),
    ],
  );
}

class _MicroBadge extends StatelessWidget {
  const _MicroBadge({
    required this.label,
    required this.fg,
    required this.bg,
    this.border,
    this.monospace = false,
  });

  final String label;
  final Color fg;
  final Color bg;
  final Color? border;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: border != null ? Border.all(color: border!) : null,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: TextStyle(
          fontFamily: monospace ? 'JetBrains Mono' : null,
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: fg,
          height: 1.1,
        ),
      ),
    );
  }
}

class _TagMicroPill extends StatelessWidget {
  const _TagMicroPill({required this.tag, required this.query});

  final String tag;
  final String query;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final q = query.trim().toLowerCase();
    final isTagQuery =
        q.startsWith('#') || q.startsWith('tag:') || q.startsWith('tag：');
    final stripped = isTagQuery
        ? q.replaceFirst(RegExp(r'^(#|tag:|tag：)'), '').trim()
        : q;
    final hit = stripped.isNotEmpty && tag.toLowerCase().contains(stripped);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
      decoration: BoxDecoration(
        color: hit ? t.primaryContainer : t.well,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        isTagQuery ? '#$tag' : tag,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'JetBrains Mono',
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: hit ? t.onPrimaryContainer : t.mutedForeground,
          height: 1.05,
        ),
      ),
    );
  }
}

/// 极简符号化认证标识：私钥着青绿钥匙图标、密码着柔和锁图标，释出地址栏空间。
class _AuthGlyph extends StatelessWidget {
  const _AuthGlyph({required this.host});

  final HostRow host;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isKey = host.authMethod == 'key' && !host.promptEveryTime;
    return Tooltip(
      message: hostAuthLabel(host),
      child: AppIcon(
        isKey ? AppIcons.key : AppIcons.lock,
        size: 11.5,
        color: isKey ? t.teal.withValues(alpha: 0.85) : t.faintForeground,
      ),
    );
  }
}

/// 等宽端点显示：SSH/SFTP 默认 22 端口自动省略，非标端口（如 `:2222`）蓝青高亮。
class _EndpointText extends StatelessWidget {
  const _EndpointText({
    required this.host,
    required this.fontSize,
    required this.color,
  });

  final HostRow host;
  final double fontSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final baseStyle = TextStyle(
      fontFamily: 'JetBrains Mono',
      fontSize: fontSize,
      color: color,
    );
    if (!host.connectable) {
      return Text(
        _displayEndpoint(host),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final base = '${host.user}@${host.hostname}';
    if (host.port == 22 || host.port <= 0) {
      return Text(
        base,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    return Text.rich(
      TextSpan(
        text: base,
        style: baseStyle,
        children: [
          TextSpan(
            text: ':${host.port}',
            style: baseStyle.copyWith(
              color: t.sky,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 搜索匹配词柔和底色高亮（无搜索词时直出普通 Text 零额外开销）。
class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
  });

  final String text;
  final String query;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final q = query.trim();
    if (q.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final clean = q
        .replaceFirst(RegExp(r'^(#|tag:|tag：)', caseSensitive: false), '')
        .trim();
    if (clean.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final idx = text.toLowerCase().indexOf(clean.toLowerCase());
    if (idx < 0) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final t = context.tokens;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          if (idx > 0) TextSpan(text: text.substring(0, idx)),
          TextSpan(
            text: text.substring(idx, idx + clean.length),
            style: style.copyWith(
              color: t.primary,
              backgroundColor: t.primaryContainer,
            ),
          ),
          if (idx + clean.length < text.length)
            TextSpan(text: text.substring(idx + clean.length)),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 列表副标题里的地址：S3 / WebDAV / 串口 / EasyTier 不拼 `user@host:port`。
String _displayEndpoint(HostRow host) {
  return switch (HostKind.fromStrOrDefault(host.kind)) {
    HostKind.s3 => displayS3Endpoint(host.hostname),
    HostKind.webdav => displayWebdavEndpoint(host.hostname),
    HostKind.serial || HostKind.easyTier => host.hostname,
    _ => host.endpoint,
  };
}

/// V3 紧凑相对时间（2m / 1h / 3d），保持等宽对齐不挤占端点地址。
String _compactRecency(int ms) {
  final diff = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(ms),
  );
  if (diff.inMinutes < 1) return '1m';
  if (diff.inHours < 1) return '${diff.inMinutes}m';
  if (diff.inDays < 1) return '${diff.inHours}h';
  return '${diff.inDays}d';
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
          borderRadius: BorderRadius.circular(t.hostCardRadius),
          border: t.isMiuix ? null : Border.all(color: t.cardBorder),
        ),
      ),
    );
  }
}
