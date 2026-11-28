import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../shell/shell_controller.dart';
import '../../state/hosts_controller.dart';
import '../../state/sessions_controller.dart';
import '../../ui/dialog.dart';
import '../../ui/icons.dart';
import '../../ui/menu.dart';
import '../../ui/toast.dart';

/// 主机行上的认证方式副标题。与列表/菜单共用同一个口径。
String hostAuthLabel(HostRow h) {
  if (h.promptEveryTime) return 'hosts.authPrompt'.tr;
  if (h.authMethod == 'key') return 'hosts.authKey'.tr;
  return 'hosts.authPassword'.tr;
}

/// 主机行长按菜单（§5.1 P1）：连接 / 仅 SFTP / 收藏 / 编辑 / 复制 / 删除。
///
/// 紧凑壳与平板侧栏共用，菜单内的动作语义只在这里定义一份。
void showHostMenu(BuildContext context, HostRow h) {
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
