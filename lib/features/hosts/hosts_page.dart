import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/style.dart';
import '../../ui/tokens.dart';
import 'host_actions.dart';
import 'host_browser.dart';

/// 主机列表（V2 现代化视图）：总数胶囊 + 紧凑左标搜索井 + 分组圆角卡片 + 活跃会话快捷回切。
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
      titleTrailing: Obx(() {
        final count = hosts.hosts.length;
        if (count == 0) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: t.well,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: Border.all(color: t.cardBorder),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: t.mutedForeground,
              height: 1.15,
            ),
          ),
        );
      }),
      actions: [
        AppIconButton(
          icon: AppIcons.folderPlus,
          subtle: true,
          tooltip: 'edit.newGroup'.tr,
          onPressed: () => showCreateGroupDialog(context),
        ),
        if (AppStyle.isClassic(context)) const SizedBox(width: 8),
        Padding(
          padding: EdgeInsets.only(
            right: AppStyle.isClassic(context) ? AppSpacing.xs : 0,
          ),
          child: AppIconButton(
            icon: AppIcons.plus,
            primary: true,
            tooltip: 'hosts.add'.tr,
            onPressed: () => shell.openHostEdit(),
          ),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              2,
              AppSpacing.lg,
              10,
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
          const Expanded(child: HostBrowser()),
        ],
      ),
    );
  }
}
