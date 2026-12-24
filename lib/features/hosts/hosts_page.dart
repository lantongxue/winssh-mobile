import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../state/settings_controller.dart';
import '../../ui/badge.dart';
import '../../ui/field.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/page.dart';
import '../../ui/style.dart';
import '../../ui/tokens.dart';
import 'host_actions.dart';
import 'host_browser.dart';

/// 主机管理面板（V3 精密主机工作台）：
/// - Tier 1 紧凑指令页头：大标题 + 在线状态直跳胶囊（零活跃回退总数胶囊）+ 列表↔网格切换 + 新建分组 + 添加主机；
/// - Tier 2 统一搜索井（含 `#tag` 快填与一键清空）+ 下方范围/分组快跳轨与机架分组/双列网格主体。
class HostsPage extends StatefulWidget {
  const HostsPage({super.key});

  @override
  State<HostsPage> createState() => _HostsPageState();
}

class _HostsPageState extends State<HostsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final initial = Get.find<HostsController>().query.value;
    if (initial.isNotEmpty) {
      _searchCtrl.text = initial;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setQuery(String value) {
    final hosts = Get.find<HostsController>();
    if (_searchCtrl.text != value) {
      _searchCtrl.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      );
    }
    hosts.query.value = value;
  }

  @override
  Widget build(BuildContext context) {
    final hosts = Get.find<HostsController>();
    final sessions = Get.find<SessionsController>();
    final settings = Get.find<SettingsController>();
    final shell = Get.find<ShellController>();
    final t = context.tokens;
    final classic = AppStyle.isClassic(context);
    final bordered = !AppStyle.isMiuix(context);

    return AppPage(
      title: 'hosts.title'.tr,
      large: true,
      titleTrailing: Obx(() {
        final active = sessions.activeCount;
        final total = hosts.hosts.length;
        if (active > 0) {
          return _LiveHeaderPill(
            activeCount: active,
            onTap: () {
              HapticFeedback.selectionClick();
              shell.switchTab(1);
            },
          );
        }
        if (total == 0) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: t.well,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: bordered ? Border.all(color: t.cardBorder) : null,
          ),
          child: Text(
            '$total',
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
        Obx(() {
          if (hosts.hosts.isEmpty) return const SizedBox.shrink();
          final isGrid = settings.hostsGridView.value;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIconButton(
                icon: isGrid ? AppIcons.list : AppIcons.grid,
                subtle: !isGrid,
                tinted: isGrid,
                tooltip: (isGrid ? 'hosts.viewList' : 'hosts.viewGrid').tr,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  settings.setHostsGridView(!isGrid);
                },
              ),
              SizedBox(width: classic ? 6 : 8),
              AppIconButton(
                icon: AppIcons.folderPlus,
                subtle: true,
                tooltip: 'edit.newGroup'.tr,
                onPressed: () => showCreateGroupDialog(context),
              ),
              const SizedBox(width: 6),
            ],
          );
        }),
        Padding(
          padding: EdgeInsets.only(right: classic ? AppSpacing.xs : 0),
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
          Obx(() {
            if (hosts.hosts.isEmpty && !hosts.loading.value) {
              return const SizedBox.shrink();
            }
            final hasQuery = hosts.query.value.isNotEmpty;
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                2,
                AppSpacing.lg,
                8,
              ),
              child: Focus(
                focusNode: _searchFocus,
                skipTraversal: true,
                child: AppTextField(
                  controller: _searchCtrl,
                  hint: 'hosts.searchHint'.tr,
                  dense: true,
                  prefix: AppIcon(
                    AppIcons.search,
                    size: 15,
                    color: hasQuery ? t.primary : t.mutedForeground,
                  ),
                  suffix: hasQuery
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _setQuery(''),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4, right: 8),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: t.well,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: AppIcon(
                                AppIcons.x,
                                size: 11,
                                color: t.mutedForeground,
                              ),
                            ),
                          ),
                        )
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            _setQuery('#');
                            _searchFocus.requestFocus();
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4, right: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: t.well,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '#tag',
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: t.faintForeground,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                        ),
                  onChanged: (v) => hosts.query.value = v,
                ),
              ),
            );
          }),
          const Expanded(child: HostBrowser()),
        ],
      ),
    );
  }
}

/// V3 标题旁交互式在线状态胶囊（替代旧版 52px 渐变提示横幅）。
class _LiveHeaderPill extends StatelessWidget {
  const _LiveHeaderPill({required this.activeCount, required this.onTap});

  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.full),
        child: Ink(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8.5),
          decoration: BoxDecoration(
            color: t.tealSoft,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: Border.all(color: t.tealRing),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppStatusDot(color: t.teal, size: 6.5, glow: true),
              const SizedBox(width: 5.5),
              Text(
                'hosts.livePill'.trParams({'n': '$activeCount'}),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: t.teal,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: 2.5),
              AppIcon(AppIcons.arrowUpRight, size: 11, color: t.teal),
            ],
          ),
        ),
      ),
    );
  }
}
