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
import 'host_browser.dart';

/// 主机列表（§5.1）：搜索 + 协议筛选 + 按分组展示（可折叠、组内计数）。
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
          const Expanded(child: HostBrowser()),
        ],
      ),
    );
  }
}
