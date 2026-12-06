import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/tokens.dart';
import 'host_actions.dart';
import 'host_browser.dart';

/// 主机列表（V2 现代化视图）：分组圆角卡片 + 活跃会话快捷回切 + 一键 SFTP 入口。
class HostsPage extends StatelessWidget {
  const HostsPage({super.key});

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
          icon: AppIcons.folderPlus,
          tooltip: 'edit.newGroup'.tr,
          onPressed: () => showCreateGroupDialog(context),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
          child: Semantics(
            button: true,
            label: 'hosts.add'.tr,
            child: Tooltip(
              message: 'hosts.add'.tr,
              child: GestureDetector(
                onTap: () => shell.openHostEdit(),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: t.primary,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: t.primary.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    AppIcons.plus,
                    size: AppIconSize.md,
                    color: t.primaryForeground,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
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
          const Expanded(child: HostBrowser()),
        ],
      ),
    );
  }
}
