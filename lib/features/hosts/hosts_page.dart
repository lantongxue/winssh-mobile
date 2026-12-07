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
            color: t.muted,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: Border.all(color: t.border),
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
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xs),
          child: Center(
            child: Semantics(
              button: true,
              label: 'hosts.add'.tr,
              child: Tooltip(
                message: 'hosts.add'.tr,
                child: Builder(
                  builder: (ctx) {
                    final classic = AppStyle.isClassic(ctx);
                    final btnSize = classic ? 34.0 : 36.0;
                    final radius = classic ? 10.0 : 18.0;
                    return Material(
                      color: t.primarySolid,
                      borderRadius: BorderRadius.circular(radius),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => shell.openHostEdit(),
                        child: SizedBox(
                          width: btnSize,
                          height: btnSize,
                          child: Center(
                            child: AppIcon(
                              AppIcons.plus,
                              size: 18,
                              color: t.primaryForeground,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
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
