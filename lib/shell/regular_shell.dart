import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../routes.dart';
import '../state/hosts_controller.dart';
import '../state/sessions_controller.dart';
import '../state/transfers_controller.dart';
import '../ui/badge.dart';
import '../ui/field.dart';
import '../ui/icon.dart';
import '../ui/icon_button.dart';
import '../ui/icons.dart';
import '../ui/list_item.dart';
import '../ui/sidebar_item.dart';
import '../ui/tokens.dart';
import 'page_tables.dart';
import 'shell_controller.dart';

/// 常规壳（iPad / Android 平板横屏）：固定侧栏 + 内容栏导航栈。
/// FloatingDock 隐藏，侧栏入口用 SidebarItem（§4.1）。
class RegularShell extends StatelessWidget {
  const RegularShell({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      backgroundColor: t.background,
      body: Row(
        children: [
          SizedBox(width: 320, child: const _Sidebar()),
          VerticalDivider(width: 1, color: t.border),
          Expanded(
            child: Navigator(
              key: Get.nestedKey(NavIds.content),
              initialRoute: Routes.welcome,
              observers: [
                GetObserver(null, Get.routing),
                Get.find<ShellController>().observerFor(NavIds.content),
              ],
              onGenerateRoute: (settings) {
                for (final page in contentPages()) {
                  if (page.name == settings.name) {
                    return GetPageRoute(
                      settings: settings,
                      page: page.page,
                      binding: page.binding,
                      transition: Transition.cupertino,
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
  const _Sidebar();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hosts = Get.find<HostsController>();
    final shell = Get.find<ShellController>();
    final sessions = Get.find<SessionsController>();
    final transfers = Get.find<TransfersController>();
    return SafeArea(
      right: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'dock.hosts'.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.plus,
                  tooltip: 'hosts.add'.tr,
                  onPressed: () => shell.openHostEdit(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: AppTextField(
              hint: 'hosts.searchHint'.tr,
              onChanged: (v) => hosts.query.value = v,
              suffix: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: AppIcon(
                  AppIcons.search,
                  size: AppIconSize.sm,
                  color: t.mutedForeground,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Expanded(
            child: Obx(() {
              final list = hosts.filtered;
              if (list.isEmpty) {
                return Center(
                  child: Text(
                    hosts.query.value.isEmpty
                        ? 'hosts.emptyTitle'.tr
                        : 'hosts.noResults'.tr,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final h = list[i];
                  return AppListItem(
                    height: 52,
                    title: h.displayName,
                    subtitle: h.endpoint,
                    onTap: () => shell.connectHost(h),
                  );
                },
              );
            }),
          ),
          Divider(height: 1, color: t.border),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              children: [
                Obx(
                  () => SidebarItem(
                    icon: AppIcons.terminal,
                    label: 'dock.sessions'.tr,
                    badge: sessions.activeCount > 0
                        ? AppBadge(
                            label: '${sessions.activeCount}',
                            tone: AppBadgeTone.success,
                          )
                        : null,
                    onTap: () =>
                        Get.toNamed(Routes.sessions, id: NavIds.content),
                  ),
                ),
                Obx(
                  () => SidebarItem(
                    icon: AppIcons.arrowUpDown,
                    label: 'transfers.title'.tr,
                    badge: transfers.activeCount > 0
                        ? AppBadge(
                            label: '${transfers.activeCount}',
                            tone: AppBadgeTone.warning,
                          )
                        : null,
                    onTap: () =>
                        Get.toNamed(Routes.transfers, id: NavIds.content),
                  ),
                ),
                SidebarItem(
                  icon: AppIcons.settings,
                  label: 'dock.settings'.tr,
                  onTap: () => Get.toNamed(Routes.settings, id: NavIds.content),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
