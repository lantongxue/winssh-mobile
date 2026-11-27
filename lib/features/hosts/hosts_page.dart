import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../native/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/badge.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/menu.dart';
import '../../ui/page.dart';
import '../../ui/field.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';

/// 主机列表（§5.1）：搜索即时过滤、最近连接倒序、空态/无结果态。
class HostsPage extends StatelessWidget {
  const HostsPage({super.key});

  static String authLabel(HostRow h) {
    if (h.promptEveryTime) return 'hosts.authPrompt'.tr;
    if (h.authMethod == 'key') return 'hosts.authKey'.tr;
    return 'hosts.authPassword'.tr;
  }

  void _showMenu(BuildContext context, HostRow h) {
    final hosts = Get.find<HostsController>();
    final shell = Get.find<ShellController>();
    showAppMenu(context, [
      if (h.connectable)
        AppMenuEntry(
          id: 'connect',
          label: 'hosts.connect'.tr,
          icon: AppIcons.terminal,
          onTap: () => shell.connectHost(h),
        ),
      if (h.connectable)
        AppMenuEntry(
          id: 'sftp',
          label: 'hosts.sftpOnly'.tr,
          icon: AppIcons.folder,
          onTap: () async {
            final entry = await Get.find<SessionsController>().connect(h);
            shell.openSftp(entry.id);
          },
        ),
      AppMenuEntry(
        id: 'star',
        label: hosts.isStarred(h.id) ? 'hosts.unstar'.tr : 'hosts.star'.tr,
        icon: AppIcons.star,
        onTap: () async {
          await hosts.toggleStar(h.id);
          AppToast.success(
            hosts.isStarred(h.id) ? 'hosts.starred'.tr : 'hosts.unstarred'.tr,
          );
        },
      ),
      AppMenuEntry(
        id: 'edit',
        label: 'common.edit'.tr,
        icon: AppIcons.pencil,
        onTap: () => shell.openHostEdit(hostId: h.id),
      ),
      AppMenuEntry(
        id: 'duplicate',
        label: 'hosts.duplicate'.tr,
        icon: AppIcons.copy,
        onTap: () async {
          await hosts.create(h.copyWith(id: '', name: '${h.displayName} copy'));
          AppToast.success('hosts.duplicated'.tr);
        },
      ),
      AppMenuEntry(
        id: 'delete',
        label: 'common.delete'.tr,
        icon: AppIcons.trash,
        danger: true,
        onTap: () => _confirmDelete(context, h),
      ),
    ]);
  }

  Future<void> _confirmDelete(BuildContext context, HostRow h) async {
    final ok = await showAppConfirm(
      context,
      title: 'hosts.deleteTitle'.tr,
      message: 'hosts.deleteMessage'.trParams({'name': h.displayName}),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    await Get.find<HostsController>().remove(h.id);
    AppToast.success('hosts.deleted'.tr);
  }

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    final shell = Get.find<ShellController>();
    final t = context.tokens;
    return AppPage(
      title: 'hosts.title'.tr,
      large: true,
      actions: [
        AppIconButton(
          icon: AppIcons.plus,
          tooltip: 'hosts.add'.tr,
          onPressed: () => shell.openHostEdit(),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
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
          Expanded(
            child: Obx(() {
              if (hosts.loading.value && hosts.hosts.isEmpty) {
                return ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: const [
                    AppSkeleton(height: 56),
                    SizedBox(height: AppSpacing.md),
                    AppSkeleton(height: 56),
                    SizedBox(height: AppSpacing.md),
                    AppSkeleton(height: 56),
                  ],
                );
              }
              if (hosts.hosts.isEmpty) {
                return AppEmpty(
                  icon: AppIcons.server,
                  title: 'hosts.emptyTitle'.tr,
                  message: 'hosts.emptyMessage'.tr,
                  actionLabel: 'hosts.add'.tr,
                  onAction: () => shell.openHostEdit(),
                );
              }
              final list = hosts.filtered;
              if (list.isEmpty) {
                return AppEmpty(
                  icon: AppIcons.search,
                  title: 'hosts.noResults'.tr,
                  message: 'hosts.noResultsMessage'.tr,
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                itemCount: list.length,
                separatorBuilder: (_, _) => const Padding(
                  padding: EdgeInsets.only(left: AppSpacing.lg),
                  child: Divider(height: 1),
                ),
                itemBuilder: (context, i) {
                  final h = list[i];
                  final lastMs = hosts.lastConnectedMs(h.id);
                  return Builder(
                    builder: (itemContext) => AppListItem(
                      height: 64,
                      title: h.displayName,
                      titleWidget: Row(
                        children: [
                          if (hosts.isStarred(h.id)) ...[
                            AppIcon(
                              AppIcons.star,
                              size: AppIconSize.sm,
                              color: t.warning,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                          ],
                          Flexible(
                            child: Text(
                              h.displayName,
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
                            '${h.endpoint} · ${authLabel(h)}',
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (lastMs != null)
                            Text(
                              Fmt.relativeTime(
                                DateTime.fromMillisecondsSinceEpoch(lastMs),
                              ),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                        ],
                      ),
                      trailing: h.connectable
                          ? null
                          : AppBadge(label: 'hosts.desktopOnly'.tr),
                      onTap: () => shell.connectHost(h),
                      onLongPress: () => _showMenu(itemContext, h),
                    ),
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}
