import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:forui/forui.dart';
import 'package:get/get.dart';

import '../features/hosts/host_browser.dart';
import '../routes.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../state/settings_controller.dart';
import '../state/transfers_controller.dart';
import '../ui/badge.dart';
import '../ui/field.dart';
import '../ui/icon.dart';
import '../ui/icon_button.dart';
import '../ui/icons.dart';
import '../ui/os_icon.dart';
import '../ui/page.dart';
import '../ui/sidebar_item.dart';
import '../ui/style.dart';
import '../ui/theme.dart';
import '../ui/tokens.dart';
import 'page_tables.dart';
import 'shell_controller.dart';

/// 常规壳（iPad / Android 平板横屏）：固定侧栏 + 内容栏导航栈。
/// FloatingDock 隐藏，侧栏入口用 SidebarItem（§4.1）。
///
/// 侧栏收起（FlClash `NavigationSidebar` 同几何/交互）：顶部收起按钮把侧栏
/// 收为 48pt icon rail、再点展开回 320pt；250ms 宽度过渡，标签淡出 + 裁切
/// （图标位置不动），rail 态入口带 tooltip；状态持久化 `app.sidebar_collapsed`。
class RegularShell extends StatelessWidget {
  const RegularShell({super.key});

  /// FlClash _compactWidth / 本仓侧栏展开宽。
  static const double _railWidth = 48;
  static const double _expandedWidth = 320;

  static final List<GetPage<dynamic>> _contentPages = contentPages();
  static const Widget _hostBrowser = Expanded(child: HostBrowser(dense: true));

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final s = Get.find<SettingsController>();
    return Scaffold(
      backgroundColor: t.background,
      body: Row(
        children: [
          Obx(
            () => TweenAnimationBuilder<double>(
              tween: Tween(end: s.sidebarCollapsed.value ? 0.0 : 1.0),
              duration: AppMotion.of(
                context,
                const Duration(milliseconds: 250),
              ),
              curve: AppMotion.curve,
              child: _hostBrowser,
              builder: (context, progress, browser) => SizedBox(
                key: const ValueKey('regular-sidebar'),
                width: lerpDouble(_railWidth, _expandedWidth, progress),
                child: _Sidebar(progress: progress, hostBrowser: browser!),
              ),
            ),
          ),
          if (AppStyle.isForui(context))
            ForuiThemeBridge(
              child: FDivider(
                axis: Axis.vertical,
                style: FDividerStyleDelta.delta(
                  color: t.border,
                  padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                ),
              ),
            )
          else if (AppStyle.isMiuix(context))
            const MiuixVerticalDivider()
          else
            VerticalDivider(width: 1, color: t.cardBorder),
          Expanded(
            child: Navigator(
              key: Get.nestedKey(NavIds.content),
              initialRoute: Routes.welcome,
              observers: [
                GetObserver(null, Get.routing),
                Get.find<ShellController>().observerFor(NavIds.content),
              ],
              onGenerateRoute: (settings) {
                for (final page in _contentPages) {
                  if (page.name == settings.name) {
                    return GetPageRoute(
                      settings: settings,
                      page: page.page,
                      binding: page.binding,
                      customTransition: AppCupertinoTransition.instance,
                      transitionDuration: kAppPageTransitionDuration,
                      popGesture: true,
                    );
                  }
                }
                return null;
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.progress, required this.hostBrowser});

  /// 0 = rail，1 = 展开；过渡期间行按展开宽排布并裁切（FlClash 同手法）。
  final double progress;
  final Widget hostBrowser;

  double get _labelOpacity => ((progress - 0.4) / 0.6).clamp(0.0, 1.0);

  bool get _rail => progress < 0.5;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hosts = Get.find<HostsController>();
    final shell = Get.find<ShellController>();
    final sessions = Get.find<SessionsController>();
    final transfers = Get.find<TransfersController>();
    final s = Get.find<SettingsController>();
    return ColoredBox(
      color: t.recessed,
      child: SafeArea(
        right: false,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                AppIconButton(
                  size: 38,
                  subtle: true,
                  icon: s.sidebarCollapsed.value
                      ? AppIcons.sidebarRight
                      : AppIcons.sidebarLeft,
                  tooltip:
                      (s.sidebarCollapsed.value
                              ? 'sidebar.expand'
                              : 'sidebar.collapse')
                          .tr,
                  onPressed: () =>
                      s.setSidebarCollapsed(!s.sidebarCollapsed.value),
                ),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: AlignmentDirectional.centerStart,
                        minWidth: 272,
                        maxWidth: 272,
                        child: Opacity(
                          opacity: _labelOpacity,
                          child: Row(
                            children: [
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'dock.hosts'.tr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              Obx(() {
                                final active = sessions.activeCount;
                                if (active == 0) return const SizedBox.shrink();
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Container(
                                    height: 22,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: t.tealSoft,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.full,
                                      ),
                                      border: Border.all(color: t.tealRing),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppStatusDot(
                                          color: t.teal,
                                          size: 5.5,
                                          glow: true,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$active',
                                          style: TextStyle(
                                            fontFamily: 'JetBrains Mono',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: t.teal,
                                            height: 1.05,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: AppIconButton(
                                  primary: true,
                                  icon: AppIcons.plus,
                                  tooltip: 'hosts.add'.tr,
                                  onPressed: () => shell.openHostEdit(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.centerStart,
                    minWidth: 312,
                    maxWidth: 312,
                    child: IgnorePointer(
                      ignoring: _rail,
                      child: Column(
                        children: [
                          _maybeFade(
                            _labelOpacity,
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                              ),
                              child: AppTextField(
                                hint: 'hosts.searchHint'.tr,
                                dense: true,
                                prefix: AppIcon(
                                  AppIcons.search,
                                  size: 15,
                                  color: t.mutedForeground,
                                ),
                                onChanged: (v) => hosts.query.value = v,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          hostBrowser,
                        ],
                      ),
                    ),
                  ),
                ),
                if (_rail)
                  Positioned.fill(
                    child: Obx(() {
                      final quick = hosts.recentConnectable.take(5).toList();
                      return ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: quick.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final host = quick[i];
                          final live = sessions.hasActiveSessionForHost(
                            host.id,
                          );
                          return Center(
                            child: Tooltip(
                              message: host.displayName,
                              child: GestureDetector(
                                onTap: () {
                                  final existing = sessions
                                      .activeSessionForHost(host.id);
                                  if (existing != null) {
                                    shell.openSession(existing.id);
                                  } else {
                                    shell.connectHost(host);
                                  }
                                },
                                child: OsPlatformTile(
                                  kind: host.kind,
                                  platform: host.platform,
                                  connectable: host.connectable,
                                  live: live,
                                  s3RootMode:
                                      host.isS3 &&
                                      host.s3Settings.bucket.trim().isEmpty,
                                  size: 32,
                                  radius: 9,
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    }),
                  ),
              ],
            ),
          ),
          if (AppStyle.isForui(context))
            ForuiThemeBridge(
              child: FDivider(
                style: FDividerStyleDelta.delta(
                  color: t.border,
                  padding: EdgeInsetsGeometryDelta.value(EdgeInsets.zero),
                ),
              ),
            )
          else if (AppStyle.isMiuix(context))
            const MiuixHorizontalDivider()
          else
            Divider(height: 1, color: t.cardBorder),
          Padding(
            padding: EdgeInsets.all(_rail ? 0 : AppSpacing.sm),
            child: SizedBox(
              height: AppStyle.isForui(context) ? 144 : 132,
              child: ClipRect(
                child: OverflowBox(
                  alignment: _rail
                      ? Alignment.center
                      : AlignmentDirectional.centerStart,
                  minWidth: 304,
                  maxWidth: 304,
                  child: Column(
                    children: [
                      Obx(
                        () => _entry(
                          icon: AppIcons.terminal,
                          label: 'dock.sessions'.tr,
                          badge: sessions.activeCount > 0
                              ? AppBadge(
                                  label: '${sessions.activeCount}',
                                  tone: AppBadgeTone.magenta,
                                  monospace: true,
                                )
                              : null,
                          onTap: () =>
                              Get.toNamed(Routes.sessions, id: NavIds.content),
                        ),
                      ),
                      Obx(
                        () => _entry(
                          icon: AppIcons.arrowUpDown,
                          label: 'transfers.title'.tr,
                          badge: transfers.activeCount > 0
                              ? AppBadge(
                                  label: '${transfers.activeCount}',
                                  tone: AppBadgeTone.primary,
                                  monospace: true,
                                )
                              : null,
                          onTap: () =>
                              Get.toNamed(Routes.transfers, id: NavIds.content),
                        ),
                      ),
                      _entry(
                        icon: AppIcons.settings,
                        label: 'dock.settings'.tr,
                        onTap: () =>
                            Get.toNamed(Routes.settings, id: NavIds.content),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _maybeFade(double opacity, Widget child) =>
      opacity >= 0.999 ? child : Opacity(opacity: opacity, child: child);

  /// rail 态入口只余图标，标签改 tooltip（FlClash rowTooltip 同语义）。
  Widget _entry({
    required String icon,
    required String label,
    Widget? badge,
    required VoidCallback onTap,
  }) {
    final item = SidebarItem(
      icon: icon,
      label: label,
      badge: badge,
      labelOpacity: _labelOpacity,
      centered: _rail,
      onTap: onTap,
    );
    return _rail ? Tooltip(message: label, child: item) : item;
  }
}
